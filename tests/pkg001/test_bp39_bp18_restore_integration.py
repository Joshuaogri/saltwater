"""BP18 owner restore and BP42 hidden-truth gates against disposable PostgreSQL."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp18_suspects_offenders import create_role, persist_role_bp38, validate_bp18_checkpoint_records
from runtime.bp38_record_store import PostgresRecordStore
from runtime.bp42_game_access import validate_hidden_truth_restore_gate
from runtime.recovery import CheckpointSource, PostgresRecoveryStore


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP18BP39RestoreIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.connect = lambda: psycopg.connect(os.environ["DATABASE_URL"])
        self.store = PostgresRecordStore(self.connect)
        self.recovery = PostgresRecoveryStore(self.connect)
        self.prefix = uuid4().hex

    def create_bp18_record(self, suffix):
        role = create_role(
            role_id=f"role-{self.prefix}-{suffix}",
            person_ref=f"person-{self.prefix}-{suffix}",
            case_id=f"case-{self.prefix}-{suffix}",
            role="SUSPECT", basis="source-led allegation requiring investigation",
            source_refs=(f"source-{self.prefix}-{suffix}",),
            actor="npc-director:bp18-restore-test", tick=100 + len(suffix),
            event_id=f"bp18-event-{self.prefix}-{suffix}",
        )
        return persist_role_bp38(
            role, store=self.store, actor_ref="npc-director:bp18-restore-test",
            tick=100 + len(suffix), idempotency_key=f"bp18:restore:{self.prefix}:{suffix}",
        )

    def validate(self, checkpoint_id):
        return self.recovery.validate_checkpoint_with_domains(
            checkpoint_id,
            {"bp18_suspects_offenders": lambda report: validate_bp18_checkpoint_records(self.connect, report)},
            technical_gate_validators={
                "permission_hidden_truth": lambda report: validate_hidden_truth_restore_gate(),
            },
            validate_domain_record_manifest=True,
        )

    def test_checkpoint_captures_bp18_history_and_rejects_post_checkpoint_change(self):
        self.create_bp18_record("first")
        checkpoint_id = self.recovery.capture_checkpoint(CheckpointSource(
            "disposable-ci", "saltwater", "main", "saltwater_test",
            "test:bp18-restore", f"approval:bp18:{self.prefix}",
        ))
        report = self.validate(checkpoint_id)
        self.assertEqual(report["gates"]["domain_record_manifest"]["status"], "pass")
        self.assertEqual(report["gates"]["permission_hidden_truth"]["status"], "pass")
        self.assertEqual(report["domain_owner_gates"]["bp18_suspects_offenders"]["status"], "pass")
        self.assertTrue(report["domain_owner_gates"]["bp18_suspects_offenders"]["checkpoint_digest_matches"])

        self.create_bp18_record("second")
        stale = self.validate(checkpoint_id)
        self.assertEqual(stale["gates"]["domain_record_manifest"]["status"], "fail")
        self.assertEqual(stale["domain_owner_gates"]["bp18_suspects_offenders"]["status"], "fail")
        self.assertFalse(stale["valid"])


if __name__ == "__main__":
    unittest.main()
