import unittest
from dataclasses import replace

from runtime.bp33_civilian_employment import OCCUPATION_BY_ID, create_assignment
from runtime.bp33_civilian_roster import WeeklyShift, RosterError
from runtime.bp33_civilian_roster_planner import (
    BP33RosterPlanningError,
    plan_explicit_weekly_roster,
)


def employment(*, template="standard_day", hours=40, status="active", start_tick=0):
    occupation = OCCUPATION_BY_ID["OCC-RET-001"]
    result = create_assignment(
        assignment_id="EMP-ROSTER-1",
        person_ref="NPC-101",
        employer_ref="SWBIZ-1",
        occupation_id=occupation.occupation_id,
        specialisation=occupation.specialisations[0],
        career_level="entry",
        skill_ids=occupation.minimum_skills,
        qualification_refs=(),
        schedule_template_id=template,
        weekly_hours=hours,
        start_tick=start_tick,
    )
    return replace(result, status=status)


def weekdays(open_minute=480, close_minute=1080):
    return {day: (open_minute, close_minute) for day in range(1, 6)}


class BP33CivilianRosterPlannerTests(unittest.TestCase):
    def test_standard_day_uses_explicit_template_and_bp04_open_hours(self):
        result = plan_explicit_weekly_roster(
            employment(), employer_status="active",
            employer_operating_hours=weekdays(), effective_from_tick=12,
        )
        self.assertEqual(len(result["shifts"]), 5)
        self.assertEqual(
            [(item.day_of_week, item.start_minute, item.end_minute) for item in result["shifts"]],
            [(day, 540, 1020) for day in range(1, 6)],
        )
        self.assertEqual(result["evidence_class"], "generated_fictional_canon")
        self.assertEqual(result["shifts"][0].effective_from_tick, 12)

    def test_part_time_template_creates_only_its_three_explicit_days(self):
        result = plan_explicit_weekly_roster(
            employment(template="part_time", hours=18),
            employer_status="active", employer_operating_hours=weekdays(),
            effective_from_tick=3,
        )
        self.assertEqual([item.day_of_week for item in result["shifts"]], [1, 2, 3])
        self.assertEqual(sum(x.end_minute - x.start_minute for x in result["shifts"]), 1080)

    def test_flexible_and_rotating_templates_are_not_guessed(self):
        for template in ("flexible", "rotating_shift"):
            result = plan_explicit_weekly_roster(
                employment(template=template, hours=40 if template == "rotating_shift" else 24),
                employer_status="active", employer_operating_hours=weekdays(),
                effective_from_tick=1,
            )
            self.assertIsNone(result)

    def test_employer_must_cover_the_entire_template_shift_on_every_template_day(self):
        hours = weekdays()
        hours[3] = (600, 1080)
        self.assertIsNone(plan_explicit_weekly_roster(
            employment(), employer_status="active",
            employer_operating_hours=hours, effective_from_tick=1,
        ))

    def test_inactive_employer_or_employment_is_not_scheduled(self):
        self.assertIsNone(plan_explicit_weekly_roster(
            employment(), employer_status="closed",
            employer_operating_hours=weekdays(), effective_from_tick=1,
        ))
        self.assertIsNone(plan_explicit_weekly_roster(
            employment(status="inactive"), employer_status="active",
            employer_operating_hours=weekdays(), effective_from_tick=1,
        ))

    def test_contract_must_exactly_match_full_template_hours(self):
        self.assertIsNone(plan_explicit_weekly_roster(
            employment(hours=24), employer_status="active",
            employer_operating_hours=weekdays(), effective_from_tick=1,
        ))

    def test_existing_employee_shift_conflict_is_rejected(self):
        existing = WeeklyShift(
            "OTHER-SHIFT", "OTHER-EMPLOYMENT", "NPC-101", "SWBIZ-OTHER",
            1, 600, 660, 0,
        )
        with self.assertRaisesRegex(RosterError, "overlapping shift"):
            plan_explicit_weekly_roster(
                employment(), employer_status="active",
                employer_operating_hours=weekdays(), effective_from_tick=1,
                existing_shifts=(existing,),
            )

    def test_invalid_bp04_hours_are_rejected(self):
        hours = weekdays()
        hours[1] = (1080, 540)
        with self.assertRaises(BP33RosterPlanningError):
            plan_explicit_weekly_roster(
                employment(), employer_status="active",
                employer_operating_hours=hours, effective_from_tick=1,
            )

    def test_effective_tick_cannot_precede_employment(self):
        with self.assertRaises(BP33RosterPlanningError):
            plan_explicit_weekly_roster(
                employment(start_tick=10), employer_status="active",
                employer_operating_hours=weekdays(), effective_from_tick=9,
            )


if __name__ == "__main__":
    unittest.main()
