"""Fast acceptance tests for the Saltwater game-facing crime taxonomy."""
import unittest
from runtime.bp13_game_crime_hierarchy import crime_families_for_category, game_crime_hierarchy, game_crime_hierarchy_summary

class BP13GameCrimeHierarchyTests(unittest.TestCase):
    def test_expands_all_24_operational_crime_categories(self):
        self.assertEqual(game_crime_hierarchy_summary()["categories"], 29)
        self.assertEqual(len(game_crime_hierarchy()["categories"]), 29)

    def test_every_category_has_unique_playable_families(self):
        all_codes = []
        for category in game_crime_hierarchy()["categories"]:
            families = crime_families_for_category(category["saltwater_code"])
            self.assertGreaterEqual(len(families), 1)
            all_codes.extend(item["code"] for item in families)
        self.assertEqual(len(all_codes), len(set(all_codes)))
        self.assertEqual(len(all_codes), 196)

    def test_known_category_returns_expected_family(self):
        labels = [item["label"] for item in crime_families_for_category("THEFT")]
        self.assertIn("Cargo and freight theft", labels)
        sexual_labels = [item["label"] for item in crime_families_for_category("SEXUAL_VIOLENCE")]
        self.assertIn("Rape", sexual_labels)
        self.assertIn("Attempted rape", sexual_labels)
        self.assertIn("Sexual assault", sexual_labels)
        self.assertIn("Money laundering", [item["label"] for item in crime_families_for_category("FINANCIAL_CRIME")])
        self.assertIn("Maritime piracy", [item["label"] for item in crime_families_for_category("MARITIME_SECURITY")])

    def test_unknown_category_is_rejected(self):
        with self.assertRaises(ValueError):
            crime_families_for_category("NOT_A_CATEGORY")

    def test_game_taxonomy_does_not_claim_iccs_group_or_class_equivalence(self):
        rules = " ".join(game_crime_hierarchy()["design_rules"]).lower()
        self.assertIn("external catalogues are optional background research only", rules)
        self.assertIn("do not control saltwater categories", rules)

if __name__ == "__main__":
    unittest.main()
