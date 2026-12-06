import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp11_operator_console import (
    OperatorConsoleError, PostgresOperatorConsoleSessions,
)


class Authorization:
    def __init__(self, allowed=True):
        self.allowed = allowed
        self.calls = []

    def decide(self, credential, **payload):
        self.calls.append((credential, payload))
        return SimpleNamespace(allowed=self.allowed, active_person_id=42)


class Capacity:
    def __init__(self, console_ready=True, action_ready=True, signoff_ready=True):
        self.console_ready = console_ready
        self.action_ready = action_ready
        self.signoff_ready = signoff_ready
        self.console_calls = []
        self.action_calls = []
        self.signoff_calls = []

    def assert_console_available(self, console_ref, **payload):
        self.console_calls.append((console_ref, payload))
        return self.console_ready

    def assert_action_available(self, actor_ref, **payload):
        self.action_calls.append((actor_ref, payload))
        return self.action_ready

    def assert_operator_can_sign_off(self, actor_ref, **payload):
        self.signoff_calls.append((actor_ref, payload))
        return self.signoff_ready


class SessionPort:
    def __init__(self):
        self.opened = []
        self.closed = []

    def open_session(self, **payload):
        self.opened.append(payload)
        return {"session_id": uuid4(), "state": "open", "replayed": False}

    def close_session(self, session_id, **payload):
        self.closed.append((session_id, payload))
        return {"session_id": session_id, "state": "closed", "replayed": False}


class OperatorConsoleSessionTests(unittest.TestCase):
    def setUp(self):
        self.auth = Authorization()
        self.capacity = Capacity()
        self.port = SessionPort()
        self.service = PostgresOperatorConsoleSessions(
            self.auth, uuid4(), self.port, operator_capacity=self.capacity
        )

    def test_open_requires_real_bp09_console_and_operator_capacity(self):
        result = self.service.open_console(
            "trusted-session", console_ref="bp09-console:dispatch-1",
            role_code="dispatcher", reason="begin dispatch shift",
            effective_tick=10, idempotency_key="console-open:1",
        )
        self.assertEqual(result["state"], "open")
        self.assertEqual(self.capacity.console_calls[0][0], "bp09-console:dispatch-1")
        self.assertEqual(self.capacity.action_calls[0][1]["action_code"], "console.open:dispatcher")
        self.assertEqual(self.port.opened[0]["actor_ref"], "officer-person:42")

    def test_unconfigured_or_unavailable_console_fails_closed(self):
        self.capacity.console_ready = False
        with self.assertRaises(PermissionError):
            self.service.open_console(
                "trusted-session", console_ref="unknown-console",
                role_code="dispatcher", reason="attempt open",
                effective_tick=10, idempotency_key="console-open:2",
            )
        self.assertEqual(self.port.opened, [])

    def test_operator_capacity_blocks_session_before_database_write(self):
        self.capacity.action_ready = False
        with self.assertRaises(PermissionError):
            self.service.open_console(
                "trusted-session", console_ref="bp09-console:dispatch-1",
                role_code="combined_operator", reason="attempt combined duty",
                effective_tick=10, idempotency_key="console-open:3",
            )
        self.assertEqual(self.port.opened, [])

    def test_authorization_denial_prevents_console_open(self):
        self.auth.allowed = False
        with self.assertRaises(PermissionError):
            self.service.open_console(
                "untrusted", console_ref="bp09-console:dispatch-1",
                role_code="dispatcher", reason="attempt open",
                effective_tick=10, idempotency_key="console-open:4",
            )
        self.assertEqual(self.capacity.console_calls, [])
        self.assertEqual(self.port.opened, [])

    def test_sign_off_is_blocked_until_active_tasks_are_handed_over(self):
        self.capacity.signoff_ready = False
        with self.assertRaises(PermissionError):
            self.service.close_console(
                "trusted-session", uuid4(), reason="active dispatch still assigned",
                effective_tick=11, idempotency_key="console-close:blocked",
            )
        self.assertEqual(self.port.closed, [])

    def test_close_is_actor_bound_and_records_reason(self):
        session_id = uuid4()
        result = self.service.close_console(
            "trusted-session", session_id, reason="handover completed",
            effective_tick=11, idempotency_key="console-close:1",
        )
        self.assertEqual(result["state"], "closed")
        self.assertEqual(self.port.closed[0][0], session_id)
        self.assertEqual(self.port.closed[0][1]["actor_ref"], "officer-person:42")

    def test_unknown_operator_role_rejected(self):
        with self.assertRaises(ValueError):
            self.service.open_console(
                "trusted-session", console_ref="bp09-console:dispatch-1",
                role_code="chief", reason="invalid role",
                effective_tick=10, idempotency_key="console-open:5",
            )
        self.assertEqual(self.port.opened, [])


if __name__ == "__main__":
    unittest.main()
