import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SEED_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"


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

    def test_seed_does_not_authorise_production_import(self):
        payload = json.loads(SEED_PATH.read_text(encoding="utf-8"))
        self.assertFalse(payload["production_import_authorized"])
        self.assertEqual(payload["identity_materialisation_status"],
                         "CANDIDATES_ONLY_NO_BP03_PERSON_ROWS_CREATED")


if __name__ == "__main__":
    unittest.main()
