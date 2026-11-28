"""Acceptance tests for the Saltwater NPC Police Chief selection rules."""
import unittest

from runtime.police_chief_selection import (
    ChiefCandidate,
    ChiefSelectionError,
    INTERVIEW_METRICS,
    select_chief,
)


def metrics(value):
    return {name: value for name in INTERVIEW_METRICS}


def candidate(
    ident,
    service_year,
    *,
    rank=3,
    overall=70,
    performance=70,
    interview=70,
    serving=True,
):
    return ChiefCandidate(
        personnel_id=ident,
        service_number=f"SW-{ident}",
        service_year=service_year,
        rank_order=rank,
        overall_performance=overall,
        performance_metrics=metrics(performance),
        interview_metrics=None if interview is None else metrics(interview),
        serving=serving,
    )


class PoliceChiefSelectionTests(unittest.TestCase):
    def test_35th_service_year_cohort_takes_priority(self):
        result = select_chief([candidate("35A", 35), candidate("34A", 34, rank=9)])
        self.assertEqual(result.cohort_year, 35)
        self.assertEqual(result.selected_personnel_id, "35A")

    def test_35th_service_year_is_final_eligible_year_and_36_is_invalid(self):
        result = select_chief([candidate("final_year", 35)])
        self.assertEqual(result.selected_service_year, 35)
        with self.assertRaises(ChiefSelectionError):
            select_chief([candidate("past_service_limit", 36)])

    def test_fallback_uses_first_non_empty_cohort_in_exact_order(self):
        for cohort in (34, 33, 32, 31, 30):
            with self.subTest(cohort=cohort):
                result = select_chief([candidate("lower", cohort), candidate("older", cohort - 1)])
                self.assertEqual(result.cohort_year, cohort)

    def test_empty_cohorts_fall_back_to_highest_rank(self):
        result = select_chief([
            candidate("low", 29, rank=2, overall=95),
            candidate("high", 12, rank=8, overall=60),
        ])
        self.assertEqual(result.selection_route, "highest_rank_below_30_years")
        self.assertEqual(result.selected_personnel_id, "high")

    def test_shortlist_is_three_best_by_six_performance_metrics(self):
        result = select_chief([
            candidate("best", 35, performance=99, interview=60),
            candidate("second", 35, performance=90, interview=80),
            candidate("third", 35, performance=80, interview=90),
            candidate("fourth", 35, performance=70, interview=100),
        ])
        self.assertEqual(set(result.shortlist_personnel_ids), {"best", "second", "third"})
        self.assertNotIn("fourth", result.shortlist_personnel_ids)

    def test_interview_result_selects_winner_from_shortlist(self):
        result = select_chief([
            candidate("best_record", 35, performance=99, interview=60),
            candidate("best_interview", 35, performance=80, interview=95),
        ])
        self.assertEqual(result.selected_personnel_id, "best_interview")

    def test_fewer_than_three_candidates_all_interviewed(self):
        result = select_chief([candidate("one", 35), candidate("two", 35)])
        self.assertEqual(set(result.shortlist_personnel_ids), {"one", "two"})
        self.assertEqual(len(result.interview_scores), 2)

    def test_lower_cohort_is_not_added_to_non_empty_higher_cohort(self):
        result = select_chief([
            candidate("cohort35", 35),
            candidate("cohort34a", 34),
            candidate("cohort34b", 34),
            candidate("cohort34c", 34),
        ])
        self.assertEqual(result.cohort_year, 35)
        self.assertEqual(result.shortlist_personnel_ids, ("cohort35",))

    def test_unshortlisted_officers_do_not_need_interview_scores(self):
        result = select_chief([
            candidate("shortlisted_best", 35, performance=100, interview=90),
            candidate("shortlisted_second", 35, performance=90, interview=80),
            candidate("shortlisted_third", 35, performance=80, interview=70),
            candidate("not_shortlisted", 35, performance=10, interview=None),
        ])
        self.assertEqual(
            set(result.shortlist_personnel_ids),
            {"shortlisted_best", "shortlisted_second", "shortlisted_third"},
        )
        self.assertEqual(result.selected_personnel_id, "shortlisted_best")

    def test_shortlisted_officers_must_have_interview_scores(self):
        with self.assertRaises(ChiefSelectionError):
            select_chief([candidate("shortlisted", 35, interview=None)])

    def test_non_serving_officers_are_excluded(self):
        result = select_chief([
            candidate("retired", 35, rank=9, serving=False),
            candidate("serving", 34, serving=True),
        ])
        self.assertEqual(result.selected_personnel_id, "serving")
        self.assertEqual(result.cohort_year, 34)

    def test_interview_tie_uses_overall_performance_then_rank(self):
        result = select_chief([
            candidate("better_overall", 35, overall=90, rank=2, interview=80),
            candidate("better_rank", 35, overall=80, rank=8, interview=80),
        ])
        self.assertEqual(result.selected_personnel_id, "better_overall")

    def test_fallback_tie_uses_rank_then_overall_performance(self):
        result = select_chief([
            candidate("lower_rank", 29, rank=7, overall=99),
            candidate("higher_rank", 10, rank=8, overall=50),
            candidate("higher_rank_better", 5, rank=8, overall=80),
        ])
        self.assertEqual(result.selected_personnel_id, "higher_rank_better")

    def test_exact_metric_dimensions_are_required(self):
        broken = candidate("broken", 35)
        object.__setattr__(broken, "interview_metrics", {"leadership_and_command": 80})
        with self.assertRaises(ChiefSelectionError):
            select_chief([broken])

    def test_metric_values_must_be_in_range(self):
        broken = candidate("broken", 35)
        object.__setattr__(broken, "performance_metrics", metrics(101))
        with self.assertRaises(ChiefSelectionError):
            select_chief([broken])

    def test_duplicate_personnel_identity_is_rejected(self):
        with self.assertRaises(ChiefSelectionError):
            select_chief([candidate("same", 35), candidate("same", 34)])

    def test_no_serving_officer_is_rejected(self):
        with self.assertRaises(ChiefSelectionError):
            select_chief([candidate("retired", 35, serving=False)])


if __name__ == "__main__":
    unittest.main()
