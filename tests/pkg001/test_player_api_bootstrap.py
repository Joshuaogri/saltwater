import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from fastapi import HTTPException, Response
from pydantic import ValidationError

from api import server


class PlayerApiBootstrapTests(unittest.TestCase):
    def setUp(self):
        self.access_key = "a" * 64
        self.player_id = "909927e3-5688-4782-9c61-230d9f68dbd5"
        self.principal_id = "1d3c100a-385e-4dd8-9341-706551f5a43e"

    def _settings(self, name):
        return {
            "SALTWATER_PLAYER_ACCESS_KEY": self.access_key,
            "SALTWATER_PLAYER_ID": self.player_id,
            "SALTWATER_PLAYER_PRINCIPAL_ID": self.principal_id,
        }[name]

    def test_sign_in_request_rejects_short_access_keys_at_schema_boundary(self):
        with self.assertRaises(ValidationError):
            server.SignInRequest(access_key="short-key")

    def test_invalid_key_is_rejected_before_database_access(self):
        with patch.object(server, "_required", side_effect=self._settings), \
             patch.object(server, "_connect") as connect:
            with self.assertRaises(HTTPException) as caught:
                server.bootstrap(server.SignInRequest(access_key="b" * 64), Response())
        self.assertEqual(caught.exception.status_code, 401)
        connect.assert_not_called()

    def test_missing_or_weak_configured_key_fails_closed(self):
        def missing(name):
            if name == "SALTWATER_PLAYER_ACCESS_KEY":
                raise RuntimeError("missing")
            return self._settings(name)

        with patch.object(server, "_required", side_effect=missing), \
             patch.object(server, "_connect") as connect:
            with self.assertRaises(HTTPException) as caught:
                server.bootstrap(server.SignInRequest(access_key=self.access_key), Response())
        self.assertEqual(caught.exception.status_code, 503)
        connect.assert_not_called()

        def weak(name):
            if name == "SALTWATER_PLAYER_ACCESS_KEY":
                return "too-short"
            return self._settings(name)

        with patch.object(server, "_required", side_effect=weak), \
             patch.object(server, "_connect") as connect:
            with self.assertRaises(HTTPException) as caught:
                server.bootstrap(server.SignInRequest(access_key=self.access_key), Response())
        self.assertEqual(caught.exception.status_code, 503)
        connect.assert_not_called()

    def test_valid_high_entropy_key_issues_only_the_bound_player_session(self):
        connection = MagicMock()
        connection.__enter__.return_value = connection
        cursor = MagicMock()
        cursor.__enter__.return_value = cursor
        cursor.fetchone.return_value = None
        connection.cursor.return_value = cursor
        connect = MagicMock(return_value=connection)
        expires = datetime.now(timezone.utc) + timedelta(hours=12)

        class Activation:
            def __init__(self, supplied_connect):
                self.connect = supplied_connect

            def activate(self, principal_id, player_id):
                self.principal_id = principal_id
                self.player_id = player_id
                return SimpleNamespace(
                    session=SimpleNamespace(credential="opaque-session-token", expires_at=expires)
                )

        with patch.object(server, "_required", side_effect=self._settings), \
             patch.object(server, "_connect", connect), \
             patch.object(server, "PostgresPlayerActivationService", Activation):
            result = server.bootstrap(server.SignInRequest(access_key=self.access_key), Response())

        self.assertTrue(result["ok"])
        self.assertEqual(result["credential"], "opaque-session-token")
        self.assertEqual(result["expires_at"], expires.isoformat())
        connect.assert_called_once()


if __name__ == "__main__":
    unittest.main()
