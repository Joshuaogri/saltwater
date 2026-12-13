"""Read-only BP03 civilian candidate profile adapter for BP33.

Only current, confirmed, high-confidence BP03 occupation and skill claims are
used. BP03 has no authoritative years-of-experience attribute in this schema,
so this adapter deliberately returns years_experience=None. The matcher will
not treat an unverified experience value as zero or infer it.
"""
from __future__ import annotations

from decimal import Decimal
from numbers import Real
from typing import Any, Callable, Mapping


class BP33CandidateProfileError(RuntimeError):
    pass


class PostgresBP33CandidateProfileProvider:
    _SQL = """
        SELECT person_id, attribute_code, attribute_value, claim_status, confidence
        FROM sw_people.person_attribute_claim_current
        WHERE attribute_code IN ('occupation_ref', 'skill_ref')
          AND claim_status = 'confirmed'
          AND confidence >= %s
          AND effective_tick <= %s
        ORDER BY person_id, attribute_code, claim_id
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
                    cur.execute(self._SQL, (self._minimum_confidence, world_tick))
                    rows = cur.fetchall()
        except Exception as exc:
            raise BP33CandidateProfileError("BP03 candidate claim lookup unavailable") from exc

        profiles: dict[int, dict[str, Any]] = {}
        for row in rows:
            if not isinstance(row, (tuple, list)) or len(row) != 5:
                raise BP33CandidateProfileError("BP03 returned a malformed attribute claim")
            person_id, code, value, status, confidence = row
            if type(person_id) is not int or person_id <= 0:
                raise BP33CandidateProfileError("BP03 returned a noncanonical person ID")
            if status != "confirmed" or not isinstance(confidence, (Real, Decimal)) or isinstance(confidence, bool) or confidence < self._minimum_confidence:
                continue
            profile = profiles.setdefault(person_id, {"person_ref": str(person_id), "skill_ids": set()})
            if code == "occupation_ref":
                # The schema stores sourced JSON. Accept only a direct string
                # reference; do not infer identifiers from arbitrary objects.
                if isinstance(value, str) and value == occupation_id:
                    profile["occupation_match"] = True
                elif isinstance(value, Mapping) and value.get("occupation_id") == occupation_id:
                    profile["occupation_match"] = True
            elif code == "skill_ref":
                skill = value if isinstance(value, str) else (
                    value.get("skill_id") if isinstance(value, Mapping) else None
                )
                if isinstance(skill, str) and skill.strip():
                    profile["skill_ids"].add(skill)

        return tuple(
            {
                "person_ref": profile["person_ref"],
                "skill_ids": tuple(sorted(profile["skill_ids"])),
                "years_experience": None,
            }
            for person_id, profile in sorted(profiles.items())
            if profile.get("occupation_match") is True
        )
