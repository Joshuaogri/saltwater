import unittest
from types import SimpleNamespace
from unittest.mock import MagicMock, patch
from uuid import uuid4

from fastapi import HTTPException

from api import server
from runtime.security import PrincipalKind, SessionStatus


class BP10GameworldApprovalApiTests(unittest.TestCase):
    def setUp(self):
        self.principal_id = uuid4()
        self.session_id = uuid4()
        self.session = SimpleNamespace(
            principal_id=self.principal_id,
            principal_kind=PrincipalKind.PLAYER,
            session_status=SessionStatus.ACTIVE,
            active_person_id=3,
            session_id=self.session_id,
        )

    def _settings(self, name):
        if name == "SALTWATER_PLAYER_PRINCIPAL_ID":
            return str(self.principal_id)
        raise RuntimeError("unexpected setting")

    def test_missing_bearer_fails_before_verification_or_database_write(self):
        with patch.object(server, "PostgresSessionVerifier") as verifier:
            with self.assertRaises(HTTPException) as caught:
                server.approve_gameworld_access_points(None)
        self.assertEqual(caught.exception.status_code, 401)
        verifier.assert_not_called()

    def test_wrong_actor_or_principal_fails_closed(self):
        for session in (
            None,
            SimpleNamespace(**{**self.session.__dict__, "principal_kind": PrincipalKind.ADMINISTRATOR}),
            SimpleNamespace(**{**self.session.__dict__, "principal_id": uuid4()}),
            SimpleNamespace(**{**self.session.__dict__, "active_person_id": None}),
        ):
            verifier = MagicMock()
            verifier.verify.return_value = session
            with patch.object(server, "PostgresSessionVerifier", return_value=verifier), \
                 patch.object(server, "_required", side_effect=self._settings), \
                 patch.object(server, "_connect") as connect:
                with self.assertRaises(HTTPException) as caught:
                    server.approve_gameworld_access_points("Bearer opaque-player-token")
            self.assertEqual(caught.exception.status_code, 401)
            connect.assert_not_called()

    def test_verified_player_session_approves_and_reviews_all_access_points(self):
        approval_id = uuid4()
        cursor = MagicMock()
        cursor.fetchone.side_effect = [(approval_id,), (1936, 1012), (1936, 1012, 2948)]
        connection = MagicMock()
        connection.__enter__.return_value = connection
        connection.cursor.return_value.__enter__.return_value = cursor
        connect = MagicMock(return_value=connection)
        verifier = MagicMock()
        verifier.verify.return_value = self.session

        with patch.object(server, "PostgresSessionVerifier", return_value=verifier), \
             patch.object(server, "_required", side_effect=self._settings), \
             patch.object(server, "_connect", connect):
            result = server.approve_gameworld_access_points("Bearer opaque-player-token")

        self.assertEqual(result["reviewed"], 2948)
        self.assertEqual(result["auto_mapped"], 1936)
        self.assertEqual(result["npc_exceptions"], 1012)
        self.assertEqual(result["approval"], "PLAYER_GAMEWORLD_APPROVAL")
        verifier.verify.assert_called_once_with("opaque-player-token")
        self.assertEqual(cursor.execute.call_count, 3)
        approval_call = cursor.execute.call_args_list[0]
        self.assertIn("authorise_bp02_gameworld_access_points", approval_call.args[0])
        self.assertEqual(approval_call.args[1][0], self.session_id)
        self.assertNotIn("opaque-player-token", str(approval_call.args[1]))

    def test_incomplete_review_rolls_back_and_returns_generic_unavailable(self):
        approval_id = uuid4()
        cursor = MagicMock()
        cursor.fetchone.side_effect = [(approval_id,), (1936, 1011), (1936, 1011, 2947)]
        connection = MagicMock()
        connection.__enter__.return_value = connection
        connection.cursor.return_value.__enter__.return_value = cursor
        verifier = MagicMock()
        verifier.verify.return_value = self.session
        with patch.object(server, "PostgresSessionVerifier", return_value=verifier), \
             patch.object(server, "_required", side_effect=self._settings), \
             patch.object(server, "_connect", MagicMock(return_value=connection)):
            with self.assertRaises(HTTPException) as caught:
                server.approve_gameworld_access_points("Bearer opaque-player-token")
        self.assertEqual(caught.exception.status_code, 503)
        self.assertEqual(caught.exception.detail, "BP10 access-point approval is unavailable.")


if __name__ == "__main__":
    unittest.main()
