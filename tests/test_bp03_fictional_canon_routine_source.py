import unittest

from runtime.bp03_fictional_canon_routine_source import (
    APPROVED_ROUTINE_POLICY_REF,
    RECORDED_BY,
    WEEKDAYS,
    build_civilian_sleep_routine_plans,
)


class FictionalCanonRoutineSourceTests(unittest.TestCase):
    ELIGIBILITY = "BP03-LIVING-CIVILIAN-RESIDENCE-SNAPSHOT-V1"

    def build(self, ids, *, player_person_id=999):
        return build_civilian_sleep_routine_plans(
            {person_id: f"BP02:RESIDENCE:{person_id}" for person_id in ids},
            player_person_id=player_person_id,
            effective_tick=0,
            eligibility_source_ref=self.ELIGIBILITY,
        )

    def test_generation_is_deterministic_and_excludes_player(self):
        first = self.build([8, 2, 999, 5])
        second = self.build([5, 999, 2, 8])
        self.assertEqual(first, second)
        self.assertEqual([item["person_id"] for item in first], [2, 5, 8])
        self.assertNotIn(999, [item["person_id"] for item in first])

    def test_full_opening_civilian_cohort_plans_are_varied_and_fit_same_day_contract(self):
        # Synthetic 9,000-ID coverage matches the opening resident cohort size;
        # it does not select or materialise any live Neon identities.
        plans = self.build(range(1, 9001), player_person_id=9001)
        self.assertEqual(len(plans), 9000)
        self.assertEqual({item["person_id"] for item in plans}, set(range(1, 9001)))
        self.assertNotIn(9001, {item["person_id"] for item in plans})
        starts = {item["schedule"]["start"] for item in plans}
        ends = {item["schedule"]["end"] for item in plans}
        self.assertGreater(len(starts), 100)
        self.assertGreater(len(ends), 100)
        self.assertTrue(all(item["schedule"]["start"] < item["schedule"]["end"] for item in plans))
        for item in plans:
            schedule = item["schedule"]
            self.assertEqual(schedule["timezone"], "simulation")
            self.assertEqual(schedule["days"], list(WEEKDAYS))
            self.assertLess(schedule["start"], schedule["end"])
            self.assertEqual(item["routine_kind"], "sleep_period")
            self.assertIsNone(item["end_tick"])
            self.assertIsNone(item["supersedes_routine_id"])

    def test_payload_is_bp03_owner_scoped_and_provenance_bearing(self):
        item = self.build([17])[0]
        self.assertEqual(item["actor_ref"], RECORDED_BY)
        self.assertIn(APPROVED_ROUTINE_POLICY_REF, item["reason"])
        self.assertTrue(item["source_ref"].startswith("SW-CIVILIAN-FICTIONAL-CANON-ROUTINES-V1:"))
        self.assertEqual(item["location_ref"], "BP02:RESIDENCE:17")
        self.assertEqual(item["effective_tick"], 0)
        for forbidden in (
            "age", "date_of_birth", "sex", "gender", "ethnicity",
            "nationality", "household_id", "relationship_id",
            "occupation_id", "employer_ref", "attendance", "movement",
        ):
            self.assertNotIn(forbidden, item)

    def test_only_caller_supplied_resident_ids_are_returned(self):
        plans = build_civilian_sleep_routine_plans(
            {4: "BP02:HOME:4", 9: "BP02:HOME:9"},
            player_person_id=99,
            effective_tick=42,
            eligibility_source_ref=self.ELIGIBILITY,
            excluded_person_ids=(9,),
        )
        self.assertEqual([item["person_id"] for item in plans], [4])
        self.assertEqual(plans[0]["effective_tick"], 42)

    def test_invalid_policy_player_tick_source_and_location_fail_closed(self):
        with self.assertRaises(PermissionError):
            build_civilian_sleep_routine_plans(
                {1: "BP02:HOME:1"}, player_person_id=9, effective_tick=0,
                eligibility_source_ref=self.ELIGIBILITY, policy_approval_ref="unapproved",
            )
        for kwargs in (
            {"player_person_id": 0, "effective_tick": 0, "eligibility_source_ref": self.ELIGIBILITY},
            {"player_person_id": 9, "effective_tick": -1, "eligibility_source_ref": self.ELIGIBILITY},
            {"player_person_id": 9, "effective_tick": 0, "eligibility_source_ref": ""},
        ):
            with self.assertRaises(ValueError):
                build_civilian_sleep_routine_plans({1: "BP02:HOME:1"}, **kwargs)
        with self.assertRaises(ValueError):
            build_civilian_sleep_routine_plans(
                {1: ""}, player_person_id=9, effective_tick=0,
                eligibility_source_ref=self.ELIGIBILITY,
            )

    def test_source_does_not_create_records_or_infer_non_supplied_person_facts(self):
        plans = self.build([31])
        self.assertEqual(len(plans), 1)
        self.assertEqual(set(plans[0]), {
            "person_id", "routine_kind", "location_ref", "schedule",
            "effective_tick", "end_tick", "supersedes_routine_id",
            "source_ref", "actor_ref", "reason",
        })


if __name__ == "__main__":
    unittest.main()
