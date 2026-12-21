import json
import unittest
from pathlib import Path

from runtime.build_bp06_opening_personnel_cohort_manifest import build_opening_personnel_cohort

ROOT = Path(__file__).resolve().parents[2]
ACADEMY_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"


class BP06OpeningPersonnelCohortManifestTests(unittest.TestCase):
    def test_exactly_500_personnel_members_with_418_sworn_82_civilian_and_20_reserves(self):
        payload = build_opening_personnel_cohort()
        self.assertEqual(payload["member_count"], 500)
        self.assertEqual(payload["category_counts"], {
            "sworn_officer": 398,
            "reserve": 20,
            "civilian_employee": 82,
        })
        self.assertEqual(payload["sworn_service_count"], 418)
        self.assertEqual(payload["civilian_employee_count"], 82)
        self.assertEqual(len({row["candidate_ref"] for row in payload["records"]}), 500)
        self.assertEqual(len({row["service_number"] for row in payload["records"]}), 500)

    def test_all_34_academy_staff_are_inside_the_82_civilian_members(self):
        payload = build_opening_personnel_cohort()
        academy = json.loads(ACADEMY_PATH.read_text(encoding="utf-8"))
        members = {row["candidate_ref"]: row for row in payload["records"]}
        self.assertEqual(academy["crosswalk_count"], 34)
        for row in academy["records"]:
            member = members[row["candidate_ref"]]
            self.assertEqual(member["personnel_category"], "civilian_employee")
            self.assertEqual(member["academy_file_ref"], row["apf_id"])
            self.assertEqual(row["personnel_category"], "civilian_employee")
        self.assertEqual(sum(row["academy_file_ref"] is not None for row in payload["records"]), 34)

    def test_service_numbers_are_deterministic_and_import_is_not_authorised(self):
        payload = build_opening_personnel_cohort()
        for index, row in enumerate(payload["records"], start=1):
            self.assertEqual(row["candidate_ref"], f"SWPSEED-{index:06d}")
            self.assertEqual(row["service_number"], f"SWP-{index:08d}")
        self.assertFalse(payload["production_import_authorized"])
        self.assertFalse(payload["bp03_person_creation"])
        self.assertFalse(payload["bp03_population_mutation"])
        self.assertFalse(payload["bp05_post_assignment"])
        self.assertFalse(payload["bp08_unit_assignment"])


if __name__ == "__main__":
    unittest.main()
