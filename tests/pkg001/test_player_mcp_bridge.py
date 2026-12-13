"""Tests for the authenticated ChatGPT MCP command bridge."""
import unittest
from types import SimpleNamespace
from unittest.mock import Mock, patch

from fastapi.testclient import TestClient

from api import server


class PlayerMcpBridgeTests(unittest.TestCase):
    def test_tool_routes_one_command_through_existing_trusted_adapter(self):
        session = SimpleNamespace(credential="opaque-player-session")
        adapter = Mock()
        adapter.execute.return_value = SimpleNamespace(
            ok=True, message="Player profile loaded."
        )

        with patch.object(server, "_issue_player_session", return_value=session), \
             patch.object(server, "_adapter", return_value=adapter):
            result = server.saltwater_command("profile")

        self.assertEqual(result, "Saltwater: Player profile loaded.")
        context, command = adapter.execute.call_args.args
        self.assertEqual(context.host_session_ref, "opaque-player-session")
        self.assertEqual(command.command_text, "profile")

    def test_mcp_endpoint_authentication_and_protocol_initialization(self):
        server.player_sign_in_limiter.reset("mcp:testserver")
        key = "a" * 64
        payload = {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {
                "protocolVersion": "2025-03-26",
                "capabilities": {},
                "clientInfo": {"name": "bridge-test", "version": "1.0"},
            },
        }
        headers = {
            "Authorization": f"Bearer {key}",
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
        }
        with patch.object(server, "_required", return_value=key), \
             TestClient(server.app) as client:
            denied = client.get("/mcp/")
            response = client.post("/mcp/", json=payload, headers=headers)

        self.assertEqual(denied.status_code, 401)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertIn("result", response.json())


    def test_tool_does_not_expose_internal_errors_or_credentials(self):
        with patch.object(
            server, "_issue_player_session",
            side_effect=RuntimeError("secret=opaque-player-session"),
        ):
            result = server.saltwater_command("profile")

        self.assertEqual(result, "Command unavailable.")
        self.assertNotIn("opaque-player-session", result)
        self.assertNotIn("secret", result)

    def test_empty_or_oversized_command_is_rejected_before_session_issue(self):
        with patch.object(server, "_issue_player_session") as issue:
            self.assertIn("Command rejected", server.saltwater_command(""))
            self.assertIn("Command rejected", server.saltwater_command("x" * 257))
        issue.assert_not_called()

if __name__ == "__main__":
    unittest.main()
