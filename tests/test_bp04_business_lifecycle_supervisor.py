import unittest
from unittest.mock import Mock

from runtime.bp04_business_lifecycle_supervisor import (
    BP04BusinessLifecycleSupervisor,
    BP04BusinessLifecycleSupervisorError,
)
from runtime.bp04_business_lifecycle_store import BusinessLifecycleWriteResult


class BP04BusinessLifecycleSupervisorTests(unittest.TestCase):
    def setUp(self):
        self.service = Mock()
        self.provider = Mock(return_value=None)
        self.supervisor = BP04BusinessLifecycleSupervisor(
            lifecycle_service=self.service,
            next_business_inputs=self.provider,
        )

    def test_missing_verified_economic_signal_is_a_safe_idle_cycle(self):
        result = self.supervisor.run_cycle(world_tick=68)
        self.assertEqual(result["status"], "idle")
        self.assertEqual(result["events_written"], 0)
        self.assertEqual(result["reason"], "no_verified_economic_signal")
        self.service.process.assert_not_called()

    def test_verified_candidate_is_processed_as_npc_director_at_current_tick(self):
        candidate = {
            "business_id": "SWBIZ-000001",
            "establishment_id": "SWEST-000001",
            "actual_status": "temporarily_closed",
            "demand_index": 0.4,
            "cost_index": 1.5,
            "strong_cycles": 0,
            "weak_cycles": 3,
            "recovery_cycles": 0,
            "active_staff_count": 2,
            "employee_capacity": 3,
        }
        self.provider.return_value = candidate
        self.service.process.return_value = BusinessLifecycleWriteResult("event-1", False)
        result = self.supervisor.run_cycle(world_tick=68)
        self.provider.assert_called_once_with(world_tick=68)
        self.service.process.assert_called_once_with(
            candidate,
            actor_kind="npc_director",
            actor_ref="npc-director:main",
            world_tick=68,
        )
        self.assertEqual(result["status"], "recorded")
        self.assertEqual(result["event_id"], "event-1")

    def test_provider_cannot_override_director_identity_or_time(self):
        self.provider.return_value = {
            "business_id": "SWBIZ-000001",
            "actor_ref": "player",
        }
        with self.assertRaises(BP04BusinessLifecycleSupervisorError):
            self.supervisor.run_cycle(world_tick=68)
        self.service.process.assert_not_called()

    def test_provider_failure_fails_closed(self):
        self.provider.side_effect = RuntimeError("offline")
        with self.assertRaises(BP04BusinessLifecycleSupervisorError):
            self.supervisor.run_cycle(world_tick=68)
        self.service.process.assert_not_called()

    def test_only_one_business_candidate_is_requested_per_cycle(self):
        self.supervisor.run_cycle(world_tick=68)
        self.provider.assert_called_once_with(world_tick=68)

    def test_rejects_invalid_tick(self):
        with self.assertRaises(BP04BusinessLifecycleSupervisorError):
            self.supervisor.run_cycle(world_tick=True)


if __name__ == "__main__":
    unittest.main()
