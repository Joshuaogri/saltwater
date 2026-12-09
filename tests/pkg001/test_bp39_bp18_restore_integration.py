"""BP18 owner restore and BP42 hidden-truth gates against disposable PostgreSQL."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp18_suspects_offenders import (\n    SuspectError, create_role, persist_role_bp38, validate_bp18_checkpoint_records,\n    bind_bp03_identity_from_postgres,\n)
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


    def test_bp03_identity_binding_reads_existing_person_without_materialising(self):
        source_ref = f"bp18:existing-person:{self.prefix}"
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            person_id = conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s)",
                (f"BP18{self.prefix[:8]}", "Canonical", source_ref,
                 "test:bp18-identity", "Disposable BP18 identity binding fixture"),
            ).fetchone()[0]
        unresolved = create_role(
            role_id=f"role-identity-{self.prefix}",
            person_ref=source_ref,
            case_id=f"case-identity-{self.prefix}",
            role="PERSON_OF_INTEREST",
            basis="source-led identity review",
            source_refs=(f"identity-source-{self.prefix}",),
            actor="npc-director:bp18-identity-test",
            tick=10, event_id=f"identity-created-{self.prefix}",
        )
        from runtime.bp18_suspects_offenders import bind_bp03_identity_from_postgres
        bound = bind_bp03_identity_from_postgres(
            unresolved, connect=self.connect, actor="player",
            tick=11, event_id=f"identity-bound-{self.prefix}",
        )
        self.assertEqual(bound.identity_kind, "BP03_PERSON")
        self.assertEqual(bound.bp03_person_id, person_id)

        missing_ref = f"bp18:must-not-create:{self.prefix}"
        missing = create_role(
            role_id=f"role-missing-{self.prefix}",
            person_ref=missing_ref,
            case_id=f"case-missing-{self.prefix}",
            role="SUSPECT", basis="source-led unresolved identity",
            source_refs=(f"missing-source-{self.prefix}",),
            actor="npc-director:bp18-identity-test",
            tick=20, event_id=f"missing-created-{self.prefix}",
        )
        with self.assertRaisesRegex(SuspectError, "no existing BP03 canonical person"):
            bind_bp03_identity_from_postgres(
                missing, connect=self.connect, actor="player",
                tick=21, event_id=f"missing-bound-{self.prefix}",
            )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            missing_count = conn.execute(
                "SELECT count(*) FROM sw_people.person WHERE source_ref=%s",
                (missing_ref,),
            ).fetchone()[0]
        self.assertEqual(missing_count, 0)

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
