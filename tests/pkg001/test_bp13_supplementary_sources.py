"""Acceptance tests for the supplementary classification source register."""
import json
import unittest
from pathlib import Path

_PATH = Path(__file__).resolve().parents[2] / "data" / "crime" / "reference_catalogues" / "supplementary_classification_sources_v1.json"

class BP13SupplementarySourcesTests(unittest.TestCase):
    def test_archived_register_preserves_source_provenance_without_gameplay_authority(self):
        with _PATH.open(encoding="utf-8") as handle:
            data = json.load(handle)
        ids = {item["source_id"] for item in data["sources"]}
        self.assertEqual(len(ids), 5)
        self.assertIn("EUROSTAT-ICCS-GUIDELINES-2017", ids)
        self.assertIn("COLOMBIA-ICCS-AC-2022", ids)
        self.assertIn("DOMINICAN-REPUBLIC-ICCS-ARD", ids)
        self.assertIn("STATISTICS-FINLAND-ICCS-2025", ids)

    def test_unextracted_sources_are_not_misrepresented_as_mappings(self):
        with _PATH.open(encoding="utf-8") as handle:
            data = json.load(handle)
        self.assertEqual(data["status"], "ARCHIVED_REFERENCE_ONLY")
        self.assertEqual(data["operational_use"], "NONE")
        self.assertTrue(all(item["source_url"].startswith("https://") for item in data["sources"]))
        for item in data["sources"]:
            self.assertIn(item["mapping_data_status"], {
                "REFERENCE_AVAILABLE_REQUIRES_EXTRACTION",
                "MACHINE_READABLE_REFERENCE_REQUIRES_VERSION_RECONCILIATION",
            })

    def test_finland_machine_readable_reference_is_kept_separate_from_base_iccs(self):
        with _PATH.open(encoding="utf-8") as handle:
            data = json.load(handle)
        source = next(item for item in data["sources"] if item["source_id"] == "STATISTICS-FINLAND-ICCS-2025")
        self.assertEqual(source["jurisdiction_scope"], "Finland; national implementation based on ICCS")
        self.assertIn("not the authoritative UNODC ICCS v1.0 dataset", source["mapping_policy"])
        self.assertTrue(source["source_url"].endswith("meta=max"))

if __name__ == "__main__":
    unittest.main()
