import unittest

from runtime.bp07_promotion_board import (
    BoardConflict, BoardMember, CandidateBoardDecision, CandidateEvidence,
    PromotionBoardError, PromotionCandidate, PublishedCriterion,
    promotion_board_record_for_candidate, record_promotion_board_proceeding,
)


class BP07PromotionBoardTests(unittest.TestCase):
    def setUp(self):
        self.members = (
            BoardMember("npc:chair", 8, 9, 0, 1000, 0, "command", ("command", "professional")),
            BoardMember("npc:member-1", 7, 9, 0, 1000, 0, "operations-a", ("operational",)),
            BoardMember("npc:member-2", 7, 9, 0, 1000, 0, "professional-a", ("professional",)),
            BoardMember("npc:member-3", 6, 9, 0, 1000, 0, "operations-b", ("operational",)),
            BoardMember("npc:member-4", 6, 9, 0, 1000, 1, "command-b", ("command",)),
        )
        self.candidates = (
            PromotionCandidate(
                "npc:candidate-a", True, 2, 8, "submitted",
                ("representation:a",), ("correction:a",), None,
                (CandidateEvidence("evidence:a", "BP31", True, True, True, True),),
            ),
            PromotionCandidate(
                "npc:candidate-b", True, 2, 8, "no_response",
                (), (), None,
                (CandidateEvidence("evidence:b", "BP32", True, True, True, True),),
            ),
            PromotionCandidate(
                "npc:candidate-c", False, 2, 8, "declined",
                (), (), None,
                (CandidateEvidence("evidence:c", "BP32", True, True, True, True),),
            ),
        )
        self.criteria = (
            PublishedCriterion("leadership", "BP07-POLICY-v1", 1, "Demonstrated leadership"),
            PublishedCriterion("professional", "BP07-POLICY-v1", 1, "Professional judgement"),
        )

    def _decisions(self, a="approved", b="not_approved"):
        return (
            CandidateBoardDecision("npc:candidate-a", a,
                {"leadership": "Strong verified leadership evidence",
                 "professional": "Verified conduct and judgement evidence"},
                ("evidence:a",)),
            CandidateBoardDecision("npc:candidate-b", b,
                {"leadership": "Evidence is less developed against this criterion",
                 "professional": "Verified assessment evidence considered"},
                ("evidence:b",)),
            CandidateBoardDecision("npc:candidate-c", "ineligible", {}, ()),
        )

    def _votes(self, a=("approve", "approve", "not_approve", "abstain", "approve"),
               b=("not_approve", "not_approve", "approve", "abstain", "not_approve")):
        refs = [m.member_ref for m in self.members]
        return {
            "npc:candidate-a": dict(zip(refs, a)),
            "npc:candidate-b": dict(zip(refs, b)),
        }

    def _record(self, **overrides):
        args = dict(
            board_ref="SW-BP07-BOARD-001", meeting_ref="MEETING-001",
            candidate_pool=self.candidates, voting_members=self.members,
            chair_ref="npc:chair", secretary_ref="npc:secretary",
            adviser_refs=("npc:legal-adviser",), attendance_refs=tuple(m.member_ref for m in self.members),
            conflicts=(), votes=self._votes(), criteria=self.criteria,
            assessment_start_tick=2, meeting_tick=10,
            decisions=self._decisions(), actor_ref="npc-director:director",
        )
        args.update(overrides)
        return record_promotion_board_proceeding(**args)

    def test_five_member_board_quorum_comparative_reasons_and_non_voting_roles(self):
        result = self._record()
        self.assertEqual(len(result.voting_members), 5)
        self.assertEqual(result.quorum, 5)
        self.assertTrue(result.comparative)
        self.assertEqual(result.record_content["secretary_ref"], "npc:secretary")
        self.assertEqual(result.record_content["adviser_refs"], ["npc:legal-adviser"])
        self.assertFalse(result.record_content["automatic_scoring"])
        self.assertEqual(result.decisions[2].decision, "ineligible")
        self.assertEqual(len(result.record_content["member_appointments"]), 5)
        self.assertEqual(len(result.record_content["candidate_fairness_records"]), 3)
        self.assertEqual(len(result.record_content["votes"]), 2)
        self.assertEqual(
            result.record_content["candidate_fairness_records"][1]["response_status"],
            "no_response",
        )

    def test_conflicted_member_must_be_recused_and_does_not_count_toward_quorum(self):
        conflict = BoardConflict("npc:member-1", ("direct_supervisor",), 1, 2)
        votes = self._votes()
        votes["npc:candidate-a"].pop("npc:member-1")
        votes["npc:candidate-b"].pop("npc:member-1")
        result = self._record(
            conflicts=(conflict,),
            attendance_refs=tuple(m.member_ref for m in self.members),
            votes=votes,
        )
        self.assertEqual(result.quorum, 4)
        self.assertEqual(result.recused_refs, ("npc:member-1",))

    def test_conflict_after_material_access_is_rejected(self):
        with self.assertRaises(PromotionBoardError):
            self._record(conflicts=(BoardConflict("npc:member-1", ("sponsor",), 3, 2),))

    def test_quorum_requires_chair_and_three_unconflicted_members(self):
        with self.assertRaises(PromotionBoardError):
            self._record(attendance_refs=("npc:member-1", "npc:member-2", "npc:member-3"))

    def test_conflicted_chair_cannot_vote_or_chair(self):
        with self.assertRaises(PromotionBoardError):
            self._record(conflicts=(BoardConflict("npc:chair", ("candidate_advocate",), 1, 2),))

    def test_tie_is_deferred_without_chair_casting_vote(self):
        tie = ("approve", "approve", "not_approve", "not_approve", "abstain")
        result = self._record(votes=self._votes(a=tie), decisions=self._decisions(a="deferred"))
        self.assertEqual(result.decisions[0].decision, "deferred")
        self.assertFalse(result.record_content["chair_casting_vote"])

    def test_policy_must_be_published_before_assessment(self):
        with self.assertRaises(PromotionBoardError):
            self._record(criteria=(PublishedCriterion("leadership", "BP07-POLICY-v1", 2, "Late"),))

    def test_mandatory_gates_precede_merit_and_ineligible_candidate_cannot_be_voted(self):
        bad_votes = self._votes()
        bad_votes["npc:candidate-c"] = {"npc:chair": "approve"}
        with self.assertRaises(PromotionBoardError):
            self._record(votes=bad_votes)

    def test_unverified_or_protected_evidence_is_rejected(self):
        bad_candidate = PromotionCandidate(
            "npc:candidate-a", True, 2, 8, "submitted", ("representation:a",), (),
            None, (CandidateEvidence("evidence:allegation", "BP31", False, False, True, False),)
        )
        candidates = (bad_candidate,) + self.candidates[1:]
        with self.assertRaises(PromotionBoardError):
            self._record(candidate_pool=candidates)

    def test_candidate_specific_payload_is_ready_for_confidential_panel_ledger(self):
        result = self._record()
        payload = promotion_board_record_for_candidate(
            result,
            candidate_ref="npc:candidate-a",
            candidate_personnel_id="personnel-uuid-a",
            eligibility_snapshot_id="snapshot-uuid-a",
        )
        self.assertEqual(payload["candidate_ref"], "npc:candidate-a")
        self.assertEqual(payload["candidate_personnel_id"], "personnel-uuid-a")
        self.assertEqual(payload["eligibility_snapshot_id"], "snapshot-uuid-a")
        self.assertEqual(len(payload["candidate_decisions"]), 1)
        self.assertEqual(payload["candidate_fairness_records"][0]["personnel_id"], "personnel-uuid-a")
        self.assertEqual(len(payload["votes"]), 1)

    def test_candidate_notice_and_response_silence_are_explicit(self):
        result = self._record()
        self.assertFalse(result.record_content["npc_response_silence_is_consent"])
        late_notice = PromotionCandidate(
            "npc:candidate-a", True, 3, 8, "no_response", (), (), None,
            (CandidateEvidence("evidence:a", "BP31", True, True, True, True),)
        )
        with self.assertRaises(PromotionBoardError):
            self._record(candidate_pool=(late_notice,) + self.candidates[1:])


if __name__ == "__main__":
    unittest.main()
