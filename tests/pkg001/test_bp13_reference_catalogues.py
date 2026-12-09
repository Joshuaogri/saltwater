"""Acceptance tests for the first sourced BP13 reference catalogue."""
import unittest

from runtime.bp13_reference_catalogues import (
    iccs_level_1_sections,
    reference_catalogue_summary,
)


class BP13ReferenceCatalogueTests(unittest.TestCase):
    def test_iccs_v1_has_eleven_unique_level_one_sections(self):
        sections = iccs_level_1_sections()
        self.assertEqual(len(sections), 11)
        self.assertEqual(len({item["code"] for item in sections}), 11)
        self.assertEqual(sections[0]["code"], "01")
        self.assertEqual(sections[-1]["code"], "11")

    def test_iccs_source_and_four_level_hierarchy_are_recorded(self):
        summary = reference_catalogue_summary()
        self.assertEqual(summary["catalogue_id"], "UNODC-ICCS-V1.0")
        self.assertEqual(summary["level_1_sections"], 11)
        self.assertEqual(summary["hierarchy_levels"], 4)

    def test_sections_are_reference_sections_not_new_selectable_labels(self):
        sections = iccs_level_1_sections()
        self.assertTrue(all("label" in item and "code" in item for item in sections))


if __name__ == "__main__":
    unittest.main()
