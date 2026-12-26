import unittest
from dataclasses import FrozenInstanceError
from runtime.postgres_bp16_specialist_owner_port import _decode, _encode
from runtime.bp17_victims_witnesses import (
    ParticipantError, create_participant, add_role, change_role_status,
    set_contact_preferences, record_contact_outcome, set_needs_state, link_source,
    record_need, record_safeguarding_concern, update_safeguarding_status,
    create_support_referral, progress_support_referral, update_referral_consent,
    set_confidentiality, authorised_participant_view_bp42, BP17AccessError,
)


class BP17ParticipantTests(unittest.TestCase):
    def setUp(self):
        self.p = create_participant(participant_id="P-1", person_ref="PERSON-1",
            case_id="CASE-1", role="ALLEGED_VICTIM", source_ref="REPORT-1",
            actor_ref="player", tick=1)

    def test_participant_view_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        resource = "case/CASE-1/participant/P-1"
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "participant.read", resource,
                      "participant_record_access"),
            GameGrant(GameActorKind.PLAYER, "read", "source:REPORT-1",
                      "participant_record_access:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:CASE-1",
                      "participant_record_access:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:PERSON-1",
                      "participant_record_access:source"),
            GameGrant(GameActorKind.PLAYER, "participant.read_field",
                      resource + "/field/roles", "participant_record_access"),
        ), InMemoryGameAccessAudit(), "bp17-view-test")
        view = authorised_participant_view_bp42(
            self.p, participant_id="P-1", actor=actor, policy=policy,
            fields=("roles", "safe_contact_ref"),
        )
        self.assertIn("roles", view)
        self.assertNotIn("safe_contact_ref", view)

    def test_participant_view_denies_missing_source_permission(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        resource = "case/CASE-1/participant/P-1"
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "participant.read", resource,
                      "participant_record_access"),
            GameGrant(GameActorKind.PLAYER, "participant.read_field",
                      resource + "/field/roles", "participant_record_access"),
        ), InMemoryGameAccessAudit(), "bp17-source-denial")
        with self.assertRaises(BP17AccessError):
            authorised_participant_view_bp42(
                self.p, participant_id="P-1", actor=actor, policy=policy,
                fields=("roles",),
            )

    def test_person_and_case_are_references_not_duplicate_records(self):
        self.assertEqual(self.p.roles[0].person_ref, "PERSON-1")
        self.assertEqual(self.p.roles[0].case_id, "CASE-1")
        self.assertFalse(hasattr(self.p, "person"))

    def test_victim_and_witness_roles_can_coexist(self):
        p = add_role(self.p, participant_id="P-2", person_ref="PERSON-1",
            case_id="CASE-1", role="WITNESS", source_ref="CALL-2",
            actor_ref="player", tick=2, reason="Separate reported role", event_id="E-2")
        self.assertEqual({r.role for r in p.roles}, {"ALLEGED_VICTIM", "WITNESS"})

    def test_role_status_preserves_history(self):
        p = change_role_status(self.p, participant_id="P-1", new_status="ACTIVE",
            actor_ref="player", tick=2, reason="Basis reviewed", event_id="E-2")
        self.assertEqual(p.roles[0].status, "ACTIVE")
        self.assertEqual(self.p.roles[0].status, "PROPOSED")

    def test_no_duplicate_equivalent_role(self):
        with self.assertRaises(ParticipantError):
            add_role(self.p, participant_id="P-2", person_ref="PERSON-1",
                case_id="CASE-1", role="ALLEGED_VICTIM", source_ref="REPORT-2",
                actor_ref="player", tick=2, reason="Duplicate", event_id="E-2")

    def test_contact_uses_restricted_reference_not_raw_value(self):
        p = set_contact_preferences(self.p, safe_contact_ref="CONTACT-REF-1",
            allowed_methods=("SMS",), actor_ref="player", tick=2,
            reason="Participant preference", event_id="E-2")
        self.assertEqual(p.safe_contact_ref, "CONTACT-REF-1")
        self.assertEqual(p.allowed_contact_methods, ("SMS",))

    def test_contact_refusal_is_recorded_without_inference(self):
        p = record_contact_outcome(self.p, outcome="REFUSED", actor_ref="player",
            tick=2, reason="Participant declined contact", event_id="E-2",
            purpose="Voluntary contact", channel="PHONE",
            authority_ref="AUTH:CONTACT:TEST")
        self.assertEqual(p.events[-1].kind, "CONTACT_REFUSED")

    def test_needs_unknown_and_declined_are_distinct(self):
        p = set_needs_state(self.p, state="DECLINED", actor_ref="player",
            tick=2, reason="Assessment declined", event_id="E-2")
        self.assertEqual(self.p.needs_state, "NOT_ASSESSED")
        self.assertEqual(p.needs_state, "DECLINED")

    def test_source_links_are_unique_and_history_is_immutable(self):
        p = link_source(self.p, source_ref="INTERVIEW-1", actor_ref="player",
            tick=2, reason="Link source", event_id="E-2")
        with self.assertRaises(ParticipantError):
            link_source(p, source_ref="INTERVIEW-1", actor_ref="player",
                tick=3, reason="Duplicate", event_id="E-3")
        with self.assertRaises(FrozenInstanceError):
            p.roles[0].status = "ENDED"


    def test_verified_contact_requires_restricted_contact_reference(self):
        with self.assertRaises(ParticipantError):
            set_contact_preferences(self.p, safe_contact_ref=None,
                allowed_methods=("PHONE",), actor_ref="player", tick=2,
                reason="Invalid verification", event_id="E-2",
                verification_state="VERIFIED")

    def test_contact_record_carries_purpose_channel_authority_and_expiry(self):
        p = set_contact_preferences(self.p, safe_contact_ref="CONTACT-REF-2",
            allowed_methods=("PHONE",), actor_ref="player", tick=2,
            reason="Verified safe number", event_id="E-2",
            verification_state="VERIFIED", expires_tick=20)
        p = record_contact_outcome(p, outcome="REFUSED", actor_ref="npc-director:caseworker",
            tick=3, reason="Participant declined", event_id="E-3",
            purpose="Arrange voluntary statement", channel="PHONE",
            authority_ref="AUTH:CONTACT:1", source_ref="CALL-1", source_version=2)
        event = p.events[-1]
        self.assertEqual((event.purpose, event.channel, event.authority_ref),
                         ("Arrange voluntary statement", "PHONE", "AUTH:CONTACT:1"))
        self.assertEqual(p.contact_expires_tick, 20)
        self.assertEqual(p.contact_verification, "VERIFIED")
        self.assertIn(("CALL-1", 2), p.source_versions)
        self.assertEqual(event.source_version, 2)

    def test_need_details_preserve_attribution_and_source(self):
        p = record_need(self.p, category="LANGUAGE", detail="Interpreter requested",
            source_ref="STATEMENT-1", attributed_to="PARTICIPANT",
            actor_ref="player", tick=2, reason="Participant request", event_id="E-2")
        self.assertEqual(p.needs_details[0].attributed_to, "PARTICIPANT")
        self.assertEqual(p.needs_details[0].source_ref, "STATEMENT-1")
        self.assertEqual(p.needs_state, "NEEDS_RECORDED")

    def test_safeguarding_concern_requires_source_authority_and_keeps_uncertainty(self):
        p = record_safeguarding_concern(self.p, concern_id="SAFE-1",
            basis="Participant reported unwanted contact", uncertainty="UNVERIFIED",
            source_ref="REPORT-2", authority_ref="AUTH:SAFEGUARD:1",
            actor_ref="npc-director:safeguarding", tick=2,
            reason="Record concern", event_id="E-2")
        self.assertEqual(p.safeguarding[0].status, "OPEN")
        self.assertEqual(p.safeguarding[0].uncertainty, "UNVERIFIED")
        p = update_safeguarding_status(p, concern_id="SAFE-1", status="REVIEWED",
            authority_ref="AUTH:SAFEGUARD:1", actor_ref="player", tick=3,
            reason="Review completed", event_id="E-3")
        self.assertEqual(p.safeguarding[0].status, "REVIEWED")

    def test_support_referral_tracks_consent_disclosure_and_provider_outcome(self):
        p = create_support_referral(self.p, referral_id="REF-1",
            provider_ref="NPC-SUPPORT-SERVICE-1", purpose="Offer support",
            consent_state="GIVEN", authority_ref="AUTH:REFERRAL:1",
            disclosure_refs=("REPORT-1",), actor_ref="player", tick=2,
            reason="Participant agreed", event_id="E-2")
        p = progress_support_referral(p, referral_id="REF-1", status="SENT",
            actor_ref="npc-director:caseworker", tick=3,
            reason="Referral sent", event_id="E-3")
        p = progress_support_referral(p, referral_id="REF-1", status="DELIVERED",
            actor_ref="npc-director:caseworker", tick=4,
            reason="Provider received referral", event_id="E-4")
        p = progress_support_referral(p, referral_id="REF-1", status="ACKNOWLEDGED",
            actor_ref="npc-director:caseworker", tick=5,
            reason="Provider acknowledged", event_id="E-5")
        p = progress_support_referral(p, referral_id="REF-1", status="ACCEPTED",
            actor_ref="npc-director:caseworker", tick=6,
            reason="Provider accepted", event_id="E-6")
        p = progress_support_referral(p, referral_id="REF-1", status="COMPLETED",
            actor_ref="npc-director:caseworker", tick=7,
            reason="Support completed", event_id="E-7", outcome="Participant received support")
        self.assertEqual(p.referrals[0].status, "COMPLETED")
        self.assertEqual(p.referrals[0].outcome, "Participant received support")
        self.assertEqual(p.referrals[0].disclosure_refs, ("REPORT-1",))
        with self.assertRaises(ParticipantError):
            create_support_referral(self.p, referral_id="REF-DENIED",
                provider_ref="NPC-SUPPORT-SERVICE-1", purpose="Offer support",
                consent_state="DECLINED", authority_ref="AUTH:REFERRAL:1",
                disclosure_refs=("REPORT-1",), actor_ref="player", tick=2,
                reason="Declined", event_id="E-2")

    def test_pending_referral_consent_must_be_resolved_before_delivery(self):
        p = create_support_referral(self.p, referral_id="REF-PENDING",
            provider_ref="NPC-SUPPORT-SERVICE-1", purpose="Offer support",
            consent_state="PENDING", authority_ref="AUTH:REFERRAL:2",
            disclosure_refs=("REPORT-1",), actor_ref="player", tick=2,
            reason="Await participant response", event_id="E-2")
        with self.assertRaises(ParticipantError):
            progress_support_referral(p, referral_id="REF-PENDING", status="SENT",
                actor_ref="player", tick=3, reason="Premature send", event_id="E-3")
        p = update_referral_consent(p, referral_id="REF-PENDING",
            consent_state="GIVEN", actor_ref="player", tick=3,
            reason="Participant agreed", event_id="E-3")
        p = progress_support_referral(p, referral_id="REF-PENDING", status="SENT",
            actor_ref="npc-director:caseworker", tick=4,
            reason="Send authorised referral", event_id="E-4")
        self.assertEqual(p.referrals[0].status, "SENT")

    def test_bp17_typed_owner_snapshot_round_trips_all_participant_history(self):
        p = record_need(self.p, category="ACCESSIBILITY",
            detail="Step-free access requested", source_ref="NEEDS-1",
            attributed_to="PARTICIPANT", actor_ref="player", tick=2,
            reason="Record need", event_id="E-2", source_version=2)
        p = record_safeguarding_concern(p, concern_id="SAFE-SNAPSHOT",
            basis="Participant reported unwanted contact", uncertainty="UNVERIFIED",
            source_ref="SAFE-SOURCE-1", source_version=3,
            authority_ref="AUTH:SAFEGUARD:SNAPSHOT", actor_ref="player",
            tick=3, reason="Record concern", event_id="E-3")
        p = create_support_referral(p, referral_id="REF-SNAPSHOT",
            provider_ref="BP04:PROVIDER:1", purpose="Offer support",
            consent_state="GIVEN", authority_ref="AUTH:REFERRAL:SNAPSHOT",
            disclosure_refs=("NEEDS-1", "SAFE-SOURCE-1"), actor_ref="player",
            tick=4, reason="Create referral", event_id="E-4")
        p = set_confidentiality(p, state="RESTRICTED",
            authority_ref="AUTH:CONFIDENTIALITY:SNAPSHOT", actor_ref="player",
            tick=5, reason="Restrict participant record", event_id="E-5")
        restored = _decode(_encode(p))
        self.assertEqual(restored, p)
        self.assertEqual(restored.source_versions,
                         (("REPORT-1", 1), ("NEEDS-1", 2), ("SAFE-SOURCE-1", 3)))

    def test_confidentiality_changes_are_attributed_and_authorised(self):
        p = set_confidentiality(self.p, state="RESTRICTED",
            authority_ref="AUTH:CONFIDENTIALITY:1", actor_ref="player",
            tick=2, reason="Participant protection", event_id="E-2")
        self.assertEqual(p.confidentiality_state, "RESTRICTED")
        self.assertEqual(p.events[-1].kind, "CONFIDENTIALITY_RESTRICTED")

    def test_source_links_retain_exact_version(self):
        p = link_source(self.p, source_ref="INTERVIEW-2", source_version=3,
            actor_ref="player", tick=2, reason="Link owner version",
            event_id="E-2")
        self.assertIn(("INTERVIEW-2", 3), p.source_versions)


    def test_role_effective_periods_survive_end_and_reopening(self):
        p = change_role_status(self.p, participant_id="P-1", new_status="ACTIVE",
            actor_ref="player", tick=2, reason="Role confirmed", event_id="E-2")
        self.assertEqual(p.roles[0].effective_periods, ((2, None),))
        p = change_role_status(p, participant_id="P-1", new_status="ENDED",
            actor_ref="player", tick=3, reason="Role ended", event_id="E-3")
        self.assertEqual(p.roles[0].effective_periods, ((2, 3),))
        p = change_role_status(p, participant_id="P-1", new_status="REOPENED",
            actor_ref="player", tick=4, reason="New source reopens role", event_id="E-4")
        self.assertEqual(p.roles[0].effective_periods, ((2, 3), (4, None)))

    def test_initial_and_added_roles_preserve_exact_source_versions(self):
        p = create_participant(participant_id="P-VERSIONED", person_ref="PERSON-1",
            case_id="CASE-1", role="WITNESS", source_ref="STATEMENT-1",
            actor_ref="player", tick=1, source_version=7)
        self.assertEqual(p.source_versions, (("STATEMENT-1", 7),))
        self.assertEqual(p.events[0].source_version, 7)
        p = add_role(p, participant_id="P-SECOND", person_ref="PERSON-1",
            case_id="CASE-1", role="AFFECTED_PERSON", source_ref="CALL-2",
            actor_ref="player", tick=2, reason="Separate role", event_id="E-2",
            source_version=9)
        self.assertIn(("CALL-2", 9), p.source_versions)
        self.assertEqual(p.events[-1].source_version, 9)


if __name__ == "__main__":
    unittest.main()
