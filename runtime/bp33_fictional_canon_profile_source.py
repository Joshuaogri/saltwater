"""Deterministic fictional-canon civilian NPC profile source.

This module derives sourced occupation, skill, experience and qualification
profiles for EXISTING BP03 civilian residents only. It creates no people,
households, employers, residences, schedules or employment assignments.
It is a source adapter: callers must persist claims/evidence through the
BP03/BP33 owner writers under NPC Director authority.
"""
from __future__ import annotations

from dataclasses import dataclass
from hashlib import sha256
from typing import Iterable

from runtime.bp33_civilian_employment import (
    OCCUPATIONS, SKILLS, LEVEL_MIN_YEARS,
)


SOURCE_DATASET_ID = "SW-CIVILIAN-FICTIONAL-CANON-PROFILES-V1"
SOURCE_VERSION = 1
SOURCE_SEED = "saltwater-civilian-canon-profiles-2026-12-30-v1"
EVIDENCE_CLASS = "generated_fictional_canon"
CLAIM_CONFIDENCE = 0.95
RECORDED_BY = "npc-director:main"


@dataclass(frozen=True, slots=True)
class CivilianCanonProfile:
    person_id: int
    source_ref: str
    occupation_id: str
    specialisation: str
    career_level: str
    skill_ids: tuple[str, ...]
    years_experience: float
    qualification_refs: tuple[str, ...]
    evidence_class: str = EVIDENCE_CLASS

    def bp03_claims(self, *, effective_tick: int, source_event_id: int) -> tuple[dict, ...]:
        """Return complete BP03 owner-writer payloads for occupation and skills."""
        if type(effective_tick) is not int or effective_tick < 0 or type(source_event_id) is not int or source_event_id <= 0:
            raise ValueError("BP03 claim effective tick and source event ID are required")
        claims = [{
            "person_id": self.person_id,
            "attribute_code": "occupation_ref",
            "attribute_value": {"occupation_id": self.occupation_id},
            "claim_status": "confirmed",
            "confidence": CLAIM_CONFIDENCE,
            "effective_tick": effective_tick,
            "source_event_id": source_event_id,
            "supersedes_claim_id": None,
            "source_ref": self.source_ref + ":occupation",
            "actor_ref": RECORDED_BY,
            "reason": "Deterministic, user-approved fictional opening-world canon profile.",
        }]
        claims.extend({
            "person_id": self.person_id,
            "attribute_code": "skill_ref",
            "attribute_value": {"skill_id": skill},
            "claim_status": "confirmed",
            "confidence": CLAIM_CONFIDENCE,
            "effective_tick": effective_tick,
            "source_event_id": source_event_id,
            "supersedes_claim_id": None,
            "source_ref": self.source_ref + ":skill:" + skill,
            "actor_ref": RECORDED_BY,
            "reason": "Skill belongs to the deterministic fictional-canon occupation profile.",
        } for skill in self.skill_ids)
        return tuple(claims)

    def bp33_evidence(self, *, recorded_tick: int, decision_tick: int) -> tuple[dict, ...]:
        """Return BP33 experience and qualification evidence payloads.

        The caller supplies the current simulation tick and records these via
        BP33's append-only evidence writer. Generated canon is not source-
        documented real-world evidence and must retain its evidence_class.
        """
        if (type(recorded_tick) is not int or recorded_tick < 0
            or type(decision_tick) is not int or decision_tick < recorded_tick):
            raise ValueError("BP33 evidence requires valid recorded and decision ticks")
        records = [{
            "evidence_id": self.source_ref + ":experience",
            "person_id": self.person_id,
            "occupation_id": self.occupation_id,
            "evidence_kind": "experience",
            "years_experience": self.years_experience,
            "qualification_ref": None,
            "verification_status": "verified",
            "evidence_ref": self.source_ref + ":experience",
            "evidence_class": self.evidence_class,
            "recorded_tick": recorded_tick,
            "recorded_by": RECORDED_BY,
            "decision_tick": decision_tick,
            "decided_by": RECORDED_BY,
            "decision_reason": "NPC Director consistency-checked deterministic fictional-canon experience.",
            "supersedes_evidence_id": None,
            "idempotency_key": self.source_ref + ":experience",
        }]
        records.extend({
            "evidence_id": self.source_ref + ":qualification:" + qualification,
            "person_id": self.person_id,
            "occupation_id": self.occupation_id,
            "evidence_kind": "qualification",
            "years_experience": None,
            "qualification_ref": qualification,
            "verification_status": "verified",
            "evidence_ref": self.source_ref + ":qualification:" + qualification,
            "evidence_class": self.evidence_class,
            "recorded_tick": recorded_tick,
            "recorded_by": RECORDED_BY,
            "decision_tick": decision_tick,
            "decided_by": RECORDED_BY,
            "decision_reason": "NPC Director consistency-checked fictional credential in approved game canon.",
            "supersedes_evidence_id": None,
            "idempotency_key": self.source_ref + ":qualification:" + qualification,
        } for qualification in self.qualification_refs)
        return tuple(records)


