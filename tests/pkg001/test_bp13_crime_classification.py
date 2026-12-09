"""BP13 simple crime and non-crime classification tests."""
import unittest
import json
from pathlib import Path

from runtime.bp13_crime_classification import CRIME_CATEGORIES, NON_CRIME_CATEGORIES, classify, catalogue_summary


class BP13ClassificationTests(unittest.TestCase):
    def test_catalogue_is_small_and_versioned(self):
        summary = catalogue_summary()
        self.assertEqual(summary["version"], "SW-CRIME-CLASSIFICATION-V1")
        self.assertEqual(summary["crime_categories"], 29)
        self.assertEqual(summary["non_crime_categories"], 8)
        self.assertEqual(summary["gameplay_families"], 196)

    def test_npc_director_can_classify_a_crime(self):
        result = classify(
            decision_id="D1", source_ref="incident:1",
            actor_ref="npc-director:dispatch", reason="Reported property removal",
            category_code="SEXUAL_VIOLENCE",
        )
        self.assertEqual(result.kind, "crime")
        self.assertEqual(result.offence_concept_code, "SW-OFF-SEXUAL-VIOLENCE")
        self.assertEqual(result.status, "PROVISIONAL")

    def test_player_can_make_a_classification(self):
        result = classify(
            decision_id="D2", source_ref="incident:2", actor_ref="player",
            reason="Player review", category_code="ASSAULT", status="CONFIRMED",
        )
        self.assertEqual(result.actor_ref, "player")
        self.assertEqual(result.status, "CONFIRMED")

    def test_non_crime_is_a_valid_result(self):
        result = classify(
            decision_id="D3", source_ref="incident:3",
            actor_ref="npc-director:supervisor", reason="No offence indicated",
            category_code="FALSE_ALARM",
        )
        self.assertEqual(result.kind, "non_crime")
        self.assertIsNone(result.offence_concept_code)

    def test_unknown_information_can_remain_unclassified(self):
        result = classify(
            decision_id="D4", source_ref="incident:4",
            actor_ref="npc-director:dispatcher", reason="Insufficient information",
        )
        self.assertEqual(result.kind, "unclassified")
        self.assertIsNone(result.category_code)

    def test_reclassification_preserves_previous_decision_reference(self):
        result = classify(
            decision_id="D5", source_ref="incident:5",
            actor_ref="npc-director:supervisor", reason="New information",
            category_code="FRAUD", supersedes_decision_id="D4",
        )
        self.assertEqual(result.supersedes_decision_id, "D4")


    def test_100_case_acceptance_catalogue_covers_all_crime_and_non_crime_categories(self):
        fixture_path = Path(__file__).resolve().parents[2] / "data" / "crime" / "bp13_classification_acceptance_100_v1.json"
        fixture = json.loads(fixture_path.read_text(encoding="utf-8"))
        cases = fixture["cases"]
        self.assertEqual(fixture["catalogue_version"], "SW-BP13-100-CLASSIFICATION-ACCEPTANCE-V1")
        self.assertEqual(len(cases), 100)
        self.assertEqual(len({item["scenario_id"] for item in cases}), 100)
        self.assertEqual(sum(item["expected_kind"] == "crime" for item in cases), 90)
        self.assertEqual(sum(item["expected_kind"] == "non_crime" for item in cases), 8)
        self.assertEqual(sum(item["expected_kind"] == "unclassified" for item in cases), 2)
        covered_crimes = set()
        covered_non_crimes = set()
        for item in cases:
            self.assertEqual(set(item), {"scenario_id", "scenario_title", "category_code", "expected_kind"})
            if item["expected_kind"] == "crime":
                covered_crimes.add(item["category_code"])
            elif item["expected_kind"] == "non_crime":
                covered_non_crimes.add(item["category_code"])
            result = classify(
                decision_id=f"BP13-ACCEPT-{item['scenario_id']}",
                source_ref=f"bp13-scenario:{item['scenario_id']}",
                actor_ref="npc-director:acceptance",
                reason="Deterministic BP13 100-case acceptance fixture",
                category_code=item["category_code"],
            )
            self.assertEqual(result.kind, item["expected_kind"], item["scenario_id"])
            self.assertEqual(result.category_code, item["category_code"], item["scenario_id"])
            self.assertEqual(result.status, "PROVISIONAL", item["scenario_id"])
        self.assertEqual(covered_crimes, set(CRIME_CATEGORIES))
        self.assertEqual(covered_non_crimes, set(NON_CRIME_CATEGORIES))

    def test_unknown_category_and_unapproved_actor_are_rejected(self):
        with self.assertRaises(ValueError):
            classify(decision_id="D6", source_ref="incident:6",
                     actor_ref="npc-director:supervisor", reason="Test",
                     category_code="MADE_UP")
        with self.assertRaises(PermissionError):
            classify(decision_id="D7", source_ref="incident:7",
                     actor_ref="unknown-person:1", reason="Test",
                     category_code="THEFT")
        with self.assertRaises(PermissionError):
            classify(decision_id="D7A", source_ref="incident:7A",
                     actor_ref="npc-director:", reason="Test", category_code="THEFT")

    def test_invalid_status_and_missing_reason_are_rejected(self):
        with self.assertRaises(ValueError):
            classify(decision_id="D8", source_ref="incident:8",
                     actor_ref="player", reason="Test", status="GUILTY")
        with self.assertRaises(ValueError):
            classify(decision_id="D9", source_ref="incident:9",
                     actor_ref="player", reason="", category_code="THEFT")


if __name__ == "__main__":
    unittest.main()
