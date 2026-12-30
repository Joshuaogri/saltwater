"""Read-only BP03/BP33 civilian candidate profile adapter.

BP03 supplies person identity, occupation and skill claims. BP33 supplies
verified occupation-specific experience and qualification evidence. Unknown
experience remains unknown; only verified evidence can satisfy career gates.
"""
from __future__ import annotations

from decimal import Decimal
from numbers import Real
from typing import Any, Callable, Mapping


class BP33CandidateProfileError(RuntimeError):
    pass


class PostgresBP33CandidateProfileProvider:
    _CLAIMS_SQL = """
        SELECT claims.person_id, claims.attribute_code, claims.attribute_value,
               claims.claim_status, claims.confidence
        FROM sw_people.person_attribute_claim_current claims
        JOIN sw_people.population_state population
          ON population.person_id = claims.person_id
         AND population.life_status = 1
        JOIN sw_people.person_residence_current residence
          ON residence.person_id = claims.person_id
        WHERE claims.attribute_code IN ('occupation_ref', 'skill_ref')
          AND claims.claim_status = 'confirmed'
          AND claims.confidence >= %s
          AND claims.effective_tick <= %s
        ORDER BY claims.person_id, claims.attribute_code, claims.claim_id
    """
    _EVIDENCE_SQL = """
        SELECT evidence.person_id, evidence.occupation_id, evidence.evidence_kind,
               evidence.years_experience, evidence.qualification_ref
        FROM sw_hr.civilian_candidate_evidence evidence
        WHERE evidence.occupation_id = %s
          AND evidence.verification_status = 'verified'
          AND evidence.decision_tick <= %s
          AND NOT EXISTS (
              SELECT 1
              FROM sw_hr.civilian_candidate_evidence successor
              WHERE successor.supersedes_evidence_id = evidence.evidence_id
                AND successor.recorded_tick <= %s
          )
        ORDER BY evidence.person_id, evidence.evidence_kind, evidence.evidence_id
    """

    def __init__(self, connect: Callable[[], Any], *, minimum_confidence: float = 0.8):
        if not callable(connect):
            raise TypeError("connect must be a trusted read-only PostgreSQL connection factory")
        if type(minimum_confidence) not in (int, float) or not 0.0 <= minimum_confidence <= 1.0:
            raise ValueError("minimum_confidence must be between zero and one")
        self._connect = connect
        self._minimum_confidence = float(minimum_confidence)

    def candidates_for(self, *, requisition_id: str, occupation_id: str, world_tick: int):
        if not isinstance(requisition_id, str) or not requisition_id.strip():
            raise BP33CandidateProfileError("requisition_id is required")
        if not isinstance(occupation_id, str) or not occupation_id.strip():
            raise BP33CandidateProfileError("occupation_id is required")
        if type(world_tick) is not int or world_tick < 0:
            raise BP33CandidateProfileError("world_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._CLAIMS_SQL, (self._minimum_confidence, world_tick))
                    claim_rows = cur.fetchall()
                    cur.execute(self._EVIDENCE_SQL, (occupation_id, world_tick, world_tick))
                    evidence_rows = cur.fetchall()
        except Exception as exc:
            raise BP33CandidateProfileError("BP03/BP33 candidate evidence lookup unavailable") from exc

        profiles: dict[int, dict[str, Any]] = {}
        for row in claim_rows:
            if not isinstance(row, (tuple, list)) or len(row) != 5:
                raise BP33CandidateProfileError("BP03 returned a malformed attribute claim")
            person_id, code, value, status, confidence = row
            if type(person_id) is not int or person_id <= 0:
                raise BP33CandidateProfileError("BP03 returned a noncanonical person ID")
            if status != "confirmed" or not isinstance(confidence, (Real, Decimal)) or isinstance(confidence, bool) or confidence < self._minimum_confidence:
                continue
            profile = profiles.setdefault(person_id, {
                "person_ref": str(person_id),
                "occupation_ids": set(),
                "skill_ids": set(),
                "qualification_refs": set(),
            })
            if code == "occupation_ref":
                occupation = value if isinstance(value, str) else (
                    value.get("occupation_id") if isinstance(value, Mapping) else None
                )
                if not isinstance(occupation, str) or not occupation.strip():
                    raise BP33CandidateProfileError("BP03 returned an invalid occupation claim")
                profile["occupation_ids"].add(occupation)
            elif code == "skill_ref":
                skill = value if isinstance(value, str) else (
                    value.get("skill_id") if isinstance(value, Mapping) else None
                )
                if not isinstance(skill, str) or not skill.strip():
                    raise BP33CandidateProfileError("BP03 returned an invalid skill claim")
                profile["skill_ids"].add(skill)
            else:
                raise BP33CandidateProfileError("BP03 returned an unsupported candidate attribute")

        for row in evidence_rows:
            if not isinstance(row, (tuple, list)) or len(row) != 5:
                raise BP33CandidateProfileError("BP33 returned malformed candidate evidence")
            person_id, evidence_occupation, kind, years, qualification_ref = row
            if type(person_id) is not int or person_id <= 0 or evidence_occupation != occupation_id:
                raise BP33CandidateProfileError("BP33 returned noncanonical candidate evidence")
            profile = profiles.setdefault(person_id, {
                "person_ref": str(person_id),
                "occupation_ids": set(),
                "skill_ids": set(),
                "qualification_refs": set(),
            })
            if kind == "experience":
                if not isinstance(years, (Real, Decimal)) or isinstance(years, bool) or years < 0:
                    raise BP33CandidateProfileError("BP33 returned invalid verified experience")
                # Do not sum overlapping employment periods. The greatest verified
                # occupation-specific duration is the conservative usable value.
                current = profile.get("years_experience")
                profile["years_experience"] = float(years) if current is None else max(current, float(years))
            elif kind == "qualification":
                if not isinstance(qualification_ref, str) or not qualification_ref.strip():
                    raise BP33CandidateProfileError("BP33 returned an invalid verified qualification")
                profile["qualification_refs"].add(qualification_ref)
            else:
                raise BP33CandidateProfileError("BP33 returned an unknown evidence kind")

        return tuple(
            {
                "person_ref": profile["person_ref"],
                "skill_ids": tuple(sorted(profile["skill_ids"])),
                "years_experience": profile.get("years_experience"),
                "qualification_refs": tuple(sorted(profile["qualification_refs"])),
            }
            for person_id, profile in sorted(profiles.items())
            if profile.get("occupation_ids") == {occupation_id}
        )
