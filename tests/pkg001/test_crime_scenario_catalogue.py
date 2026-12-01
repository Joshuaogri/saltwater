"""BP09 scenario-catalogue integrity and coverage tests."""
import unittest

from runtime.crime_scenario_catalogue import build_catalogue, load_catalogue


class CrimeScenarioCatalogueTests(unittest.TestCase):
    def test_catalogue_contains_1600_distinct_scenario_types(self):
        rows = load_catalogue()
        self.assertEqual(len(rows), 1600)
        self.assertEqual(len({row["scenario_type_id"] for row in rows}), 1600)
        self.assertEqual(rows[0]["scenario_type_id"], "SWCR-0001")
        self.assertEqual(rows[-1]["scenario_type_id"], "SWCR-1600")

    def test_catalogue_matches_deterministic_source_builder(self):
        self.assertEqual(load_catalogue(), build_catalogue())

    def test_each_family_has_ten_methods_and_ten_contexts(self):
        rows = load_catalogue()
        families = {row["offence_family_code"] for row in rows}
        self.assertEqual(len(families), 16)
        for family in families:
            subset = [row for row in rows if row["offence_family_code"] == family]
            self.assertEqual(len(subset), 100, family)
            self.assertEqual(len({row["method_pattern_code"] for row in subset}), 10, family)
            self.assertEqual(len({row["context_pattern_code"] for row in subset}), 10, family)
            self.assertEqual(len({(row["method_pattern_code"], row["context_pattern_code"]) for row in subset}), 100, family)

    def test_templates_require_fair_evidence_and_bounded_npc_knowledge(self):
        for row in load_catalogue():
            self.assertGreaterEqual(int(row["minimum_independent_evidence_paths"]), 3)
            self.assertEqual(row["requires_exculpatory_lead"], "true")
            self.assertEqual(row["npc_knowledge_policy"], "source_bounded")
            self.assertEqual(row["solution_fixed_before_investigation"], "true")
            self.assertGreaterEqual(len(row["evidence_channels"].split(";")), 4)
            self.assertIn("undetermined", row["motive_options"].split(";"))

    def test_catalogue_is_archetypes_not_hidden_solution_data(self):
        for row in load_catalogue():
            self.assertNotIn("culprit", row)
            self.assertNotIn("perpetrator_person_id", row)
            self.assertNotIn("solution_payload", row)


if __name__ == "__main__":
    unittest.main()
