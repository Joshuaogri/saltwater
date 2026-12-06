import unittest
from uuid import uuid4

from runtime.bp11_contact_port import PostgresContactPort, PostgresContactPortError


class Cursor:
    def __init__(self, connection):
        self.connection = connection
        self.row = None
        self.rows = []
        self.description = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.connection.calls.append((sql, params))
        if "sw_comms.record_callback_attempt" in sql:
            self.row = (9, params[3], False)
        elif "sw_comms.read_contact_queue" in sql:
            self.description = [("contact_id",), ("current_state",)]
            self.rows = [(uuid4(), "queued")]
        elif "sw_comms.read_contact(" in sql:
            self.description = [("contact_id",), ("current_state",)]
            self.row = (params[0], "received")
        elif "sw_comms.create_contact" in sql:
            self.row = (uuid4(), "received", False)
        elif "sw_comms.transition_contact" in sql:
            self.row = (params[0], params[3], 7, False)
        elif "sw_comms.correct_contact_location" in sql:
            self.row = (params[0], True, 8, False)
        else:
            raise AssertionError("unexpected SQL")

    def fetchone(self):
        return self.row

    def fetchall(self):
        return self.rows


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


class BP11ContactPortTests(unittest.TestCase):
    def setUp(self):
        self.connection = Connection()
        self.port = PostgresContactPort(lambda: self.connection)

    def test_create_contact_calls_controlled_sql_function(self):
        result = self.port.create_contact(
            channel="emergency_telephone", source_ref="gateway:1",
            received_tick=10, idempotency_key="contact:1",
            actor_ref="officer-person:42", caller_ref=None,
            caller_claim="caller", anonymous=True, callback_ref=None,
            raw_location="north gate", location_confidence="approximate",
            canonical_location_ref=None, body_text="help", language_code=None,
            accessibility_need=None, test_contact=False,
            command_fingerprint="a" * 64,
        )
        sql, params = self.connection.calls[0]
        self.assertIn("sw_comms.create_contact", sql)
        self.assertEqual(len(params), 17)
        self.assertEqual(result["state"], "received")
        self.assertEqual(self.connection.committed, 1)

    def test_transition_maps_event_to_resulting_state(self):
        contact_id = uuid4()
        result = self.port.transition_contact(
            contact_id, event_type="ContactAnswered",
            expected_state="queued", actor_ref="officer-person:42",
            effective_tick=11, reason="operator answered",
            idempotency_key="answer:1", attributes={"console_ref":"console:1"},
        )
        sql, params = self.connection.calls[0]
        self.assertIn("sw_comms.transition_contact", sql)
        self.assertEqual(params[3], "answered")
        self.assertEqual(result["state"], "answered")

    def test_unknown_event_type_is_rejected(self):
        with self.assertRaises(PostgresContactPortError):
            self.port.transition_contact(
                uuid4(), event_type="UnknownEvent", expected_state="received",
                actor_ref="officer-person:42", effective_tick=11,
                reason="test", idempotency_key="event:1",
            )
        self.assertEqual(self.connection.calls, [])

    def test_location_correction_calls_controlled_function(self):
        contact_id = uuid4()
        result = self.port.correct_contact_location(
            contact_id, actor_ref="officer-person:42",
            raw_location="north gate", confidence="supported_candidate",
            canonical_location_ref="bp02:access:4", reason="caller clarified",
            effective_tick=12, idempotency_key="location:1",
        )
        self.assertIn("sw_comms.correct_contact_location", self.connection.calls[0][0])
        self.assertEqual(result["contact_id"], contact_id)
        self.assertTrue(result["versioned"])

    def test_database_error_rolls_back_and_closes_connection(self):
        class BrokenCursor(Cursor):
            def execute(self, sql, params):
                raise RuntimeError("database unavailable")
        class BrokenConnection(Connection):
            def cursor(self):
                return BrokenCursor(self)
        broken = BrokenConnection()
        port = PostgresContactPort(lambda: broken)
        with self.assertRaises(RuntimeError):
            port.create_contact(
                channel="emergency_telephone", source_ref="gateway:1",
                received_tick=10, idempotency_key="contact:1",
                actor_ref="officer-person:42", caller_ref=None,
                caller_claim=None, anonymous=True, callback_ref=None,
                raw_location=None, location_confidence="unresolved",
                canonical_location_ref=None, body_text=None, language_code=None,
                accessibility_need=None, test_contact=False,
                command_fingerprint="a" * 64,
            )
        self.assertEqual(broken.rolled_back, 1)
        self.assertEqual(broken.closed, 1)


    def test_read_contact_uses_audited_read_function(self):
        contact_id = uuid4()
        result = self.port.read_contact(
            contact_id, actor_ref="officer-person:42",
            purpose="police_workflow", effective_tick=13,
            idempotency_key="read:1",
        )
        self.assertIn("sw_comms.read_contact(", self.connection.calls[0][0])
        self.assertEqual(result["contact_id"], contact_id)

    def test_list_queue_uses_bounded_audited_read_function(self):
        result = self.port.list_contact_queue(
            actor_ref="officer-person:42", purpose="police_workflow",
            effective_tick=13, idempotency_key="queue:read:1", limit=25,
        )
        self.assertIn("sw_comms.read_contact_queue", self.connection.calls[0][0])
        self.assertEqual(result[0]["current_state"], "queued")


    def test_callback_attempt_uses_controlled_postgres_function(self):
        contact_id = uuid4()
        result = self.port.record_callback_attempt(
            contact_id, callback_ref="callback:1", actor_ref="officer-person:42",
            outcome="no_answer", source_ref="gateway:1", effective_tick=14,
            reason="no answer", idempotency_key="callback:1",
        )
        self.assertIn("sw_comms.record_callback_attempt", self.connection.calls[0][0])
        self.assertEqual(result["outcome"], "no_answer")


if __name__ == "__main__":
    unittest.main()
