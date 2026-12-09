"""BP13 simple crime and non-crime classification tests."""
import unittest

from runtime.bp13_crime_classification import classify, catalogue_summary


class BP13ClassificationTests(unittest.TestCase):
    def test_catalogue_is_small_and_versioned(self):
        summary = catalogue_summary()
        self.assertEqual(summary["version"], "SW-CRIME-CLASSIFICATION-V1")
        self.assertEqual(summary["crime_categories"], 16)
        self.assertEqual(summary["non_crime_categories"], 8)
        self.assertEqual(summary["reference_catalogues"], 1)
        self.assertEqual(summary["iccs_level_1_sections"], 11)
        self.assertEqual(summary["iccs_level_2_divisions"], 63)

    def test_npc_director_can_classify_a_crime(self):
        result = classify(
            decision_id="D1", source_ref="incident:1",
            actor_ref="npc-director:dispatch", reason="Reported property removal",
            category_code="THEFT",
        )
        self.assertEqual(result.kind, "crime")
        self.assertEqual(result.offence_concept_code, "SW-OFF-THEFT")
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
