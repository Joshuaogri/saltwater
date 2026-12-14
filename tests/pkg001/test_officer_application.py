"""PostgreSQL-backed officer tool composition root contract tests."""
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import Mock, patch
from uuid import uuid4

from runtime.officer_application import create_postgres_officer_tool_application
from runtime.player_host_adapter import TrustedHostContext
from runtime.security import PrincipalKind, PrincipalStatus, SessionStatus


class Session:
    principal_id = uuid4()
    principal_kind = PrincipalKind.OFFICER
    principal_status = PrincipalStatus.ACTIVE
    session_status = SessionStatus.ACTIVE
    active_person_id = 41
    roles = frozenset({"officer"})
    issued_at = datetime.now(timezone.utc) - timedelta(minutes=1)
    expires_at = datetime.now(timezone.utc) + timedelta(minutes=10)


class Provider:
    def __init__(self):
        self.contexts = []

    def resolve(self, context):
        self.contexts.append(context)
        return "opaque-game-credential"


class OfficerApplicationTests(unittest.TestCase):
    def setUp(self):
        self.connect = Mock(name="connect")
        self.provider = Provider()
        self.context = TrustedHostContext(
            "trusted-host-session",
            datetime.now(timezone.utc) + timedelta(minutes=5),
        )

    def test_factory_wires_postgres_adapters_without_opening_connections(self):
        with patch("runtime.officer_application.PostgresSessionVerifier") as verifier_cls, \
             patch("runtime.officer_application.PostgresAuditSink") as audit_cls, \
             patch("runtime.officer_application.PostgresGrantProvider") as grants_cls, \
             patch("runtime.officer_application.PostgresOfficerSessionVerifier") as officer_verifier_cls:
            app = create_postgres_officer_tool_application(self.connect, self.provider)
        verifier_cls.assert_called_once_with(self.connect)
        audit_cls.assert_called_once_with(self.connect)
        grants_cls.assert_called_once_with(self.connect)
        officer_verifier_cls.assert_called_once_with(self.connect, verifier_cls.return_value)
        self.assertIs(app.authorization._verifier, officer_verifier_cls.return_value)
        self.assertIs(app.authorization._audit, audit_cls.return_value)
        self.assertIs(app.authorization._grants, grants_cls.return_value)
        self.connect.assert_not_called()

    def test_trusted_host_context_reaches_provider_and_help_uses_real_runtime(self):
        app = create_postgres_officer_tool_application(self.connect, self.provider)
        app.verifier.verify = Mock(return_value=Session())
        result = app.handle({"command_text": "help"}, self.context)
        self.assertTrue(result["ok"])
        self.assertIn("patrol arrive", result["message"])
        self.assertEqual(self.provider.contexts, [self.context])
        self.assertEqual(app.verifier.verify.call_args.args, ("opaque-game-credential",))
        self.connect.assert_not_called()

    def test_model_cannot_supply_identity_or_credential(self):
        app = create_postgres_officer_tool_application(self.connect, self.provider)
        result = app.handle(
            {"command_text": "dispatch", "credential": "forged"},
            self.context,
        )
        self.assertEqual(result, {"ok": False, "message": "Invalid command request."})
        self.assertEqual(self.provider.contexts, [])

    def test_invalid_factory_dependencies_are_rejected(self):
        with self.assertRaises(TypeError):
            create_postgres_officer_tool_application(None, self.provider)
        with self.assertRaises(TypeError):
            create_postgres_officer_tool_application(self.connect, object())
        with self.assertRaises(ValueError):
            create_postgres_officer_tool_application(
                self.connect, self.provider, policy_version=" "
            )


if __name__ == "__main__":
    unittest.main()
