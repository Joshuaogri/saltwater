import unittest
from uuid import uuid4

from runtime.bp11_message_port import PostgresMessagePort, PostgresMessagePortError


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
        if "sw_comms.send_message" in sql:
            self.row = (uuid4(), "sent", False)
        elif "sw_comms.record_message_delivery" in sql:
            self.row = (params[0], params[2], 7, False)
        elif "sw_comms.acknowledge_message" in sql:
            self.row = (params[0], "acknowledged", 8, False)
        elif "sw_comms.relay_message" in sql:
            self.row = (uuid4(), params[0], "sent", False)
        elif "sw_comms.create_interagency_request" in sql:
            self.row = (uuid4(), "requested", None, False)
        elif "sw_comms.transition_interagency_request" in sql:
            self.row = (params[0], "accepted", True, False)
        elif "sw_comms.record_service_outage" in sql:
            self.row = (uuid4(), "open", False)
        elif "sw_comms.record_service_recovery_provisional" in sql:
            self.row = (params[0], "open", False)
        elif "sw_comms.confirm_service_recovery" in sql:
            self.row = (params[0], "recovered", False)
        else:
            raise AssertionError("unexpected SQL")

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


class BP11MessagePortTests(unittest.TestCase):
    def setUp(self):
        self.connection = Connection()
        self.port = PostgresMessagePort(lambda: self.connection)

    def test_send_message_calls_controlled_writer(self):
        result = self.port.send_message(
            channel_ref="radio:1", sender_ref="unit:1",
            recipient_refs=["dispatch:1"], body_text="Status",
            priority=2, access_class="operational", effective_tick=10,
            idempotency_key="message:1", actor_ref="officer-person:42",
        )
        sql, params = self.connection.calls[0]
        self.assertIn("sw_comms.send_message", sql)
        self.assertEqual(len(params), 9)
        self.assertEqual(result["delivery_state"], "sent")

    def test_delivery_receipt_maps_recipient_and_source(self):
        message_id = uuid4()
        result = self.port.record_message_delivery(
            message_id, recipient_ref="dispatch:1", delivery_state="received",
            effective_tick=11, source_ref="radio-gateway:1",
            idempotency_key="delivery:1", actor_ref="officer-person:42",
        )
        self.assertIn("sw_comms.record_message_delivery", self.connection.calls[0][0])
        self.assertEqual(result["delivery_state"], "received")

    def test_acknowledgement_maps_distinct_command(self):
        result = self.port.acknowledge_message(
            uuid4(), recipient_ref="dispatch:1", effective_tick=12,
            acknowledgement_text="Received", idempotency_key="ack:1",
            actor_ref="officer-person:42",
        )
        self.assertIn("sw_comms.acknowledge_message", self.connection.calls[0][0])
        self.assertEqual(result["state"], "acknowledged")

    def test_relay_preserves_parent_identity(self):
        parent_id = uuid4()
        result = self.port.relay_message(
            parent_id, relay_actor_ref="unit:2", channel_ref="radio:backup",
            recipient_refs=["dispatch:1"], effective_tick=13,
            idempotency_key="relay:1", actor_ref="officer-person:42",
        )
        self.assertIn("sw_comms.relay_message", self.connection.calls[0][0])
        self.assertEqual(result["parent_message_id"], parent_id)

    def test_interagency_request_json_encodes_disclosure_references(self):
        result = self.port.create_interagency_request(
            requester_ref="dispatcher:1", service_ref="medical:1",
            request_text="Request assistance", location_ref=None, priority=1,
            disclosed_refs=["hazard:1"], effective_tick=14,
            idempotency_key="agency:1", actor_ref="officer-person:42",
        )
        self.assertIn("sw_comms.create_interagency_request", self.connection.calls[0][0])
        self.assertEqual(self.connection.calls[0][1][5], '["hazard:1"]')
        self.assertIsNone(result["eta"])

    def test_interagency_transition_maps_acknowledgement(self):
        request_id = uuid4()
        result = self.port.transition_interagency_request(
            request_id, expected_state="requested",
            event_type="InteragencyRequestAcknowledged", recipient_ref="medical:1",
            effective_tick=15, response_text="Accepted",
            idempotency_key="agency-ack:1", actor_ref="officer-person:42",
        )
        self.assertIn("sw_comms.transition_interagency_request", self.connection.calls[0][0])
        self.assertTrue(result["responsibility_transfers"])

    def test_provisional_recovery_uses_separate_non_final_function(self):
        outage_id = uuid4()
        result = self.port.record_recovery_provisional(
            outage_id, actor_ref="officer-person:42",
            source_ref="monitor:provisional:1",
            reason="initial service probe suggests restoration",
            effective_tick=17, idempotency_key="outage:provisional:1",
        )
        self.assertIn(
            "sw_comms.record_service_recovery_provisional",
            self.connection.calls[0][0],
        )
        self.assertEqual(result["state"], "open")

    def test_outage_and_recovery_use_separate_functions(self):
        self.port.record_outage(
            service_code="radio", affected_scope="north",
            source_ref="monitor:1", impact_text="Unavailable",
            effective_tick=16, idempotency_key="outage:1",
            actor_ref="officer-person:42",
        )
        outage_id = uuid4()
        result = self.port.recover_outage(
            outage_id, confirmer_ref="supervisor:1",
            confirmation_source_ref="radio-check:passed",
            effective_tick=17, idempotency_key="recovery:1",
            actor_ref="officer-person:42",
        )
        self.assertIn("sw_comms.record_service_outage", self.connection.calls[0][0])
        self.assertIn("sw_comms.confirm_service_recovery", self.connection.calls[1][0])
        self.assertEqual(result["state"], "recovered")

    def test_database_failure_rolls_back_and_closes(self):
        class BrokenCursor(Cursor):
            def execute(self, sql, params):
                raise RuntimeError("database unavailable")
        class BrokenConnection(Connection):
            def cursor(self):
                return BrokenCursor(self)
        broken = BrokenConnection()
        port = PostgresMessagePort(lambda: broken)
        with self.assertRaises(RuntimeError):
            port.send_message(
                channel_ref="radio:1", sender_ref="unit:1",
                recipient_refs=["dispatch:1"], body_text="Status",
                priority=2, access_class="operational", effective_tick=10,
                idempotency_key="message:2", actor_ref="officer-person:42",
            )
        self.assertEqual(broken.rolled_back, 1)
        self.assertEqual(broken.closed, 1)


if __name__ == "__main__":
    unittest.main()
