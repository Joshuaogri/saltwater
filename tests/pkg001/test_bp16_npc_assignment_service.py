import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch

from runtime.bp16_npc_assignment_service import PostgresBP16NPCAssignmentService
from runtime.bp16_investigation import create_investigation, add_task


class BP16NPCAssignmentServiceTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(
            investigation_id="INV-READY", case_id="CASE-READY",
            title="Readiness test", actor_ref="player", tick=1,
        )
        self.inv = add_task(
            self.inv, task_id="TASK-READY", description="Check a supplied record",
            actor_ref="player", tick=2, reason="Player instruction",
            required_capabilities=("records",),
            required_authorities=("case-read",),
        )
        self.port = Mock()
        self.port.get.return_value = self.inv
        self.port.save.return_value = {
            "record_version": self.inv.version + 1, "replayed": False,
        }
        self.readiness = Mock()
        self.readiness.read.return_value = SimpleNamespace(
            eligible=True, personnel_id="PERS-1", world_tick=3,
            personnel_state="active",
            roster_state="eligible_for_controlled_assignment_only",
        )
        self.authority = Mock()
        self.context = lambda investigation_id, npc_ref, tick: {
            "personnel_id": "PERS-1",
            "capabilities": ("records",),
            "authorities": ("case-read",),
            "known_source_refs": (),
            "simulation_paused": False,
        }
        self.service = PostgresBP16NPCAssignmentService(
            self.port, self.readiness, Mock(), self.authority, self.context,
        )

    @patch("runtime.bp16_npc_assignment_service.assign_npc_task")
    def test_assignment_requires_bp30_bp06_bp08_and_director_context(self, assign):
        changed = Mock(version=self.inv.version + 1)
        assign.return_value = changed
        result = self.service.assign(
            "INV-READY", "TASK-READY", npc_ref="npc-director:one",
            personnel_id="PERS-1", actor_ref="player",
            authority_ref="BP30:DECISION:INVESTIGATION", world_tick=3,
            reason="NPC Director assignment", event_id="EV-READY",
            idempotency_key="bp16-npc-ready-001", simulation_paused=False,
        )
        self.authority.require_authority.assert_called_once()
        self.readiness.read.assert_called_once_with("PERS-1", world_tick=3)
        assign.assert_called_once()
        self.port.save.assert_called_once()
        self.assertEqual(result["bp06_personnel_state"], "active")
        self.assertEqual(result["bp08_roster_state"],
            "eligible_for_controlled_assignment_only")

    def test_paused_simulation_and_non_director_cannot_assign(self):
        with self.assertRaises(PermissionError):
            self.service.assign(
                "INV-READY", "TASK-READY", npc_ref="npc-director:one",
                personnel_id="PERS-1", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Paused",
                event_id="EV-1", idempotency_key="bp16-npc-ready-002",
                simulation_paused=True,
            )
        with self.assertRaises(PermissionError):
            self.service.assign(
                "INV-READY", "TASK-READY", npc_ref="player",
                personnel_id="PERS-1", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Invalid actor",
                event_id="EV-2", idempotency_key="bp16-npc-ready-003",
                simulation_paused=False,
            )
        self.port.save.assert_not_called()

    def test_director_identity_mismatch_and_unknown_pause_state_fail_closed(self):
        self.service._director_context = lambda *args: {
            "personnel_id": "PERS-OTHER", "capabilities": ("records",),
            "authorities": ("case-read",), "known_source_refs": (),
            "simulation_paused": False,
        }
        with self.assertRaises(PermissionError):
            self.service.assign(
                "INV-READY", "TASK-READY", npc_ref="npc-director:one",
                personnel_id="PERS-1", actor_ref="player",
                authority_ref="AUTH", world_tick=3, reason="Mismatch",
                event_id="EV-3", idempotency_key="bp16-npc-ready-004",
                simulation_paused=False,
            )
        self.port.save.assert_not_called()


if __name__ == "__main__":
    unittest.main()
