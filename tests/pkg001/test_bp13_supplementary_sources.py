"""Acceptance tests for the supplementary classification source register."""
import json
import unittest
from pathlib import Path

_PATH = Path(__file__).resolve().parents[2] / "data" / "crime" / "reference_catalogues" / "supplementary_classification_sources_v1.json"

class BP13SupplementarySourcesTests(unittest.TestCase):
    def test_register_contains_distinct_official_source_families(self):
        with _PATH.open(encoding="utf-8") as handle:
            data = json.load(handle)
        ids = {item["source_id"] for item in data["sources"]}
        self.assertEqual(len(ids), 4)
        self.assertIn("EUROSTAT-ICCS-GUIDELINES-2017", ids)
        self.assertIn("COLOMBIA-ICCS-AC-2022", ids)
        self.assertIn("DOMINICAN-REPUBLIC-ICCS-ARD", ids)

    def test_unextracted_sources_are_not_misrepresented_as_mappings(self):
        with _PATH.open(encoding="utf-8") as handle:
            data = json.load(handle)
        self.assertEqual(data["status"], "SOURCE_REGISTER_ONLY")
        self.assertTrue(all(item["mapping_data_status"] == "REFERENCE_AVAILABLE_REQUIRES_EXTRACTION" for item in data["sources"]))
        self.assertTrue(all(item["source_url"].startswith("https://") for item in data["sources"]))

if __name__ == "__main__":
    unittest.main()
