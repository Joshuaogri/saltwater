import unittest

from runtime.bp33_civilian_requisition_matcher import (
    BP33CivilianRequisitionMatcher,
    BP33RequisitionMatchingError,
)


class BP33CivilianRequisitionMatcherTests(unittest.TestCase):
    def setUp(self):
        self.requisition = {
            "requisition_id": "REQ-RET-001",
            "requisition_status": "open",
            "employer_ref": "BUS-RET-001",
            "role_title": "Retail assistant",
            "occupation_id": "OCC-RET-001",
            "specialisation": "customer service",
            "career_level": "entry",
            "skill_ids": ("communication", "customer_service"),
            "qualification_refs": (),
            "schedule_template_id": "standard_day",
            "weekly_hours": 40,
        }

    def matcher(self, candidates, *, verify=lambda person, occupation, quals: True, requisition=None):
        return BP33CivilianRequisitionMatcher(
            next_open_requisition=lambda **kwargs: self.requisition if requisition is None else requisition,
            candidates_for=lambda **kwargs: candidates,
            verify_qualifications=verify,
        )

    def test_selects_existing_eligible_candidate_deterministically(self):
        matcher = self.matcher([
            {"person_ref": "2", "years_experience": 4,
             "skill_ids": ["communication", "customer_service"]},
            {"person_ref": "1", "years_experience": 1,
             "skill_ids": ["communication", "customer_service"]},
        ])
        result = matcher.next_assignment(world_tick=25)
        self.assertEqual(result["person_ref"], "1")
        self.assertEqual(result["employer_ref"], "BUS-RET-001")
        self.assertEqual(result["start_tick"], 25)
        self.assertEqual(result["idempotency_key"], "bp33:hire:REQ-RET-001:1")

    def test_equal_fit_candidates_rotate_by_simulation_tick(self):
        candidates = [
            {"person_ref": "9", "years_experience": 1,
             "skill_ids": ["communication", "customer_service"]},
            {"person_ref": "2", "years_experience": 1,
             "skill_ids": ["communication", "customer_service"]},
            {"person_ref": "5", "years_experience": 1,
             "skill_ids": ["communication", "customer_service"]},
        ]
        matcher = self.matcher(candidates)
        self.assertEqual(matcher.next_assignment(world_tick=0)["person_ref"], "2")
        self.assertEqual(matcher.next_assignment(world_tick=1)["person_ref"], "5")
        self.assertEqual(matcher.next_assignment(world_tick=2)["person_ref"], "9")
        self.assertEqual(matcher.next_assignment(world_tick=3)["person_ref"], "2")
        # Replaying the same tick produces the same candidate and idempotency key.
        first = matcher.next_assignment(world_tick=1)
        replay = matcher.next_assignment(world_tick=1)
        self.assertEqual(first, replay)

    def test_best_fit_experience_cohort_takes_priority_over_rotation(self):
        candidates = [
            {"person_ref": "1", "years_experience": 4,
             "skill_ids": ["communication", "customer_service"]},
            {"person_ref": "2", "years_experience": 0,
             "skill_ids": ["communication", "customer_service"]},
        ]
        matcher = self.matcher(candidates)
        self.assertEqual(matcher.next_assignment(world_tick=0)["person_ref"], "2")
        self.assertEqual(matcher.next_assignment(world_tick=999)["person_ref"], "2")

    def test_qualification_verifier_receives_numeric_bp03_person_id(self):
        calls = []
        matcher = self.matcher(
            [{"person_ref": "17", "years_experience": 0,
              "skill_ids": ["communication", "customer_service"]}],
            verify=lambda person_id, occupation, quals: calls.append(person_id) or True,
        )
        matcher.next_assignment(world_tick=1)
        self.assertEqual(calls, [17])
        self.assertIs(type(calls[0]), int)

    def test_rejects_noncanonical_bp03_person_reference(self):
        matcher = self.matcher([{"person_ref": "BP03:PERSON:1", "years_experience": 1,
                                 "skill_ids": ["communication", "customer_service"]}])
        with self.assertRaises(BP33RequisitionMatchingError):
            matcher.next_assignment(world_tick=1)

    def test_rejects_noncanonical_leading_zero_person_reference(self):
        matcher = self.matcher([{"person_ref": "01", "years_experience": 1,
                                 "skill_ids": ["communication", "customer_service"]}])
        with self.assertRaises(BP33RequisitionMatchingError):
            matcher.next_assignment(world_tick=1)

    def test_rejects_missing_required_skills(self):
        matcher = self.matcher([{"person_ref": "1", "years_experience": 0,
                                 "skill_ids": ["communication"]}])
        self.assertIsNone(matcher.next_assignment(world_tick=1))

    def test_rejects_candidate_with_unknown_experience_without_crashing(self):
        matcher = self.matcher([{"person_ref": "1", "years_experience": None,
                                 "skill_ids": ["communication", "customer_service"]}])
        self.assertIsNone(matcher.next_assignment(world_tick=1))

    def test_requires_verified_bp33_qualification_evidence_before_external_check(self):
        req = dict(self.requisition, qualification_refs=("CERT-1",))
        calls = []
        matcher = self.matcher(
            [{"person_ref": "1", "years_experience": 0,
              "skill_ids": ["communication", "customer_service"],
              "qualification_refs": ()}],
            verify=lambda *args: calls.append(args) or True, requisition=req,
        )
        self.assertIsNone(matcher.next_assignment(world_tick=1))
        self.assertEqual(calls, [])

    def test_accepts_verified_candidate_qualification_then_external_verification(self):
        req = dict(self.requisition, qualification_refs=("CERT-1",))
        calls = []
        matcher = self.matcher(
            [{"person_ref": "1", "years_experience": 0,
              "skill_ids": ["communication", "customer_service"],
              "qualification_refs": ["CERT-1"]}],
            verify=lambda *args: calls.append(args) or True, requisition=req,
        )
        self.assertEqual(matcher.next_assignment(world_tick=1)["person_ref"], "1")
        self.assertEqual(calls, [(1, "OCC-RET-001", ("CERT-1",))])

    def test_rejects_unverified_qualifications(self):
        req = dict(self.requisition, qualification_refs=("QUAL-1",))
        matcher = self.matcher([{"person_ref": "1", "years_experience": 0,
                                 "skill_ids": ["communication", "customer_service"]}],
                               verify=lambda *args: False, requisition=req)
        self.assertIsNone(matcher.next_assignment(world_tick=1))

    def test_candidate_provider_failure_fails_closed(self):
        matcher = BP33CivilianRequisitionMatcher(
            next_open_requisition=lambda **kwargs: self.requisition,
            candidates_for=lambda **kwargs: (_ for _ in ()).throw(RuntimeError("offline")),
            verify_qualifications=lambda *args: True,
        )
        with self.assertRaises(BP33RequisitionMatchingError):
            matcher.next_assignment(world_tick=1)

    def test_invalid_requisition_fails_closed(self):
        matcher = self.matcher([], requisition={"requisition_status": "closed"})
        with self.assertRaises(BP33RequisitionMatchingError):
            matcher.next_assignment(world_tick=1)

    def test_no_open_requisition_is_idle(self):
        matcher = self.matcher([])
        matcher._next_requisition = lambda **kwargs: None
        self.assertIsNone(matcher.next_assignment(world_tick=1))


if __name__ == "__main__":
    unittest.main()
