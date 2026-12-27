"""BP26 owner validation through the real BP39 checkpoint manifest on disposable PostgreSQL."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp26_custody_detention import receive_handover, record_control
from runtime.bp26_custody_store import (
    PostgresBP26CustodyStore, validate_bp26_checkpoint_records,
)
from runtime.bp38_record_store import PostgresRecordStore
from runtime.recovery import CheckpointSource, PostgresRecoveryStore


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP26BP39RestoreIntegrationTests(unittest.TestCase):
    def test_bp39_checkpoint_manifest_and_bp26_owner_gate_validate_custody_episode(self):
        connect = lambda: psycopg.connect(os.environ["DATABASE_URL"])
        actor = f"npc-director:bp26-recovery-{uuid4().hex[:12]}"
        records = PostgresRecordStore(
            connect, authorize=lambda actor_ref, action, resource, purpose: True
        )
        custody_store = PostgresBP26CustodyStore(records)
        recovery = PostgresRecoveryStore(connect)
        custody_id = f"CU-BP39-{uuid4().hex[:12].upper()}"
        episode = receive_handover(
            custody_id=custody_id, case_ref="CASE-BP39-1",
            arrest_ref="AR-BP39-1", person_ref="PERSON-BP39-1",
            facility_ref="FAC-BP39-1", cell_ref="CELL-BP39-1",
            receiving_npc_ref="npc-director:detention-officer",
            arrest_status="COMPLETED", actor_ref="npc-director:booking-officer",
            tick=1, event_id=f"{custody_id}:received",
        )
        episode = record_control(
            episode, control_kind="CLOCK",
            payload={"start_tick": 1},
            actor_ref="npc-director:booking-officer", tick=1,
            event_id=f"{custody_id}:clock-start",
        )
        custody_store.save(episode, actor_ref=actor)

        checkpoint_id = recovery.capture_checkpoint(CheckpointSource(
            "disposable-ci", "saltwater", "main", "saltwater_test",
            "test:bp26-bp39-recovery", f"approval:bp26-bp39:{custody_id}",
        ))
        report = recovery.validate_checkpoint_with_domains(
            checkpoint_id,
            {"bp26_custody": lambda snapshot: validate_bp26_checkpoint_records(
                records, snapshot, actor_ref=actor
            )},
            technical_gate_validators={
                "business_minimum": lambda snapshot: {
                    "status": "pass",
                    "reason": "BP04 business inventory is intentionally outside this isolated BP26 recovery fixture",
                },
            },
            validate_domain_record_manifest=True,
        )
        self.assertTrue(report["valid"], report)
        self.assertEqual(report["gates"]["domain_record_manifest"]["status"], "pass")
        self.assertEqual(report["domain_owner_gates"]["bp26_custody"]["status"], "pass")
        self.assertEqual(report["domain_owner_gates"]["bp26_custody"]["custody_episode_count"], 1)
        self.assertEqual(report["domain_owner_gates"]["bp26_custody"]["control_snapshot_count"], 1)
