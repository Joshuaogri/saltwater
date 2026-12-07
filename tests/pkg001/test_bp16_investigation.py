import unittest
from dataclasses import FrozenInstanceError
from runtime.bp16_investigation import (
    InvestigationError, create_investigation, add_task, update_task,
    link_source, record_action, set_investigation_status,
)


class BP16InvestigationTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(investigation_id="I-1", case_id="C-1",
            title="Main enquiry", actor_ref="player", tick=1)

    def test_references_bp15_case_without_copying_case(self):
        self.assertEqual(self.inv.case_id, "C-1")
        self.assertFalse(hasattr(self.inv, "case"))

    def test_task_assignment_and_completion_are_tracked(self):
        inv = add_task(self.inv, task_id="T-1", description="Check supplied record",
            actor_ref="player", tick=2, reason="Player instruction")
        inv = update_task(inv, task_id="T-1", new_status="ASSIGNED",
            owner_ref="npc-director:officer-1", actor_ref="player", tick=3,
            reason="Allocate work", event_id="E-3")
        inv = update_task(inv, task_id="T-1", new_status="IN_PROGRESS",
            actor_ref="npc-director:officer-1", tick=4, reason="Started",
            event_id="E-4")
        inv = update_task(inv, task_id="T-1", new_status="COMPLETED",
            actor_ref="npc-director:officer-1", tick=5, reason="Returned result",
            event_id="E-5")
        self.assertEqual(inv.tasks[0].status, "COMPLETED")
        self.assertEqual(inv.tasks[0].owner_ref, "npc-director:officer-1")

    def test_source_is_reference_only_and_unique(self):
        inv = link_source(self.inv, source_ref="EXHIBIT-1", actor_ref="player",
            tick=2, reason="Existing exhibit", event_id="E-2")
        self.assertEqual(inv.source_refs, ("EXHIBIT-1",))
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


if __name__ == "__main__":
    unittest.main()
