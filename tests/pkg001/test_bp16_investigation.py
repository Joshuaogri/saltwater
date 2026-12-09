import unittest
from dataclasses import FrozenInstanceError
from runtime.bp16_investigation import (
    InvestigationError, InvestigationPortfolio, add_investigation, create_investigation,
    add_task, update_task, link_source, record_action, set_investigation_status,
    add_work_item, update_work_item, assign_team_member, acknowledge_handover,
    record_specialist_response, record_review, npc_task_eligibility, task_summary,
    investigation_snapshot, restore_investigation, create_workstream, add_objective,
    add_lead, add_hypothesis, record_decision, submit_specialist_request,
    create_handover, record_npc_task_result,
)


class BP16InvestigationTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(investigation_id="I-1", case_id="C-1",
            title="Main enquiry", actor_ref="player", tick=1)

    def test_references_bp15_case_without_copying_case(self):
        self.assertEqual(self.inv.case_id, "C-1")
        self.assertFalse(hasattr(self.inv, "case"))

    def test_multiple_investigations_per_case(self):
        portfolio = InvestigationPortfolio("C-1")
        portfolio = add_investigation(portfolio, self.inv)
        second = create_investigation(investigation_id="I-2", case_id="C-1",
            title="Separate mandate", actor_ref="player", tick=1)
        portfolio = add_investigation(portfolio, second)
        self.assertEqual(len(portfolio.investigations),  2)
        with self.assertRaises(InvestigationError):
            add_investigation(portfolio, second)

    def test_task_assignment_and_completion_record_actual_outcome(self):
        inv = add_task(self.inv, task_id="T-1", description="Check supplied record",
            actor_ref="player", tick=2, reason="Player instruction")
        inv = update_task(inv, task_id="T-1", new_status="ASSIGNED",
            owner_ref="npc-director:officer-1", actor_ref="player", tick=3,
            reason="Allocate work", event_id="E-3")
        inv = update_task(inv, task_id="T-1", new_status="IN_PROGRESS",
            actor_ref="npc-director:officer-1", tick=4, reason="Started", event_id="E-4")
        inv = update_task(inv, task_id="T-1", new_status="COMPLETED",
            actor_ref="npc-director:officer-1", tick=5, reason="Returned result",
            event_id="E-5", result_category="INCONCLUSIVE", result_summary="No reliable match")
        self.assertEqual(inv.tasks[0].status, "COMPLETED")
        self.assertEqual(inv.tasks[0].result_category, "INCONCLUSIVE")

    def test_task_completion_requires_outcome_and_dependencies(self):
        inv = add_task(self.inv, task_id="T-1", description="First", actor_ref="player",
            tick=2, reason="Plan")
        inv = add_task(inv, task_id="T-2", description="Second", actor_ref="player",
            tick=3, reason="Plan", dependencies=("T-1",))
        inv = update_task(inv, task_id="T-2", new_status="ASSIGNED", owner_ref="npc-director:two",
            actor_ref="player", tick=4, reason="Assign", event_id="E4")
        inv = update_task(inv, task_id="T-2", new_status="IN_PROGRESS", actor_ref="npc-director:two",
            tick=5, reason="Start", event_id="E5")
        with self.assertRaises(InvestigationError):
            update_task(inv, task_id="T-2", new_status="COMPLETED", actor_ref="npc-director:two",
                tick=6, reason="Try early", event_id="E6", result_category="SUCCESS", result_summary="Done")
        with self.assertRaises(InvestigationError):
            update_task(inv, task_id="T-1", new_status="COMPLETED", actor_ref="player",
                tick=6, reason="No outcome", event_id="E7")

    def test_source_is_reference_only_versioned_and_unique(self):
        inv = link_source(self.inv, source_ref="EXHIBIT-1", source_version="v3",
            actor_ref="player", tick=2, reason="Existing exhibit", event_id="E-2")
        self.assertEqual(inv.source_refs, ("EXHIBIT-1",))
        self.assertEqual(dict(inv.items[0].attributes)["source_version"], "v3")
        with self.assertRaises(InvestigationError):
            link_source(inv, source_ref="EXHIBIT-1", actor_ref="player",
                tick=3, reason="Duplicate", event_id="E-3")

    def test_action_history_is_append_only(self):
        inv = record_action(self.inv, action="Reviewed available statement",
            actor_ref="player", tick=2, reason="Requested review", event_id="E-2")
        self.assertEqual(len(inv.events), 2)
        with self.assertRaises(FrozenInstanceError):
            inv.status = "CLOSED"

    def test_invalid_transition_and_duplicate_event_rejected(self):
        with self.assertRaises(InvestigationError):
            set_investigation_status(self.inv, new_status="OPEN",
                actor_ref="player", tick=2, reason="Repeat current state", event_id="E-1")
        with self.assertRaises(InvestigationError):
            record_action(self.inv, action="Review", actor_ref="player",
                tick=2, reason="Review", event_id="I-1:E001")

    def test_monotonic_ticks_and_actor_validation(self):
        with self.assertRaises(InvestigationError):
            record_action(self.inv, action="Review", actor_ref="player",
                tick=0, reason="Review", event_id="E-2")
        with self.assertRaises(PermissionError):
            record_action(self.inv, action="Review", actor_ref="unknown",
                tick=2, reason="Review", event_id="E-2")

    def test_closed_investigation_cannot_receive_tasks(self):
        inv = set_investigation_status(self.inv, new_status="CLOSED",
            actor_ref="player", tick=2, reason="No further work", event_id="E-2")
        with self.assertRaises(InvestigationError):
            add_task(inv, task_id="T-1", description="New work",
                actor_ref="player", tick=3, reason="Late task")

    def test_workstreams_objectives_leads_and_hypotheses(self):
        inv = add_work_item(self.inv, record_id="W-1", kind="WORKSTREAM",
            actor_ref="player", tick=2, reason="Separate line", attributes={"scope":"premises"})
        inv = add_work_item(inv, record_id="O-1", kind="OBJECTIVE",
            actor_ref="player", tick=3, reason="Question", attributes={"statement":"Establish access timeline"})
        inv = add_work_item(inv, record_id="L-1", kind="LEAD",
            actor_ref="player", tick=4, reason="Reported observation", attributes={"description":"Unverified account"},
            status="UNASSESSED")
        inv = add_work_item(inv, record_id="H-1", kind="HYPOTHESIS",
            actor_ref="player", tick=5, reason="Provisional explanation",
            attributes={"proposition":"Alternative A","supporting_refs":["SRC-1"],"contrary_refs":["SRC-2"]})
        self.assertEqual({x.kind for x in inv.items}, {"WORKSTREAM","OBJECTIVE","LEAD","HYPOTHESIS"})

    def test_hypothesis_requires_supporting_and_contrary_material(self):
        with self.assertRaises(InvestigationError):
            add_work_item(self.inv, record_id="H-1", kind="HYPOTHESIS",
                actor_ref="player", tick=2, reason="Hypothesis",
                attributes={"proposition":"A","supporting_refs":[]})

    def test_lead_disposition_and_history(self):
        inv = add_work_item(self.inv, record_id="L-1", kind="LEAD",
            actor_ref="player", tick=2, reason="Open lead", attributes={"source":"REPORT-1"})
        inv = update_work_item(inv, record_id="L-1", status="CONTRADICTED",
            actor_ref="player", tick=3, reason="Contrary source", event_id="E3",
            attributes={"source":"REPORT-1","contrary_ref":"SRC-2"})
        self.assertEqual(next(x for x in inv.items if x.record_id=="L-1").status, "CONTRADICTED")
        self.assertEqual(inv.events[-1].kind, "LEAD_UPDATED")

    def test_decision_records_rationale_and_source_basis(self):
        inv = add_work_item(self.inv, record_id="D-1", kind="DECISION",
            actor_ref="player", tick=2, reason="Decision",
            attributes={"question":"Whether to defer","rationale":"Await source response","alternatives":["continue","defer"]},
            source_refs=("SRC-1",))
        self.assertEqual(inv.events[-1].source_refs, ("SRC-1",))

    def test_specialist_request_handles_non_success_outcomes(self):
        inv = add_work_item(self.inv, record_id="R-1", kind="SPECIALIST_REQUEST",
            actor_ref="player", tick=2, reason="Request BP24 examination",
            attributes={"owner_division":"BP24","requested_action":"examination","authority_ref":"AUTH-1"},
            status="SUBMITTED")
        inv = record_specialist_response(inv, request_id="R-1", outcome="INCONCLUSIVE",
            actor_ref="npc-director:specialist", tick=3, reason="No conclusion possible",
            event_id="E3", response_ref="BP24-REPORT-1", source_version="v1")
        self.assertEqual(next(x for x in inv.items if x.record_id=="R-1").status, "INCONCLUSIVE")
        self.assertIn("BP24-REPORT-1", inv.events[-1].source_refs)

    def test_team_membership_and_handover_acknowledgement(self):
        inv = assign_team_member(self.inv, member_ref="npc-director:officer-2", role="investigator",
            actor_ref="player", tick=2, reason="Join team", event_id="unused",
            capability_refs=("interview-trained",))
        inv = add_work_item(inv, record_id="HO-1", kind="HANDOVER", actor_ref="player",
            tick=3, reason="Transfer briefing", attributes={"from_ref":"player","to_ref":"npc-director:officer-2",
            "open_task_refs":[]}, status="PENDING")
        inv = acknowledge_handover(inv, handover_id="HO-1", receiving_actor_ref="npc-director:officer-2",
            tick=4, reason="Briefing accepted", event_id="HO-ACK")
        self.assertEqual(next(x for x in inv.items if x.record_id=="HO-1").status, "ACKNOWLEDGED")

    def test_wrong_handover_recipient_cannot_acknowledge(self):
        inv = add_work_item(self.inv, record_id="HO-1", kind="HANDOVER", actor_ref="player",
            tick=2, reason="Transfer", attributes={"to_ref":"npc-director:two"}, status="PENDING")
        with self.assertRaises(PermissionError):
            acknowledge_handover(inv, handover_id="HO-1", receiving_actor_ref="npc-director:three",
                tick=3, reason="Wrong recipient", event_id="E3")

    def test_supervisory_review_is_recorded(self):
        inv = record_review(self.inv, review_id="REV-1", reviewer_ref="npc-director:supervisor",
            scope="decision audit", outcome="ACCEPT_WITH_ACTIONS", actor_ref="npc-director:supervisor",
            tick=2, reason="Scheduled review", event_id="unused", independent=True)
        self.assertEqual(inv.items[-1].kind, "REVIEW")

    def test_npc_eligibility_fails_closed(self):
        inv = add_task(self.inv, task_id="T-1", description="Check record", actor_ref="player",
            tick=2, reason="Player instruction", required_capabilities=("records",),
            required_authorities=("case-access",), knowledge_refs=("SRC-1",))
        inv = update_task(inv, task_id="T-1", new_status="ASSIGNED", owner_ref="npc-director:one",
            actor_ref="player", tick=3, reason="Assign", event_id="E3")
        task = inv.tasks[0]
        ok, _ = npc_task_eligibility(task, npc_ref="npc-director:one", capabilities=("records",),
            authorities=("case-access",), known_source_refs=("SRC-1",), available=True, simulation_paused=False)
        self.assertTrue(ok)
        self.assertFalse(npc_task_eligibility(task, npc_ref="npc-director:one", capabilities=("records",),
            authorities=("case-access",), known_source_refs=("SRC-1",), available=True, simulation_paused=True)[0])
        self.assertFalse(npc_task_eligibility(task, npc_ref="npc-director:one", capabilities=(),
            authorities=("case-access",), known_source_refs=("SRC-1",), available=True, simulation_paused=False)[0])
        self.assertFalse(npc_task_eligibility(task, npc_ref="npc-director:one", capabilities=("records",),
            authorities=("case-access",), known_source_refs=(), available=True, simulation_paused=False)[0])


    def test_domain_workflow_helpers_capture_investigative_detail(self):
        inv = create_workstream(self.inv, workstream_id="WS-1", title="Premises",
            scope="Entry and exit chronology", actor_ref="player", tick=2, reason="Player direction")
        inv = add_objective(inv, objective_id="OBJ-1", statement="Establish access sequence",
            rationale="Unresolved timing", actor_ref="player", tick=3, reason="Set objective")
        inv = add_lead(inv, lead_id="LEAD-1", description="Unverified account",
            basis="Witness report reference", actor_ref="player", tick=4, reason="Record lead",
            source_refs=("BP19:STATEMENT-1",))
        inv = add_hypothesis(inv, hypothesis_id="HYP-1", proposition="Alternative explanation",
            supporting_refs=("BP19:STATEMENT-1",), contrary_refs=("BP23:EXHIBIT-2",),
            actor_ref="player", tick=5, reason="Preserve alternative")
        inv = record_decision(inv, decision_id="DEC-1", question="Whether to defer",
            rationale="Await specialist response", decision="Defer this enquiry",
            alternatives_considered=("Continue now", "Defer"), actor_ref="player",
            tick=6, reason="Player decision", source_refs=("BP23:EXHIBIT-2",))
        self.assertEqual(len(inv.items), 5)

    def test_specialist_requests_are_owned_by_existing_bp17_to_bp27_domains(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-1", owner_division="BP24",
            requested_action="Examination", scope="Exhibit BP23:1", purpose="Clarify material",
            authority_ref="AUTH:1", actor_ref="player", tick=2, reason="Player request")
        self.assertEqual(inv.items[-1].status, "SUBMITTED")
        with self.assertRaises(InvestigationError):
            submit_specialist_request(self.inv, request_id="REQ-2", owner_division="BP16",
                requested_action="Self-referral", scope="All", purpose="Invalid", authority_ref="AUTH:1",
                actor_ref="player", tick=2, reason="Invalid owner")

    def test_handover_contains_only_known_task_and_explicit_knowledge(self):
        inv = add_task(self.inv, task_id="T-1", description="Review source",
            actor_ref="player", tick=2, reason="Player task")
        inv = create_handover(inv, handover_id="HO-1", from_ref="player",
            to_ref="npc-director:officer-1", open_task_refs=("T-1",),
            knowledge_refs=("BP19:STATEMENT-1",), actor_ref="player",
            tick=3, reason="Transfer knowledge")
        self.assertEqual(inv.items[-1].status, "PENDING")
        self.assertEqual(inv.events[-1].source_refs, ("BP19:STATEMENT-1",))

    def test_npc_work_result_requires_authority_knowledge_and_active_simulation(self):
        inv = add_task(self.inv, task_id="T-1", description="Check a supplied record",
            actor_ref="player", tick=2, reason="Explicit assignment",
            required_capabilities=("records",), required_authorities=("case-read",),
            knowledge_refs=("BP19:STATEMENT-1",))
        inv = update_task(inv, task_id="T-1", new_status="ASSIGNED",
            owner_ref="npc-director:one", actor_ref="player", tick=3,
            reason="Assign", event_id="E3")
        inv = update_task(inv, task_id="T-1", new_status="IN_PROGRESS",
            actor_ref="npc-director:one", tick=4, reason="Started", event_id="E4")
        inv = record_npc_task_result(inv, task_id="T-1", npc_ref="npc-director:one",
            capabilities=("records",), authorities=("case-read",),
            known_source_refs=("BP19:STATEMENT-1",), available=True, simulation_paused=False,
            result_category="NO_HIT", result_summary="No matching record located",
            result_source_refs=("BP19:STATEMENT-1",), tick=5,
            reason="NPC completed assigned search", event_id="E5")
        self.assertEqual(inv.tasks[0].status, "COMPLETED")
        self.assertEqual(inv.tasks[0].result_category, "NO_HIT")

    def test_nested_hidden_truth_is_rejected(self):
        with self.assertRaises(PermissionError):
            add_work_item(self.inv, record_id="H-1", kind="HYPOTHESIS",
                actor_ref="player", tick=2, reason="Bad nested input",
                attributes={"proposition":"A","supporting_refs":[],
                    "contrary_refs":[],"metadata":{"generator_truth":"secret"}})

    def test_protected_truth_is_rejected(self):
        with self.assertRaises(PermissionError):
            add_work_item(self.inv, record_id="H-1", kind="HYPOTHESIS", actor_ref="player",
                tick=2, reason="Bad input", attributes={"hidden_truth":"secret",
                "supporting_refs":[],"contrary_refs":[]})

    def test_neutral_metrics_and_durable_snapshot_roundtrip(self):
        inv = add_task(self.inv, task_id="T-1", description="Check record", actor_ref="player",
            tick=2, reason="Player instruction")
        inv = add_work_item(inv, record_id="L-1", kind="LEAD", actor_ref="player",
            tick=3, reason="Lead", attributes={"description":"Unverified"})
        snapshot = investigation_snapshot(inv)
        restored = restore_investigation(snapshot)
        self.assertEqual(investigation_snapshot(restored), snapshot)
        self.assertEqual(task_summary(inv)["leads"], 1)

    def test_restore_rejects_corrupt_or_duplicate_history(self):
        snapshot = investigation_snapshot(self.inv)
        snapshot["events"].append(snapshot["events"][0])
        with self.assertRaises(InvestigationError):
            restore_investigation(snapshot)


if __name__ == "__main__":
    unittest.main()
