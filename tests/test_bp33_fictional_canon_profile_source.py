import unittest
from unittest.mock import patch

import runtime.bp33_fictional_canon_profile_source as source
from runtime.bp33_civilian_employment import OCCUPATION_BY_ID


class FictionalCanonProfileSourceTests(unittest.TestCase):
    POLICY = "TEST-APPROVED-POLICY"
    ELIGIBILITY = "TEST-ELIGIBILITY-SOURCE"

    def build(self, person_ids, *, excluded_person_ids=()):
        return source.build_civilian_canon_profiles(
            person_ids,
            excluded_person_ids=excluded_person_ids,
            policy_approval_ref=self.POLICY,
            eligibility_source_ref=self.ELIGIBILITY,
        )

    def test_generation_uses_the_explicitly_approved_fictional_canon_policy(self):
        self.assertEqual(
            source.APPROVED_PROFILE_POLICY_REF,
            "CHAT-AUTHORIZATION-2026-12-30-FICTIONAL-CANON-PROFILES",
        )
        profiles = source.build_civilian_canon_profiles(
            [17, 23],
            policy_approval_ref=source.APPROVED_PROFILE_POLICY_REF,
            eligibility_source_ref=self.ELIGIBILITY,
        )
        self.assertEqual([profile.person_id for profile in profiles], [17, 23])
        self.assertTrue(all(profile.policy_approval_ref == source.APPROVED_PROFILE_POLICY_REF for profile in profiles))
        self.assertTrue(all(profile.eligibility_source_ref == self.ELIGIBILITY for profile in profiles))

    @patch.object(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    def test_eligibility_source_provenance_is_mandatory_after_approval(self):
        with self.assertRaises(ValueError):
            source.build_civilian_canon_profiles([1], policy_approval_ref=self.POLICY)

    @patch.object(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    def test_profile_source_is_deterministic_and_uses_only_supplied_eligible_people(self):
        first = self.build([9, 2, 7, 4])
        second = self.build([4, 7, 2, 9])
        self.assertEqual(first, second)
        self.assertEqual([profile.person_id for profile in first], [2, 4, 7, 9])
        self.assertTrue(all(profile.source_ref.startswith(source.SOURCE_DATASET_ID) for profile in first))

    @patch.object(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    def test_profile_source_excludes_player_binding_without_creating_replacements(self):
        profiles = self.build([1, 2, 3], excluded_person_ids=[2])
        self.assertEqual([profile.person_id for profile in profiles], [1, 3])

    @patch.object(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    def test_profile_claims_and_evidence_are_sourced_and_owner_scoped(self):
        profile = self.build([17])[0]
        claims = profile.bp03_claims(effective_tick=0, source_event_id=1)
        evidence = profile.bp33_evidence(recorded_tick=0, decision_tick=0)
        self.assertEqual({claim["attribute_code"] for claim in claims}, {"occupation_ref", "skill_ref"})
        self.assertTrue(all(claim["claim_status"] == "confirmed" for claim in claims))
        self.assertTrue(all(claim["source_ref"].startswith(profile.source_ref) for claim in claims))
        self.assertTrue(all(claim["actor_ref"] == "npc-director:main" for claim in claims))
        self.assertTrue(evidence and all(item["evidence_class"] == source.EVIDENCE_CLASS for item in evidence))
        self.assertTrue(all(item["verification_status"] == "verified" for item in evidence))
        self.assertTrue(all(item["recorded_by"] == "npc-director:main" for item in evidence))
        self.assertTrue(all(item["decision_tick"] == 0 and item["decided_by"] == "npc-director:main" for item in evidence))
        self.assertTrue(all(item["idempotency_key"] == item["evidence_id"] for item in evidence))
        self.assertTrue(all(claim["effective_tick"] == 0 and claim["source_event_id"] == 1 for claim in claims))
        self.assertTrue(all(self.POLICY in claim["reason"] for claim in claims))
        self.assertIn(self.ELIGIBILITY, profile.source_ref)

    @patch.object(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    def test_profiles_meet_occupation_skill_and_regulated_qualification_contracts(self):
        profiles = self.build(range(1, 1001))
        self.assertEqual(len(profiles), 1000)
        for profile in profiles:
            occupation = OCCUPATION_BY_ID[profile.occupation_id]
            self.assertTrue(set(occupation.minimum_skills).issubset(profile.skill_ids))
            self.assertIn(profile.career_level, occupation.career_levels)
            self.assertGreaterEqual(profile.years_experience, 0)
            self.assertLessEqual(profile.years_experience, 16)
            self.assertEqual(profile.qualification_refs, occupation.required_qualification_refs)

    @patch.object(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    def test_duplicate_or_noncanonical_person_ids_are_rejected(self):
        with self.assertRaises(ValueError):
            self.build([1, 1])
        with self.assertRaises(ValueError):
            self.build([0])

    @patch.object(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    def test_only_preapproved_eligible_worker_subset_is_profiled(self):
        profiles = self.build([1, 2, 3, 4], excluded_person_ids=[2, 4])
        self.assertEqual([profile.person_id for profile in profiles], [1, 3])
        for profile in profiles:
            for field in ("age", "date_of_birth", "sex", "gender", "ethnicity", "nationality", "household_id", "employer_ref", "residence_ref"):
                self.assertFalse(hasattr(profile, field))


if __name__ == "__main__":
    unittest.main()