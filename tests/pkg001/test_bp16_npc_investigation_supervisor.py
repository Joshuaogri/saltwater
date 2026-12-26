"""Bounded NPC Director orchestration tests for BP16 task assignment and execution."""
from __future__ import annotations

import unittest
from unittest.mock import Mock

from runtime.bp16_npc_investigation_supervisor import BP16NPCInvestigationSupervisor


class BP16NPCInvestigationSupervisorTests(unittest.TestCase):
    def _assignment(self):
        return {
            "investigation_id": "INV-1",
            "task_id": "TASK-1",
            "npc_ref": "npc-director:officer-1",
            "personnel_id": "00000000-0000-4000-8000-000000000101",
            "actor_ref": "player",
            "authority_ref": "BP30:ASSIGN",
            "reason": "Assign the next eligible investigation task",
            "event_id": "EV-ASSIGN-1",
            "idempotency_key": "BP16:ASSIGN:1",
            "simulation_paused": False,
        }

    def _task_action(self, action):
        return {
            "action": action,
            "investigation_id": "INV-1",
            "task_id": "TASK-1",
            "npc_ref": "npc-director:officer-1",
            "personnel_id": "00000000-0000-4000-8000-000000000101",
            "authority_ref": "BP30:TASK",
            "reason": "Advance the assigned investigation task",
            "event_id": f"EV-{action}-1",
            "idempotency_key": f"BP16:{action}:1",
            "simulation_paused": False,
        }

    def test_assignment_is_first_priority_and_runs_once_per_cycle(self):
        assignment = Mock()
        assignment.assign.return_value = {"record_version": 2}
        task_service = Mock()
        proposal = self._assignment()
        supervisor = BP16NPCInvestigationSupervisor(
            assignment, lambda tick: proposal,
            task_service=task_service,
            next_task_action=lambda tick: self._task_action("START_TASK"),
        )
        result = supervisor.run_cycle(world_tick=7)
        self.assertEqual(result["status"], "ASSIGNED")
        self.assertEqual(result["world_tick"], 7)
        assignment.assign.assert_called_once()
        self.assertEqual(assignment.assign.call_args.args, ("INV-1", "TASK-1"))
        task_service.start_task.assert_not_called()

    def test_start_task_is_dispatched_to_durable_task_service(self):
        assignment = Mock()
        task_service = Mock()
        task_service.start_task.return_value = {"record_version": 3}
        supervisor = BP16NPCInvestigationSupervisor(
            assignment, lambda tick: None,
            task_service=task_service,
            next_task_action=lambda tick: self._task_action("START_TASK"),
        )
        result = supervisor.run_cycle(world_tick=8)
        self.assertEqual(result["status"], "STARTED")
        self.assertEqual(result["record_version"], 3)
        task_service.start_task.assert_called_once()
        self.assertEqual(task_service.start_task.call_args.args, ("INV-1", "TASK-1"))

    def test_result_submission_preserves_source_refs_and_summary(self):
        assignment = Mock()
        task_service = Mock()
        task_service.record_result.return_value = {"record_version": 4}
        action = self._task_action("RECORD_RESULT")
        action.update({
            "result_category": "NO_HIT",
            "result_summary": "The authorised search returned no matching record.",
            "result_source_refs": ("BP19:STATEMENT-1",),
        })
        supervisor = BP16NPCInvestigationSupervisor(
            assignment, lambda tick: None,
            task_service=task_service,
            next_task_action=lambda tick: action,
        )
        result = supervisor.run_cycle(world_tick=9)
        self.assertEqual(result["status"], "RESULT_RECORDED")
        self.assertEqual(
            task_service.record_result.call_args.kwargs["result_source_refs"],
            ("BP19:STATEMENT-1",),
        )
        self.assertEqual(
            task_service.record_result.call_args.kwargs["result_summary"],
            "The authorised search returned no matching record.",
        )

    def test_pause_or_player_absence_freezes_without_requesting_proposals(self):
        assignment = Mock()
        proposal = Mock()
        action = Mock()
        supervisor = BP16NPCInvestigationSupervisor(
            assignment, proposal, task_service=Mock(), next_task_action=action,
        )
        paused = supervisor.run_cycle(world_tick=10, simulation_paused=True)
        absent = supervisor.run_cycle(world_tick=10, player_present=False)
        self.assertEqual(paused["status"], "FROZEN")
        self.assertEqual(absent["status"], "FROZEN")
        proposal.assert_not_called()
        action.assert_not_called()
        assignment.assign.assert_not_called()

    def test_service_denial_is_reported_as_blocked_not_false_success(self):
        assignment = Mock()
        assignment.assign.side_effect = PermissionError("NPC lacks task authority")
        supervisor = BP16NPCInvestigationSupervisor(
            assignment, lambda tick: self._assignment(),
        )
        result = supervisor.run_cycle(world_tick=11)
        self.assertEqual(result["status"], "BLOCKED")
        self.assertEqual(result["reason"], "NPC lacks task authority")
        self.assertEqual(supervisor.last_blocker, "NPC lacks task authority")

    def test_task_action_rejects_unexpected_fields(self):
        assignment = Mock()
        action = self._task_action("START_TASK")
        action["hidden_truth"] = "must never enter the NPC task action"
        supervisor = BP16NPCInvestigationSupervisor(
            assignment, lambda tick: None,
            task_service=Mock(), next_task_action=lambda tick: action,
        )
        with self.assertRaisesRegex(ValueError, "unexpected fields"):
            supervisor.run_cycle(world_tick=12)


if __name__ == "__main__":
    unittest.main()
