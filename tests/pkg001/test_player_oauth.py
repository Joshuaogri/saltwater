"""Focused OAuth discovery and authorization tests for the Saltwater MCP bridge."""
import unittest
from datetime import datetime, timezone
from unittest.mock import patch

from fastapi.testclient import TestClient

from api import server


class PlayerOAuthTests(unittest.TestCase):
    def test_discovery_metadata_advertises_resource_and_pkce(self):
        with TestClient(server.app) as client:
            protected = client.get("/.well-known/oauth-protected-resource/mcp")
            authorization = client.get("/.well-known/oauth-authorization-server")

        self.assertEqual(protected.status_code, 200)
        self.assertEqual(protected.json()["resource"], server.OAUTH_RESOURCE)
        self.assertEqual(protected.json()["authorization_servers"], [server.OAUTH_ISSUER])
        self.assertEqual(authorization.status_code, 200)
        metadata = authorization.json()
        self.assertIn("S256", metadata["code_challenge_methods_supported"])
        self.assertTrue(metadata["client_id_metadata_document_supported"])
        self.assertTrue(metadata["authorization_response_iss_parameter_supported"])
        self.assertEqual(metadata["token_endpoint_auth_methods_supported"], ["none"])

    def test_authorize_returns_saltwater_login_page_for_exact_chatgpt_callback(self):
        params = {
            "response_type": "code",
            "client_id": server.OAUTH_CLIENT_ID,
            "redirect_uri": server.OAUTH_REDIRECT_URI,
            "state": "test-state",
            "code_challenge": "A" * 43,
            "code_challenge_method": "S256",
            "resource": server.OAUTH_RESOURCE,
            "scope": "mcp",
        }
        with patch.object(server, "_required", return_value="s" * 64), TestClient(server.app) as client:
            response = client.get("/oauth/authorize", params=params)

        self.assertEqual(response.status_code, 200)
        self.assertIn("Sign in to Saltwater", response.text)
        self.assertIn("name='access_key'", response.text)

    def test_authorize_rejects_untrusted_redirect_uri(self):
        params = {
            "response_type": "code",
            "client_id": server.OAUTH_CLIENT_ID,
            "redirect_uri": "https://attacker.example/callback",
            "state": "test-state",
            "code_challenge": "A" * 43,
            "code_challenge_method": "S256",
            "resource": server.OAUTH_RESOURCE,
            "scope": "mcp",
        }
        with TestClient(server.app) as client:
            response = client.get("/oauth/authorize", params=params)

        self.assertEqual(response.status_code, 400)

    def test_login_ticket_is_bound_to_access_key_and_stage(self):
        payload = {
            "stage": "login", "client_id": server.OAUTH_CLIENT_ID,
            "redirect_uri": server.OAUTH_REDIRECT_URI, "state": "state",
            "challenge": "A" * 43, "resource": server.OAUTH_RESOURCE,
            "scope": server.OAUTH_SCOPE,
            "issued": int(datetime.now(timezone.utc).timestamp()),
        }
        with patch.object(server, "_required", return_value="s" * 64):
            ticket = server._oauth_sign_ticket(payload)
            self.assertIsNotNone(server._oauth_read_ticket(ticket, stage="login"))
            self.assertIsNone(server._oauth_read_ticket(ticket, stage="consent"))
        with patch.object(server, "_required", return_value="different-key-value"):
            self.assertIsNone(server._oauth_read_ticket(ticket, stage="login"))


if __name__ == "__main__":
    unittest.main()
