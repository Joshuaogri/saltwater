import unittest
from uuid import uuid4

from runtime.bp11_cad_port import PostgresCadPort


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
        if "create_incident_from_contact" in sql:
            self.row = (params[0], 321, False)
        elif "link_contact_to_incident" in sql:
            self.row = (params[0], params[1], params[2], False)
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


class BP11CadPortTests(unittest.TestCase):
    def setUp(self):
        self.connection = Connection()
        self.port = PostgresCadPort(lambda: self.connection)

    def test_create_incident_calls_canonical_bp12_bridge(self):
        contact_id = uuid4()
        result = self.port.create_incident_from_contact(
            contact_id, actor_ref="officer-person:42", category_code="medical",
            priority=2, severity_code="moderate", operator_summary=None,
            reason="player authorised creation", effective_tick=10,
            idempotency_key="cad-create:1",
        )
        self.assertIn("sw_comms.create_incident_from_contact", self.connection.calls[0][0])
        self.assertEqual(self.connection.calls[0][1][3], 2)
        self.assertEqual(result["incident_id"], 321)

    def test_duplicate_link_calls_canonical_bp12_source_link(self):
        contact_id = uuid4()
        result = self.port.link_contact_to_incident(
            contact_id, 321, link_type="duplicate",
            actor_ref="officer-person:42", reason="duplicate candidate",
            effective_tick=11, idempotency_key="cad-link:1",
        )
        self.assertIn("sw_comms.link_contact_to_incident", self.connection.calls[0][0])
        self.assertEqual(result["link_type"], "duplicate")


if __name__ == "__main__":
    unittest.main()
