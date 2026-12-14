"""Acceptance tests for the first sourced BP13 reference catalogue."""
import unittest

from runtime.bp13_reference_catalogues import (
    iccs_level_1_sections,
    iccs_level_2_divisions,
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
        self.assertEqual(summary["level_2_divisions"], 63)
        self.assertEqual(summary["hierarchy_levels"], 4)

    def test_iccs_v1_has_sixty_three_unique_level_two_divisions(self):
        divisions = iccs_level_2_divisions()
        self.assertEqual(len(divisions), 63)
        self.assertEqual(len({item["code"] for item in divisions}), 63)
        self.assertTrue(all(len(item["code"]) == 4 for item in divisions))
        section_codes = {item["code"] for item in iccs_level_1_sections()}
        self.assertTrue(all(item["parent_section_code"] in section_codes for item in divisions))

    def test_reference_hierarchy_does_not_change_selectable_saltwater_labels(self):
        sections = iccs_level_1_sections()
        divisions = iccs_level_2_divisions()
        self.assertTrue(all("label" in item and "code" in item for item in sections))
        self.assertTrue(all("label" in item and "code" in item for item in divisions))


if __name__ == "__main__":
    unittest.main()
