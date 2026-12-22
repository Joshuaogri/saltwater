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
    rank=6,
    interview=70,
    serving=True,
):
    return ChiefCandidate(
        personnel_id=ident,
        service_number=f"SW-{ident}",
        service_year=service_year,
        rank_order=rank,
        interview_metrics=None if interview is None else metrics(interview),
        serving=serving,
    )


class PoliceChiefSelectionTests(unittest.TestCase):
    def test_35th_service_year_cohort_takes_priority(self):
        result = select_chief([candidate("35A", 35, rank=6), candidate("34A", 34, rank=8)])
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
            candidate("low", 29, rank=2),
            candidate("high", 12, rank=8),
        ])
        self.assertEqual(result.selection_route, "highest_rank_below_30_years")
        self.assertEqual(result.selected_personnel_id, "high")

    def test_shortlist_is_three_highest_substantive_ranks_regardless_of_performance(self):
        result = select_chief([
            candidate("rank8", 35, rank=8, interview=60),
            candidate("rank7", 35, rank=7, interview=80),
            candidate("rank6", 35, rank=6, interview=90),
            candidate("rank5_ineligible", 35, rank=5, interview=100),
        ])
        self.assertEqual(result.shortlist_personnel_ids, ("rank8", "rank7", "rank6"))
        self.assertNotIn("rank5_ineligible", result.shortlist_personnel_ids)

    def test_interview_result_selects_winner_from_rank_shortlist(self):
        result = select_chief([
            candidate("highest_rank", 35, rank=8, interview=60),
            candidate("second_rank", 35, rank=7, interview=95),
        ])
        self.assertEqual(result.selected_personnel_id, "second_rank")

    def test_fewer_than_three_candidates_all_interviewed(self):
        result = select_chief([candidate("one", 35, rank=8), candidate("two", 35, rank=7)])
        self.assertEqual(result.shortlist_personnel_ids, ("one", "two"))
        self.assertEqual(len(result.interview_scores), 2)

    def test_lower_cohort_is_not_added_to_non_empty_higher_cohort(self):
        result = select_chief([
            candidate("cohort35", 35, rank=8),
            candidate("cohort34a", 34, rank=8),
            candidate("cohort34b", 34, rank=7),
            candidate("cohort34c", 34, rank=6),
        ])
        self.assertEqual(result.cohort_year, 35)
        self.assertEqual(result.shortlist_personnel_ids, ("cohort35",))

    def test_unshortlisted_officers_do_not_need_interview_scores(self):
        result = select_chief([
            candidate("shortlisted_best", 35, rank=8, interview=90),
            candidate("shortlisted_second", 35, rank=7, interview=80),
            candidate("shortlisted_third", 35, rank=6, interview=70),
            candidate("not_shortlisted", 35, rank=5, interview=None),
        ])
        self.assertEqual(
            result.shortlist_personnel_ids,
            ("shortlisted_best", "shortlisted_second", "shortlisted_third"),
        )
        self.assertEqual(result.selected_personnel_id, "shortlisted_best")

    def test_shortlisted_officers_must_have_interview_scores(self):
        with self.assertRaises(ChiefSelectionError):
            select_chief([candidate("shortlisted", 35, rank=8, interview=None)])

    def test_non_serving_officers_are_excluded(self):
        result = select_chief([
            candidate("retired", 35, rank=8, serving=False),
            candidate("serving", 34, rank=6, serving=True),
        ])
        self.assertEqual(result.selected_personnel_id, "serving")
        self.assertEqual(result.cohort_year, 34)

    def test_interview_tie_uses_substantive_rank_then_stable_identity(self):
        result = select_chief([
            candidate("lower_rank", 35, rank=6, interview=80),
            candidate("higher_rank", 35, rank=8, interview=80),
        ])
        self.assertEqual(result.selected_personnel_id, "higher_rank")

    def test_exact_rank_tie_uses_stable_personnel_identity(self):
        result = select_chief([
            candidate("person_b", 35, rank=7, interview=80),
            candidate("person_a", 35, rank=7, interview=80),
        ])
        self.assertEqual(result.shortlist_personnel_ids, ("person_a", "person_b"))
        self.assertEqual(result.selected_personnel_id, "person_a")

    def test_fallback_tie_uses_stable_identity_after_rank(self):
        result = select_chief([
            candidate("person_b", 29, rank=8),
            candidate("person_a", 10, rank=8),
            candidate("lower_rank", 5, rank=7),
        ])
        self.assertEqual(result.selected_personnel_id, "person_a")


    def test_chief_rank_band_excludes_constable_and_chief_rank(self):
        result = select_chief([
            candidate("chief_rank_9", 35, rank=9, interview=100),
            candidate("deputy_chief_8", 34, rank=8, interview=70),
            candidate("assistant_chief_7", 34, rank=7, interview=70),
            candidate("chief_superintendent_6", 34, rank=6, interview=70),
            candidate("superintendent_5", 35, rank=5, interview=100),
        ])
        self.assertEqual(result.cohort_year, 34)
        self.assertNotIn("chief_rank_9", result.shortlist_personnel_ids)
        self.assertNotIn("superintendent_5", result.shortlist_personnel_ids)

    def test_no_eligible_rank_returns_no_selection(self):
        with self.assertRaisesRegex(ChiefSelectionError, "rank eligibility"):
            select_chief([
                candidate("constable", 35, rank=1),
                candidate("chief_of_police", 35, rank=9),
            ])

    def test_exact_interview_metric_dimensions_are_required(self):
        broken = candidate("broken", 35, rank=8)
        object.__setattr__(broken, "interview_metrics", {"leadership_and_command": 80})
        with self.assertRaises(ChiefSelectionError):
            select_chief([broken])

    def test_interview_metric_values_must_be_in_range(self):
        broken = candidate("broken", 35, rank=8)
        object.__setattr__(broken, "interview_metrics", metrics(101))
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

