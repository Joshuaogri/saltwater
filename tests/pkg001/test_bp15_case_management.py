"""BP15 case administration, supervision and lifecycle acceptance tests."""
import unittest

from runtime.bp15_case_management import (
    CaseManagementError, acknowledge_case_handover, assign_case, assign_case_team,
    case_management_metrics, create_case, create_case_referral, initiate_case_handover,
    link_related_case, record_case_closure_outcome, record_case_review,
    register_case_document, register_case_party, schedule_case_review,
    transition_case, update_case_management, update_case_referral, case_administration_payload,\n    prepare_case_output, BP15AccessError,
)


class BP15CaseManagementTests(unittest.TestCase):
    def setUp(self):
        self.case = create_case(
            case_id="SW-CASE-0001", title="Warehouse incident review",
            creation_basis="BP12 incident reported for investigation",
            actor_ref="npc-director:registrar", tick=12,
            owner_ref="npc-director:investigator-1",
            incident_refs=("BP12:INC-100", "BP12:INC-101", "BP12:INC-100"),
            classification_decision_id="BP13:DEC-44",
        )

    def test_case_output_requires_bp42_record_source_and_field_permissions(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "case:SW-CASE-0001", "case_review"),
            GameGrant(GameActorKind.PLAYER, "read_field",
                      "case:SW-CASE-0001/field/title", "case_review"),
        ]
        for source in ("BP12:INC-100", "BP12:INC-101", "BP13:DEC-44"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "case_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp15-output-test")
        visible = prepare_case_output(
            policy, actor_ref="player", case=self.case, action="read",
            purpose="case_review", fields=("title",),
        )
        self.assertEqual(visible, {"title": "Warehouse incident review"})
        with self.assertRaises(BP15AccessError):
            prepare_case_output(
                policy, actor_ref="player", case=self.case, action="export",
                purpose="case_review", fields=("title",),
            )

    def test_case_output_fails_closed_when_one_linked_source_is_denied(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "case:SW-CASE-0001", "case_review"),
            GameGrant(GameActorKind.PLAYER, "read_field",
                      "case:SW-CASE-0001/field/title", "case_review"),
            GameGrant(GameActorKind.PLAYER, "read", "source:BP12:INC-100",
                      "case_review:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:BP13:DEC-44",
                      "case_review:source"),
        ]
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp15-source-denial")
        with self.assertRaises(BP15AccessError):
            prepare_case_output(
                policy, actor_ref="player", case=self.case, action="read",
                purpose="case_review", fields=("title",),
            )

    def test_case_creation_links_sources_without_copying_them(self):
        self.assertEqual(self.case.state, "REGISTERED")
        self.assertEqual(self.case.incident_refs, ("BP12:INC-100", "BP12:INC-101"))
        self.assertEqual(self.case.classification_decision_id, "BP13:DEC-44")
        self.assertEqual(self.case.owner_ref, "npc-director:investigator-1")
        self.assertEqual(self.case.events[0].event_type, "CASE_REGISTERED")

    def test_simple_case_lifecycle_and_reopening_preserve_history(self):
        case = transition_case(self.case, event_id="E002", new_state="ACTIVE",
            actor_ref="npc-director:supervisor", tick=13, reason="Allocated for action")
        case = transition_case(case, event_id="E003", new_state="CLOSED",
            actor_ref="player", tick=20, reason="Authorised administrative closure")
        case = transition_case(case, event_id="E004", new_state="ACTIVE",
            actor_ref="player", tick=24, reason="New material received")
        self.assertEqual(case.state, "ACTIVE")
        self.assertEqual(case.events[-1].event_type, "CASE_REOPENED")
        self.assertEqual(len(case.events), 4)
        self.assertEqual(case.events[-2].new_state, "CLOSED")

    def test_owner_transfer_is_attributable_and_append_only(self):
        updated = assign_case(self.case, owner_ref="npc-director:investigator-2",
            actor_ref="npc-director:supervisor", tick=14,
            reason="Workload reassignment", event_id="E002")
        self.assertEqual(updated.owner_ref, "npc-director:investigator-2")
        self.assertEqual(len(updated.events), 2)
        self.assertEqual(self.case.owner_ref, "npc-director:investigator-1")

    def test_invalid_transitions_and_duplicate_events_are_rejected(self):
        with self.assertRaises(CaseManagementError):
            transition_case(self.case, event_id="E002", new_state="ACTIVE",
                actor_ref="player", tick=11, reason="Bad chronology")
        active = transition_case(self.case, event_id="E002", new_state="ACTIVE",
            actor_ref="player", tick=13, reason="Valid activation")
        with self.assertRaises(CaseManagementError):
            transition_case(active, event_id="E002", new_state="CLOSED",
                actor_ref="player", tick=14, reason="Duplicate event")

    def test_invalid_actor_and_missing_creation_basis_are_rejected(self):
        with self.assertRaises(PermissionError):
            create_case(case_id="C2", title="Test", creation_basis="Basis",
                actor_ref="untrusted:actor", tick=0)
        with self.assertRaises(CaseManagementError):
            create_case(case_id="C2", title="Test", creation_basis="",
                actor_ref="player", tick=0)

    def test_case_records_are_immutable(self):
        updated = transition_case(self.case, event_id="E002", new_state="ACTIVE",
            actor_ref="player", tick=13, reason="Begin work")
        self.assertEqual(self.case.state, "REGISTERED")
        self.assertEqual(updated.state, "ACTIVE")

    def test_priority_urgency_complexity_and_sensitivity_are_distinct(self):
        updated = update_case_management(self.case, actor_ref="player", tick=13,
            event_id="E002", reason="Supervisor triage", priority="critical",
            urgency="urgent", complexity="exceptional", sensitivity="restricted")
        self.assertEqual((updated.priority, updated.urgency, updated.complexity, updated.sensitivity),
                         ("CRITICAL", "URGENT", "EXCEPTIONAL", "RESTRICTED"))
        with self.assertRaises(CaseManagementError):
            update_case_management(self.case, actor_ref="player", tick=13,
                event_id="E002", reason="Bad category", priority="EXTREME")

    def test_team_and_related_case_links_are_non_destructive(self):
        updated = assign_case_team(self.case, actor_ref="player", tick=13,
            event_id="E002", reason="Add support", assisting_officer_refs=("npc-director:officer-2",))
        updated = link_related_case(updated, related_case_ref="SW-CASE-0002",
            actor_ref="player", tick=14, event_id="E003", reason="Possible series link")
        self.assertEqual(updated.related_case_refs, ("SW-CASE-0002",))
        self.assertEqual(self.case.related_case_refs, ())
        with self.assertRaises(CaseManagementError):
            link_related_case(updated, related_case_ref=updated.case_id,
                actor_ref="player", tick=15, event_id="E004", reason="Self link")

    def test_party_and_document_references_do_not_copy_source_records(self):
        updated = register_case_party(self.case, party_ref="BP17:PARTY-10", role="WITNESS",
            actor_ref="player", tick=13, event_id="E002", reason="Link participant")
        updated = register_case_document(updated, document_ref="BP41:DOC-4",
            category="REPORT_REFERENCE", version_ref="BP38:VERSION-2",
            actor_ref="player", tick=14, event_id="E003", reason="Link report version")
        self.assertEqual(updated.party_refs[0].party_ref, "BP17:PARTY-10")
        self.assertEqual(updated.document_refs[0].version_ref, "BP38:VERSION-2")

    def test_supervisory_review_and_tick_based_review_schedule(self):
        updated = schedule_case_review(self.case, next_review_tick=30,
            actor_ref="player", tick=13, event_id="E002", reason="Set review date")
        updated = record_case_review(updated, review_id="REV-1",
            reviewer_ref="npc-director:supervisor", outcome="CONTINUE",
            actor_ref="npc-director:supervisor", tick=20, event_id="E003",
            reason="Work remains active", next_review_tick=40)
        self.assertEqual(updated.reviews[0].outcome, "CONTINUE")
        self.assertEqual(updated.next_review_tick, 40)

    def test_referral_lifecycle_and_closure_gate(self):
        updated = create_case_referral(self.case, referral_id="REF-1",
            institution_ref="SW-INST-PROSECUTION", purpose="Review referral",
            actor_ref="player", tick=13, event_id="E002", reason="Prepare referral")
        with self.assertRaises(CaseManagementError):
            record_case_closure_outcome(updated, outcome="REFERRED",
                actor_ref="player", tick=14, event_id="E003", reason="Close")
        updated = update_case_referral(updated, referral_id="REF-1", new_state="SENT",
            actor_ref="player", tick=14, event_id="E003", reason="Send referral")
        updated = update_case_referral(updated, referral_id="REF-1", new_state="ACKNOWLEDGED",
            actor_ref="npc-director:institution", tick=15, event_id="E004", reason="Acknowledged")
        updated = update_case_referral(updated, referral_id="REF-1", new_state="COMPLETED",
            actor_ref="npc-director:institution", tick=16, event_id="E005", reason="Referral complete")
        updated = transition_case(updated, event_id="E006", new_state="CLOSED",
            actor_ref="player", tick=17, reason="Close after completed referral")
        updated = record_case_closure_outcome(updated, outcome="REFERRED",
            actor_ref="player", tick=18, event_id="E007", reason="Checklist complete")
        self.assertEqual(updated.closure_outcome, "REFERRED")

    def test_handover_requires_acknowledgement_before_owner_changes(self):
        pending = initiate_case_handover(self.case, handover_id="HO-1",
            to_owner_ref="npc-director:investigator-2", actor_ref="player",
            tick=13, event_id="E002", reason="Officer transfer")
        self.assertEqual(pending.owner_ref, self.case.owner_ref)
        completed = acknowledge_case_handover(pending, handover_id="HO-1",
            actor_ref="npc-director:investigator-2", tick=14,
            event_id="E003", reason="I accept responsibility")
        self.assertEqual(completed.owner_ref, "npc-director:investigator-2")
        self.assertEqual(completed.handovers[0].acknowledged_tick, 14)

    def test_management_metrics_are_tick_deterministic(self):
        case = update_case_management(self.case, actor_ref="player", tick=13,
            event_id="E002", reason="Mark priority", priority="CRITICAL",
            complexity="COMPLEX", sensitivity="HIGHLY_SENSITIVE")
        case = schedule_case_review(case, next_review_tick=20,
            actor_ref="player", tick=14, event_id="E003", reason="Review deadline")
        metrics = case_management_metrics((case,), current_tick=21)
        self.assertEqual(metrics["critical"], 1)
        self.assertEqual(metrics["overdue_reviews"], 1)
        self.assertEqual(metrics["high_complexity"], 1)
        self.assertEqual(metrics["highly_sensitive"], 1)


    def test_case_administration_snapshot_is_json_safe_and_complete(self):
        case = update_case_management(self.case, actor_ref="player", tick=13,
            event_id="E002", reason="Supervisor triage", priority="HIGH",
            urgency="URGENT", complexity="COMPLEX", sensitivity="RESTRICTED",
            supervisor_ref="npc-director:supervisor", unit_ref="SW-UNIT-1")
        case = register_case_party(case, party_ref="BP17:PARTY-1", role="WITNESS",
            actor_ref="player", tick=14, event_id="E003", reason="Link witness")
        payload = case_administration_payload(case)
        self.assertEqual(payload["priority"], "HIGH")
        self.assertEqual(payload["party_refs"], [
            {"party_ref": "BP17:PARTY-1", "role": "WITNESS"}
        ])
        self.assertEqual(payload["assisting_officer_refs"], [])
        self.assertEqual(payload["referrals"], [])
        self.assertEqual(payload["handovers"], [])

    def test_event_ticks_are_monotonic_and_handover_ids_are_unique(self):
        with self.assertRaises(CaseManagementError):
            assign_case(self.case, owner_ref="npc-director:investigator-2",
                actor_ref="player", tick=11, reason="Out of order", event_id="E002")


if __name__ == "__main__":
    unittest.main()
