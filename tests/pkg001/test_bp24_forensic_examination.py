import unittest
from dataclasses import FrozenInstanceError

from runtime.bp24_forensic_examination import (
    ForensicError, request_examination, set_status, add_finding,
    record_sample, record_quality_review, issue_report, add_report_addendum,
    correct_report, link_exhibit_version, prepare_forensic_output, BP24AccessError,
)


def request():
    return request_examination(
        examination_id="FX-1", case_ref="CASE-1", exhibit_refs=("EX-1",),
        purpose="Resolve a stated case question",
        question="What can be established from this item?", discipline="TRACE",
        method_ref="METHOD-1", authority_ref="AUTH-1", actor_ref="player",
        tick=1, event_id="EV-1", submission_refs=("SUB-1",),
        exhibit_version_refs=("bp23-record-1:1",), condition_refs=("COND-1",),
    )


def accepted(exam=None):
    exam = exam or request()
    return set_status(
        exam, new_status="ACCEPTED", examiner_ref="npc-director:examiner-1",
        method_ref="METHOD-1", method_version="1.2",
        equipment_ref="equipment:microscope-1",
        reference_standard_ref="standard:trace-1",
        competence_ref="personnel:competence-1",
        validation_ref="validation:method-1:v1",
        method_limitations="Validated for this stated material class.",
        actor_ref="player", tick=2, event_id="EV-2", reason="Competent examiner assigned",
    )


def working(exam=None):
    exam = accepted(exam)
    return set_status(
        exam, new_status="IN_PROGRESS", actor_ref="npc-director:examiner-1",
        tick=3, event_id="EV-3", reason="Examination started",
    )


def completed(exam=None):
    exam = working(exam)
    exam = add_finding(
        exam, finding_id="F-1", kind="INCONCLUSIVE",
        text="No reliable conclusion can be drawn from the submitted material.",
        limitation="Insufficient discriminating features.",
        uncertainty="High; no validated probability estimate available.",
        actor_ref="npc-director:examiner-1", tick=4, event_id="EV-4",
        interpretation_scope="INCONCLUSIVE",
        source_refs=("bp23:exhibit-source-1",),
    )
    return set_status(
        exam, new_status="COMPLETED", actor_ref="npc-director:examiner-1",
        tick=5, event_id="EV-5", reason="Examination completed",
    )


def reviewed(exam=None):
    exam = completed(exam)
    exam = record_quality_review(
        exam, review_id="QA-1", reviewer_ref="npc-director:reviewer-1",
        checklist_ref="bp24:qa-checklist-v1", result="PASS",
        validation_refs=("validation:peer-review-1", "validation:method-check-1"),
        deviations="None identified.", corrective_action="None required.",
        tick=6, event_id="EV-6",
    )
    return set_status(
        exam, new_status="REVIEWED", actor_ref="player", tick=7,
        event_id="EV-7", reason="Independent review accepted",
    )


