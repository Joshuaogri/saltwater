import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp11_application import create_postgres_communications_console
from runtime.bp11_communications_console import CommunicationsConsoleError


class Authorization:
    def decide(self, credential, **kwargs):
        self.last_request = kwargs
        return SimpleNamespace(allowed=True, active_person_id=None)


class Cursor:
    def __init__(self, connection):
        self.connection = connection
        self.row = None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.connection.calls.append((sql, params))
        if "open_operator_console_session" in sql:
            self.row = (uuid4(), "open", False)
        elif "resume_operator_console_session" in sql:
            self.row = (uuid4(), "bp09-console:dispatch-1", "dispatcher", "open", False)
        elif "create_incident_from_contact" in sql:
            self.row = (params[0], 777, False)
        else:
            raise AssertionError("unexpected database command")

    def fetchone(self):
        return self.row


class Connection:
    def __init__(self):
        self.calls = []
        self.committed = 0
        self.rolled_back = 0
        self.closed = 0

    def cursor(self):
        return Cursor(self)

    def commit(self):
        self.committed += 1

    def rollback(self):
        self.rolled_back += 1

    def close(self):
        self.closed += 1


class ChannelReadiness:
    def assert_channel_ready(self, channel_ref, **kwargs):
        return True

    def assert_recipient_configured(self, recipient_ref, **kwargs):
        return True


class ServiceRegistry:
    def assert_service_available(self, service_ref, **kwargs):
        return True


class OperatorCapacity:
    def assert_action_available(self, actor_ref, **kwargs):
        return True

    def assert_console_available(self, console_ref, **kwargs):
        return True

    def assert_operator_can_sign_off(self, actor_ref, **kwargs):
        return True


class BP11ApplicationCompositionTests(unittest.TestCase):
    def test_composition_is_side_effect_free(self):
        calls = []
        def connect():
            calls.append("connect")
            return Connection()
        console = create_postgres_communications_console(
            "trusted-host-credential", Authorization(), uuid4(), connect,
            channel_readiness=ChannelReadiness(), service_registry=ServiceRegistry(),
            operator_capacity=OperatorCapacity(),
        )
        self.assertIsNotNone(console)
        self.assertTrue(callable(console.open_operator_console))
        self.assertTrue(callable(console.resume_operator_console))
        self.assertTrue(callable(console.close_operator_console))
        self.assertEqual(calls, [])

    def test_host_restart_can_resume_existing_operator_session(self):
        connection = Connection()
        console = create_postgres_communications_console(
            "trusted-host-credential", Authorization(), uuid4(),
            lambda: connection, channel_readiness=ChannelReadiness(),
            service_registry=ServiceRegistry(), operator_capacity=OperatorCapacity(),
        )
        result = console.resume_operator_console(
            console_ref="bp09-console:dispatch-1", role_code="dispatcher",
            reason="restore after host restart", effective_tick=10,
            idempotency_key="composition-resume:1", operator_person_id=42,
        )
        self.assertEqual(result["state"], "open")
        self.assertIsNotNone(console._active_session_id)
        self.assertIn("resume_operator_console_session", connection.calls[0][0])

    def test_player_command_reaches_canonical_cad_port(self):
        connection = Connection()
        console = create_postgres_communications_console(
            "trusted-host-credential", Authorization(), uuid4(),
            lambda: connection, channel_readiness=ChannelReadiness(),
            service_registry=ServiceRegistry(),
            operator_capacity=OperatorCapacity(),
        )
        console.open_operator_console(
            console_ref="bp09-console:dispatch-1", role_code="dispatcher",
            reason="begin dispatch shift", effective_tick=10,
            idempotency_key="composition-console:1", operator_person_id=42,
        )
        contact_id = uuid4()
        result = console.create_incident_from_contact(
            contact_id, category_code="medical", priority=2,
            severity_code="moderate", operator_summary=None,
            reason="player authorised conversion", effective_tick=10,
            idempotency_key="composition-cad:1",
        )
        self.assertEqual(result["incident_id"], 777)
        self.assertEqual(len(connection.calls), 2)
        self.assertIn("open_operator_console_session", connection.calls[0][0])
        self.assertIn("create_incident_from_contact", connection.calls[1][0])
        self.assertEqual(connection.committed, 2)
        self.assertEqual(connection.closed, 2)

    def test_player_cannot_override_host_credential(self):
        console = create_postgres_communications_console(
            "trusted-host-credential", Authorization(), uuid4(),
            lambda: Connection(), channel_readiness=ChannelReadiness(),
            service_registry=ServiceRegistry(),
            operator_capacity=OperatorCapacity(),
        )
        with self.assertRaises(CommunicationsConsoleError):
            console.receive_contact(credential="player-supplied")
        

if __name__ == "__main__":
    unittest.main()
