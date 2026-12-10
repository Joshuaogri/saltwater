"""BP05 Chief-term lifecycle BP35 bridge tests."""
import unittest
from uuid import uuid4

from runtime.bp05_chief_term_lifecycle_handler import (
    BP05ChiefTermLifecycleReconciler,
    bp05_chief_term_lifecycle_handler_spec,
)
from runtime.event_engine import EventWork


class Reader:
    def __init__(self, record):
        self.record = record
        self.calls = []

    def get_lifecycle_event(self, source_event_id):
        self.calls.append(source_event_id)
        return self.record


def make_work(**changes):
    values = {
        "event_id": 801,
        "event_code": "CHIEF_TERM_LIFECYCLE_RECORDED",
        "owner_domain": "police",
        "handler_key": "bp05:chief:term:lifecycle",
        "handler_version": 1,
        "schema_version": 1,
        "due_tick": 50,
        "priority": 0,
        "attempt_count": 1,
        "claim_token": uuid4(),
        "idempotency_key": "bp05:chief-term:work:601",
        "actor_ref": "SWPS:BP05:CHIEF-TERM-SCHEDULER",
        "source_division": "bp05",
        "source_ref": "chief-term-event:701",
        "causation_event_id": 601,
        "correlation_id": None,
        "visibility_class": "internal",
        "prerequisite_event_ids": (),
        "max_attempts": 5,
    }
    values.update(changes)
    return EventWork(**values)


def make_record():
    return {
        "chief_term_event_id": 701,
        "term_id": "11111111-1111-4111-8111-111111111111",
        "event_kind": "renewal_offered",
        "effective_tick": 50,
        "actor_ref": "SWPS:BP05:CHIEF-TERM-SCHEDULER",
        "source_event_id": 601,
        "source_ref": "bp05:chief-term-renewal-offer:term:50",
        "reason": "The five-year Chief term reached its final tick.",
        "event_id": 601,
        "event_code": "CHIEF_TERM_LIFECYCLE_RECORDED",
        "event_tick": 50,
        "subject_kind": "personnel",
        "event_source_ref": "bp05:chief-term-renewal-offer:term:50",
        "attributes": {
            "term_id": "11111111-1111-4111-8111-111111111111",
            "event_kind": "renewal_offered",
            "actor_ref": "SWPS:BP05:CHIEF-TERM-SCHEDULER",
            "reason": "The five-year Chief term reached its final tick.",
        },
    }


class BP05ChiefTermLifecycleHandlerTests(unittest.TestCase):
    def test_valid_lifecycle_event_is_reconciled(self):
        reader = Reader(make_record())
        receipt = BP05ChiefTermLifecycleReconciler(reader).handle(make_work(), 50)
        self.assertTrue(receipt.success)
        self.assertEqual(
            receipt.outcome_ref,
            "bp05:chief-term:11111111-1111-4111-8111-111111111111:701",
        )
        self.assertEqual(reader.calls, [601])

    def test_wrong_event_contract_fails_closed_without_read(self):
        reader = Reader(make_record())
        receipt = BP05ChiefTermLifecycleReconciler(reader).handle(
            make_work(event_code="CASE_OWNER_ASSIGNED"), 50
        )
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "chief_term_lifecycle_contract_invalid")
        self.assertEqual(reader.calls, [])

    def test_wrong_causation_key_fails_closed(self):
        reader = Reader(make_record())
        receipt = BP05ChiefTermLifecycleReconciler(reader).handle(
            make_work(causation_event_id=999), 50
        )
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "chief_term_lifecycle_causation_invalid")
        self.assertEqual(reader.calls, [])

    def test_source_event_attribute_mismatch_fails_closed(self):
        record = make_record()
        record["attributes"]["event_kind"] = "renewal_accepted"
        receipt = BP05ChiefTermLifecycleReconciler(Reader(record)).handle(make_work(), 50)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "chief_term_lifecycle_provenance_mismatch")

    def test_missing_canonical_history_is_not_accepted(self):
        receipt = BP05ChiefTermLifecycleReconciler(Reader(None)).handle(make_work(), 50)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "chief_term_lifecycle_record_not_found")

    def test_wrong_history_row_reference_fails_provenance_check(self):
        receipt = BP05ChiefTermLifecycleReconciler(Reader(make_record())).handle(
            make_work(source_ref="chief-term-event:702"), 50
        )
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "chief_term_lifecycle_provenance_mismatch")

    def test_handler_spec_is_scoped_to_bp05_event(self):
        spec = bp05_chief_term_lifecycle_handler_spec(Reader(make_record()))
        self.assertEqual(spec.owner_domain, "police")
        self.assertEqual(spec.event_codes, frozenset({"CHIEF_TERM_LIFECYCLE_RECORDED"}))
        self.assertEqual(spec.permission_action, "reconcile_chief_term_lifecycle")


if __name__ == "__main__":
    unittest.main()
