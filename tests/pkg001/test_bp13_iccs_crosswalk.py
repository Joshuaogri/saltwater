"""Acceptance tests for BP13's Saltwater-to-ICCS candidate crosswalk."""
import unittest
from runtime.bp13_iccs_crosswalk import crosswalk_for_category, crosswalk_summary, saltwater_iccs_crosswalk


class BP13ICCSCrosswalkTests(unittest.TestCase):
    def test_every_saltwater_crime_category_has_one_crosswalk_entry(self):
        mappings = saltwater_iccs_crosswalk()
        self.assertEqual(len(mappings), 16)
        self.assertEqual(len({item["saltwater_code"] for item in mappings}), 16)

    def test_crosswalk_targets_are_valid_iccs_divisions(self):
        self.assertEqual(crosswalk_for_category("THEFT")["candidate_iccs_division_codes"], ["0502"])
        self.assertEqual(crosswalk_for_category("CYBER_INTRUSION")["candidate_iccs_division_codes"], ["0903"])

    def test_broad_categories_keep_multiple_contextual_candidates(self):
        for code in ("HOMICIDE", "SMUGGLING", "EXPLOITATION"):
            item = crosswalk_for_category(code)
            self.assertEqual(item["mapping_status"], "context_dependent")
            self.assertGreater(len(item["candidate_iccs_division_codes"]), 1)

    def test_non_crime_categories_are_not_mapped_as_offences(self):
        self.assertEqual(crosswalk_summary()["non_crime_categories_mapped"], 0)

    def test_unknown_saltwater_category_is_rejected(self):
        with self.assertRaises(ValueError):
            crosswalk_for_category("NOT_A_CATEGORY")


if __name__ == "__main__":
    unittest.main()
