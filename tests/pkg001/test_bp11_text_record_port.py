import unittest
from uuid import uuid4

from runtime.bp11_text_record_port import PostgresTextRecordPort


class Cursor:
    def __init__(self, connection):
        self.connection = connection
        self.row = None
        self.description = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.connection.calls.append((sql, params))
        if "create_text_record" in sql:
            self.row = (uuid4(), 1, False)
        elif "correct_text_record" in sql:
            self.row = (params[0], 2, False)
        elif "read_text_record" in sql:
            self.description = [("text_record_id",), ("content_text",)]
            self.row = (params[0], "source text")
        elif "export_text_record" in sql:
            self.row = (params[0], True, 7)
        elif "get_text_retention_status" in sql:
            self.row = (params[0], "BP38/BP39", False, "awaiting_policy")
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


class BP11TextRecordPortTests(unittest.TestCase):
    def setUp(self):
        self.connection = Connection()
        self.port = PostgresTextRecordPort(lambda: self.connection)

    def test_create_text_record_calls_controlled_writer(self):
        result = self.port.create_text_record(
            source_ref="contact:1", source_type="public_contact",
            text_kind="caller_supplied_text", content_text="Need help",
            actor_ref="officer-person:42", effective_tick=10,
            idempotency_key="text:1", speaker_ref=None,
            speaker_claim="caller", speaker_confidence="claimed",
            language_code=None, access_class="operational",
        )
        self.assertIn("sw_comms.create_text_record", self.connection.calls[0][0])
        self.assertEqual(len(self.connection.calls[0][1]), 12)
        self.assertEqual(result["version"], 1)

    def test_correction_preserves_version_command(self):
        record_id = uuid4()
        result = self.port.correct_text_record(
            record_id, corrected_text="Corrected text",
            editor_ref="officer-person:42", reason="source correction",
            effective_tick=11, idempotency_key="text-correct:1",
        )
        self.assertIn("sw_comms.correct_text_record", self.connection.calls[0][0])
        self.assertEqual(result["version"], 2)

    def test_read_text_record_uses_audited_function(self):
        record_id = uuid4()
        result = self.port.read_text_record(
            record_id, actor_ref="officer-person:42",
            purpose="police_workflow", effective_tick=12,
            idempotency_key="text-read:1",
        )
        self.assertIn("sw_comms.read_text_record", self.connection.calls[0][0])
        self.assertEqual(result["content_text"], "source text")

    def test_export_requires_explicit_recipient_and_purpose(self):
        record_id = uuid4()
        result = self.port.export_text_record(
            record_id, purpose="case referral", recipient_ref="case:1",
            export_format="json", effective_tick=13,
            idempotency_key="text-export:1", actor_ref="officer-person:42",
        )
        self.assertIn("sw_comms.export_text_record", self.connection.calls[0][0])
        self.assertTrue(result["exported"])

    def test_retention_status_is_delegated_to_records_policy(self):
        record_id = uuid4()
        result = self.port.get_retention_status(
            record_id, actor_ref="officer-person:42",
            purpose="police_workflow", effective_tick=14,
            idempotency_key="text-retention:1",
        )
        self.assertIn("sw_comms.get_text_retention_status", self.connection.calls[0][0])
        self.assertEqual(result["policy_owner"], "BP38/BP39")
        self.assertFalse(result["automatic_expiry"])


if __name__ == "__main__":
    unittest.main()
