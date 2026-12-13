"""BP33 civilian HR commands exposed through the existing authenticated player API."""
import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch

from fastapi import HTTPException

from api import server


class BP33PlayerApiTests(unittest.TestCase):
    def test_bp33_occupation_catalogue_uses_existing_trusted_player_adapter(self):
        adapter = Mock()
        adapter.execute.return_value = SimpleNamespace(
            ok=True, message="CIVILIAN OCCUPATIONS | 120 of 120"
        )
        with patch.object(server, "_adapter", return_value=adapter):
            result = server.player_command(
                server.PlayerCommandRequest(command_text="hr occupations"),
                authorization="Bearer opaque-player-session",
            )

        self.assertEqual(
            result,
            {"ok": True, "message": "CIVILIAN OCCUPATIONS | 120 of 120"},
        )
        context, request = adapter.execute.call_args.args
        self.assertEqual(context.host_session_ref, "opaque-player-session")
        self.assertEqual(request.command_text, "hr occupations")

    def test_bp33_occupation_detail_uses_same_authenticated_command_path(self):
        adapter = Mock()
        adapter.execute.return_value = SimpleNamespace(
            ok=True, message="Registered nurse | OCC-HEA-002"
        )
        with patch.object(server, "_adapter", return_value=adapter):
            result = server.player_command(
                server.PlayerCommandRequest(
                    command_text="hr occupation OCC-HEA-002",
                    request_reference="bp33-occupation-detail-1",
                ),
                authorization="Bearer opaque-player-session",
            )

        self.assertTrue(result["ok"])
        context, request = adapter.execute.call_args.args
        self.assertEqual(context.host_session_ref, "opaque-player-session")
        self.assertEqual(request.command_text, "hr occupation OCC-HEA-002")
        self.assertEqual(request.request_reference, "bp33-occupation-detail-1")

    def test_bp33_command_requires_a_bearer_session(self):
        for authorization in (None, "", "opaque-player-session", "Basic opaque"):
            with self.subTest(authorization=authorization):
                with self.assertRaises(HTTPException) as caught:
                    server.player_command(
                        server.PlayerCommandRequest(command_text="hr occupations"),
                        authorization=authorization,
                    )
                self.assertEqual(caught.exception.status_code, 401)

    def test_adapter_failure_returns_generic_unavailable_response(self):
        adapter = Mock()
        adapter.execute.side_effect = RuntimeError(
            "private database host and credential must not be disclosed"
        )
        with patch.object(server, "_adapter", return_value=adapter):
            with self.assertRaises(HTTPException) as caught:
                server.player_command(
                    server.PlayerCommandRequest(command_text="hr occupations"),
                    authorization="Bearer opaque-player-session",
                )

        self.assertEqual(caught.exception.status_code, 503)
        self.assertEqual(caught.exception.detail, "Command unavailable.")
        self.assertNotIn("private database", caught.exception.detail)


if __name__ == "__main__":
    unittest.main()
