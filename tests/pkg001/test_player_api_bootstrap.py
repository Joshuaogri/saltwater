import unittest
from pathlib import Path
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
        server.player_sign_in_limiter.reset("198.51.100.10")

    def _settings(self, name):
        return {
            "SALTWATER_PLAYER_ACCESS_KEY": self.access_key,
            "SALTWATER_PLAYER_ID": self.player_id,
            "SALTWATER_PLAYER_PRINCIPAL_ID": self.principal_id,
        }[name]

    def test_new_recruit_personnel_file_is_linked_to_the_durable_academy_queue(self):
        source = Path("api/server.py").read_text(encoding="utf-8")
        start = source.index('@app.post("/api/player/recruit-application")')
        end = source.index('@app.get("/api/player/recruit-application")', start)
        submit = source[start:end]
        self.assertIn("application_references = academy_application_record_references(", submit)
        self.assertIn("references=application_references,", submit)
        self.assertNotIn("references=(person_ref,),", submit)

    def test_sign_in_request_rejects_short_access_keys_at_schema_boundary(self):
        with self.assertRaises(ValidationError):
            server.SignInRequest(access_key="short-key")

    def test_invalid_key_is_rejected_before_database_access(self):
        with patch.object(server, "_required", side_effect=self._settings), \
             patch.object(server, "_connect") as connect:
            with self.assertRaises(HTTPException) as caught:
                server.bootstrap(server.SignInRequest(access_key="b" * 64), SimpleNamespace(client=SimpleNamespace(host="198.51.100.10")), Response())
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
                server.bootstrap(server.SignInRequest(access_key=self.access_key), SimpleNamespace(client=SimpleNamespace(host="198.51.100.10")), Response())
        self.assertEqual(caught.exception.status_code, 503)
        connect.assert_not_called()

        def weak(name):
            if name == "SALTWATER_PLAYER_ACCESS_KEY":
                return "too-short"
            return self._settings(name)

        with patch.object(server, "_required", side_effect=weak), \
             patch.object(server, "_connect") as connect:
            with self.assertRaises(HTTPException) as caught:
                server.bootstrap(server.SignInRequest(access_key=self.access_key), SimpleNamespace(client=SimpleNamespace(host="198.51.100.10")), Response())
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
            result = server.bootstrap(server.SignInRequest(access_key=self.access_key), SimpleNamespace(client=SimpleNamespace(host="198.51.100.10")), Response())

        self.assertTrue(result["ok"])
        self.assertEqual(result["credential"], "opaque-session-token")
        self.assertEqual(result["expires_at"], expires.isoformat())
        connect.assert_called_once()


    def test_failed_sign_in_attempts_are_rate_limited_per_client(self):
        request = SimpleNamespace(client=SimpleNamespace(host="198.51.100.10"))
        with patch.object(server, "_required", side_effect=self._settings), \
             patch.object(server, "_connect") as connect:
            for _ in range(5):
                with self.assertRaises(HTTPException) as caught:
                    server.bootstrap(server.SignInRequest(access_key="b" * 64), request, Response())
                self.assertEqual(caught.exception.status_code, 401)
            with self.assertRaises(HTTPException) as limited:
                server.bootstrap(server.SignInRequest(access_key="b" * 64), request, Response())
        self.assertEqual(limited.exception.status_code, 429)
        self.assertGreaterEqual(int(limited.exception.headers["Retry-After"]), 1)
        connect.assert_not_called()

    def test_successful_sign_in_resets_failed_attempt_window(self):
        request = SimpleNamespace(client=SimpleNamespace(host="198.51.100.10"))
        for _ in range(4):
            server.player_sign_in_limiter.record_failure("198.51.100.10")
        connection = MagicMock()
        connection.__enter__.return_value = connection
        cursor = MagicMock()
        cursor.__enter__.return_value = cursor
        cursor.fetchone.return_value = None
        connection.cursor.return_value = cursor
        expires = datetime.now(timezone.utc) + timedelta(hours=12)

        class Activation:
            def __init__(self, supplied_connect):
                self.connect = supplied_connect
            def activate(self, principal_id, player_id):
                return SimpleNamespace(session=SimpleNamespace(credential="opaque-session-token", expires_at=expires))

        with patch.object(server, "_required", side_effect=self._settings), \
             patch.object(server, "_connect", MagicMock(return_value=connection)), \
             patch.object(server, "PostgresPlayerActivationService", Activation):
            result = server.bootstrap(server.SignInRequest(access_key=self.access_key), request, Response())
        self.assertTrue(result["ok"])
        self.assertEqual(server.player_sign_in_limiter.check("198.51.100.10"), (True, 0))


    def test_limiter_expires_old_attempts_and_isolates_clients(self):
        limiter = server.InProcessAttemptLimiter(max_attempts=2, window_seconds=60)
        limiter.record_failure("client-a", now=10)
        limiter.record_failure("client-a", now=20)
        self.assertEqual(limiter.check("client-a", now=20), (False, 50))
        self.assertEqual(limiter.check("client-b", now=20), (True, 0))
        self.assertEqual(limiter.check("client-a", now=70), (True, 0))

    def test_limiter_rejects_invalid_configuration_and_client_keys(self):
        with self.assertRaises(ValueError):
            server.InProcessAttemptLimiter(max_attempts=0)
        with self.assertRaises(ValueError):
            server.InProcessAttemptLimiter(window_seconds=0)
        limiter = server.InProcessAttemptLimiter()
        with self.assertRaises(ValueError):
            limiter.check("")


if __name__ == "__main__":
    unittest.main()
