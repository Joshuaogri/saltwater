import json
import re
import unittest

from runtime.build_bp03_opening_police_identity_materialisation import render_materialisation_sql
from runtime.opening_police_person_seed import build_opening_police_person_seed


class BP03OpeningPoliceMaterialisationTests(unittest.TestCase):
    def test_sql_payload_is_generated_from_the_exact_500_person_manifest(self):
        sql = render_materialisation_sql()
        match = re.search(r"\$cohort\$(.*?)\$cohort\$::jsonb", sql, re.DOTALL)
        self.assertIsNotNone(match)
        rows = json.loads(match.group(1))
        self.assertEqual(len(rows), 500)
        self.assertEqual(sum(row["personnel_category"] == "sworn_officer" for row in rows), 418)
        self.assertEqual(sum(row["personnel_category"] == "civilian_employee" for row in rows), 82)

    def test_academy_names_are_in_the_bp03_import_payload_exactly_once(self):
        sql = render_materialisation_sql()
        match = re.search(r"\$cohort\$(.*?)\$cohort\$::jsonb", sql, re.DOTALL)
        rows = json.loads(match.group(1))
        seed = build_opening_police_person_seed()
        by_ref = {row["candidate_ref"]: row for row in seed["records"]}
        payload_by_ref = {row["candidate_ref"]: row for row in rows}
        self.assertEqual(len(payload_by_ref), 500)
        for index in range(419, 453):
            ref = f"SWPSEED-{index:06d}"
            candidate = by_ref[ref]
            payload = payload_by_ref[ref]
            self.assertEqual(payload["given_name"], candidate["given_name"])
            self.assertIsNone(payload["middle_name"])
            self.assertEqual(payload["family_name"], candidate["family_name"])
            self.assertEqual(payload["personnel_category"], "civilian_employee")

    def test_materialisation_source_remains_non_authorising(self):
        sql = render_materialisation_sql()
        self.assertIn("DO NOT run against production Neon", sql)
        self.assertIn("Category totals are validated here but personnel_category remains BP06-owned.", sql)


if __name__ == "__main__":
    unittest.main()
