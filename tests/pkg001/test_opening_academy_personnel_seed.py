import json
import unittest
from pathlib import Path

from runtime.opening_police_person_seed import build_opening_police_person_seed


ROOT = Path(__file__).resolve().parents[2]
SEED_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"
CATEGORY_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"


class OpeningAcademyPersonnelSeedTests(unittest.TestCase):
    def test_exactly_34_apf_identities_with_stable_npc_refs(self):
        payload = json.loads(SEED_PATH.read_text(encoding="utf-8"))
        rows = payload["records"]
        self.assertEqual(payload["target_count"], 34)
        self.assertEqual(len(rows), 34)
        self.assertEqual([row["apf_id"] for row in rows],
                         [f"APF-{i:03d}" for i in range(1, 35)])
        self.assertEqual(len({row["npc_ref"] for row in rows}), 34)
        self.assertEqual(len({row["candidate_ref"] for row in rows}), 34)
        self.assertEqual(len({row["source_ref"] for row in rows}), 34)

    def test_all_academy_staff_are_civilian_and_have_no_police_appointment(self):
        payload = json.loads(SEED_PATH.read_text(encoding="utf-8"))
        for row in payload["records"]:
            self.assertEqual(row["personnel_category"], "civilian_employee")
            self.assertFalse(row["police_appointment"])
            self.assertEqual(row["employment_status"], "active")
            self.assertEqual(row["effective_day"], 0)

    def test_academy_staff_map_one_to_one_into_the_500_person_civilian_cohort(self):
        academy = json.loads(SEED_PATH.read_text(encoding="utf-8"))
        categories = json.loads(CATEGORY_PATH.read_text(encoding="utf-8"))
        police = build_opening_police_person_seed()
        police_by_ref = {row["candidate_ref"]: row for row in police["records"]}
        category_by_ref = {row["candidate_ref"]: row["personnel_category"] for row in categories["records"]}

        self.assertEqual(academy["crosswalk_status"], "ONE_TO_ONE_WITHIN_500_POLICE_CANDIDATES")
        self.assertEqual(academy["crosswalk_count"], 34)
        expected_refs = [f"SWPSEED-{i:06d}" for i in range(419, 453)]
        self.assertEqual([row["candidate_ref"] for row in academy["records"]], expected_refs)
        self.assertEqual(len(police["records"]), 500)

        for row in academy["records"]:
            candidate = police_by_ref[row["candidate_ref"]]
            self.assertEqual(category_by_ref[row["candidate_ref"]], "civilian_employee")
            self.assertEqual(candidate["given_name"], row["canonical_given_name"])
            self.assertIsNone(candidate["middle_name"])
            self.assertEqual(candidate["family_name"], row["canonical_family_name"])
            self.assertEqual(candidate["display_name"], row["canonical_display_name"])
            if row["honorific"]:
                self.assertNotIn(row["honorific"], candidate["display_name"])
            self.assertFalse(row["police_appointment"])
            self.assertEqual(row["personnel_category"], "civilian_employee")

    def test_honorifics_are_display_metadata_not_canonical_name_components(self):
        academy = json.loads(SEED_PATH.read_text(encoding="utf-8"))
        titled = [row for row in academy["records"] if row["honorific"]]
        self.assertEqual({row["honorific"] for row in titled}, {"Dr.", "Captain"})
        for row in titled:
            self.assertNotIn(row["honorific"], row["canonical_display_name"])
            self.assertIsNone(row["canonical_middle_name"])

    def test_seed_does_not_authorise_production_import(self):
        payload = json.loads(SEED_PATH.read_text(encoding="utf-8"))
        self.assertFalse(payload["production_import_authorized"])
        self.assertEqual(payload["identity_materialisation_status"],
                         "CANDIDATES_ONLY_NO_BP03_PERSON_ROWS_CREATED")


if __name__ == "__main__":
    unittest.main()
