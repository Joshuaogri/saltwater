import unittest
from types import SimpleNamespace

from runtime.bp12_incident_created_handler import (
    BP12IncidentCreatedReconciler, bp12_incident_created_handler_spec,
)


class Reader:
    def __init__(self, record):
        self.record = record
        self.calls = []

    def get_created_event(self, incident_id):
        self.calls.append(incident_id)
        return self.record


def work(**overrides):
    values = {
        "owner_domain": "police",
        "handler_key": "bp12:incident:created",
        "handler_version": 1,
        "schema_version": 1,
        "source_division": "bp12",
        "event_code": "INCIDENT_CREATED",
        "source_ref": "incident:71",
        "causation_event_id": 91,
    }
    values.update(overrides)
    return SimpleNamespace(**values)


class BP12IncidentCreatedHandlerTests(unittest.TestCase):
    def test_handler_reconciles_canonical_incident_and_causation(self):
        reader = Reader({
            "incident_id": 71,
            "created_event_id": 91,
            "incident_ref": "SWI-0000071",
        })
        receipt = BP12IncidentCreatedReconciler(reader).handle(work(), 4)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp12:incident:SWI-0000071")
        self.assertEqual(reader.calls, [71])

    def test_handler_rejects_missing_or_mismatched_canonical_incident(self):
        for record in (
            None,
            {"incident_id": 71, "created_event_id": 92, "incident_ref": "SWI-0000071"},
            {"incident_id": 72, "created_event_id": 91, "incident_ref": "SWI-0000072"},
        ):
            with self.subTest(record=record):
                receipt = BP12IncidentCreatedReconciler(Reader(record)).handle(work(), 4)
                self.assertFalse(receipt.success)

    def test_handler_rejects_untrusted_event_contract(self):
        receipt = BP12IncidentCreatedReconciler(
            Reader({"incident_id": 71, "created_event_id": 91, "incident_ref": "SWI-0000071"})
        ).handle(work(source_division="bp15"), 4)
        self.assertFalse(receipt.success)

    def test_registered_spec_is_scoped_to_bp12_incident_created(self):
        spec = bp12_incident_created_handler_spec(Reader(None))
        self.assertEqual(spec.owner_domain, "police")
        self.assertEqual(spec.handler_key, "bp12:incident:created")
        self.assertEqual(spec.event_codes, frozenset({"INCIDENT_CREATED"}))


if __name__ == "__main__":
    unittest.main()