class BP24ForensicTests(unittest.TestCase):
    def test_submission_requires_exact_linked_bp23_sources(self):
        exam = request()
        self.assertEqual(exam.submission_refs, ("SUB-1",))
        self.assertEqual(exam.exhibit_version_refs, ("bp23-record-1:1",))
        with self.assertRaises(ForensicError):
            request_examination(
                examination_id="BAD", case_ref="CASE-1", exhibit_refs=("EX-1","EX-2"),
                purpose="P", question="Q", discipline="D", method_ref="M",
                authority_ref="A", actor_ref="player", tick=1, event_id="BAD-1",
                submission_refs=("SUB-1",), exhibit_version_refs=("VERSION-1",),
            )

    def test_exact_bp23_source_version_is_refreshed_after_sampling(self):
        exam = request()
        updated = link_exhibit_version(
            exam, exhibit_ref="EX-1", version_ref="bp23-record-1:2",
            actor_ref="npc-director:examiner-1", tick=2,
            event_id="EV-SOURCE-2",
        )
        self.assertEqual(updated.exhibit_version_refs, ("bp23-record-1:2",))
        self.assertEqual(updated.events[-1].kind, "BP23_SOURCE_VERSION_LINKED")

    def test_method_equipment_reference_standard_and_competence_are_required(self):
        exam = request()
        with self.assertRaises(ForensicError):
            set_status(
                exam, new_status="ACCEPTED", examiner_ref="npc-director:e1",
                method_ref="METHOD-1", actor_ref="player", tick=2,
                event_id="EV-2", reason="Assign examiner",
            )
        accepted_exam = accepted(exam)
        self.assertEqual(accepted_exam.method_record.method_version, "1.2")
        self.assertEqual(accepted_exam.method_record.equipment_ref, "equipment:microscope-1")
        self.assertEqual(accepted_exam.method_record.competence_ref, "personnel:competence-1")

    def test_sample_quantity_chain_rejects_overdraw_and_records_remaining(self):
        exam = working()
        with self.assertRaises(ForensicError):
            record_sample(
                exam, sample_id="S-1", exhibit_ref="EX-1", parent_sample_ref=None,
                action="CONSUME", quantity_before="2.0", quantity_transferred="1.5",
                quantity_consumed="1.0", unit="mg", from_ref="lab:bench",
                to_ref="waste:controlled", authority_ref="AUTH-1",
                condition_before="sealed", condition_after="opened",
                actor_ref="npc-director:examiner-1", tick=4, event_id="S-ERR",
                limitation="Test",
            )
        updated = record_sample(
            exam, sample_id="S-1", exhibit_ref="EX-1", parent_sample_ref=None,
            action="CONSUME", quantity_before="2.0", quantity_transferred="0",
            quantity_consumed="0.5", unit="mg", from_ref="lab:bench",
            to_ref="waste:controlled", authority_ref="AUTH-1",
            condition_before="sealed", condition_after="opened",
            actor_ref="npc-director:examiner-1", tick=4, event_id="S-1",
            limitation="Small destructive test; remaining quantity retained.",
        )
        self.assertEqual(updated.samples[0].quantity_remaining, "1.5")
        self.assertEqual(updated.samples[0].quantity_consumed, "0.5")

    def test_sample_subdivision_lineage_and_no_sampling_decision(self):
        exam = working()
        parent = record_sample(
            exam, sample_id="S-PARENT", exhibit_ref="EX-1", parent_sample_ref=None,
            action="SUBDIVIDE", quantity_before="2", quantity_transferred="1",
            quantity_consumed="0", unit="mg", from_ref="lab:bench",
            to_ref="lab:subsample-1", authority_ref="AUTH-1",
            condition_before="sealed", condition_after="opened",
            actor_ref="npc-director:examiner-1", tick=4, event_id="S-PARENT",
            limitation="One milligram retained as parent material.",
        )
        child = record_sample(
            parent, sample_id="S-CHILD", exhibit_ref="EX-1",
            parent_sample_ref="S-PARENT", action="CONSUME",
            quantity_before="1", quantity_transferred="0",
            quantity_consumed="0.25", unit="mg", from_ref="lab:subsample-1",
            to_ref="waste:controlled", authority_ref="AUTH-1",
            condition_before="intact", condition_after="partly consumed",
            actor_ref="npc-director:examiner-1", tick=5, event_id="S-CHILD",
            limitation="Destructive test of a recorded child sample.",
        )
        self.assertEqual(child.samples[-1].quantity_remaining, "0.75")
        no_sample = record_sample(
            working(), sample_id="S-NONE", exhibit_ref="EX-1",
            parent_sample_ref=None, action="NOT_REQUIRED",
            quantity_before="0", quantity_transferred="0",
            quantity_consumed="0", unit="mg", from_ref="exhibit:EX-1",
            to_ref="not-applicable", authority_ref="AUTH-1",
            condition_before="unchanged", condition_after="unchanged",
            actor_ref="npc-director:examiner-1", tick=4, event_id="S-NONE",
            limitation="Non-destructive visual assessment; no physical sample required.",
        )
        self.assertEqual(no_sample.samples[0].quantity_remaining, "0")

    def test_finding_kinds_uncertainty_and_interpretation_boundary(self):
        exam = working()
        with self.assertRaises(ForensicError):
            add_finding(
                exam, finding_id="F-BAD", kind="INTERPRETATION", text="Person is guilty",
                limitation="None", actor_ref="npc-director:examiner-1",
                tick=4, event_id="EV-BAD", interpretation_scope="GUILT_ESTABLISHED",
            )
        result = add_finding(
            exam, finding_id="F-1", kind="INTERPRETATION",
            text="The observed features are consistent with the stated comparison class.",
            limitation="No individual identification is made.",
            uncertainty="Moderate; comparison material is incomplete.",
            actor_ref="npc-director:examiner-1", tick=4, event_id="EV-4",
            interpretation_scope="COMPATIBILITY_ONLY",
            source_refs=("bp23:comparison-source-1",),
        )
        self.assertEqual(result.findings[0].uncertainty, "Moderate; comparison material is incomplete.")
        self.assertEqual(result.findings[0].interpretation_scope, "COMPATIBILITY_ONLY")

    def test_independent_quality_review_required_before_review_and_report(self):
        exam = completed()
        with self.assertRaises(ForensicError):
            set_status(
                exam, new_status="REVIEWED", actor_ref="player", tick=6,
                event_id="EV-6", reason="Skip QA",
            )
        with self.assertRaises(ForensicError):
            record_quality_review(
                exam, review_id="QA-BAD", reviewer_ref="npc-director:examiner-1",
                checklist_ref="bp24:qa-v1", result="PASS",
                validation_refs=("validation:1",), deviations="None",
                corrective_action="None", tick=6, event_id="QA-BAD",
            )
        reviewed_exam = reviewed()
        self.assertEqual(reviewed_exam.quality_reviews[0].reviewer_ref, "npc-director:reviewer-1")
        self.assertEqual(reviewed_exam.status, "REVIEWED")

    def test_report_provenance_and_correction_are_versioned(self):
        exam = reviewed()
        exam = issue_report(
            exam, report_id="R-1", actor_ref="player", tick=8, event_id="EV-8",
        )
        report = exam.reports[0]
        self.assertEqual(report.source_exhibit_version_refs, ("bp23-record-1:1",))
        self.assertEqual(report.method_version, "1.2")
        self.assertEqual(report.quality_review_ref, "QA-1")
        corrected = correct_report(
            exam, report_id="R-1", correction_id="RC-1",
            corrected_text="Clarified method limitation.",
            reason="A limitation needed greater precision.",
            source_ref="bp24:source-note-1", actor_ref="player",
            tick=9, event_id="EV-9",
        )
        self.assertEqual(corrected.report_corrections[0].previous_version, 1)
        self.assertEqual(corrected.report_corrections[0].superseding_version, 2)
        self.assertEqual(corrected.reports[0].version, 2)
        self.assertEqual(exam.reports[0].version, 1)

    def test_addendum_preserves_prior_report_value(self):
        exam = reviewed()
        exam = issue_report(exam, report_id="R-1", actor_ref="player", tick=8, event_id="EV-8")
        updated = add_report_addendum(
            exam, report_id="R-1", text="Clarification only",
            actor_ref="player", tick=9, event_id="EV-9",
        )
        self.assertEqual(updated.reports[0].version, 2)
        self.assertEqual(updated.reports[0].addenda, ("Clarification only",))
        self.assertEqual(exam.reports[0].version, 1)

    def test_actor_and_event_history_are_immutable_and_monotonic(self):
        exam = request()
        with self.assertRaises(FrozenInstanceError):
            exam.status = "ISSUED"
        with self.assertRaises(ForensicError):
            set_status(
                exam, new_status="ACCEPTED", examiner_ref="npc-director:e1",
                method_ref="M", method_version="1", equipment_ref="E",
                reference_standard_ref="S", competence_ref="C", validation_ref="V",
                method_limitations="L", actor_ref="player", tick=0,
                event_id="EV-2", reason="Backdated",
            )

    def test_report_requires_review_and_no_forced_positive_result(self):
        exam = completed()
        with self.assertRaises(ForensicError):
            issue_report(exam, report_id="R-1", actor_ref="player", tick=6, event_id="EV-6")
        self.assertEqual(exam.findings[0].kind, "INCONCLUSIVE")

    def test_forensic_output_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        exam = request()
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "forensic:FX-1", "forensic_review"),
            GameGrant(GameActorKind.PLAYER, "forensic.read_field",
                      "forensic:FX-1/field/question", "forensic_review"),
        ]
        for source in ("CASE-1", "METHOD-1", "AUTH-1", "EX-1", "SUB-1", "bp23-record-1:1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "forensic_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(), "bp24-output-test")
        visible = prepare_forensic_output(
            policy, actor=actor, examination=exam, action="read",
            purpose="forensic_review", fields=("question", "discipline"),
        )
        self.assertEqual(visible, {"question": "What can be established from this item?"})
        with self.assertRaises(BP24AccessError):
            prepare_forensic_output(
                policy, actor=actor, examination=exam, action="export",
                purpose="forensic_review", fields=("question",),
            )


if __name__ == "__main__":
    unittest.main()
