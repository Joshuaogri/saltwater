import unittest

from runtime.bp33_fictional_canon_profile_source import build_civilian_canon_profiles
from runtime.bp33_fictional_canon_workforce_source import (
    APPROVED_WORKFORCE_POLICY_REF,
    MAX_INITIAL_WORKER_COHORT_SIZE,
    build_eligible_worker_cohort,
)


class FictionalCanonWorkforceSourceTests(unittest.TestCase):
    def build(self, civilians, *, police=(), player=999, max_workers=4500):
        return build_eligible_worker_cohort(
            civilians,
            police_person_ids=police,
            player_person_id=player,
            max_workers=max_workers,
        )

    def test_cohort_is_deterministic_bounded_and_order_independent(self):
        civilians = range(1, 9001)
        first = self.build(civilians, player=9001)
        second = self.build(reversed(tuple(civilians)), player=9001)
        self.assertEqual(first, second)
        self.assertEqual(len(first.person_ids), 4500)
        self.assertLessEqual(len(first.person_ids), MAX_INITIAL_WORKER_COHORT_SIZE)
        self.assertEqual(first.input_civilian_count, 9000)

    def test_police_and_player_are_excluded_from_worker_cohort(self):
        cohort = self.build(
            [1, 2, 3, 4, 5, 6],
            police=[2, 5],
            player=4,
            max_workers=10,
        )
        self.assertEqual(set(cohort.person_ids), {1, 3, 6})
        self.assertEqual(cohort.excluded_police_count, 2)
        self.assertTrue(cohort.excluded_player)

    def test_small_civilian_population_is_not_filled_with_invented_ids(self):
        cohort = self.build([11, 12, 13], player=99, max_workers=4500)
        self.assertEqual(cohort.person_ids, (11, 12, 13))

    def test_policy_and_eligibility_source_are_provenance_bearing(self):
        cohort = self.build([31, 32, 33], player=99, max_workers=2)
        self.assertEqual(cohort.policy_approval_ref, APPROVED_WORKFORCE_POLICY_REF)
        self.assertTrue(cohort.eligibility_source_ref.startswith(
            "SW-CIVILIAN-FICTIONAL-CANON-WORKFORCE-V1:v1:"
        ))
        self.assertEqual(len(cohort.eligibility_source_ref), 64)

    def test_selected_cohort_flows_into_bp33_profile_source_with_same_provenance(self):
        cohort = self.build([51, 52, 53], police=[52], player=99, max_workers=2)
        profiles = build_civilian_canon_profiles(
            cohort.person_ids,
            policy_approval_ref=cohort.policy_approval_ref,
            eligibility_source_ref=cohort.eligibility_source_ref,
        )
        self.assertEqual(
            tuple(profile.person_id for profile in profiles),
            cohort.person_ids,
        )
        self.assertTrue(all(
            profile.eligibility_source_ref == cohort.eligibility_source_ref
            for profile in profiles
        ))

    def test_source_does_not_assign_demographic_household_or_employment_fields(self):
        cohort = self.build([41, 42], player=99)
        for field in (
            "age", "date_of_birth", "sex", "gender", "ethnicity",
            "nationality", "household_id", "relationship_id",
            "employer_ref", "occupation_id", "employment_id",
        ):
            self.assertFalse(hasattr(cohort, field))

    def test_invalid_policy_ids_and_caps_fail_closed(self):
        with self.assertRaises(PermissionError):
            build_eligible_worker_cohort(
                [1], police_person_ids=[], player_person_id=9,
                policy_approval_ref="unapproved",
            )
        for kwargs in (
            {"living_civilian_person_ids": [1, 1], "police_person_ids": [], "player_person_id": 9},
            {"living_civilian_person_ids": [0], "police_person_ids": [], "player_person_id": 9},
            {"living_civilian_person_ids": [1], "police_person_ids": [1, 1], "player_person_id": 9},
            {"living_civilian_person_ids": [1], "police_person_ids": [], "player_person_id": 0},
            {"living_civilian_person_ids": [1], "police_person_ids": [], "player_person_id": 9, "max_workers": 4501},
        ):
            with self.assertRaises((TypeError, ValueError)):
                build_eligible_worker_cohort(**kwargs)


if __name__ == "__main__":
    unittest.main()
