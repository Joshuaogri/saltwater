import unittest
from uuid import uuid4

from runtime.bp10_field_activity_handover_handler import (
    BP10FieldActivityHandoverReconciler,
    PostgresFieldActivityHandoverReader,
    bp10_field_activity_handover_handler_spec,
)
from runtime.event_engine import EventWork, HandlerReceipt


def work(**changes):
    values = dict(
        event_id=1901, event_code="FIELD_ACTIVITY_HANDED_OVER",
        owner_domain="police", handler_key="bp10:field-activity:handover",
        handler_version=1, schema_version=1, due_tick=25, priority=0,
        attempt_count=1, claim_token=uuid4(), idempotency_key="bp10:handover:1901",
        actor_ref="officer-person:101", source_division="bp10",
        source_ref="field-activity:handover:1", causation_event_id=None,
        correlation_id=uuid4(), visibility_class="police_operational",
        prerequisite_event_ids=(), max_attempts=5,
    )
    values.update(changes)
    return EventWork(**values)


class Reader:
    def __init__(self, record):
        self.record = record
        self.calls = []

    def get_by_source_event(self, event_id):
        self.calls.append(event_id)
        return self.record


class BP10FieldActivityHandoverHandlerTests(unittest.TestCase):
    def test_reconciles_exact_immutable_handover(self):
        item = work()
        record = {
            "handover_id": uuid4(), "field_activity_id": item.correlation_id,
            "effective_tick": item.due_tick, "source_ref": item.source_ref,
        }
        receipt = BP10FieldActivityHandoverReconciler(Reader(record)).handle(item, 25)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, f"bp10:field-activity-handover:{record['handover_id']}")

    def test_missing_record_is_nonretryable(self):
        receipt = BP10FieldActivityHandoverReconciler(Reader(None)).handle(work(), 25)
        self.assertEqual(receipt.error_code, "field_activity_handover_not_found")
        self.assertFalse(receipt.retryable)

    def test_mismatched_record_is_rejected(self):
        item = work()
        record = {
            "handover_id": uuid4(), "field_activity_id": uuid4(),
            "effective_tick": item.due_tick, "source_ref": item.source_ref,
        }
        receipt = BP10FieldActivityHandoverReconciler(Reader(record)).handle(item, 25)
        self.assertEqual(receipt.error_code, "field_activity_handover_mismatch")
        self.assertFalse(receipt.retryable)

    def test_invalid_contract_does_not_read_database(self):
        reader = Reader(None)
        receipt = BP10FieldActivityHandoverReconciler(reader).handle(
            work(source_division="bp11"), 25
        )
        self.assertEqual(receipt.error_code, "field_activity_handover_contract_invalid")
        self.assertEqual(reader.calls, [])

    def test_handler_spec_matches_bp10_event_contract(self):
        spec = bp10_field_activity_handover_handler_spec(Reader(None))
        self.assertEqual(spec.handler_key, "bp10:field-activity:handover")
        self.assertEqual(spec.event_codes, frozenset({"FIELD_ACTIVITY_HANDED_OVER"}))


if __name__ == "__main__":
    unittest.main()
