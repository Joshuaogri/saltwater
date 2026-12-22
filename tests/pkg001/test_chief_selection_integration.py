"""BP05/BP07 Chief selection integration tests."""
import unittest
from uuid import uuid4

from runtime.bp07_service_year import ServiceYearProjection, ServiceYearReading
from runtime.chief_selection_integration import select_chief_from_verified_records
from runtime.police_chief_selection import ChiefSelectionError, INTERVIEW_METRICS


def interview(score):
    return {name: score for name in INTERVIEW_METRICS}


def reading(personnel_id, completed=34, state="active", status="resolved", due=False, reason=None):
    projection = None if status != "resolved" else ServiceYearProjection(
        status="resolved",
        service_start_tick=0,
        evaluation_tick=100,
        service_start_date=None,
        evaluation_date=None,
        completed_service_years=completed,
        thirty_fifth_anniversary_tick=1000,
        retirement_due=due,
    )
    return ServiceYearReading(
        status=status,
        personnel_id=personnel_id,
        appointment_id=uuid4(),
        service_state=state,
        projection=projection,
        configuration_id="fixture-calendar",
        configuration_version=1,
        appointment_source_ref="BP06:fixture",
        reason=reason,
    )


class ChiefSelectionIntegrationTests(unittest.TestCase):
    def test_service_year_cohort_comes_from_completed_bp07_years(self):
        person = uuid4()
        result = select_chief_from_verified_records(
            [{"personnel_id": person, "service_number": "SW-001", "rank_order": 8}],
            {person: reading(person, completed=34)},
            {str(person): interview(80)},
        )
        self.assertEqual(result.cohort_year, 35)
        self.assertEqual(result.selected_personnel_id, str(person))

    def test_first_non_empty_cohort_uses_bp07_service_years(self):
        person35, person34 = uuid4(), uuid4()
        records = [
            {"personnel_id": person35, "service_number": "SW-035", "rank_order": 3},
            {"personnel_id": person34, "service_number": "SW-034", "rank_order": 9},
        ]
        readings = {
            person35: reading(person35, completed=34),
            person34: reading(person34, completed=33),
        }
        assessments = {str(person35): interview(75)}
        result = select_chief_from_verified_records(records, readings, assessments)
        self.assertEqual(result.cohort_year, 35)
        self.assertEqual(result.selected_personnel_id, str(person35))

    def test_non_serving_states_are_excluded(self):
        retired, serving = uuid4(), uuid4()
        result = select_chief_from_verified_records(
            [
                {"personnel_id": retired, "service_number": "SW-R", "rank_order": 9},
                {"personnel_id": serving, "service_number": "SW-A", "rank_order": 5},
            ],
            {
                retired: reading(retired, state="retired", status="unresolved"),
                serving: reading(serving, completed=33),
            },
            {str(serving): interview(80)},
        )
        self.assertEqual(result.selected_personnel_id, str(serving))

    def test_retirement_due_candidate_is_excluded(self):
        retired_due, serving = uuid4(), uuid4()
        result = select_chief_from_verified_records(
            [
                {"personnel_id": retired_due, "service_number": "SW-D", "rank_order": 9},
                {"personnel_id": serving, "service_number": "SW-S", "rank_order": 4},
            ],
            {
                retired_due: reading(retired_due, completed=35, due=True),
                serving: reading(serving, completed=33),
            },
            {str(serving): interview(80)},
        )
        self.assertEqual(result.selected_personnel_id, str(serving))

    def test_unresolved_potentially_serving_history_fails_closed(self):
        person = uuid4()
        with self.assertRaises(ChiefSelectionError):
            select_chief_from_verified_records(
                [{"personnel_id": person, "service_number": "SW-U", "rank_order": 8}],
                {person: reading(person, status="unresolved", reason="multiple engagements")},
                {},
            )

    def test_acting_rank_is_not_an_accepted_input(self):
        person = uuid4()
        with self.assertRaises(ChiefSelectionError):
            select_chief_from_verified_records(
                [{"personnel_id": person, "service_number": "SW-A", "rank_order": "acting:9"}],
                {person: reading(person)},
                {str(person): interview(80)},
            )

    def test_missing_interview_assessment_for_shortlisted_candidate_fails(self):
        person = uuid4()
        with self.assertRaises(ChiefSelectionError):
            select_chief_from_verified_records(
                [{"personnel_id": person, "service_number": "SW-M", "rank_order": 8}],
                {person: reading(person)},
                {},
            )


if __name__ == "__main__":
    unittest.main()
