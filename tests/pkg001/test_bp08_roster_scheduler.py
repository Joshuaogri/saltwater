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
    def __init__(self, plans, responses, shortfalls=(), candidates=(), attendance=(), relation_exists=True):
        self.plans = plans
        self.relation_exists = relation_exists
        self.responses = list(responses)
        self.shortfalls = list(shortfalls)
        self.candidates = list(candidates)
        self.attendance = list(attendance)
        self.fetchall_count = 0
        self.executed = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, query, params=None):
        self.executed.append((query, params))
        self.last_query = query

    def fetchall(self):
        if "roster_assignment_attendance_at_tick" in self.last_query:
            return self.attendance
        self.fetchall_count += 1
        if self.fetchall_count == 1:
            return self.plans
        if self.fetchall_count == 2:
            return self.shortfalls
        return self.candidates

    def fetchone(self):
        if "to_regclass('sw_police.duty_roster_plan')" in self.last_query:
            return (self.relation_exists,)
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
    def bind(self, handler, authorize=None):
        handler.bind_bp42(authorize or (lambda action, resource, purpose: True))
        return handler

    def test_missing_roster_plan_schema_is_a_nonblocking_unavailable_noop(self):
        cursor = _Cursor([], [], relation_exists=False)
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")
        result = handler(schedule, world_tick=0)
        self.assertTrue(result.success)
        self.assertEqual(handler.last_availability, "unavailable")
        self.assertEqual(cursor.fetchall_count, 0)

    def test_progresses_roster_using_effective_npc_command_and_database_workflow(self):
        plan_id = uuid4()
        actor_id = uuid4()
        cursor = _Cursor(
            [(plan_id, "unit-1")],
            [(actor_id, "appointment-1"), (plan_id,)],
        )
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, (str(plan_id),))
        self.assertEqual(handler.last_waiting, ())
        self.assertEqual(len(cursor.executed), 5)
        self.assertIn("unit_command_roles_at_tick", cursor.executed[1][0])
        self.assertIn("publish_duty_roster_plan_automatically", cursor.executed[2][0])
        self.assertEqual(cursor.executed[2][1], (
            plan_id, actor_id, "appointment-1", "appointment-1", "appointment-1",
            f"saltwater:bp08:roster:{plan_id}",
            f"saltwater:bp08:roster:{plan_id}",
        ))

    def test_waits_without_effective_npc_command_holder(self):
        plan_id = uuid4()
        cursor = _Cursor([(plan_id, "unit-1")], [None])
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, ())
        self.assertEqual(handler.last_waiting, (str(plan_id),))
        self.assertEqual(len(cursor.executed), 4)

    def test_keeps_partially_staffed_plan_for_next_tick_retry(self):
        plan_id = uuid4()
        actor_id = uuid4()
        cursor = _Cursor([(plan_id, "unit-1")], [(actor_id, "acting-authority"), (None,)])
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, ())
        self.assertEqual(handler.last_waiting, (str(plan_id),))

    def test_does_not_invent_plans_shifts_or_coverage_when_no_authoritative_plan_exists(self):
        cursor = _Cursor([], [])
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_published, ())
        self.assertEqual(handler.last_waiting, ())
        self.assertEqual(len(cursor.executed), 3)
        self.assertIn("FROM sw_police.duty_roster_plan", cursor.executed[0][0])
        self.assertNotIn("INSERT INTO", cursor.executed[0][0].upper())

    def test_fills_published_shortfall_only_through_controlled_npc_assignment(self):
        plan_id, shift_id, slot_id = uuid4(), uuid4(), uuid4()
        actor_id, personnel_id, assignment_id = uuid4(), uuid4(), uuid4()
        shortfall = (
            plan_id, "published", "unit-1", shift_id, slot_id,
            2, 1, 0, 2, "coverage_shortfall_or_assignment_blocked",
        )
        attendance_row = (
            uuid4(), "SHIFT-01", "unit-1", "slot-1", personnel_id,
            "verified_absent", "absent", "verified", "attendance-01", 12, None,
        )
        cursor = _Cursor(
            [], [(actor_id, "appointment-1"), (1,), (assignment_id,)],
            [shortfall], [(personnel_id,)], [attendance_row],
        )
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_shortfalls, (shortfall,))
        self.assertEqual(handler.last_repaired_assignments, (str(assignment_id),))
        self.assertIn("roster_coverage_shortfalls_at_tick", cursor.executed[1][0])
        self.assertIn("roster_slot_eligibility_at_tick", cursor.executed[4][0])
        self.assertIn("identity_binding", cursor.executed[4][0])
        self.assertIn("assign_npc_to_roster_slot", cursor.executed[5][0])
        self.assertIn("NOT EXISTS", cursor.executed[4][0])
        self.assertIn("shift_instance_id=%s", cursor.executed[3][0])
        self.assertEqual(cursor.executed[3][1], (shift_id, slot_id, shift_id, shift_id))
        self.assertNotIn("INSERT INTO", cursor.executed[5][0].upper())
        self.assertIn("roster_assignment_attendance_at_tick", cursor.executed[-1][0])
        self.assertEqual(handler.last_attendance, (attendance_row,))

    def test_does_not_release_incumbent_using_vacancy_only_eligibility_projection(self):
        plan_id, shift_id, slot_id = uuid4(), uuid4(), uuid4()
        actor_id = uuid4()
        shortfall = (
            plan_id, "published", "unit-1", shift_id, slot_id,
            1, 1, 0, 1, "coverage_shortfall_or_assignment_blocked",
        )
        cursor = _Cursor([], [(actor_id, "appointment-1"), (1,)], [shortfall])
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=20)

        self.assertTrue(result.success)
        self.assertFalse(any("close_npc_roster_assignment" in entry[0] for entry in cursor.executed))
        self.assertFalse(any("assign_npc_to_roster_slot" in entry[0] for entry in cursor.executed))
        self.assertEqual(handler.last_repaired_assignments, ())

    def test_does_not_repair_authorised_shortfall_or_invent_candidates(self):
        plan_id, shift_id, slot_id = uuid4(), uuid4(), uuid4()
        shortfall = (
            plan_id, "authorised", "unit-1", shift_id, slot_id,
            1, 0, 0, 1, "uncovered",
        )
        cursor = _Cursor([], [], [shortfall])
        handler = self.bind(BP08RosterPlanScheduleHandler(lambda: _Connection(cursor)))
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")

        result = handler(schedule, world_tick=12)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_repaired_assignments, ())
        self.assertEqual(len(cursor.executed), 3)

    def test_roster_planner_fails_closed_without_bp42_binding(self):
        factory = Mock()
        handler = BP08RosterPlanScheduleHandler(factory)
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")
        with self.assertRaisesRegex(PermissionError, "BP42"):
            handler(schedule, world_tick=12)
        factory.assert_not_called()

    def test_roster_planner_fails_closed_when_director_action_is_denied(self):
        factory = Mock()
        handler = self.bind(
            BP08RosterPlanScheduleHandler(factory),
            authorize=lambda action, resource, purpose: resource != "npc/simulation/roster_plan",
        )
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp08-roster-planner")
        with self.assertRaisesRegex(PermissionError, "BP42"):
            handler(schedule, world_tick=12)
        factory.assert_not_called()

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
