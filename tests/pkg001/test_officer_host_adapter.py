"""PKG-008 trusted officer host adapter tests."""
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import Mock

from runtime.officer_host_adapter import (
    OfficerHostCommandRequest, OfficerHostCommandResponse, TrustedOfficerHostAdapter,
)
from runtime.player_host_adapter import TrustedHostContext


class Provider:
    def __init__(self, credential="officer-credential"):
        self.credential = credential
        self.contexts = []
    def resolve(self, context):
        self.contexts.append(context)
        return self.credential


class OfficerHostAdapterTests(unittest.TestCase):
    def setUp(self):
        self.context = TrustedHostContext(
            "opaque-officer-host", datetime.now(timezone.utc) + timedelta(minutes=5)
        )
        self.provider = Provider()
        self.runtime = Mock()
        self.runtime.execute.return_value = type(
            "Result", (), {"ok": True, "output": "Patrol activity recorded."}
        )()
        self.adapter = TrustedOfficerHostAdapter(self.provider, self.runtime)

    def test_resolves_host_credential_and_forwards_one_command(self):
        request = OfficerHostCommandRequest("dispatch", "req-1")
        result = self.adapter.execute(self.context, request)
        self.assertEqual(result, OfficerHostCommandResponse(True, "Patrol activity recorded."))
        self.assertEqual(self.provider.contexts, [self.context])
        self.runtime.execute.assert_called_once_with("officer-credential", "dispatch")

    def test_missing_forged_and_expired_contexts_fail_before_provider(self):
        expired = TrustedHostContext(
            "expired", datetime.now(timezone.utc) - timedelta(seconds=1)
        )
        for context in (None, {"host_session_ref": "forged"}, expired):
            result = self.adapter.execute(context, OfficerHostCommandRequest("help"))
            self.assertFalse(result.ok)
        self.assertEqual(self.provider.contexts, [])
        self.runtime.execute.assert_not_called()

    def test_invalid_request_and_credentials_fail_closed(self):
        with self.assertRaises(ValueError):
            OfficerHostCommandRequest("")
        with self.assertRaises(ValueError):
            OfficerHostCommandRequest("x" * 2049)
        with self.assertRaises(ValueError):
            OfficerHostCommandRequest("dispatch\ndispatch")
        adapter = TrustedOfficerHostAdapter(Provider(None), self.runtime)
        result = adapter.execute(self.context, OfficerHostCommandRequest("dispatch"))
        self.assertEqual(result, OfficerHostCommandResponse(False, "Access denied."))
        self.runtime.execute.assert_not_called()

    def test_credential_and_host_reference_are_never_returned(self):
        self.runtime.execute.return_value = type(
            "Result", (), {"ok": True, "output": "officer-credential"}
        )()
        result = self.adapter.execute(self.context, OfficerHostCommandRequest("help"))
        self.assertEqual(result, OfficerHostCommandResponse(False, "Command unavailable."))
        self.runtime.execute.return_value = type(
            "Result", (), {"ok": True, "output": "opaque-officer-host"}
        )()
        result = self.adapter.execute(self.context, OfficerHostCommandRequest("help"))
        self.assertEqual(result, OfficerHostCommandResponse(False, "Command unavailable."))

    def test_provider_and_runtime_exceptions_are_generic(self):
        self.provider.resolve = Mock(side_effect=RuntimeError("secret SQL credential"))
        result = self.adapter.execute(self.context, OfficerHostCommandRequest("dispatch"))
        self.assertEqual(result, OfficerHostCommandResponse(False, "Command unavailable."))
        self.provider.resolve = Provider().resolve
        self.runtime.execute.side_effect = RuntimeError("SQL credential stack")
        result = self.adapter.execute(self.context, OfficerHostCommandRequest("dispatch"))
        self.assertEqual(result, OfficerHostCommandResponse(False, "Command unavailable."))


if __name__ == "__main__":
    unittest.main()
