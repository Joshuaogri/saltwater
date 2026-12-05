"""BP08 NPC roster planning scheduler tests."""
import unittest
from types import SimpleNamespace
from unittest.mock import Mock
from uuid import uuid4

from runtime.bp08_roster_scheduler import (
    BP08RosterPlanScheduleHandler,
    register_bp08_roster_plan_schedule,
)
from runtime.scheduling import InMemoryScheduleStore, Lifecycle, TickScheduler


class _Cursor:
    def __init__(self, plans, responses, shortfalls=(), candidates=(), invalid_assignments=()):
        self.plans = plans
        self.responses = list(responses)
        self.shortfalls = list(shortfalls)
        self.candidates = list(candidates)
        self.invalid_assignments = list(invalid_assignments)
        self.fetchall_count = 0
        self.executed = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, query, params=None):
        self.executed.append((query, params))

    def fetchall(self):
        self.fetchall_count += 1
        if self.fetchall_count == 1:
            return self.plans
        if self.fetchall_count == 2:
            return self.shortfalls
        if self.fetchall_count == 3:
            return self.invalid_assignments
        return self.candidates

    def fetchone(self):
        return self.responses.pop(0)


class _Connection:
    def __init__(self, cursor):
        self._cursor = cursor

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self._cursor


class BP08RosterPlanScheduleHandlerTests(unittest.TestCase):
    def test_progresses_roster_using_effective_npc_command_and_database_workflow(self):
        plan_id = uuid4()
        actor_id = uuid4()
        cursor = _Cursor(
            [(plan_id, "unit-1")],
            [(actor_id, "appointment-1"), (plan_id,)],
        )
        handler = BP08RosterPlanScheduleHandler(lambda: _Connection(cursor))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, (str(plan_id),))
        self.assertEqual(handler.last_waiting, ())
        self.assertEqual(len(cursor.executed), 4)
        self.assertIn("unit_command_roles_at_tick", cursor.executed[1][0])
        self.assertIn("publish_duty_roster_plan_automatically", cursor.executed[2][0])
        self.assertEqual(cursor.executed[2][1], (
            plan_id, actor_id, "appointment-1",
            f"saltwater:bp08:roster:{plan_id}",
            f"saltwater:bp08:roster:{plan_id}",
        ))

    def test_waits_without_effective_npc_command_holder(self):
        plan_id = uuid4()
        cursor = _Cursor([(plan_id, "unit-1")], [None])
        handler = BP08RosterPlanScheduleHandler(lambda: _Connection(cursor))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, ())
        self.assertEqual(handler.last_waiting, (str(plan_id),))
        self.assertEqual(len(cursor.executed), 3)

    def test_keeps_partially_staffed_plan_for_next_tick_retry(self):
        plan_id = uuid4()
        actor_id = uuid4()
        cursor = _Cursor([(plan_id, "unit-1")], [(actor_id, "acting-authority"), (None,)])
        handler = BP08RosterPlanScheduleHandler(lambda: _Connection(cursor))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, ())
        self.assertEqual(handler.last_waiting, (str(plan_id),))

    def test_does_not_invent_plans_shifts_or_coverage_when_no_authoritative_plan_exists(self):
        cursor = _Cursor([], [])
        handler = BP08RosterPlanScheduleHandler(lambda: _Connection(cursor))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, ())
        self.assertEqual(handler.last_waiting, ())
        self.assertEqual(len(cursor.executed), 2)
        self.assertIn("FROM sw_police.duty_roster_plan", cursor.executed[0][0])
        self.assertNotIn("INSERT INTO", cursor.executed[0][0].upper())

    def test_fills_published_shortfall_only_through_controlled_npc_assignment(self):
        plan_id, shift_id, slot_id = uuid4(), uuid4(), uuid4()
        actor_id, personnel_id, assignment_id = uuid4(), uuid4(), uuid4()
        shortfall = (
            plan_id, "published", "unit-1", shift_id, slot_id,
            2, 1, 0, 2, "coverage_shortfall_or_assignment_blocked",
        )
        cursor = _Cursor(
            [], [(actor_id, "appointment-1"), (1,), (assignment_id,)],
            [shortfall], [(personnel_id,)],
        )
        handler = BP08RosterPlanScheduleHandler(lambda: _Connection(cursor))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_shortfalls, (shortfall,))
        self.assertEqual(handler.last_repaired_assignments, (str(assignment_id),))
        self.assertIn("roster_coverage_shortfalls_at_tick", cursor.executed[1][0])
        self.assertIn("roster_slot_eligibility_at_tick", cursor.executed[5][0])
        self.assertIn("identity_binding", cursor.executed[5][0])
        self.assertIn("assign_npc_to_roster_slot", cursor.executed[6][0])
        self.assertIn("NOT EXISTS", cursor.executed[5][0])
        self.assertIn("shift_instance_id=%s", cursor.executed[3][0])
        self.assertEqual(cursor.executed[3][1], (12, shift_id, slot_id, shift_id, shift_id))
        self.assertNotIn("INSERT INTO", cursor.executed[6][0].upper())

    def test_releases_ineligible_published_assignment_before_replacement(self):
        plan_id, shift_id, slot_id = uuid4(), uuid4(), uuid4()
        actor_id, old_personnel_id, assignment_id = uuid4(), uuid4(), uuid4()
        new_personnel_id, replacement_id = uuid4(), uuid4()
        shortfall = (
            plan_id, "published", "unit-1", shift_id, slot_id,
            1, 1, 0, 1, "coverage_shortfall_or_assignment_blocked",
        )
        cursor = _Cursor(
            [],
            [
                (actor_id, "appointment-1"),
                (15,),  # shift start; tick 20 means release, not future cancellation
                (assignment_id,),
                (0,),   # closure freed the occupied slot
                (replacement_id,),
            ],
            [shortfall],
            [(new_personnel_id,)],
            [(assignment_id, old_personnel_id, "NPC career is no longer active")],
        )
        handler = BP08RosterPlanScheduleHandler(lambda: _Connection(cursor))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=20)

        self.assertTrue(result.success)
        closure_calls = [entry for entry in cursor.executed if "close_npc_roster_assignment" in entry[0]]
        self.assertEqual(len(closure_calls), 1)
        self.assertEqual(closure_calls[0][1][1], "release")
        self.assertEqual(closure_calls[0][1][0], assignment_id)
        self.assertTrue(any("assign_npc_to_roster_slot" in entry[0] for entry in cursor.executed))
        self.assertEqual(handler.last_repaired_assignments, (str(replacement_id),))

    def test_does_not_repair_authorised_shortfall_or_invent_candidates(self):
        plan_id, shift_id, slot_id = uuid4(), uuid4(), uuid4()
        shortfall = (
            plan_id, "authorised", "unit-1", shift_id, slot_id,
            1, 0, 0, 1, "uncovered",
        )
        cursor = _Cursor([], [], [shortfall])
        handler = BP08RosterPlanScheduleHandler(lambda: _Connection(cursor))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_repaired_assignments, ())
        self.assertEqual(len(cursor.executed), 2)

    def test_rejects_wrong_schedule_subject(self):
        handler = BP08RosterPlanScheduleHandler(lambda: None)
        schedule = SimpleNamespace(owner_domain="police", subject_ref="wrong")
        result = handler(schedule, world_tick=12)
        self.assertFalse(result.success)
        self.assertEqual(result.error_code, "bp08_roster_schedule_mismatch")

    def test_registers_one_recurring_schedule_on_shared_bp37_scheduler(self):
        kernel = SimpleNamespace(status=lambda: SimpleNamespace(
            lifecycle=Lifecycle.RUNNING, player_present=True, world_tick=5
        ))
        scheduler = TickScheduler(kernel, InMemoryScheduleStore(), {})
        schedule_id, handler = register_bp08_roster_plan_schedule(
            scheduler, lambda: None
        )

        self.assertEqual(schedule_id, 1)
        self.assertIsInstance(handler, BP08RosterPlanScheduleHandler)
        self.assertIs(
            scheduler.subject_handlers[("police", "bp08-roster-planner")],
            handler,
        )
        self.assertEqual(scheduler.store.inspect(schedule_id)["definition"].interval_ticks, 1)
        self.assertEqual(scheduler.store.inspect(schedule_id)["definition"].due_tick, 6)


if __name__ == "__main__":
    unittest.main()
