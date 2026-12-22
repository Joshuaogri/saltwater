"""BP15 case-owner assignment event verification tests."""
import unittest
from uuid import uuid4

from runtime.bp15_case_owner_assigned_handler import (
    BP15CaseOwnerAssignedReconciler,
    bp15_case_owner_assigned_handler_spec,
)
from runtime.event_engine import EventWork


class Reader:
    def __init__(self, record):
        self.record = record
        self.calls = []

    def get_assignment(self, case_id, idempotency_key, event_id):
        self.calls.append((case_id, idempotency_key, event_id))
        return self.record


def make_work(**changes):
    values = {
        "event_id": 700,
        "event_code": "CASE_OWNER_ASSIGNED",
        "owner_domain": "police",
        "handler_key": "bp15:case:owner:assigned",
        "handler_version": 1,
        "schema_version": 1,
        "due_tick": 12,
        "priority": 0,
        "attempt_count": 1,
        "claim_token": uuid4(),
        "idempotency_key": "bp15:case-owner:work:case:owner:1",
        "actor_ref": "player:one",
        "source_division": "bp15",
        "source_ref": "case:SW-CASE-15",
        "causation_event_id": 501,
        "correlation_id": None,
        "visibility_class": "internal",
        "prerequisite_event_ids": (),
        "max_attempts": 5,
    }
    values.update(changes)
    return EventWork(**values)


def make_record():
    return {
        "case_event_id": 91,
        "case_id": "SW-CASE-15",
        "prior_owner_ref": "npc-director:owner-1",
        "owner_ref": "npc-director:owner-2",
        "actor_ref": "player:one",
        "tick": 12,
        "reason": "Reallocate workload",
        "source_ref": "BP15:PLAYER-REQUEST",
        "idempotency_key": "case:owner:1",
        "event_id": 501,
        "event_code": "CASE_OWNER_ASSIGNED",
        "subject_kind": "case",
        "subject_ref": "SW-CASE-15",
        "event_source_ref": "BP15:PLAYER-REQUEST",
        "event_tick": 12,
        "attributes": {
            "case_event_id": 91,
            "prior_owner_ref": "npc-director:owner-1",
            "owner_ref": "npc-director:owner-2",
            "actor_ref": "player:one",
            "tick": 12,
            "reason": "Reallocate workload",
            "source_ref": "BP15:PLAYER-REQUEST",
            "idempotency_key": "case:owner:1",
        },
    }


class BP15CaseOwnerAssignedHandlerTests(unittest.TestCase):
    def test_valid_assignment_is_reconciled_against_case_history_and_source_event(self):
        reader = Reader(make_record())
        receipt = BP15CaseOwnerAssignedReconciler(reader).handle(make_work(), 12)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp15:case-owner:SW-CASE-15:91")
        self.assertEqual(reader.calls, [("SW-CASE-15", "case:owner:1", 501)])

    def test_mismatched_source_event_attributes_fail_closed(self):
        record = make_record()
        record["attributes"]["owner_ref"] = "npc-director:wrong-owner"
        receipt = BP15CaseOwnerAssignedReconciler(Reader(record)).handle(make_work(), 12)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "case_owner_assignment_provenance_mismatch")

    def test_invalid_event_contract_is_not_reconciled(self):
        reader = Reader(make_record())
        receipt = BP15CaseOwnerAssignedReconciler(reader).handle(
            make_work(event_code="INCIDENT_CREATED"), 12
        )
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "case_owner_assigned_contract_invalid")
        self.assertEqual(reader.calls, [])

    def test_handler_spec_registers_only_bp15_assignment_event(self):
        spec = bp15_case_owner_assigned_handler_spec(Reader(make_record()))
        self.assertEqual(spec.owner_domain, "police")
        self.assertEqual(spec.handler_key, "bp15:case:owner:assigned")
        self.assertEqual(spec.event_codes, frozenset({"CASE_OWNER_ASSIGNED"}))
        self.assertEqual(spec.permission_action, "reconcile_case_owner_assignment")


if __name__ == "__main__":
    unittest.main()
