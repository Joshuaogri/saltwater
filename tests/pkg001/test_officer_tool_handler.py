"""PKG-009 officer ChatGPT tool handler contract tests."""
import json
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import Mock

from runtime.officer_host_adapter import OfficerHostCommandResponse
from runtime.officer_tool_handler import handle_officer_command
from runtime.player_host_adapter import TrustedHostContext


class OfficerToolHandlerTests(unittest.TestCase):
    def setUp(self):
        self.context = TrustedHostContext(
            "opaque-officer-host", datetime.now(timezone.utc) + timedelta(minutes=5)
        )
        self.adapter = Mock()
        self.adapter.execute.return_value = OfficerHostCommandResponse(True, "SALTWATER DISPATCH")

    def call_handler(self, args, context=None):
        return handle_officer_command(args, self.context if context is None else context, self.adapter)

    def test_decoded_and_json_arguments_delegate_once(self):
        for args in ({"command_text": "dispatch", "request_reference": "req-1"},
                     json.dumps({"command_text": "patrol review activity_id=00000000-0000-0000-0000-000000000001"})):
            result = self.call_handler(args)
            self.assertEqual(result, {"ok": True, "message": "SALTWATER DISPATCH"})
        self.assertEqual(self.adapter.execute.call_count, 2)

    def test_unknown_fields_malformed_json_and_invalid_shapes_fail_before_adapter(self):
        for args in ({"command_text": "dispatch", "credential": "forged"},
                     {"command_text": "dispatch", "principal_id": "forged"},
                     {}, '{"command_text":', "[]", [], None):
            result = self.call_handler(args)
            self.assertEqual(result, {"ok": False, "message": "Invalid command request."})
        self.adapter.execute.assert_not_called()

    def test_length_control_character_and_reference_limits(self):
        for args in ({"command_text": ""}, {"command_text": "x" * 2049},
                     {"command_text": "dispatch\ndispatch"},
                     {"command_text": "help", "request_reference": "x" * 129},
                     {"command_text": "help", "request_reference": 123}):
            self.assertFalse(self.call_handler(args)["ok"])
        self.adapter.execute.assert_not_called()
        self.assertTrue(self.call_handler({"command_text": "help", "request_reference": "x" * 128})["ok"])

    def test_missing_forged_and_expired_context_fail_before_adapter(self):
        expired = TrustedHostContext(
            "expired", datetime.now(timezone.utc) - timedelta(seconds=1)
        )
        for context in (None, {"host_session_ref": "forged"}, expired):
            self.assertEqual(
                handle_officer_command({"command_text": "dispatch"}, context, self.adapter),
                {"ok": False, "message": "Access denied."},
            )
        self.adapter.execute.assert_not_called()

    def test_malformed_adapter_responses_and_exceptions_are_generic(self):
        self.adapter.execute.return_value = {"ok": True, "message": "bad"}
        self.assertEqual(self.call_handler({"command_text": "help"}),
                         {"ok": False, "message": "Command unavailable."})
        self.adapter.execute.side_effect = RuntimeError("secret SQL stack")
        self.assertEqual(self.call_handler({"command_text": "help"}),
                         {"ok": False, "message": "Command unavailable."})


if __name__ == "__main__":
    unittest.main()
