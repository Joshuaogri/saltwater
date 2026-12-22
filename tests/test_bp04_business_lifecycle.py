import unittest

from runtime.bp04_business_lifecycle import (
    BP04BusinessLifecycleError,
    plan_business_lifecycle_event,
)


def business(**overrides):
    result = {
        "business_id": "SWBIZ-000001",
        "establishment_id": "SWEST-000001",
        "actual_status": "open",
        "demand_index": 1.0,
        "cost_index": 1.0,
        "strong_cycles": 0,
        "weak_cycles": 0,
        "recovery_cycles": 0,
        "active_staff_count": 3,
        "employee_capacity": 3,
    }
    result.update(overrides)
    return result


class BP04BusinessLifecyclePlannerTests(unittest.TestCase):
    def test_expands_only_after_sustained_demand_and_full_staffing(self):
        result = plan_business_lifecycle_event(
            business(demand_index=1.5, strong_cycles=3), world_tick=12
        )
        self.assertEqual(result["event_type"], "capacity_changed")
        self.assertEqual(result["event_payload"]["capacity_value"], 4)
        self.assertEqual(result["event_payload"]["capacity_unit"], "employee_positions")
        self.assertEqual(result["actor_ref"], "npc-director:main")
        self.assertEqual(result["effective_tick"], 12)

    def test_no_expansion_when_staffing_is_below_capacity(self):
        self.assertIsNone(plan_business_lifecycle_event(
            business(demand_index=1.8, strong_cycles=5, active_staff_count=2),
            world_tick=12,
        ))

    def test_no_expansion_from_one_strong_cycle_or_unknown_status(self):
        self.assertIsNone(plan_business_lifecycle_event(
            business(demand_index=1.8, strong_cycles=1), world_tick=12
        ))
        self.assertIsNone(plan_business_lifecycle_event(
            business(actual_status="unknown", demand_index=1.8, strong_cycles=5),
            world_tick=12,
        ))

    def test_temporarily_closes_only_after_sustained_weak_economy(self):
        result = plan_business_lifecycle_event(
            business(demand_index=0.4, cost_index=1.5, weak_cycles=3),
            world_tick=20,
        )
        self.assertEqual(result["event_type"], "business_temporarily_closed")
        self.assertTrue(result["event_payload"]["temporary_closure"])
        self.assertEqual(result["event_payload"]["actual_status"], "temporarily_closed")

    def test_does_not_permanently_close_businesses(self):
        result = plan_business_lifecycle_event(
            business(demand_index=0.1, cost_index=2.0, weak_cycles=50),
            world_tick=20,
        )
        self.assertEqual(result["event_type"], "business_temporarily_closed")
        self.assertNotEqual(result["event_type"], "business_closed")

    def test_reopens_only_after_sustained_recovery(self):
        result = plan_business_lifecycle_event(
            business(
                actual_status="temporarily_closed",
                demand_index=0.9,
                cost_index=1.0,
                recovery_cycles=2,
            ),
            world_tick=30,
        )
        self.assertEqual(result["event_type"], "business_reopened")
        self.assertEqual(result["event_payload"]["actual_status"], "open")
        self.assertFalse(result["event_payload"]["temporary_closure"])

    def test_no_reopen_from_insufficient_recovery(self):
        self.assertIsNone(plan_business_lifecycle_event(
            business(actual_status="temporarily_closed", demand_index=1.0,
                     cost_index=1.0, recovery_cycles=1),
            world_tick=30,
        ))

    def test_no_closure_is_inferred_from_zero_staff_or_unknown_signals(self):
        self.assertIsNone(plan_business_lifecycle_event(
            business(active_staff_count=0, demand_index=1.0, cost_index=1.0),
            world_tick=30,
        ))

    def test_deterministic_idempotency_key_and_no_identity_creation(self):
        result = plan_business_lifecycle_event(
            business(demand_index=0.4, cost_index=1.5, weak_cycles=3),
            world_tick=20,
        )
        self.assertEqual(result["idempotency_key"],
                         "sw-biz-cycle:SWBIZ-000001:20:business_temporarily_closed")
        self.assertNotIn("person_id", result)
        self.assertNotIn("new_business_id", result)

    def test_rejects_invalid_economy_inputs(self):
        with self.assertRaises(BP04BusinessLifecycleError):
            plan_business_lifecycle_event(business(strong_cycles=True), world_tick=1)
        with self.assertRaises(BP04BusinessLifecycleError):
            plan_business_lifecycle_event(business(demand_index=-1), world_tick=1)
        with self.assertRaises(BP04BusinessLifecycleError):
            plan_business_lifecycle_event(business(), world_tick=-1)


if __name__ == "__main__":
    unittest.main()
