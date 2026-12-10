from __future__ import annotations

import io
import json
import unittest
from datetime import datetime, timedelta, timezone

from runtime.player_host_adapter import TrustedHostContext, TrustedPlayerHostAdapter
from runtime.player_http import create_player_command_wsgi_app


class Provider:
    def resolve(self, context):
        return "opaque-game-session"


class Runtime:
    def __init__(self):
        self.commands = []

    def execute(self, credential, command_text):
        self.commands.append((credential, command_text))
        return type("Result", (), {"ok": True, "message": "Executed: " + command_text})()


class PlayerHttpTests(unittest.TestCase):
    def setUp(self):
        self.runtime = Runtime()
        self.adapter = TrustedPlayerHostAdapter(Provider(), self.runtime)
        self.context = TrustedHostContext("server-session", datetime.now(timezone.utc) + timedelta(minutes=5))
        self.app = create_player_command_wsgi_app(self.adapter, lambda environ, body: self.context)

    def request(self, payload, method="POST", path="/api/player/command", content_type="application/json"):
        raw = json.dumps(payload).encode()
        environ = {
            "REQUEST_METHOD": method, "PATH_INFO": path, "CONTENT_TYPE": content_type,
            "CONTENT_LENGTH": str(len(raw)), "wsgi.input": io.BytesIO(raw),
        }
        captured = {}
        def start_response(status, headers):
            captured["status"] = status
            captured["headers"] = dict(headers)
        body = b"".join(self.app(environ, start_response))
        return captured, json.loads(body)

    def test_valid_command_uses_existing_adapter(self):
        response, body = self.request({"command_text": "status"})
        self.assertEqual(response["status"], "200 OK")
        self.assertTrue(body["ok"])
        self.assertEqual(self.runtime.commands, [("opaque-game-session", "status")])

    def test_workspace_is_limited_to_known_ids(self):
        _, good = self.request({"command_text": "workspace operations"})
        _, bad = self.request({"command_text": "workspace invented"})
        self.assertTrue(good["ok"])
        self.assertFalse(bad["ok"])
        self.assertEqual(len(self.runtime.commands), 1)

    def test_existing_gameplay_commands_reach_the_runtime(self):
        _, body = self.request({"command_text": "dispatch"})
        self.assertTrue(body["ok"])
        self.assertEqual(self.runtime.commands, [("opaque-game-session", "dispatch")])

    def test_hidden_truth_and_unknown_commands_are_rejected(self):
        _, body = self.request({"command_text": "bingo"})
        self.assertFalse(body["ok"])
        self.assertEqual(self.runtime.commands, [])

    def test_browser_cannot_supply_identity_or_credentials(self):
        response, body = self.request({"command_text": "status", "player_id": "1"})
        self.assertEqual(response["status"], "400 Bad Request")
        self.assertFalse(body["ok"])
        self.assertEqual(self.runtime.commands, [])

    def test_non_post_and_wrong_path_are_rejected(self):
        response, _ = self.request({"command_text": "status"}, method="GET")
        self.assertEqual(response["status"], "404 Not Found")

    def test_missing_trusted_context_fails_closed(self):
        app = create_player_command_wsgi_app(self.adapter, lambda environ, body: None)
        self.app = app
        _, body = self.request({"command_text": "status"})
        self.assertFalse(body["ok"])
        self.assertEqual(self.runtime.commands, [])


if __name__ == "__main__":
    unittest.main()
