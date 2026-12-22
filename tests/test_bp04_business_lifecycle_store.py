import unittest
from unittest.mock import Mock

from runtime.bp04_business_lifecycle_store import (
    BP04BusinessLifecycleService, BusinessLifecycleWriteResult,
)


def business(**overrides):
    record = {
        "business_id": "SWBIZ-000001",
        "establishment_id": "SWEST-000001",
        "actual_status": "open",
        "demand_index": 0.4,
        "cost_index": 1.5,
        "strong_cycles": 0,
        "weak_cycles": 3,
        "recovery_cycles": 0,
        "active_staff_count": 2,
        "employee_capacity": 3,
    }
    record.update(overrides)
    return record


class BP04BusinessLifecycleServiceTests(unittest.TestCase):
    def setUp(self):
        self.writer = Mock()
        self.writer.record.return_value = BusinessLifecycleWriteResult(
            "00000000-0000-0000-0000-000000000001", False
        )
        self.authorize = Mock(return_value=True)
        self.service = BP04BusinessLifecycleService(
            writer=self.writer, authorize=self.authorize
        )

    def test_npc_director_persists_planned_event_after_bp42_check(self):
        result = self.service.process(
            business(), actor_kind="npc_director",
            actor_ref="npc-director:main", world_tick=9,
        )
        self.assertEqual(result.event_id, "00000000-0000-0000-0000-000000000001")
        self.authorize.assert_called_once_with(
            "npc.business.lifecycle.persist", "business:SWBIZ-000001",
            "bp04_business_lifecycle",
        )
        event = self.writer.record.call_args.args[0]
        self.assertEqual(event["event_type"], "business_temporarily_closed")
        self.assertEqual(event["actor_ref"], "npc-director:main")

    def test_no_event_means_no_write(self):
        result = self.service.process(
            business(demand_index=1.0, cost_index=1.0, weak_cycles=0),
            actor_kind="npc_director", actor_ref="npc-director:main",
            world_tick=9,
        )
        self.assertIsNone(result)
        self.writer.record.assert_not_called()

    def test_player_cannot_run_npc_lifecycle_automation(self):
        with self.assertRaises(PermissionError):
            self.service.process(
                business(), actor_kind="player", actor_ref="player",
                world_tick=9,
            )
        self.writer.record.assert_not_called()

    def test_bp42_denial_fails_closed(self):
        self.authorize.return_value = False
        with self.assertRaises(PermissionError):
            self.service.process(
                business(), actor_kind="npc_director",
                actor_ref="npc-director:main", world_tick=9,
            )
        self.writer.record.assert_not_called()

    def test_bp42_outage_fails_closed(self):
        self.authorize.side_effect = RuntimeError("offline")
        with self.assertRaises(PermissionError):
            self.service.process(
                business(), actor_kind="npc_director",
                actor_ref="npc-director:main", world_tick=9,
            )
        self.writer.record.assert_not_called()


if __name__ == "__main__":
    unittest.main()
