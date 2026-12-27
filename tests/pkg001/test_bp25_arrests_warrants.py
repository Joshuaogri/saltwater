import unittest
from runtime.bp25_arrests_warrants import (
    ActionError, consider_arrest, decide_arrest, record_arrest_execution,
    create_warrant, decide_warrant, update_warrant, create_search,
    update_search, record_seizure, prepare_action_output, BP25AccessError,
    submit_warrant, record_warrant_service, record_warrant_execution,
    record_arrest_safeguards, record_arrest_execution_detail, record_personal_property,
)


class BP25ActionTests(unittest.TestCase):
    def test_arrest_view_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        record = consider_arrest(arrest_id="A1", case_ref="C1", person_ref="P1",
            grounds_refs=("SOURCE-1",), authority_ref="RULE-1", purpose="Fictional grounds",
            actor_ref="player", tick=1, event_id="E1")
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "arrest:A1", "arrest_review"),
            GameGrant(GameActorKind.PLAYER, "arrest.read_field",
                      "arrest:A1/field/status", "arrest_review"),
        ]
        for source in ("C1", "P1", "RULE-1", "SOURCE-1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "arrest_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp25-output-test")
        visible = prepare_action_output(
            policy, actor=actor, record=record, action="read",
            purpose="arrest_review", fields=("status",),
        )
        self.assertEqual(visible, {"status": "CONSIDERED"})
        with self.assertRaises(BP25AccessError):
            prepare_action_output(
                policy, actor=actor, record=record, action="export",
                purpose="arrest_review", fields=("status",),
            )

    def test_arrest_requires_grounds_and_explicit_authority(self):
        with self.assertRaises(ActionError):
            consider_arrest(arrest_id="A", case_ref="C", person_ref="P",
                grounds_refs=(), authority_ref="AUTH", purpose="Purpose",
                actor_ref="player", tick=1, event_id="E1")

    def test_arrest_decision_and_execution_are_separate(self):
        r = consider_arrest(arrest_id="A1", case_ref="C1", person_ref="P1",
            grounds_refs=("SOURCE-1",), authority_ref="RULE-1", purpose="Fictional grounds",
            actor_ref="player", tick=1, event_id="E1")
        r = decide_arrest(r, decision="AUTHORISED", decision_ref="DEC-1",
            actor_ref="player", tick=2, event_id="E2", reason="Decision recorded")
        self.assertEqual(r.status, "AUTHORISED")
        r = record_arrest_execution(r, outcome="COMPLETED", actor_ref="npc-director:officer-1",
            tick=3, event_id="E3", reason="NPC execution outcome")
        self.assertEqual(r.status, "COMPLETED")

    def test_arrest_cannot_execute_without_authorisation(self):
        r = consider_arrest(arrest_id="A1", case_ref="C1", person_ref="P1",
            grounds_refs=("S1",), authority_ref="R1", purpose="Purpose",
            actor_ref="player", tick=1, event_id="E1")
        with self.assertRaises(ActionError):
            record_arrest_execution(r, outcome="COMPLETED", actor_ref="player",
                tick=2, event_id="E2", reason="Attempt")

    def test_warrant_application_is_not_issued_warrant(self):
        w = create_warrant(warrant_id="W1", case_ref="C1", target_ref="PLACE-1",
            target_kind="PREMISES", scope=("ROOM-A",), authority_ref="RULE-1",
            expiry_ref="EXPIRY-1", actor_ref="player", tick=1, event_id="E1")
        self.assertEqual(w.status, "DRAFT")
        with self.assertRaises(ActionError):
            update_warrant(w, new_status="EXECUTED", actor_ref="player",
                tick=2, event_id="E2", reason="Cannot execute draft")

    def test_warrant_decision_and_variation_are_versioned(self):
        w = create_warrant(warrant_id="W1", case_ref="C1", target_ref="PLACE-1",
            target_kind="PREMISES", scope=("ROOM-A",), authority_ref="RULE-1",
            expiry_ref="EXPIRY-1", actor_ref="player", tick=1, event_id="E1")
        w = decide_warrant(w, decision="ISSUED", actor_ref="npc-director:issuer",
            tick=2, event_id="E2", reason="Fictional approval")
        w = update_warrant(w, new_status="SUSPENDED", actor_ref="npc-director:issuer",
            tick=3, event_id="E3", reason="Suspended")
        w = update_warrant(w, new_status="ISSUED", new_expiry_ref="EXPIRY-2",
            actor_ref="npc-director:issuer", tick=4, event_id="E4", reason="Explicit variation")
        self.assertEqual(w.version, 2)
        self.assertEqual(w.expiry_ref, "EXPIRY-2")

    def test_arrest_safeguards_execution_detail_and_personal_property_are_separate(self):
        record = consider_arrest(
            arrest_id="AR-SAFE", case_ref="CASE-1", person_ref="PERSON-1",
            grounds_refs=("GROUND-1",), authority_ref="AUTH-1",
            purpose="Fictional grounds", actor_ref="player", tick=1,
            event_id="AR-SAFE:considered",
        )
        with self.assertRaises(ActionError):
            record_arrest_safeguards(record, notice_refs=("NOTICE-1",),
                actor_ref="player", tick=2, event_id="AR-SAFE:early-safeguard",
                reason="Too early")
        record = decide_arrest(record, decision="AUTHORISED", decision_ref="DEC-1",
            actor_ref="npc-director:decision-maker", tick=2,
            event_id="AR-SAFE:decision", reason="Approved")
        record = record_arrest_safeguards(record, notice_refs=("NOTICE-1",),
            support_refs=("SUPPORT-1",), interpreter_ref="INTERPRETER-1",
            welfare_ref="WELFARE-1", actor_ref="npc-director:officer",
            tick=3, event_id="AR-SAFE:safeguards", reason="Notices and support recorded")
        record = record_arrest_execution(record, outcome="COMPLETED",
            actor_ref="npc-director:officer", tick=4,
            event_id="AR-SAFE:completed", reason="Arrest completed")
        record = record_arrest_execution_detail(record, location_ref="LOC-1",
            persons_present_refs=("OFFICER-1", "PERSON-1"),
            deviations=("No deviation",), actor_ref="npc-director:officer",
            tick=5, event_id="AR-SAFE:execution-detail", reason="Execution details")
        record = record_personal_property(record, property_ref="PROPERTY-1",
            actor_ref="npc-director:officer", tick=6,
            event_id="AR-SAFE:property", reason="Personal property inventoried")
        self.assertEqual(record.safeguard_notice_refs, ("NOTICE-1",))
        self.assertEqual(record.safeguard_support_refs, ("SUPPORT-1",))
        self.assertEqual(record.interpreter_ref, "INTERPRETER-1")
        self.assertEqual(record.welfare_ref, "WELFARE-1")
        self.assertEqual(record.execution_location_ref, "LOC-1")
        self.assertEqual(record.execution_person_refs, ("OFFICER-1", "PERSON-1"))
        self.assertEqual(record.personal_property_refs, ("PROPERTY-1",))
        self.assertNotIn("PROPERTY-1", record.grounds_refs)

    def test_warrant_submission_service_and_execution_are_distinct(self):
        w = create_warrant(warrant_id="W-SERVICE", case_ref="C1", target_ref="PLACE-1",
            target_kind="PREMISES", scope=("ROOM-A",), authority_ref="RULE-1",
            expiry_ref="EXP-1", actor_ref="player", tick=1, event_id="E1",
            conditions=("Only listed premises and rooms",))
        w = submit_warrant(w, actor_ref="player", tick=2,
            event_id="E2", reason="Application submitted")
        self.assertEqual(w.status, "SUBMITTED")
        self.assertEqual(w.conditions, ("Only listed premises and rooms",))
        w = decide_warrant(w, decision="ISSUED", actor_ref="npc-director:issuer",
            tick=3, event_id="E3", reason="Issued")
        with self.assertRaises(ActionError):
            record_warrant_execution(w, outcome="EXECUTED", location_ref="LOC-1",
                persons_present_refs=("PERSON-1",), actor_ref="npc-director:officer",
                tick=4, event_id="E4", reason="Cannot execute before service")
        w = record_warrant_service(w, service_ref="SERVICE-1",
            actor_ref="npc-director:server", tick=4, event_id="E4",
            reason="Service recorded")
        self.assertEqual(w.status, "SERVED")
        with self.assertRaises(ActionError):
            record_warrant_execution(w, outcome="EXECUTED", location_ref="LOC-1",
                persons_present_refs=(), actor_ref="npc-director:officer",
                tick=5, event_id="E5", reason="Persons present missing")
        w = record_warrant_execution(w, outcome="PARTIALLY_EXECUTED",
            location_ref="LOC-1", persons_present_refs=("PERSON-1", "OFFICER-1"),
            deviations=("One room inaccessible",), actor_ref="npc-director:officer",
            tick=5, event_id="E5", reason="Partial execution")
        self.assertEqual(w.status, "PARTIALLY_EXECUTED")
        self.assertEqual(w.execution_location_ref, "LOC-1")
        self.assertEqual(w.execution_person_refs, ("PERSON-1", "OFFICER-1"))
        self.assertEqual(w.execution_deviations, ("One room inaccessible",))

    def test_warrant_cannot_skip_submission_or_issue_before_service(self):
        w = create_warrant(warrant_id="W-GATED", case_ref="C1", target_ref="PLACE-1",
            target_kind="PREMISES", scope=("ROOM-A",), authority_ref="RULE-1",
            expiry_ref="EXP-1", actor_ref="player", tick=1, event_id="E1")
        with self.assertRaises(ActionError):
            record_warrant_service(w, service_ref="SERVICE-1",
                actor_ref="npc-director:server", tick=2, event_id="E2",
                reason="Draft cannot be served")
        with self.assertRaises(ActionError):
            update_warrant(w, new_status="EXECUTED", actor_ref="player",
                tick=2, event_id="E2", reason="Cannot bypass service")

    def test_search_requires_explicit_scope_and_authority(self):
        with self.assertRaises(ActionError):
            create_search(search_id="S", case_ref="C", target_ref="P",
                target_kind="PREMISES", authority_ref="R", scope=(),
                actor_ref="player", tick=1, event_id="E1")

    def test_seizure_links_bp23_exhibit_without_owning_custody(self):
        s = create_search(search_id="S1", case_ref="C1", target_ref="PLACE-1",
            target_kind="PREMISES", authority_ref="RULE-1", scope=("ROOM-A",),
            actor_ref="player", tick=1, event_id="E1")
        s = update_search(s, new_status="AUTHORISED", actor_ref="player",
            tick=2, event_id="E2", reason="Approved")
        s = update_search(s, new_status="IN_PROGRESS", actor_ref="npc-director:officer",
            tick=3, event_id="E3", reason="Started")
        s = record_seizure(s, exhibit_ref="EX-1", authority_ref="RULE-1",
            actor_ref="npc-director:officer", tick=4, event_id="E4", reason="Item seized")
        self.assertEqual(s.seized_exhibit_refs, ("EX-1",))
        self.assertFalse(hasattr(s, "custody"))

    def test_duplicate_seizure_and_wrong_authority_rejected(self):
        s = create_search(search_id="S1", case_ref="C1", target_ref="P1",
            target_kind="PROPERTY", authority_ref="R1", scope=("ITEMS",),
            actor_ref="player", tick=1, event_id="E1")
        s = update_search(s, new_status="AUTHORISED", actor_ref="player",
            tick=2, event_id="E2", reason="Approved")
        s = update_search(s, new_status="IN_PROGRESS", actor_ref="player",
            tick=3, event_id="E3", reason="Started")
        with self.assertRaises(ActionError):
            record_seizure(s, exhibit_ref="EX-1", authority_ref="WRONG",
                actor_ref="player", tick=4, event_id="E4", reason="Wrong authority")


if __name__ == "__main__":
    unittest.main()
