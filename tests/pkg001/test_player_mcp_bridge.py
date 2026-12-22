"""Tests for the authenticated ChatGPT MCP command bridge."""
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import Mock, patch
from uuid import UUID

from fastapi.testclient import TestClient
from starlette.requests import Request

from api import server


PLAYER_PRINCIPAL_ID = UUID("1d3c100a-385e-4dd8-9341-706551f5a43e")


class PlayerMcpBridgeTests(unittest.TestCase):
    def _context(self, authorization=None):
        headers = []
        if authorization:
            headers.append((b"authorization", authorization.encode("ascii")))
        request = Request({
            "type": "http",
            "http_version": "1.1",
            "method": "POST",
            "scheme": "https",
            "path": "/mcp/",
            "raw_path": b"/mcp/",
            "query_string": b"",
            "headers": headers,
            "client": ("test-client", 54321),
            "server": ("saltwater-player-api.vercel.app", 443),
        })
        return SimpleNamespace(
            request_context=SimpleNamespace(request=request)
        )

    def _verified_session(self):
        return SimpleNamespace(
            principal_id=PLAYER_PRINCIPAL_ID,
            principal_status=server.PrincipalStatus.ACTIVE,
            session_status=server.SessionStatus.ACTIVE,
            expires_at=datetime.now(timezone.utc) + timedelta(hours=1),
        )

    def _patch_valid_player_token(self, token):
        return (
            patch.object(server, "_required", return_value=str(PLAYER_PRINCIPAL_ID)),
            patch.object(
                server.PostgresSessionVerifier,
                "verify",
                return_value=self._verified_session(),
            ),
        )

    def test_tool_routes_one_command_through_existing_trusted_adapter(self):
        session = SimpleNamespace(credential="opaque-player-session")
        adapter = Mock()
        adapter.execute.return_value = SimpleNamespace(
            ok=True, message="Player profile loaded."
        )
        token = "opaque-verified-player-session"
        server.player_sign_in_limiter.reset("mcp:test-client")
        required_patch, verifier_patch = self._patch_valid_player_token(token)

        with required_patch, verifier_patch, \
             patch.object(server, "_issue_player_session", return_value=session), \
             patch.object(server, "_adapter", return_value=adapter):
            result = server.saltwater_command(
                "profile", self._context(f"Bearer {token}")
            )

        self.assertEqual(result.content[0].text, "Saltwater: Player profile loaded.")
        self.assertFalse(result.isError)
        context, command = adapter.execute.call_args.args
        self.assertEqual(context.host_session_ref, "opaque-player-session")
        self.assertEqual(command.command_text, "profile")
        server.player_sign_in_limiter.reset("mcp:test-client")

    def test_tool_advertises_oauth_security_scheme(self):
        tool = server.mcp_server._tool_manager.get_tool("saltwater_command")
        self.assertIsNotNone(tool)
        self.assertEqual(
            tool.meta,
            {"securitySchemes": [{"type": "oauth2", "scopes": ["mcp"]}]},
        )

    def test_missing_mcp_token_returns_chatgpt_oauth_challenge(self):
        with patch.object(server, "_issue_player_session") as issue:
            result = server.saltwater_command("profile", self._context())

        self.assertTrue(result.isError)
        self.assertIn("mcp/www_authenticate", result.meta)
        challenge = result.meta["mcp/www_authenticate"][0]
        self.assertIn('resource_metadata="https://saltwater-player-api.vercel.app/.well-known/oauth-protected-resource/mcp"', challenge)
        self.assertIn('error="invalid_token"', challenge)
        self.assertIn("error_description=", challenge)
        issue.assert_not_called()

    def test_mcp_endpoint_allows_discovery_then_requests_oauth_for_tool_call(self):
        initialize = {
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
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
        }
        with TestClient(server.app) as client:
            initialized = client.post("/mcp/", json=initialize, headers=headers)
            listed = client.post(
                "/mcp/",
                json={"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
                headers=headers,
            )
            called = client.post(
                "/mcp/",
                json={
                    "jsonrpc": "2.0",
                    "id": 3,
                    "method": "tools/call",
                    "params": {
                        "name": "saltwater_command",
                        "arguments": {"command_text": "profile"},
                    },
                },
                headers=headers,
            )

        self.assertEqual(initialized.status_code, 200, initialized.text)
        self.assertEqual(listed.status_code, 200, listed.text)
        tool = listed.json()["result"]["tools"][0]
        self.assertEqual(
            tool["_meta"]["securitySchemes"],
            [{"type": "oauth2", "scopes": ["mcp"]}],
        )
        self.assertEqual(called.status_code, 200, called.text)
        result = called.json()["result"]
        self.assertTrue(result["isError"])
        self.assertIn("mcp/www_authenticate", result["_meta"])

    def test_tool_does_not_expose_internal_errors_or_credentials(self):
        token = "opaque-verified-player-session"
        server.player_sign_in_limiter.reset("mcp:test-client")
        required_patch, verifier_patch = self._patch_valid_player_token(token)
        with required_patch, verifier_patch, patch.object(
            server, "_issue_player_session",
            side_effect=RuntimeError("secret=opaque-player-session"),
        ):
            result = server.saltwater_command(
                "profile", self._context(f"Bearer {token}")
            )

        self.assertEqual(result.content[0].text, "Command unavailable.")
        self.assertNotIn("opaque-player-session", result.content[0].text)
        self.assertNotIn("secret", result.content[0].text)
        server.player_sign_in_limiter.reset("mcp:test-client")

    def test_empty_or_oversized_command_is_rejected_before_session_issue(self):
        token = "opaque-verified-player-session"
        server.player_sign_in_limiter.reset("mcp:test-client")
        required_patch, verifier_patch = self._patch_valid_player_token(token)
        with required_patch, verifier_patch, patch.object(server, "_issue_player_session") as issue:
            empty = server.saltwater_command("", self._context(f"Bearer {token}"))
            oversized = server.saltwater_command("x" * 257, self._context(f"Bearer {token}"))

        self.assertIn("Command rejected", empty.content[0].text)
        self.assertIn("Command rejected", oversized.content[0].text)
        issue.assert_not_called()
        server.player_sign_in_limiter.reset("mcp:test-client")


if __name__ == "__main__":
    unittest.main()
