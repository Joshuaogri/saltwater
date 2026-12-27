"""BP24 durable forensic examination and BP39 owner acceptance against disposable PostgreSQL only."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp24_forensic_examination import (
    request_examination, set_status, add_finding, record_sample,
    record_quality_review, issue_report, correct_report,
)
from runtime.bp24_forensic_store import (
    PostgresBP24ForensicStore, validate_bp24_checkpoint_records,
)
from runtime.bp38_record_store import PostgresRecordStore
from runtime.recovery import CheckpointSource, PostgresRecoveryStore


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP24PostgresForensicPersistenceTests(unittest.TestCase):
    def setUp(self):
        self.actor = f"player:bp24-test-{uuid4().hex[:12]}"
        self.records = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor, action, resource, purpose: True,
        )
        self.store = PostgresBP24ForensicStore(self.records)
        self.examination_id = f"FX-{uuid4().hex[:12].upper()}"

    def build_examination(self):
        exam = request_examination(
            examination_id=self.examination_id, case_ref="case:BP24-TEST",
            exhibit_refs=("EX-BP24-TEST",), purpose="Test trace examination",
            question="What can be established from this submitted material?",
            discipline="TRACE", method_ref="method:trace-v1",
            authority_ref="authority:BP24-TEST", actor_ref="player",
            tick=100, event_id=f"{self.examination_id}:requested",
            submission_refs=("SUB-BP24-TEST",),
            exhibit_version_refs=("bp23-record:1",),
            condition_refs=("COND-BP24-TEST",),
        )
        exam = set_status(
            exam, new_status="ACCEPTED", examiner_ref="npc-director:examiner-1",
            method_ref="method:trace-v1", method_version="1.0",
            equipment_ref="equipment:microscope-1",
            reference_standard_ref="standard:trace-1",
            competence_ref="personnel:competence-1",
            validation_ref="validation:trace-1",
            method_limitations="Limited to the submitted material class.",
            actor_ref="player", tick=101, event_id=f"{self.examination_id}:accepted",
            reason="Competent examiner assigned",
        )
        exam = set_status(
            exam, new_status="IN_PROGRESS", actor_ref="npc-director:examiner-1",
            tick=102, event_id=f"{self.examination_id}:started",
            reason="Examination started",
        )
        exam = record_sample(
            exam, sample_id=f"{self.examination_id}:S1",
            exhibit_ref="EX-BP24-TEST", parent_sample_ref=None,
            action="CONSUME", quantity_before="2.0",
            quantity_transferred="0", quantity_consumed="0.25", unit="mg",
            from_ref="lab:bench-1", to_ref="waste:controlled-1",
            authority_ref="authority:BP24-TEST",
            condition_before="sealed", condition_after="opened",
            actor_ref="npc-director:examiner-1", tick=103,
            event_id=f"{self.examination_id}:sample-1",
            limitation="Small destructive test; remainder retained.",
        )
        exam = add_finding(
            exam, finding_id=f"{self.examination_id}:F1", kind="INCONCLUSIVE",
            text="No reliable conclusion can be drawn.",
            limitation="Insufficient discriminating features.",
            uncertainty="High; no validated probability estimate.",
            actor_ref="npc-director:examiner-1", tick=104,
            event_id=f"{self.examination_id}:finding-1",
            interpretation_scope="INCONCLUSIVE",
            source_refs=("bp23:source-test",),
        )
        exam = set_status(
            exam, new_status="COMPLETED", actor_ref="npc-director:examiner-1",
            tick=105, event_id=f"{self.examination_id}:completed",
            reason="Examination completed",
        )
        exam = record_quality_review(
            exam, review_id=f"{self.examination_id}:QA1",
            reviewer_ref="npc-director:reviewer-1",
            checklist_ref="bp24:qa-checklist-v1", result="PASS",
            validation_refs=("validation:peer-review-1",),
            deviations="None identified.", corrective_action="None required.",
            tick=106, event_id=f"{self.examination_id}:qa",
        )
        exam = set_status(
            exam, new_status="REVIEWED", actor_ref="player", tick=107,
            event_id=f"{self.examination_id}:reviewed",
            reason="Independent QA accepted",
        )
        exam = issue_report(
            exam, report_id=f"{self.examination_id}:R1",
            actor_ref="player", tick=108,
            event_id=f"{self.examination_id}:report",
        )
        issued = exam
        corrected = correct_report(
            exam, report_id=f"{self.examination_id}:R1",
            correction_id=f"{self.examination_id}:RC1",
            corrected_text="Clarified the report limitation.",
            reason="Clarification required after review.",
            source_ref="bp24:source-note-1", actor_ref="player",
            tick=109, event_id=f"{self.examination_id}:correction",
        )
        return issued, corrected

    def test_postgres_round_trip_and_restart_preserve_examination_history(self):
        issued, exam = self.build_examination()
        self.store.save_examination(issued, actor_ref=self.actor)
        self.store.save_examination(exam, actor_ref=self.actor)
        restarted = PostgresBP24ForensicStore(self.records)
        restored = restarted.get_examination(self.examination_id, actor_ref=self.actor)
        self.assertEqual(restored, exam)
        self.assertEqual(restored.samples[0].quantity_remaining, "1.75")
        self.assertEqual(restored.method_record.competence_ref, "personnel:competence-1")
        self.assertEqual(restored.quality_reviews[0].result, "PASS")
        self.assertEqual(restored.reports[0].source_exhibit_version_refs, ("bp23-record:1",))

        reference = self.store._reference(self.examination_id)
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
        self.assertEqual([row[1] for row in rows], [1, 2])
        self.assertIsNone(rows[0][2])
        self.assertEqual(rows[1][2], rows[0][0])
        self.assertEqual(event_count, 2)

    def test_bp39_checkpoint_captures_bp24_owner_manifest(self):
        issued, exam = self.build_examination()
        self.store.save_examination(issued, actor_ref=self.actor)
        self.store.save_examination(exam, actor_ref=self.actor)
        recovery = PostgresRecoveryStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"])
        )
        checkpoint_id = recovery.capture_checkpoint(CheckpointSource(
            environment="disposable-ci", project="saltwater", branch="main",
            database="saltwater_test", actor_ref="test:bp24-owner-validator",
            approval_ref="approval:BP24-BP39-POSTGRES-ACCEPTANCE",
        ))
        report = recovery.validate_checkpoint(checkpoint_id)
        self.assertEqual(report["gates"]["manifest_identity"]["status"], "pass")
        self.assertEqual(report["gates"]["domain_record_manifest"]["status"], "pass")
        domain_manifest = recovery.validate_domain_record_manifest(checkpoint_id)
        self.assertEqual(domain_manifest["status"], "pass")
        owner = validate_bp24_checkpoint_records(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]), report
        )
        self.assertEqual(owner["status"], "pass")
        self.assertTrue(owner["checkpoint_digest_matches"])
        self.assertEqual(owner["broken_version_links"], 0)
        self.assertEqual(owner["records_with_incomplete_bp24_payload"], 0)


if __name__ == "__main__":
    unittest.main()
