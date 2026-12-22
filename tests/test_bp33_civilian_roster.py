import unittest

from runtime.bp33_civilian_employment import OCCUPATION_BY_ID, create_assignment
from runtime.bp33_civilian_roster import RosterError, WeeklyShift, create_weekly_roster


def assignment(*, assignment_id="JOB-1", person_ref="17", employer_ref="BUS-1", hours=40):
    occupation = OCCUPATION_BY_ID["OCC-RET-001"]
    return create_assignment(
        assignment_id=assignment_id,
        person_ref=person_ref,
        employer_ref=employer_ref,
        occupation_id=occupation.occupation_id,
        specialisation=occupation.specialisations[0],
        career_level="entry",
        skill_ids=occupation.minimum_skills,
        qualification_refs=(),
        schedule_template_id="standard_day",
        weekly_hours=hours,
        start_tick=0,
    )


def shift(shift_id, assignment_id, person_ref, employer_ref, day, start, end, from_tick=0, to_tick=None):
    return WeeklyShift(
        shift_id, assignment_id, person_ref, employer_ref, day, start, end, from_tick, to_tick
    )


class CivilianRosterTests(unittest.TestCase):
    def test_explicit_weekly_roster_is_accepted_and_sorted(self):
        job = assignment()
        roster = create_weekly_roster(job, [
            shift("S2", "JOB-1", "17", "BUS-1", 2, 540, 1020),
            shift("S1", "JOB-1", "17", "BUS-1", 1, 540, 1020),
        ])
        self.assertEqual([item.shift_id for item in roster], ["S1", "S2"])

    def test_adjacent_shifts_do_not_conflict(self):
        job = assignment(hours=16)
        roster = create_weekly_roster(job, [
            shift("S1", "JOB-1", "17", "BUS-1", 1, 480, 960),
            shift("S2", "JOB-1", "17", "BUS-1", 1, 960, 1200),
        ])
        self.assertEqual(len(roster), 2)

    def test_overlapping_shift_at_another_employer_is_rejected(self):
        job = assignment()
        existing = shift("OTHER", "JOB-OTHER", "17", "BUS-2", 1, 600, 900)
        with self.assertRaisesRegex(RosterError, "overlapping shift"):
            create_weekly_roster(job, [
                shift("S1", "JOB-1", "17", "BUS-1", 1, 540, 660),
            ], existing_shifts=(existing,))

    def test_conflicts_only_apply_when_effective_periods_overlap(self):
        job = assignment()
        existing = shift("OTHER", "JOB-OTHER", "17", "BUS-2", 1, 600, 900, 0, 100)
        roster = create_weekly_roster(job, [
            shift("S1", "JOB-1", "17", "BUS-1", 1, 540, 660, 100),
        ], existing_shifts=(existing,))
        self.assertEqual(len(roster), 1)

    def test_rostered_hours_cannot_exceed_contract(self):
        job = assignment(hours=8)
        with self.assertRaisesRegex(RosterError, "exceed contracted"):
            create_weekly_roster(job, [
                shift("S1", "JOB-1", "17", "BUS-1", 1, 540, 1080),
            ])

    def test_shift_must_match_existing_assignment_references(self):
        job = assignment()
        with self.assertRaisesRegex(RosterError, "references do not match"):
            create_weekly_roster(job, [
                shift("S1", "JOB-1", "17", "BUS-OTHER", 1, 540, 600),
            ])

    def test_invalid_day_and_time_are_rejected(self):
        job = assignment()
        with self.assertRaisesRegex(RosterError, "day_of_week"):
            create_weekly_roster(job, [
                shift("S1", "JOB-1", "17", "BUS-1", 8, 540, 600),
            ])
        with self.assertRaisesRegex(RosterError, "same-day interval"):
            create_weekly_roster(job, [
                shift("S2", "JOB-1", "17", "BUS-1", 1, 600, 600),
            ])

    def test_duplicate_shift_ids_are_rejected(self):
        job = assignment()
        repeated = shift("S1", "JOB-1", "17", "BUS-1", 1, 540, 600)
        with self.assertRaisesRegex(RosterError, "duplicate shift_id"):
            create_weekly_roster(job, [repeated, repeated])


if __name__ == "__main__":
    unittest.main()
