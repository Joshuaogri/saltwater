import unittest
from types import SimpleNamespace
from unittest.mock import patch
from uuid import UUID, uuid4

from fastapi import HTTPException

from api import server


class PlayerApiLogoutTests(unittest.TestCase):
    def setUp(self):
        self.principal_id = UUID("1d3c100a-385e-4dd8-9341-706551f5a43e")
        self.session_id = uuid4()
        self.verified = SimpleNamespace(
            principal_id=self.principal_id,
            session_id=self.session_id,
            policy_version="policy-test",
        )

    def test_invalid_session_cannot_revoke_or_audit(self):
        class Verifier:
            def __init__(self, connect):
                pass
            def verify(self, credential):
                return None

        with patch.object(server, "PostgresSessionVerifier", Verifier), \
             patch.object(server, "PostgresSessionLifecycle") as lifecycle, \
             patch.object(server, "PostgresAuditSink") as audit:
            with self.assertRaises(HTTPException) as caught:
                server.player_logout("Bearer invalid-token")
        self.assertEqual(caught.exception.status_code, 401)
        lifecycle.assert_not_called()
        audit.assert_not_called()

    def test_logout_revokes_only_verified_player_session_and_audits_it(self):
        from unittest.mock import MagicMock

        records = []
        connection = MagicMock()
        connection.__enter__.return_value = connection
        cursor = MagicMock()
        cursor.__enter__.return_value = cursor
        connection.cursor.return_value = cursor
        connect = MagicMock(return_value=connection)

        class Verifier:
            def __init__(self, supplied_connect):
                pass
            def verify(self, credential):
                self_outer.assertEqual(credential, "opaque-session-token")
                return self_outer.verified

        class Lifecycle:
            @staticmethod
            def revoke_in_transaction(cur, session_id, *, principal_id, now):
                self_outer.assertIs(cur, cursor)
                self_outer.assertEqual(session_id, self_outer.session_id)
                self_outer.assertEqual(principal_id, self_outer.principal_id)
                return True

        class Audit:
            @staticmethod
            def append_in_transaction(cur, record):
                self_outer.assertIs(cur, cursor)
                records.append(record)

        self_outer = self
        with patch.object(server, "_required", return_value=str(self.principal_id)), \
             patch.object(server, "_connect", connect), \
             patch.object(server, "PostgresSessionVerifier", Verifier), \
             patch.object(server, "PostgresSessionLifecycle", Lifecycle), \
             patch.object(server, "PostgresAuditSink", Audit):
            result = server.player_logout("Bearer opaque-session-token")

        self.assertEqual(result, {"ok": True})
        connect.assert_called_once()
        self.assertEqual(len(records), 1)
        self.assertEqual(records[0].action, "session.logout")
        self.assertEqual(records[0].resource, f"session:{self.session_id}")
        self.assertEqual(records[0].purpose, "player_logout")
        self.assertTrue(records[0].allowed)


    def test_logout_rejects_a_different_principal(self):
        other = SimpleNamespace(
            principal_id=uuid4(), session_id=self.session_id,
            policy_version="policy-test",
        )

        class Verifier:
            def __init__(self, connect):
                pass
            def verify(self, credential):
                return other

        with patch.object(server, "_required", return_value=str(self.principal_id)), \
             patch.object(server, "PostgresSessionVerifier", Verifier), \
             patch.object(server, "PostgresSessionLifecycle") as lifecycle:
            with self.assertRaises(HTTPException) as caught:
                server.player_logout("Bearer another-player-token")
        self.assertEqual(caught.exception.status_code, 401)
        lifecycle.assert_not_called()


if __name__ == "__main__":
    unittest.main()
