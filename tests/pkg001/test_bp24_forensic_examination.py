import unittest
from dataclasses import FrozenInstanceError
from runtime.bp24_forensic_examination import (
    ForensicError, request_examination, set_status, add_finding,
    issue_report, add_report_addendum, prepare_forensic_output, BP24AccessError,
)


class BP24ForensicTests(unittest.TestCase):
    def setUp(self):
        self.exam = request_examination(examination_id="FX-1", case_ref="CASE-1",
            exhibit_refs=("EX-1",), purpose="Resolve a stated case question",
            question="What can be established from this item?", discipline="TRACE",
            method_ref="METHOD-1:v1", authority_ref="AUTH-1",
            actor_ref="player", tick=1, event_id="EV-1")

    def progress_to_work(self):
        exam = set_status(self.exam, new_status="ACCEPTED", examiner_ref="npc-director:examiner-1",
            method_ref="METHOD-1:v1", actor_ref="player", tick=2,
            event_id="EV-2", reason="NPC Director assigns available examiner")
        return set_status(exam, new_status="IN_PROGRESS", actor_ref="npc-director:examiner-1",
            tick=3, event_id="EV-3", reason="Examination started")

    def test_forensic_output_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "forensic:FX-1", "forensic_review"),
            GameGrant(GameActorKind.PLAYER, "forensic.read_field",
                      "forensic:FX-1/field/question", "forensic_review"),
        ]
        for source in ("CASE-1", "METHOD-1:v1", "AUTH-1", "EX-1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "forensic_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp24-output-test")
        visible = prepare_forensic_output(
            policy, actor=actor, examination=self.exam, action="read",
            purpose="forensic_review", fields=("question", "discipline"),
        )
        self.assertEqual(visible, {"question": "What can be established from this item?"})
        with self.assertRaises(BP24AccessError):
            prepare_forensic_output(
                policy, actor=actor, examination=self.exam, action="export",
                purpose="forensic_review", fields=("question",),
            )

    def test_links_case_and_bp23_exhibit_without_copying(self):
        self.assertEqual(self.exam.exhibit_refs, ("EX-1",))
        self.assertFalse(hasattr(self.exam, "exhibit"))

    def test_request_requires_exhibit_and_authority(self):
        with self.assertRaises(ForensicError):
            request_examination(examination_id="X", case_ref="C", exhibit_refs=(),
                purpose="P", question="Q", discipline="D", method_ref="M",
                authority_ref="A", actor_ref="player", tick=0, event_id="E")

    def test_npc_examiner_accepts_and_records_finding(self):
        exam = add_finding(self.progress_to_work(), finding_id="F-1",
            kind="OBSERVATION", text="A feature was observed",
            limitation="Only the submitted description was assessed",
            actor_ref="npc-director:examiner-1", tick=4, event_id="EV-4")
        self.assertEqual(exam.findings[0].method_ref, "METHOD-1:v1")

    def test_only_assigned_examiner_can_author_findings(self):
        with self.assertRaises(PermissionError):
            add_finding(self.progress_to_work(), finding_id="F-1",
                kind="RESULT", text="Result", limitation="Limited",
                actor_ref="player", tick=4, event_id="EV-4")

    def test_finding_kinds_are_explicit(self):
        with self.assertRaises(ForensicError):
            add_finding(self.progress_to_work(), finding_id="F-1",
                kind="GUILT", text="Guilty", limitation="None",
                actor_ref="npc-director:examiner-1", tick=4, event_id="EV-4")

    def test_report_requires_completion_and_review(self):
        exam = self.progress_to_work()
        exam = add_finding(exam, finding_id="F-1", kind="LIMITATION",
            text="No reliable result could be obtained", limitation="Insufficient material",
            actor_ref="npc-director:examiner-1", tick=4, event_id="EV-4")
        exam = set_status(exam, new_status="COMPLETED", actor_ref="npc-director:examiner-1",
            tick=5, event_id="EV-5", reason="Work completed")
        with self.assertRaises(ForensicError):
            issue_report(exam, report_id="R-1", actor_ref="player", tick=6, event_id="EV-6")
        exam = set_status(exam, new_status="REVIEWED", actor_ref="npc-director:reviewer-1",
            tick=6, event_id="EV-6", reason="Quality review completed")
        exam = issue_report(exam, report_id="R-1", actor_ref="npc-director:reviewer-1",
            tick=7, event_id="EV-7")
        self.assertEqual(exam.status, "ISSUED")
        self.assertEqual(exam.reports[0].finding_ids, ("F-1",))

    def test_addendum_preserves_original_report_and_increments_version(self):
        exam = self.progress_to_work()
        exam = add_finding(exam, finding_id="F-1", kind="RESULT", text="Inconclusive",
            limitation="No identity conclusion", actor_ref="npc-director:examiner-1",
            tick=4, event_id="EV-4")
        exam = set_status(exam, new_status="COMPLETED", actor_ref="npc-director:examiner-1",
            tick=5, event_id="EV-5", reason="Complete")
        exam = set_status(exam, new_status="REVIEWED", actor_ref="player",
            tick=6, event_id="EV-6", reason="Reviewed")
        exam = issue_report(exam, report_id="R-1", actor_ref="player", tick=7, event_id="EV-7")
        exam = add_report_addendum(exam, report_id="R-1", text="Clarification only",
            actor_ref="player", tick=8, event_id="EV-8")
        self.assertEqual(exam.reports[0].version, 2)
        self.assertEqual(exam.reports[0].addenda, ("Clarification only",))

    def test_events_are_immutable_and_ticks_monotonic(self):
        with self.assertRaises(FrozenInstanceError):
            self.exam.status = "ISSUED"
        with self.assertRaises(ForensicError):
            set_status(self.exam, new_status="ACCEPTED", examiner_ref="npc-director:e1",
                actor_ref="player", tick=0, event_id="EV-2", reason="Backdated")

    def test_duplicate_event_and_invalid_transition_rejected(self):
        with self.assertRaises(ForensicError):
            set_status(self.exam, new_status="ISSUED", actor_ref="player",
                tick=2, event_id="EV-1", reason="Skip steps")


if __name__ == "__main__":
    unittest.main()
