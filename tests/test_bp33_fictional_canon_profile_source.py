import pytest

import runtime.bp33_fictional_canon_profile_source as source
from runtime.bp33_civilian_employment import OCCUPATION_BY_ID


def _build(monkeypatch, person_ids, *, excluded_person_ids=()):
    monkeypatch.setattr(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    return source.build_civilian_canon_profiles(
        person_ids,
        excluded_person_ids=excluded_person_ids,
        policy_approval_ref="TEST-APPROVED-POLICY",
        eligibility_source_ref="TEST-ELIGIBILITY-SOURCE",
    )


def test_generation_is_disabled_until_explicit_user_policy_approval():
    with pytest.raises(PermissionError):
        source.build_civilian_canon_profiles([1], policy_approval_ref="UNAPPROVED")


def test_eligibility_source_provenance_is_mandatory_after_approval(monkeypatch):
    monkeypatch.setattr(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    with pytest.raises(ValueError):
        source.build_civilian_canon_profiles([1], policy_approval_ref="TEST-APPROVED-POLICY")

def test_profile_source_is_deterministic_and_uses_only_supplied_eligible_people(monkeypatch):
    first = _build(monkeypatch, [9, 2, 7, 4])
    second = _build(monkeypatch, [4, 7, 2, 9])
    assert first == second
    assert [profile.person_id for profile in first] == [2, 4, 7, 9]
    assert all(profile.source_ref.startswith(source.SOURCE_DATASET_ID) for profile in first)


def test_profile_source_excludes_player_binding_without_creating_replacements(monkeypatch):
    profiles = _build(monkeypatch, [1, 2, 3], excluded_person_ids=[2])
    assert [profile.person_id for profile in profiles] == [1, 3]


def test_profile_claims_and_evidence_are_sourced_and_owner_scoped(monkeypatch):
    profile = _build(monkeypatch, [17])[0]
    claims = profile.bp03_claims(effective_tick=0, source_event_id=1)
    evidence = profile.bp33_evidence(recorded_tick=0, decision_tick=0)
    assert {claim["attribute_code"] for claim in claims} == {"occupation_ref", "skill_ref"}
    assert all(claim["claim_status"] == "confirmed" for claim in claims)
    assert all(claim["source_ref"].startswith(profile.source_ref) for claim in claims)
    assert all(claim["actor_ref"] == "npc-director:main" for claim in claims)
    assert evidence and all(item["evidence_class"] == source.EVIDENCE_CLASS for item in evidence)
    assert all(item["verification_status"] == "verified" for item in evidence)
    assert all(item["recorded_by"] == "npc-director:main" for item in evidence)
    assert all(item["decision_tick"] == 0 and item["decided_by"] == "npc-director:main" for item in evidence)
    assert all(item["idempotency_key"] == item["evidence_id"] for item in evidence)
    assert all(claim["effective_tick"] == 0 and claim["source_event_id"] == 1 for claim in claims)
    assert all("TEST-APPROVED-POLICY" in claim["reason"] for claim in claims)
    assert "TEST-ELIGIBILITY-SOURCE" in profile.source_ref


def test_profiles_meet_occupation_skill_and_regulated_qualification_contracts(monkeypatch):
    profiles = _build(monkeypatch, range(1, 1001))
    assert len(profiles) == 1000
    for profile in profiles:
        occupation = OCCUPATION_BY_ID[profile.occupation_id]
        assert set(occupation.minimum_skills).issubset(profile.skill_ids)
        assert profile.career_level in occupation.career_levels
        assert 0 <= profile.years_experience <= 16
        assert profile.qualification_refs == occupation.required_qualification_refs


def test_duplicate_or_noncanonical_person_ids_are_rejected(monkeypatch):
    monkeypatch.setattr(source, "APPROVED_PROFILE_POLICY_REF", "TEST-APPROVED-POLICY")
    with pytest.raises(ValueError):
        source.build_civilian_canon_profiles([1, 1], policy_approval_ref="TEST-APPROVED-POLICY", eligibility_source_ref="TEST-ELIGIBILITY-SOURCE")
    with pytest.raises(ValueError):
        source.build_civilian_canon_profiles([0], policy_approval_ref="TEST-APPROVED-POLICY", eligibility_source_ref="TEST-ELIGIBILITY-SOURCE")


def test_only_preapproved_eligible_worker_subset_is_profiled(monkeypatch):
    profiles = _build(monkeypatch, [1, 2, 3, 4], excluded_person_ids=[2, 4])
    assert [profile.person_id for profile in profiles] == [1, 3]
    assert all(not hasattr(profile, field) for field in (
        "age", "date_of_birth", "sex", "gender", "ethnicity", "nationality",
        "household_id", "employer_ref", "residence_ref",
    ))
