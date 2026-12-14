import unittest
from uuid import uuid4

from runtime.bp05_organisation_command_handover_handler import (
    BP05OrganisationCommandHandoverReconciler,
    PostgresOrganisationCommandHandoverReader,
    bp05_organisation_command_handover_handler_spec,
)
from runtime.event_engine import EventWork, HandlerReceipt


class HandoverReader:
    def __init__(self, record):
        self.record = record
        self.calls = []

    def get_by_source_event(self, event_id):
        self.calls.append(event_id)
        return self.record


def work(**changes):
    values = dict(
        event_id=481, event_code="ORGANISATIONAL_COMMAND_HANDOVER_RECORDED",
        owner_domain="police",
        handler_key="sw_police.organisation_command_handover_effective",
        handler_version=1, schema_version=1, due_tick=25, priority=50,
        attempt_count=1, claim_token=uuid4(), idempotency_key="handover:481",
        actor_ref="personnel:outgoing", source_division="police_architecture",
        source_ref="bp05:handover:CMD-7", causation_event_id=None,
        correlation_id=None, visibility_class="command_confidential",
        prerequisite_event_ids=(), max_attempts=5,
    )
    values.update(changes)
    return EventWork(**values)


class BP05OrganisationCommandHandoverHandlerTests(unittest.TestCase):
    def test_reconciles_exact_immutable_handover_record(self):
        item = work()
        reader = HandoverReader({
            "handover_id": 12, "handover_ref": "HANDOVER-12",
            "effective_tick": 25, "source_ref": item.source_ref,
        })
        receipt = BP05OrganisationCommandHandoverReconciler(reader).handle(item, 25)
        self.assertEqual(receipt, HandlerReceipt(
            True, outcome_ref="bp05:command-handover:HANDOVER-12"
        ))
        self.assertEqual(reader.calls, [481])

    def test_missing_record_is_nonretryable_invariant_failure(self):
        receipt = BP05OrganisationCommandHandoverReconciler(
            HandoverReader(None)
        ).handle(work(), 25)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "command_handover_record_not_found")
        self.assertFalse(receipt.retryable)

    def test_due_tick_or_source_mismatch_is_rejected(self):
        item = work()
        for record in (
            {"handover_ref": "H1", "effective_tick": 26, "source_ref": item.source_ref},
            {"handover_ref": "H1", "effective_tick": 25, "source_ref": "other"},
        ):
            receipt = BP05OrganisationCommandHandoverReconciler(
                HandoverReader(record)
            ).handle(item, 25)
            self.assertFalse(receipt.success)
            self.assertFalse(receipt.retryable)

    def test_invalid_contract_does_not_read_database(self):
        reader = HandoverReader(None)
        receipt = BP05OrganisationCommandHandoverReconciler(reader).handle(
            work(source_division="bp08"), 25
        )
        self.assertEqual(receipt.error_code, "command_handover_contract_invalid")
        self.assertEqual(reader.calls, [])

    def test_handler_spec_matches_migration_contract(self):
        spec = bp05_organisation_command_handover_handler_spec(HandoverReader(None))
        self.assertEqual(
            spec.handler_key,
            "sw_police.organisation_command_handover_effective",
        )
        self.assertEqual(
            spec.event_codes,
            frozenset({"ORGANISATIONAL_COMMAND_HANDOVER_RECORDED"}),
        )

    def test_postgres_reader_uses_exact_source_event_id(self):
        class Cursor:
            def __init__(self):
                self.query = None
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params):
                self.query, self.params = query, params
            def fetchone(self):
                return (12, "HANDOVER-12", 25, "bp05:handover:CMD-7")
        class Connection:
            def __init__(self):
                self.cursor_value = Cursor()
                self.closed = False
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return self.cursor_value
            def close(self): self.closed = True
        connection = Connection()
        reader = PostgresOrganisationCommandHandoverReader(lambda: connection)
        record = reader.get_by_source_event(481)
        self.assertEqual(record["handover_ref"], "HANDOVER-12")
        self.assertEqual(connection.cursor_value.params, (481,))
        self.assertIn("WHERE source_event_id=%s", connection.cursor_value.query)
        self.assertTrue(connection.closed)


if __name__ == "__main__":
    unittest.main()
