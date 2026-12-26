"""BP13 authenticated player API route tests."""
import unittest
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from fastapi import HTTPException

from api import server
from runtime.security import PrincipalKind, SessionStatus


class BP13PlayerAPITests(unittest.TestCase):
    def _session(self, *, kind=PrincipalKind.PLAYER, active=True):
        return SimpleNamespace(
            principal_kind=kind,
            principal_id=server.UUID("1d3c100a-385e-4dd8-9341-706551f5a43e"),
            session_status=SessionStatus.ACTIVE if active else SessionStatus.REVOKED,
        )

    def test_player_catalogue_returns_all_categories_and_families(self):
        with patch.object(server, "_bp13_verified_player", return_value=self._session()):
            result = server.bp13_classification_catalogue("Bearer test-session")
        self.assertEqual(len(result["crime_categories"]), 29)
        self.assertEqual(len(result["non_crime_categories"]), 8)
        self.assertEqual(result["summary"]["gameplay_families"], 196)

    def test_player_decision_requires_running_player_present_tick(self):
        connection = MagicMock()
        connection.__enter__.return_value = connection
        cursor = MagicMock()
        cursor.__enter__.return_value = cursor
        cursor.fetchone.return_value = None
        connection.cursor.return_value = cursor
        with patch.object(server, "_bp13_verified_player", return_value=self._session()), \
             patch.object(server, "_connect", return_value=connection), \
             patch.object(server, "PostgresBP13ClassificationService") as service:
            payload = server.BP13ClassificationRequest(
                decision_ref="BP13-API-1", category_code="THEFT",
                family_code="THEFT-F01", status="PROVISIONAL",
                reason="Player review",
            )
            with self.assertRaises(HTTPException) as caught:
                server.bp13_player_classify_incident(7, payload, "Bearer test-session")
        self.assertEqual(caught.exception.status_code, 409)
        service.assert_not_called()

    def test_player_decision_uses_server_tick_and_service_writer(self):
        connection = MagicMock()
        connection.__enter__.return_value = connection
        cursor = MagicMock()
        cursor.__enter__.return_value = cursor
        cursor.fetchone.return_value = (68,)
        connection.cursor.return_value = cursor
        expected = {"decision_ref": "BP13-API-2", "classification_kind": "crime"}
        with patch.object(server, "_bp13_verified_player", return_value=self._session()), \
             patch.object(server, "_connect", return_value=connection), \
             patch.object(server, "PostgresBP13ClassificationService") as service:
            service.return_value.record_player_incident.return_value = expected
            payload = server.BP13ClassificationRequest(
                decision_ref="BP13-API-2", category_code="THEFT",
                family_code="THEFT-F01", status="PROVISIONAL",
                reason="Player review",
            )
            result = server.bp13_player_classify_incident(7, payload, "Bearer test-session")
        self.assertTrue(result["ok"])
        self.assertEqual(result["decision"], expected)
        service.return_value.record_player_incident.assert_called_once_with(
            decision_ref="BP13-API-2", incident_id=7, category_code="THEFT",
            family_code="THEFT-F01", status="PROVISIONAL",
            reason="Player review", effective_tick=68,
            supersedes_decision_ref=None,
        )


if __name__ == "__main__":
    unittest.main()
