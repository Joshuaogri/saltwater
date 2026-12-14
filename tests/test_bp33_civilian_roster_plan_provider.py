"""Tests for the read-port to planner BP33 roster adapter."""
from __future__ import annotations

import unittest

from runtime.bp33_civilian_employment import EmploymentAssignment
from runtime.bp33_civilian_roster import WeeklyShift
from runtime.bp33_civilian_roster_plan_provider import (
    BP33CivilianRosterPlanProvider,
    BP33CivilianRosterPlanProviderError,
)


class BP33CivilianRosterPlanProviderTests(unittest.TestCase):
    def setUp(self):
        self.assignment = EmploymentAssignment(
            assignment_id="EMP-100",
            person_ref="100",
            employer_ref="BUS-100",
            occupation_id="OCC-ADM-001",
            specialisation="Administration",
            career_level="experienced",
            skill_ids=(),
            qualification_refs=(),
            schedule_template_id="standard_day",
            weekly_hours=40,
            start_tick=1,
            status="active",
        )
        self.snapshot = {
            "assignment": self.assignment,
            "employer_status": "active",
            "employer_operating_hours": {
                1: (480, 1020), 2: (480, 1020), 3: (480, 1020),
                4: (480, 1020), 5: (480, 1020),
            },
            "existing_shifts": (),
        }

    def test_builds_one_explicit_plan_from_read_snapshot(self):
        calls = []
        provider = BP33CivilianRosterPlanProvider(
            next_employment=lambda **kw: calls.append(kw) or self.snapshot
        )
        plan = provider(world_tick=10)
        self.assertEqual(calls, [{"world_tick": 10}])
        self.assertEqual(plan["assignment"], self.assignment)
        self.assertEqual(len(plan["shifts"]), 5)
        self.assertTrue(all(item.effective_from_tick == 10 for item in plan["shifts"]))

    def test_idle_when_no_eligible_employment(self):
        provider = BP33CivilianRosterPlanProvider(next_employment=lambda **kw: None)
        self.assertIsNone(provider(world_tick=10))

    def test_closed_employer_is_not_scheduled(self):
        snapshot = {**self.snapshot, "employer_status": "closed"}
        provider = BP33CivilianRosterPlanProvider(next_employment=lambda **kw: snapshot)
        self.assertIsNone(provider(world_tick=10))

    def test_rotating_template_is_not_given_guessed_times(self):
        assignment = EmploymentAssignment(
            assignment_id="EMP-101", person_ref="101", employer_ref="BUS-100",
            occupation_id="OCC-ADM-001", specialisation="Administration",
            career_level="experienced", skill_ids=(), qualification_refs=(),
            schedule_template_id="rotating_shift", weekly_hours=40,
            start_tick=1, status="active",
        )
        snapshot = {**self.snapshot, "assignment": assignment}
        provider = BP33CivilianRosterPlanProvider(next_employment=lambda **kw: snapshot)
        self.assertIsNone(provider(world_tick=10))

    def test_existing_employee_overlap_is_rejected(self):
        other = WeeklyShift(
            shift_id="OTHER-1", assignment_id="OTHER-EMP", person_ref="100",
            employer_ref="BUS-OTHER", day_of_week=1, start_minute=480,
            end_minute=960, effective_from_tick=1,
        )
        snapshot = {**self.snapshot, "existing_shifts": (other,)}
        provider = BP33CivilianRosterPlanProvider(next_employment=lambda **kw: snapshot)
        with self.assertRaises(BP33CivilianRosterPlanProviderError):
            provider(world_tick=10)

    def test_missing_operating_hours_fails_closed(self):
        snapshot = {**self.snapshot, "employer_operating_hours": {}}
        provider = BP33CivilianRosterPlanProvider(next_employment=lambda **kw: snapshot)
        self.assertIsNone(provider(world_tick=10))

    def test_malformed_snapshot_fails_closed(self):
        provider = BP33CivilianRosterPlanProvider(next_employment=lambda **kw: [])
        with self.assertRaises(BP33CivilianRosterPlanProviderError):
            provider(world_tick=10)

    def test_read_port_failure_is_wrapped(self):
        def unavailable(**kwargs):
            raise OSError("private database detail")
        provider = BP33CivilianRosterPlanProvider(next_employment=unavailable)
        with self.assertRaises(BP33CivilianRosterPlanProviderError) as raised:
            provider(world_tick=10)
        self.assertNotIn("private database detail", str(raised.exception))

    def test_rejects_invalid_tick(self):
        provider = BP33CivilianRosterPlanProvider(next_employment=lambda **kw: None)
        with self.assertRaises(BP33CivilianRosterPlanProviderError):
            provider(world_tick=True)


if __name__ == "__main__":
    unittest.main()
