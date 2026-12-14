from __future__ import annotations

import unittest
from uuid import uuid4

from runtime.bp11_readiness_adapters import PostgresBP11Readiness


class _Cursor:
    def __init__(self, row):
        self.row = row
        self.sql = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.sql, self.params = sql, params

    def fetchone(self):
        return self.row


class _Connection:
    def __init__(self, row):
        self.cursor_instance = _Cursor(row)
        self.closed = False

    def cursor(self):
        return self.cursor_instance

    def close(self):
        self.closed = True


class BP11ReadinessAdapterTests(unittest.TestCase):
    def provider(self, row):
        self.connection = _Connection(row)
        return PostgresBP11Readiness(lambda: self.connection)

    def test_bp08_action_delegates_to_tick_bound_roster_gate(self):
        provider = self.provider((True,))
        self.assertTrue(provider.assert_action_available(
            "officer-person:42", action_code="contact.answer", effective_tick=17
        ))
        self.assertIn("bp11_operator_action_ready", self.connection.cursor_instance.sql)
        self.assertEqual(self.connection.cursor_instance.params, (42, 17, "contact.answer"))
        self.assertTrue(self.connection.closed)

    def test_bp09_console_and_channel_use_distinct_readiness_gates(self):
        provider = self.provider((True,))
        self.assertTrue(provider.assert_console_available(
            "console:central-01", actor_ref="officer-person:42", effective_tick=17
        ))
        self.assertIn("bp11_console_ready", self.connection.cursor_instance.sql)
        provider = self.provider((True,))
        self.assertTrue(provider.assert_channel_ready(
            "radio:dispatch", actor_ref="officer-person:42", effective_tick=17
        ))
        self.assertIn("bp11_channel_ready", self.connection.cursor_instance.sql)

    def test_bp09_fallback_requires_primary_and_live_fallback_console(self):
        provider = self.provider((True,))
        self.assertTrue(provider.assert_fallback_console_available(
            "console:primary", actor_ref="officer-person:42", effective_tick=17
        ))
        self.assertIn("bp11_fallback_console_ready", self.connection.cursor_instance.sql)
        self.assertEqual(self.connection.cursor_instance.params, ("console:primary", 17))

    def test_bp09_fallback_mapping_requires_exact_alternate_console(self):
        provider = self.provider((True,))
        self.assertTrue(provider.assert_fallback_console_mapping_ready(
            "console:primary", "console:alternate",
            actor_ref="officer-person:42", effective_tick=18,
        ))
        self.assertIn("bp11_fallback_console_mapping_ready", self.connection.cursor_instance.sql)
        self.assertEqual(
            self.connection.cursor_instance.params,
            ("console:primary", "console:alternate", 18),
        )

    def test_bp04_service_and_recipient_are_checked_independently(self):
        provider = self.provider((True,))
        self.assertTrue(provider.assert_service_available(
            "agency:fire-rescue", actor_ref="officer-person:42", effective_tick=17
        ))
        self.assertIn("bp11_interagency_service_available", self.connection.cursor_instance.sql)
        provider = self.provider((True,))
        self.assertTrue(provider.assert_recipient_configured(
            "service:fire-rescue", actor_ref="officer-person:42", effective_tick=17
        ))
        self.assertIn("bp11_channel_recipient_configured", self.connection.cursor_instance.sql)

    def test_bp10_bp12_signoff_checks_session_and_handover_gate(self):
        session_id = uuid4()
        provider = self.provider((True,))
        self.assertTrue(provider.assert_operator_can_sign_off(
            "officer-person:42", session_id=session_id, effective_tick=17
        ))
        self.assertIn("bp11_operator_can_sign_off", self.connection.cursor_instance.sql)
        self.assertEqual(self.connection.cursor_instance.params, (42, session_id, 17))

    def test_false_readiness_fails_closed(self):
        provider = self.provider((False,))
        with self.assertRaises(PermissionError):
            provider.assert_service_available(
                "agency:unknown", actor_ref="officer-person:42", effective_tick=17
            )

    def test_missing_readiness_schema_fails_closed(self):
        class BrokenCursor(_Cursor):
            def execute(self, sql, params):
                raise RuntimeError("database function is not installed")

        class BrokenConnection(_Connection):
            def __init__(self):
                self.cursor_instance = BrokenCursor(None)
                self.closed = False

        provider = PostgresBP11Readiness(BrokenConnection)
        with self.assertRaisesRegex(PermissionError, "readiness source is unavailable"):
            provider.assert_service_available(
                "agency:unregistered", actor_ref="officer-person:42", effective_tick=17
            )

    def test_invalid_actor_and_tick_are_rejected_before_database_access(self):
        provider = self.provider((True,))
        with self.assertRaises(PermissionError):
            provider.assert_action_available(
                "npc-director:service", action_code="contact.answer", effective_tick=17
            )
        with self.assertRaises(ValueError):
            provider.assert_action_available(
                "officer-person:42", action_code="contact.answer", effective_tick=-1
            )


if __name__ == "__main__":
    unittest.main()
