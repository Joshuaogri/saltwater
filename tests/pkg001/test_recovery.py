from __future__ import annotations

import unittest
from uuid import uuid4

from runtime.recovery import (
    CheckpointSource, ClaimReconciliation, PostgresRecoveryStore, RecoveryError,
)


class FakeCursor:
    def __init__(self, responses):
        self.responses = list(responses)
        self.calls = []
        self.current = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, sql, params=None):
        self.calls.append((sql, params))
        if sql.startswith("SET TRANSACTION ISOLATION LEVEL"):
            self.current = None
            return
        self.current = self.responses.pop(0) if self.responses else None

    def fetchone(self):
        return self.current


class FakeConnection:
    def __init__(self, responses=()):
        self.cursor_value = FakeCursor(responses)
        self.closed = False

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self.cursor_value

    def close(self):
        self.closed = True


class RecoveryContractTests(unittest.TestCase):
    def test_checkpoint_source_requires_explicit_provenance(self):
        CheckpointSource("test", "saltwater", "main", "disposable", "test:actor", "approval:1").validate()
        with self.assertRaises(RecoveryError):
            CheckpointSource("", "saltwater", "main", "disposable", "test:actor", "approval:1").validate()

    def test_committed_effect_requires_outcome_reference(self):
        decision = ClaimReconciliation(
            7, uuid4(), "effect_committed", "geography", "owner:reconcile:7",
            None, "test:actor", "approval:1", "verified_committed", "recovery:7",
        )
        with self.assertRaises(RecoveryError):
            decision.validate()

    def test_absent_or_indeterminate_cannot_claim_outcome(self):
        for state in ("effect_absent", "indeterminate"):
            decision = ClaimReconciliation(
                7, uuid4(), state, "geography", "owner:reconcile:7", "invented:outcome",
                "test:actor", "approval:1", "owner_confirmed", "recovery:7",
            )
            with self.assertRaises(RecoveryError):
                decision.validate()

    def test_valid_reconciliation_contract(self):
        ClaimReconciliation(
            7, uuid4(), "effect_committed", "geography", "owner:reconcile:7",
            "domain:outcome:7", "test:actor", "approval:1", "verified_committed", "recovery:7",
        ).validate()

    def test_checkpoint_capture_uses_repeatable_read_and_explicit_source(self):
        checkpoint_id = uuid4()
        conn = FakeConnection([(checkpoint_id,)])
        store = PostgresRecoveryStore(lambda: conn)
        result = store.capture_checkpoint(
            CheckpointSource("disposable", "saltwater", "main", "saltwater_test",
                             "test:actor", "approval:bp39-01")
        )
        self.assertEqual(result, checkpoint_id)
        self.assertEqual(conn.cursor_value.calls[0][0],
                         "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
        self.assertIn("capture_checkpoint_manifest", conn.cursor_value.calls[1][0])
        self.assertIn("capture_domain_record_manifest", conn.cursor_value.calls[2][0])
        self.assertTrue(conn.closed)

    def test_recovery_decision_calls_authoritative_database_function(self):
        conn = FakeConnection([("completed",)])
        store = PostgresRecoveryStore(lambda: conn)
        decision = ClaimReconciliation(
            7, uuid4(), "effect_committed", "geography", "owner:reconcile:7",
            "domain:outcome:7", "test:actor", "approval:bp39-01",
            "verified_committed", "recovery:7",
        )
        self.assertEqual(store.reconcile_claim(decision), "completed")
        self.assertIn("reconcile_event_claim", conn.cursor_value.calls[0][0])
        self.assertEqual(conn.cursor_value.calls[0][1][0], 7)
        self.assertTrue(conn.closed)

    def test_quarantine_resolution_requires_conclusive_owner_decision(self):
        conn = FakeConnection([("failed",)])
        store = PostgresRecoveryStore(lambda: conn)
        decision = ClaimReconciliation(
            9, uuid4(), "effect_absent", "geography", "owner:reconcile:9",
            None, "test:actor", "approval:bp39-01", "owner_confirmed_absent", "resolution:9",
        )
        self.assertEqual(store.resolve_quarantined_claim(decision), "failed")
        self.assertIn("resolve_quarantined_event_claim", conn.cursor_value.calls[0][0])

    def test_indeterminate_decision_cannot_clear_quarantine(self):
        store = PostgresRecoveryStore(lambda: self.fail("database must not be called"))
        decision = ClaimReconciliation(
            9, uuid4(), "indeterminate", "geography", "owner:reconcile:9",
            None, "test:actor", "approval:bp39-01", "still_unknown", "resolution:9",
        )
        with self.assertRaises(RecoveryError):
            store.resolve_quarantined_claim(decision)

    def test_checkpoint_validation_returns_separate_gates(self):
        expected = {"valid": False, "gates": {"schema_watermark": {"status": "pass"},
                                               "business_minimum": {"status": "not_executed"}}}
        conn = FakeConnection([(expected,)])
        result = PostgresRecoveryStore(lambda: conn).validate_checkpoint(uuid4())
        self.assertEqual(result["gates"]["schema_watermark"]["status"], "pass")
        self.assertEqual(result["gates"]["business_minimum"]["status"], "not_executed")
        self.assertEqual(conn.cursor_value.calls[0][0],
                         "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")

    def test_domain_record_manifest_validation_uses_repeatable_read(self):
        checkpoint_id = uuid4()
        conn = FakeConnection([({"status": "pass", "mismatched_record_groups": 0},)])
        result = PostgresRecoveryStore(lambda: conn).validate_domain_record_manifest(checkpoint_id)
        self.assertEqual(result["status"], "pass")
        self.assertEqual(conn.cursor_value.calls[0][0],
                         "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
        self.assertIn("validate_domain_record_manifest", conn.cursor_value.calls[1][0])

    def test_recovery_completion_requires_checkpoint_identity(self):
        checkpoint_id = uuid4()
        conn = FakeConnection([(True,)])
        store = PostgresRecoveryStore(lambda: conn)
        self.assertTrue(store.finish_claim_recovery(checkpoint_id))
        self.assertEqual(conn.cursor_value.calls[0][0],
                         "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
        self.assertIn("finish_event_claim_recovery(%s)", conn.cursor_value.calls[1][0])
        self.assertEqual(conn.cursor_value.calls[1][1], (checkpoint_id,))

    def test_invalid_event_identity_rejected_before_database_access(self):
        with self.assertRaises(RecoveryError):
            ClaimReconciliation(
                0, uuid4(), "effect_absent", "geography", "owner:response",
                None, "actor", "approval", "confirmed_absent", "key",
            ).validate()


    def test_checkpoint_domain_owner_gate_is_combined_without_hiding_technical_gates(self):
        checkpoint_id = uuid4()
        technical = {"valid": True, "gates": {"schema_watermark": {"status": "pass"}}}
        conn = FakeConnection([(technical,)])
        store = PostgresRecoveryStore(lambda: conn)
        result = store.validate_checkpoint_with_domains(
            checkpoint_id,
            {"bp36_social_context": lambda report: {
                "status": "pass", "record_count": 4,
                "saw_technical_gate": report["gates"]["schema_watermark"]["status"],
            }},
        )
        self.assertTrue(result["valid"])
        self.assertEqual(result["gates"]["schema_watermark"]["status"], "pass")
        self.assertEqual(result["domain_owner_gates"]["bp36_social_context"]["record_count"], 4)


    def test_checkpoint_technical_gate_can_be_resolved_only_by_explicit_validator(self):
        technical = {
            "valid": False,
            "gates": {
                "schema_watermark": {"status": "pass"},
                "permission_hidden_truth": {"status": "not_executed"},
            },
        }
        conn = FakeConnection([(technical,)])
        result = PostgresRecoveryStore(lambda: conn).validate_checkpoint_with_domains(
            uuid4(), {},
            technical_gate_validators={
                "permission_hidden_truth": lambda report: {
                    "status": "pass", "checks_total": 3,
                    "saw_schema_gate": report["gates"]["schema_watermark"]["status"],
                },
            },
        )
        self.assertTrue(result["valid"])
        self.assertEqual(result["gates"]["permission_hidden_truth"]["status"], "pass")

    def test_checkpoint_technical_gate_cannot_override_a_measured_failure(self):
        technical = {"valid": False, "gates": {"permission_hidden_truth": {"status": "fail"}}}
        with self.assertRaises(RecoveryError):
            PostgresRecoveryStore(lambda: FakeConnection([(technical,)])).validate_checkpoint_with_domains(
                uuid4(), {},
                technical_gate_validators={
                    "permission_hidden_truth": lambda report: {"status": "pass"},
                },
            )

    def test_checkpoint_domain_owner_failure_blocks_valid_restore(self):
        technical = {"valid": True, "gates": {"runtime_and_tick": {"status": "pass"}}}
        conn = FakeConnection([(technical,)])
        result = PostgresRecoveryStore(lambda: conn).validate_checkpoint_with_domains(
            uuid4(), {"bp36_social_context": lambda report: {"status": "fail", "reason": "bad history"}},
        )
        self.assertFalse(result["valid"])
        self.assertEqual(result["domain_owner_gates"]["bp36_social_context"]["status"], "fail")

    def test_checkpoint_domain_validator_exception_fails_closed(self):
        technical = {"valid": True, "gates": {"schema_watermark": {"status": "pass"}}}
        conn = FakeConnection([(technical,)])
        def unavailable(_report):
            raise RuntimeError("owner database unavailable")
        result = PostgresRecoveryStore(lambda: conn).validate_checkpoint_with_domains(
            uuid4(), {"bp36_social_context": unavailable},
        )
        self.assertFalse(result["valid"])
        self.assertEqual(result["domain_owner_gates"]["bp36_social_context"]["status"], "fail")


if __name__ == "__main__":
    unittest.main()
