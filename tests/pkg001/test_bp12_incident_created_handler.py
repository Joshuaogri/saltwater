import unittest
from types import SimpleNamespace

from runtime.bp12_incident_created_handler import (
    BP12IncidentCreatedReconciler, PostgresIncidentCreatedReader,
    bp12_incident_created_handler_spec,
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


class ClassificationService:
    def __init__(self, existing=None):
        self.existing = existing
        self.writes = []
        self.lookups = []

    def get_decision(self, decision_ref):
        self.lookups.append(decision_ref)
        return self.existing

    def record_npc_decision(self, **kwargs):
        self.writes.append(kwargs)
        return {"decision_ref": kwargs["decision_ref"]}


class BP12IncidentCreatedHandlerTests(unittest.TestCase):
    def test_postgres_reader_returns_bp12_category_and_created_tick_for_bp13(self):
        from unittest.mock import MagicMock
        connection = MagicMock()
        connection.__enter__.return_value = connection
        cursor = MagicMock()
        cursor.__enter__.return_value = cursor
        cursor.fetchone.return_value = (71, 91, "SWI-0000071", "THEFT", 3)
        connection.cursor.return_value = cursor
        record = PostgresIncidentCreatedReader(lambda: connection).get_created_event(71)
        self.assertEqual(record["category_code"], "THEFT")
        self.assertEqual(record["created_tick"], 3)
        self.assertIn("category_code, created_tick", cursor.execute.call_args.args[0])
        self.assertIn("sw_crime.bp13_incident_classification_source", cursor.execute.call_args.args[0])
        connection.close.assert_called_once()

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

    def test_bp13_npc_classification_uses_only_explicit_bp12_category_code(self):
        reader = Reader({
            "incident_id": 71, "created_event_id": 91,
            "incident_ref": "SWI-0000071", "category_code": "THEFT",
            "created_tick": 3,
        })
        classifier = ClassificationService()
        receipt = BP12IncidentCreatedReconciler(reader, classifier).handle(work(), 4)
        self.assertTrue(receipt.success)
        self.assertEqual(len(classifier.writes), 1)
        decision = classifier.writes[0]
        self.assertEqual(decision["actor_ref"], "npc-director:main")
        self.assertEqual(decision["category_code"], "THEFT")
        self.assertEqual(decision["source_ref"], "incident:71")
        self.assertEqual(decision["effective_tick"], 3)
        self.assertEqual(decision["status"], "PROVISIONAL")

    def test_bp13_npc_classification_keeps_unknown_bp12_category_unclassified(self):
        reader = Reader({
            "incident_id": 71, "created_event_id": 91,
            "incident_ref": "SWI-0000071", "category_code": "made_up",
            "created_tick": 3,
        })
        classifier = ClassificationService()
        receipt = BP12IncidentCreatedReconciler(reader, classifier).handle(work(), 4)
        self.assertTrue(receipt.success)
        self.assertIsNone(classifier.writes[0]["category_code"])
        self.assertIn("unclassified", classifier.writes[0]["reason"])

    def test_bp13_incident_classification_is_idempotent_on_event_retry(self):
        existing = {
            "source_type": "incident", "source_ref": "incident:71",
            "incident_id": 71, "category_code": "THEFT", "family_code": None,
            "status": "PROVISIONAL", "actor_ref": "npc-director:main",
            "effective_tick": 3,
        }
        reader = Reader({
            "incident_id": 71, "created_event_id": 91,
            "incident_ref": "SWI-0000071", "category_code": "THEFT",
            "created_tick": 3,
        })
        classifier = ClassificationService(existing)
        receipt = BP12IncidentCreatedReconciler(reader, classifier).handle(work(), 4)
        self.assertTrue(receipt.success)
        self.assertEqual(classifier.lookups, ["BP13-INCIDENT-71-INITIAL"])
        self.assertEqual(classifier.writes, [])

    def test_registered_spec_is_scoped_to_bp12_incident_created(self):
        spec = bp12_incident_created_handler_spec(Reader(None))
        self.assertEqual(spec.owner_domain, "police")
        self.assertEqual(spec.handler_key, "bp12:incident:created")
        self.assertEqual(spec.event_codes, frozenset({"INCIDENT_CREATED"}))


if __name__ == "__main__":
    unittest.main()
