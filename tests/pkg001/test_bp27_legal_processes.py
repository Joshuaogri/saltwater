import unittest
from runtime.bp27_legal_processes import (
    LegalProcessError, create_referral, submit_referral, decide_referral,
    add_disclosure_reference, file_with_court,
    prepare_legal_process_output, BP27AccessError,
)


def referral():
    return create_referral(referral_id="LR1", case_ref="CASE1",
        person_ref="PERSON1", offence_ref="OFFENCE1", source_refs=("SRC1",),
        actor_ref="player", tick=1, event_id="E1", reason="Refer for review")


class BP27LegalProcessTests(unittest.TestCase):
    def test_legal_process_view_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "legal-process:LR1", "legal_review"),
            GameGrant(GameActorKind.PLAYER, "legal_process.read_field",
                      "legal-process:LR1/field/status", "legal_review"),
        ]
        for source in ("CASE1", "PERSON1", "OFFENCE1", "SRC1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "legal_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp27-output-test")
        visible = prepare_legal_process_output(
            policy, actor=actor, process=referral(), action="read",
            purpose="legal_review", fields=("status", "person_ref"),
        )
        self.assertEqual(visible, {"status": "REFERRED"})
        with self.assertRaises(BP27AccessError):
            prepare_legal_process_output(
                policy, actor=actor, process=referral(), action="export",
                purpose="legal_review", fields=("status",),
            )

    def test_referral_requires_source(self):
        with self.assertRaises(LegalProcessError):
            create_referral(referral_id="R", case_ref="C", person_ref="P",
                offence_ref="O", source_refs=(), actor_ref="player",
                tick=1, event_id="E", reason="No source")

    def test_referral_submission_and_npc_charge_decision(self):
        p = submit_referral(referral(), actor_ref="player", tick=2,
            event_id="E2", reason="Submit")
        p = decide_referral(p, decision="CHARGE", decision_ref="DEC1",
            charge_ref="CHG1", actor_ref="npc-director:legal-officer",
            tick=3, event_id="E3", reason="NPC legal decision")
        self.assertEqual(p.status, "CHARGE_AUTHORISED")
        self.assertEqual(p.charge_ref, "CHG1")

    def test_no_charge_and_defer_are_distinct(self):
        p = submit_referral(referral(), actor_ref="player", tick=2,
            event_id="E2", reason="Submit")
        p = decide_referral(p, decision="NO_CHARGE", decision_ref="D1",
            actor_ref="npc-director:reviewer", tick=3, event_id="E3",
            reason="Insufficient material")
        self.assertEqual(p.status, "NO_CHARGE")
        self.assertIsNone(p.charge_ref)

    def test_charge_requires_charge_reference(self):
        p = submit_referral(referral(), actor_ref="player", tick=2,
            event_id="E2", reason="Submit")
        with self.assertRaises(LegalProcessError):
            decide_referral(p, decision="CHARGE", decision_ref="D1",
                actor_ref="player", tick=3, event_id="E3", reason="Missing charge")

    def test_decision_requires_submitted_referral(self):
        with self.assertRaises(LegalProcessError):
            decide_referral(referral(), decision="DEFER", decision_ref="D1",
                actor_ref="player", tick=2, event_id="E2", reason="Not submitted")

    def test_disclosure_links_source_without_copying_it(self):
        p = submit_referral(referral(), actor_ref="player", tick=2,
            event_id="E2", reason="Submit")
        p = decide_referral(p, decision="CHARGE", decision_ref="D1",
            charge_ref="CHG1", actor_ref="npc-director:reviewer",
            tick=3, event_id="E3", reason="Authorised")
        p = add_disclosure_reference(p, source_ref="EXACT-SOURCE-V2",
            actor_ref="npc-director:disclosure", tick=4, event_id="E4",
            reason="Include source version")
        self.assertEqual(p.disclosure_refs, ("EXACT-SOURCE-V2",))

    def test_only_authorised_charge_can_be_filed_to_bp28(self):
        p = submit_referral(referral(), actor_ref="player", tick=2,
            event_id="E2", reason="Submit")
        p = decide_referral(p, decision="CHARGE", decision_ref="D1",
            charge_ref="CHG1", actor_ref="npc-director:reviewer",
            tick=3, event_id="E3", reason="Authorised")
        p = file_with_court(p, court_ref="BP28-COURT", filing_ref="F1",
            actor_ref="npc-director:prosecutor", tick=4, event_id="E4",
            reason="Transmit charge")
        self.assertEqual(p.status, "FILED")
        self.assertEqual(p.court_ref, "BP28-COURT")

    def test_duplicate_event_and_non_monotonic_tick_rejected(self):
        p = submit_referral(referral(), actor_ref="player", tick=2,
            event_id="E2", reason="Submit")
        with self.assertRaises(LegalProcessError):
            decide_referral(p, decision="DEFER", decision_ref="D1",
                actor_ref="player", tick=1, event_id="E3", reason="Old tick")
        with self.assertRaises(LegalProcessError):
            decide_referral(p, decision="DEFER", decision_ref="D1",
                actor_ref="player", tick=3, event_id="E2", reason="Duplicate event")


if __name__ == "__main__":
    unittest.main()
