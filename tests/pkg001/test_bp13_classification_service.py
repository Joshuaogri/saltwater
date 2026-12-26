"""BP13 durable classification service access and validation tests."""
import unittest
from unittest.mock import MagicMock

from runtime.bp13_classification_service import (
    PostgresBP13ClassificationService, bp13_classification_access_policy,
)


class BP13ClassificationServiceTests(unittest.TestCase):
    def test_catalogue_exposes_native_saltwater_categories_and_families(self):
        result = PostgresBP13ClassificationService.catalogue()
        self.assertEqual(len(result["crime_categories"]), 29)
        self.assertEqual(len(result["non_crime_categories"]), 8)
        self.assertEqual(result["summary"]["gameplay_families"], 196)

    def test_player_decision_is_attributed_and_persisted_through_function(self):
        cursor = MagicMock()
        cursor.fetchone.return_value = (1, "D-1", "incident", "incident:7", 7,
            "THEFT", "crime", "PROVISIONAL", "player", "reason", 3, None)
        connection = MagicMock()
        connection.__enter__.return_value = connection
        connection.cursor.return_value.__enter__.return_value = cursor
        service = PostgresBP13ClassificationService(lambda: connection)
        result = service.record_player_incident(
            decision_ref="D-1", incident_id=7, category_code="THEFT",
            family_code="THEFT-F01", reason="Reported property removal", effective_tick=3,
        )
        self.assertEqual(result["actor_ref"], "player")
        self.assertEqual(result["classification_kind"], "crime")
        self.assertEqual(result["family_code"], "THEFT-F01")
        self.assertIn("sw_crime.record_classification", cursor.execute.call_args.args[0])
        self.assertTrue(connection.commit.called)

    def test_npc_director_can_record_non_crime_and_unclassified_results(self):
        cursor = MagicMock()
        cursor.fetchone.return_value = (2, "D-2", "occurrence", "occ:2", None,
            None, "unclassified", "PROVISIONAL", "npc-director:main", "unknown", 4, None)
        connection = MagicMock()
        connection.__enter__.return_value = connection
        connection.cursor.return_value.__enter__.return_value = cursor
        service = PostgresBP13ClassificationService(lambda: connection)
        result = service.record_npc_decision(
            decision_ref="D-2", actor_ref="npc-director:main",
            source_type="occurrence", source_ref="occ:2", category_code=None,
            reason="Insufficient available information", effective_tick=4,
        )
        self.assertEqual(result["classification_kind"], "unclassified")

    def test_hidden_truth_source_is_rejected_before_database_access(self):
        connect = MagicMock()
        service = PostgresBP13ClassificationService(connect)
        with self.assertRaises(PermissionError):
            service.record_npc_decision(
                decision_ref="D-3", actor_ref="npc-director:main",
                source_type="occurrence", source_ref="BP14:hidden-truth:1",
                category_code="THEFT", reason="forbidden", effective_tick=1,
            )
        connect.assert_not_called()

    def test_player_cannot_use_npc_only_write_action(self):
        policy = bp13_classification_access_policy()
        from runtime.bp42_game_access import GameActor, GameActorKind
        actor = GameActor("player:single-player", GameActorKind.PLAYER)
        with self.assertRaises(Exception):
            policy.require(actor, action="write", resource="crime_classification:occurrence:x",
                           purpose="npc_classification")

    def test_invalid_category_status_and_incident_identity_are_rejected(self):
        connect = MagicMock()
        service = PostgresBP13ClassificationService(connect)
        with self.assertRaises(ValueError):
            service.record_player_incident(
                decision_ref="D-4", incident_id=0, category_code="THEFT",
                reason="reason", effective_tick=1,
            )
        with self.assertRaises(ValueError):
            service.record_player_incident(
                decision_ref="D-5", incident_id=7, category_code="NOT_REAL",
                reason="reason", effective_tick=1,
            )
        with self.assertRaises(ValueError):
            service.record_player_incident(
                decision_ref="D-6", incident_id=7, category_code="THEFT",
                family_code="FRAUD-F01", reason="reason", effective_tick=1,
            )
        connect.assert_not_called()


if __name__ == "__main__":
    unittest.main()