def _digest(person_id: int, purpose: str) -> bytes:
    return sha256(
        f"{SOURCE_SEED}|{SOURCE_VERSION}|{person_id}|{purpose}".encode("utf-8")
    ).digest()


def _pick(values: tuple, person_id: int, purpose: str):
    return values[int.from_bytes(_digest(person_id, purpose)[:8], "big") % len(values)]


def build_civilian_canon_profiles(
    person_ids: Iterable[int],
    *,
    excluded_person_ids: Iterable[int] = (),
) -> tuple[CivilianCanonProfile, ...]:
    """Build stable profiles for supplied canonical civilian resident IDs.

    person_ids MUST come from BP03's current-residence + living-population
    join. This function deliberately does not query or create identities.
    Exclusions allow the host to enforce the authoritative player binding.
    """
    if person_ids is None:
        raise TypeError("existing civilian person IDs are required")
    excluded = set(excluded_person_ids)
    if any(type(value) is not int or value <= 0 for value in excluded):
        raise ValueError("excluded person IDs must be positive canonical integers")
    supplied = list(person_ids)
    if any(type(value) is not int or value <= 0 for value in supplied):
        raise ValueError("person IDs must be positive canonical integers")
    if len(supplied) != len(set(supplied)):
        raise ValueError("duplicate civilian person IDs are not allowed")

    occupations = tuple(sorted(OCCUPATIONS, key=lambda item: item.occupation_id))
    skills_catalogue = tuple(sorted(SKILLS))
    profiles = []
    for person_id in sorted(set(supplied) - excluded):
        occupation = _pick(occupations, person_id, "occupation")
        raw_years = int.from_bytes(_digest(person_id, "experience")[:4], "big") % 1601
        years = round(raw_years / 100, 2)  # 0.00 through 16.00
        career_level = max(
            (level for level, minimum in LEVEL_MIN_YEARS.items() if years >= minimum),
            key=lambda level: LEVEL_MIN_YEARS[level],
        )
        skills = set(occupation.minimum_skills)
        for skill in skills_catalogue:
            if skill not in skills and _digest(person_id, "skill:" + skill)[0] < 24:
                skills.add(skill)
        qualification_refs = (
            (f"SW-CANON-QUAL:{occupation.occupation_id}:CORE",)
            if occupation.regulated else ()
        )
        profiles.append(CivilianCanonProfile(
            person_id=person_id,
            source_ref=f"{SOURCE_DATASET_ID}:v{SOURCE_VERSION}:person:{person_id}",
            occupation_id=occupation.occupation_id,
            specialisation=_pick(occupation.specialisations, person_id, "specialisation"),
            career_level=career_level,
            skill_ids=tuple(sorted(skills)),
            years_experience=years,
            qualification_refs=qualification_refs,
        ))
    return tuple(profiles)
