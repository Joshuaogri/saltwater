"""BP23 durable evidence persistence acceptance against disposable PostgreSQL only."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp23_evidence_management import (
    register_exhibit, accept_initial_custody, record_recovery_context,
    record_digital_acquisition, record_exhibit_access, record_disclosure,
    record_court_production, set_retention, record_exception,
    resolve_exception, correct_exhibit,
)
from runtime.bp23_evidence_store import (
    PostgresBP23EvidenceStore, validate_bp23_checkpoint_records,
)
from runtime.recovery import CheckpointSource, PostgresRecoveryStore
from runtime.bp38_record_store import PostgresRecordStore


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP23PostgresEvidencePersistenceTests(unittest.TestCase):
    def setUp(self):
        self.actor = f"player:bp23-test-{uuid4().hex[:12]}"
        self.records = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor, action, resource, purpose: True,
        )
        self.store = PostgresBP23EvidenceStore(self.records)
        self.exhibit_id = f"EX-{uuid4().hex[:12].upper()}"

    def build_exhibit(self):
        item = register_exhibit(
            exhibit_id=self.exhibit_id, description="Metal fragment",
            category="PHYSICAL", source_refs=("bp22:recovery-test",),
            scene_refs=("bp22:scene-test",), case_refs=("case:BP23-TEST",),
            actor_ref="player", tick=100, event_id=f"{self.exhibit_id}:registered",
        )
        item = accept_initial_custody(
            item, custodian_ref="person:OFFICER-TEST",
            location_ref="bp04:store-test", actor_ref="npc-director:handler",
            tick=101, event_id=f"{self.exhibit_id}:custody",
        )
        item = record_recovery_context(
            item, recovery_id=f"{self.exhibit_id}:REC-1",
            source_ref="bp22:recovery-test", scene_ref="bp22:scene-test",
            location_ref="bp04:location-test", method="Visual recovery",
            collector_ref="person:OFFICER-TEST", tick=102,
            condition="Intact", limitation="No laboratory assessment",
            actor_ref="player", package_ref="bp23:package-test",
        )
        item = record_digital_acquisition(
            item, acquisition_id=f"{self.exhibit_id}:DIG-1",
            source_ref="bp22:recovery-test", original_sha256="a" * 64,
            acquired_sha256="b" * 64, acquired_by="person:OFFICER-TEST",
            tick=103, format_ref="application/pdf", byte_length=4096,
            limitation="Hash values recorded; content not retained",
            actor_ref="player",
        )
        item = record_exhibit_access(
            item, access_id=f"{self.exhibit_id}:ACCESS-1", action="VIEW",
            authority_ref="bp27:authority-test", purpose="Initial inspection",
            condition_before="Intact", condition_after="Intact",
            limitation="Visual only", actor_ref="player", tick=104,
        )
        item = record_disclosure(
            item, disclosure_id=f"{self.exhibit_id}:DISC-1",
            recipient_ref="bp27:recipient-test", authority_ref="bp27:authority-test",
            fields=("description", "category"), tick=105, actor_ref="player",
            purpose="Authorised disclosure",
            source_version_ref="BP23-SHA256:" + "c" * 64,
        )
        item = record_court_production(
            item, production_id=f"{self.exhibit_id}:PROD-1",
            court_ref="bp28:court-test", authority_ref="bp28:order-test",
            fields=("description",), tick=106, actor_ref="player",
            purpose="Court production",
            source_version_ref="BP23-SHA256:" + "c" * 64,
        )
        item = set_retention(
            item, schedule_ref="bp27:schedule-test", review_tick=200,
            hold_refs=("bp27:hold-test",), authority_ref="bp27:authority-test",
            decision_ref="bp27:decision-test", actor_ref="player", tick=107,
            reason="Active legal hold",
        )
        item = record_exception(
            item, exception_id=f"{self.exhibit_id}:EXC-1", kind="DAMAGE",
            description="Package corner dented", source_ref="bp22:recovery-test",
            actor_ref="player", tick=108, limitation="Extent unknown",
        )
        item = resolve_exception(
            item, exception_id=f"{self.exhibit_id}:EXC-1",
            resolution_ref="bp27:review-test", actor_ref="npc-director:supervisor",
            tick=109, reason="Damage documented", event_id=f"{self.exhibit_id}:EXC-1:resolved",
        )
        return correct_exhibit(
            item, correction_id=f"{self.exhibit_id}:COR-1",
            field_name="description", corrected_value="Metal fragment (corrected label)",
            source_ref="bp22:recovery-test", actor_ref="player", tick=110,
            reason="Original label was inaccurate",
        )

    def test_postgres_round_trip_versions_and_restart(self):
        item = self.build_exhibit()
        self.store.save_exhibit(item, actor_ref=self.actor)
        self.store.save_exhibit(item, actor_ref=self.actor)
        restored = PostgresBP23EvidenceStore(self.records).get_exhibit(
            self.exhibit_id, actor_ref=self.actor
        )
        self.assertEqual(restored, item)
        self.assertEqual(restored.recovery_contexts[0].collector_ref, "person:OFFICER-TEST")
        self.assertEqual(restored.digital_acquisitions[0].algorithm, "SHA-256")
        self.assertEqual(restored.disclosures[0].fields, ("description", "category"))
        self.assertEqual(restored.court_productions[0].court_ref, "bp28:court-test")
        self.assertEqual(restored.exceptions[0].status, "RESOLVED")
        self.assertEqual(restored.corrections[0].previous_value, "Metal fragment")

        reference = self.store._reference(self.exhibit_id)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute("""
                SELECT record_id,version,supersedes_record_id
                FROM sw_core.canonical_record
                WHERE references_json @> %s::jsonb
                ORDER BY version
            """, (psycopg.types.json.Jsonb([reference]),)).fetchall()
            event_count = conn.execute("""
                SELECT count(*)
                FROM sw_core.canonical_record_event e
                JOIN sw_core.canonical_record r ON r.record_id=e.record_id
                WHERE r.references_json @> %s::jsonb
            """, (psycopg.types.json.Jsonb([reference]),)).fetchone()[0]
        self.assertEqual([row[1] for row in rows], [1])
        self.assertIsNone(rows[0][2])
        self.assertEqual(event_count, 1)

    def test_bp39_checkpoint_captures_and_bp23_owner_validates_records(self):
        item = self.build_exhibit()
        self.store.save_exhibit(item, actor_ref=self.actor)
        item = correct_exhibit(
            item, correction_id=f"{self.exhibit_id}:COR-2",
            field_name="category", corrected_value="TRACE",
            source_ref="bp22:recovery-test", actor_ref="player", tick=111,
            reason="Category corrected",
        )
        self.store.save_exhibit(item, actor_ref=self.actor)
        recovery = PostgresRecoveryStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"])
        )
        checkpoint_id = recovery.capture_checkpoint(CheckpointSource(
            environment="disposable-ci", project="saltwater", branch="main",
            database="saltwater_test", actor_ref="test:bp23-owner-validator",
            approval_ref="approval:BP23-BP39-POSTGRES-ACCEPTANCE",
        ))
        checkpoint_report = recovery.validate_checkpoint(checkpoint_id)
        self.assertEqual(checkpoint_report["gates"]["manifest_identity"]["status"], "pass")
        self.assertEqual(checkpoint_report["gates"]["domain_record_manifest"]["status"], "pass")
        domain_manifest = recovery.validate_domain_record_manifest(checkpoint_id)
        self.assertEqual(domain_manifest["status"], "pass")
        owner_report = validate_bp23_checkpoint_records(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            checkpoint_report,
        )
        self.assertEqual(owner_report["status"], "pass")
        self.assertTrue(owner_report["checkpoint_digest_matches"])
        self.assertEqual(owner_report["records_without_matching_event"], 0)
        self.assertEqual(owner_report["records_with_non_single_event_history"], 0)
        self.assertEqual(owner_report["broken_version_links"], 0)
        self.assertEqual(owner_report["records_with_incomplete_bp23_payload"], 0)

        restore_report = recovery.validate_checkpoint_with_domains(
            checkpoint_id,
            domain_validators={
                "BP23": lambda report: validate_bp23_checkpoint_records(
                    lambda: psycopg.connect(os.environ["DATABASE_URL"]), report
                )
            },
            validate_domain_record_manifest=True,
        )
        self.assertEqual(restore_report["domain_owner_gates"]["BP23"]["status"], "pass")
        self.assertEqual(restore_report["gates"]["domain_record_manifest"]["status"], "pass")


if __name__ == "__main__":
    unittest.main()
