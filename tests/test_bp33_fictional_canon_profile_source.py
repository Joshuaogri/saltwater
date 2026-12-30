from runtime.bp33_fictional_canon_profile_source import (
    EVIDENCE_CLASS,
    SOURCE_DATASET_ID,
    build_civilian_canon_profiles,
)
from runtime.bp33_civilian_employment import OCCUPATION_BY_ID


def test_profile_source_is_deterministic_and_uses_existing_people_only():
    first = build_civilian_canon_profiles([9, 2, 7, 4])
    second = build_civilian_canon_profiles([4, 7, 2, 9])
    assert first == second
    assert [profile.person_id for profile in first] == [2, 4, 7, 9]
    assert all(profile.source_ref.startswith(SOURCE_DATASET_ID) for profile in first)


def test_profile_source_excludes_player_binding_without_creating_replacements():
    profiles = build_civilian_canon_profiles(
        [1, 2, 3], excluded_person_ids=[2]
    )
    assert [profile.person_id for profile in profiles] == [1, 3]


def test_profile_claims_and_evidence_are_sourced_and_owner_scoped():
    profile = build_civilian_canon_profiles([17])[0]
    claims = profile.bp03_claims(effective_tick=0, source_event_id=1)
    evidence = profile.bp33_evidence(recorded_tick=0, decision_tick=0)
    assert {claim["attribute_code"] for claim in claims} == {"occupation_ref", "skill_ref"}
    assert all(claim["claim_status"] == "confirmed" for claim in claims)
    assert all(claim["source_ref"].startswith(profile.source_ref) for claim in claims)
    assert evidence and all(item["evidence_class"] == EVIDENCE_CLASS for item in evidence)
    assert all(item["verification_status"] == "verified" for item in evidence)
    assert all(item["recorded_by"] == "npc-director:main" for item in evidence)
    assert all(item["decision_tick"] == 0 and item["decided_by"] == "npc-director:main" for item in evidence)
    assert all(item["idempotency_key"] == item["evidence_id"] for item in evidence)
    assert all(claim["effective_tick"] == 0 and claim["source_event_id"] == 1 for claim in claims)


def test_profiles_meet_occupation_skill_and_regulated_qualification_contracts():
    profiles = build_civilian_canon_profiles(range(1, 1001))
    assert len(profiles) == 1000
    for profile in profiles:
        occupation = OCCUPATION_BY_ID[profile.occupation_id]
        assert set(occupation.minimum_skills).issubset(profile.skill_ids)
        assert profile.career_level in occupation.career_levels
        assert 0 <= profile.years_experience <= 16
        if occupation.regulated:
            assert profile.qualification_refs == (
                f"SW-CANON-QUAL:{profile.occupation_id}:CORE",
            )
        else:
            assert profile.qualification_refs == ()


def test_duplicate_or_noncanonical_person_ids_are_rejected():
    import pytest

    with pytest.raises(ValueError):
        build_civilian_canon_profiles([1, 1])
    with pytest.raises(ValueError):
        build_civilian_canon_profiles([0])


def test_full_opening_civilian_cohort_generates_one_stable_profile_per_existing_id():
    profiles = build_civilian_canon_profiles(range(1, 9001))
    assert len(profiles) == 9000
    assert len({profile.person_id for profile in profiles}) == 9000
    assert len({profile.source_ref for profile in profiles}) == 9000
    assert {profile.occupation_id for profile in profiles} == set(OCCUPATION_BY_ID)
    assert all(not hasattr(profile, field) for field in (
        "age", "date_of_birth", "sex", "gender", "ethnicity", "nationality",
        "household_id", "employer_ref", "residence_ref",
    ))
