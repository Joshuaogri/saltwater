import unittest

from runtime.bp24_forensic_examination import (
    request_examination, set_status, add_finding, record_quality_review,
    issue_report, correct_report,
)
from runtime.bp24_forensic_store import (
    BP24StoreError, PostgresBP24ForensicStore, validate_bp24_checkpoint_records,
)
from runtime.bp38_record_store import InMemoryRecordStore


class _FakeCursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.statements = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.statements.append((sql, params))

    def fetchone(self):
        return self.rows.pop(0)


class _FakeConnection:
    def __init__(self, rows):
        self.cursor_value = _FakeCursor(rows)
        self.closed = False

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self.cursor_value

    def close(self):
        self.closed = True


def full_examination():
    exam = request_examination(
        examination_id="FX-STORE-1", case_ref="case:BP24-1",
        exhibit_refs=("EX-1",), purpose="Test source",
        question="What can be established?", discipline="TRACE",
        method_ref="method:trace-1", authority_ref="authority:BP24-1",
        actor_ref="player", tick=1, event_id="EV-1",
        submission_refs=("SUB-1",), exhibit_version_refs=("bp23-record:1",),
        condition_refs=("COND-1",),
    )
    exam = set_status(
        exam, new_status="ACCEPTED", examiner_ref="npc-director:examiner-1",
        method_ref="method:trace-1", method_version="1.0",
        equipment_ref="equipment:microscope-1",
        reference_standard_ref="standard:trace-1",
        competence_ref="personnel:competence-1",
        validation_ref="validation:trace-1",
        method_limitations="Limited to submitted material.",
        actor_ref="player", tick=2, event_id="EV-2", reason="Assigned",
    )
    exam = set_status(
        exam, new_status="IN_PROGRESS", actor_ref="npc-director:examiner-1",
        tick=3, event_id="EV-3", reason="Started",
    )
    exam = add_finding(
        exam, finding_id="F-1", kind="INCONCLUSIVE",
        text="No reliable conclusion.", limitation="Insufficient material.",
        uncertainty="High.", actor_ref="npc-director:examiner-1",
        tick=4, event_id="EV-4", interpretation_scope="INCONCLUSIVE",
        source_refs=("bp23:source-1",),
    )
    exam = set_status(
        exam, new_status="COMPLETED", actor_ref="npc-director:examiner-1",
        tick=5, event_id="EV-5", reason="Completed",
    )
    exam = record_quality_review(
        exam, review_id="QA-1", reviewer_ref="npc-director:reviewer-1",
        checklist_ref="bp24:checklist-v1", result="PASS",
        validation_refs=("validation:peer-1",), deviations="None",
        corrective_action="None", tick=6, event_id="EV-6",
    )
    exam = set_status(
        exam, new_status="REVIEWED", actor_ref="player",
        tick=7, event_id="EV-7", reason="Review accepted",
    )
    exam = issue_report(
        exam, report_id="R-1", actor_ref="player", tick=8, event_id="EV-8",
    )
    return correct_report(
        exam, report_id="R-1", correction_id="RC-1",
        corrected_text="Clarified limitation.",
        reason="Report clarification", source_ref="bp24:source-note-1",
        actor_ref="player", tick=9, event_id="EV-9",
    )


class BP24ForensicStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP24ForensicStore(self.records)
        self.actor = "player:bp24-store-test"

    def test_round_trip_restores_all_nested_bp24_records(self):
        exam = full_examination()
        self.store.save_examination(exam, actor_ref=self.actor)
        restored = self.store.get_examination(exam.examination_id, actor_ref=self.actor)
        self.assertEqual(restored, exam)
        self.assertEqual(restored.method_record.competence_ref, "personnel:competence-1")
        self.assertEqual(restored.quality_reviews[0].reviewer_ref, "npc-director:reviewer-1")
        self.assertEqual(restored.reports[0].source_exhibit_version_refs, ("bp23-record:1",))
        self.assertEqual(restored.report_corrections[0].superseding_version, 2)

    def test_changes_append_canonical_bp38_versions_and_restore_after_restart(self):
        exam = full_examination()
        self.store.save_examination(exam, actor_ref=self.actor)
        reference = self.store._reference(exam.examination_id)
        root = self.records.find_by_reference(reference, actor_ref=self.actor)[0]
        updated = correct_report(
            exam, report_id="R-1", correction_id="RC-2",
            corrected_text="A further provenance clarification.",
            reason="Second reviewed correction.", source_ref="bp24:source-note-2",
            actor_ref="player", tick=10, event_id="EV-10",
        )
        self.store.save_examination(updated, actor_ref=self.actor)
        history = self.records.get_history(root.record_id)
        self.assertEqual(len(history), 2)
        self.assertEqual(history[0].payload()["report_corrections"][-1]["correction_id"], "RC-1")
        self.assertEqual(history[1].payload()["report_corrections"][-1]["correction_id"], "RC-2")
        restarted = PostgresBP24ForensicStore(self.records)
        self.assertEqual(restarted.list_examinations(actor_ref=self.actor), (updated,))

    def test_identical_save_is_idempotent_and_invalid_record_rejected(self):
        exam = full_examination()
        self.store.save_examination(exam, actor_ref=self.actor)
        self.store.save_examination(exam, actor_ref=self.actor)
        self.assertEqual(len(self.records._records), 1)
        self.assertEqual(len(self.records._events), 1)
        with self.assertRaises(BP24StoreError):
            self.store.save_examination({"examination_id": "bad"}, actor_ref=self.actor)

    def test_checkpoint_owner_validator_passes_and_fails_closed(self):
        good = _FakeConnection([
            (1, "bp24-digest"),
            (1, "bp24-digest", 0, 0, 0, 0),
        ])
        report = validate_bp24_checkpoint_records(
            lambda: good, {"checkpoint_id": "checkpoint-bp24-1"}
        )
        self.assertEqual(report["status"], "pass")
        self.assertTrue(report["checkpoint_digest_matches"])
        self.assertEqual(
            good.cursor_value.statements[0][1],
            ("checkpoint-bp24-1", "forensics", "examination.record"),
        )
        bad = _FakeConnection([
            (1, "captured"),
            (1, "different", 0, 1, 0, 1),
        ])
        failed = validate_bp24_checkpoint_records(
            lambda: bad, {"checkpoint_id": "checkpoint-bp24-2"}
        )
        self.assertEqual(failed["status"], "fail")
        self.assertFalse(failed["checkpoint_digest_matches"])
        self.assertEqual(failed["records_with_incomplete_bp24_payload"], 1)


if __name__ == "__main__":
    unittest.main()
