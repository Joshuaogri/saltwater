"""Read-only BP33 open civilian requisition provider."""
from __future__ import annotations

from decimal import Decimal
from numbers import Real
from typing import Any, Callable, Mapping


class BP33RequisitionProviderError(RuntimeError):
    pass


class PostgresBP33CivilianRequisitionProvider:
    _SQL = """
        SELECT requisition_id, employer_business_id, employer_organisation_id,
               role_title, occupation_id, specialisation, career_level,
               skill_ids, qualification_refs, schedule_template_id, weekly_hours,
               requisition_status
        FROM sw_hr.civilian_requisition
        WHERE requisition_status = 'open' AND opened_tick <= %s
        ORDER BY opened_tick, requisition_id
        LIMIT 1
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted read-only PostgreSQL connection factory")
        self._connect = connect

    def next_open_requisition(self, *, world_tick: int) -> Mapping[str, Any] | None:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33RequisitionProviderError("world_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._SQL, (world_tick,))
                    row = cur.fetchone()
        except Exception as exc:
            raise BP33RequisitionProviderError("BP33 open requisition lookup unavailable") from exc
        if row is None:
            return None
        if not isinstance(row, (tuple, list)) or len(row) != 12:
            raise BP33RequisitionProviderError("BP33 returned a malformed requisition")
        (requisition_id, business_id, organisation_id, role_title, occupation_id,
         specialisation, career_level, skills, qualifications, schedule_template_id,
         weekly_hours, status) = row
        if (not isinstance(requisition_id, str) or not requisition_id.strip()
            or (business_id is None) == (organisation_id is None)
            or not isinstance(business_id if business_id is not None else organisation_id, str)
            or not all(isinstance(value, str) and value.strip() for value in
                (role_title, occupation_id, specialisation, career_level, schedule_template_id))
            or status != "open"):
            raise BP33RequisitionProviderError("BP33 requisition identity or state is invalid")
        if not isinstance(skills, (tuple, list)) or not isinstance(qualifications, (tuple, list)):
            raise BP33RequisitionProviderError("BP33 requisition skill and qualification arrays are invalid")
        if any(not isinstance(x, str) or not x.strip() for x in (*skills, *qualifications)):
            raise BP33RequisitionProviderError("BP33 requisition contains invalid requirements")
        if not isinstance(weekly_hours, (Real, Decimal)) or isinstance(weekly_hours, bool) or not 0 < weekly_hours <= 80:
            raise BP33RequisitionProviderError("BP33 requisition weekly hours are invalid")
        return {
            "requisition_id": requisition_id,
            "employer_ref": business_id if business_id is not None else organisation_id,
            "role_title": role_title,
            "occupation_id": occupation_id,
            "specialisation": specialisation,
            "career_level": career_level,
            "skill_ids": tuple(skills),
            "qualification_refs": tuple(qualifications),
            "schedule_template_id": schedule_template_id,
            "weekly_hours": float(weekly_hours),
            "requisition_status": status,
        }


class PostgresBP33CivilianQualificationVerifier:
    """Re-check that each required civilian credential is verified in BP33.

    BP32 is the police academy qualification authority; civilian credentials
    are verified in BP33's own evidence register and must not be conflated.
    A recorded successor supersedes its predecessor from the successor's
    recorded simulation tick, irrespective of the successor's decision status.
    """
    _SQL = """
        SELECT count(DISTINCT evidence.qualification_ref)
        FROM sw_hr.civilian_candidate_evidence evidence
        CROSS JOIN sw_runtime.state runtime
        WHERE runtime.singleton = true
          AND evidence.person_id = %s
          AND evidence.occupation_id = %s
          AND evidence.evidence_kind = 'qualification'
          AND evidence.verification_status = 'verified'
          AND evidence.qualification_ref = ANY(%s)
          AND NOT EXISTS (
              SELECT 1
              FROM sw_hr.civilian_candidate_evidence successor
              WHERE successor.supersedes_evidence_id = evidence.evidence_id
                AND successor.recorded_tick <= runtime.world_tick
          )
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted read-only PostgreSQL connection factory")
        self._connect = connect

    def __call__(self, person_id: int, occupation_id: str, qualification_refs: tuple[str, ...]) -> bool:
        if type(person_id) is not int or person_id <= 0:
            return False
        if not isinstance(occupation_id, str) or not occupation_id.strip():
            return False
        if not isinstance(qualification_refs, tuple) or any(
            not isinstance(ref, str) or not ref.strip() for ref in qualification_refs
        ):
            return False
        if not qualification_refs:
            return True
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._SQL, (person_id, occupation_id, list(qualification_refs)))
                    row = cur.fetchone()
        except Exception as exc:
            raise BP33RequisitionProviderError("BP33 civilian qualification verification unavailable") from exc
        return bool(row and type(row[0]) is int and row[0] == len(set(qualification_refs)))


class PostgresBP33CivilianRequisitionLifecycleWriter:
    """Complete a vacancy only after its canonical BP33 employment exists."""
    _FILL_SQL = """
        SELECT requisition_id, requisition_status, replayed
        FROM sw_hr.fill_civilian_requisition(%s,%s,%s::bigint,%s::bigint,%s,%s,%s,%s)
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted sw_game_command connection factory")
        self._connect = connect

    def fill(self, *, requisition_id: str, employment_id: str, world_tick: int,
             actor_ref: str, idempotency_key: str) -> bool:
        if (not isinstance(requisition_id, str) or not requisition_id.strip()
            or not isinstance(employment_id, str) or not employment_id.strip()
            or type(world_tick) is not int or world_tick < 0
            or not isinstance(actor_ref, str) or not actor_ref.startswith("npc-director:")
            or not isinstance(idempotency_key, str) or not idempotency_key.strip()):
            raise BP33RequisitionProviderError("invalid BP33 vacancy fill request")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._FILL_SQL, (
                        requisition_id, employment_id, world_tick, world_tick,
                        actor_ref, f"bp33:requisition:{requisition_id}",
                        "gameplay_action", idempotency_key,
                    ))
                    row = cur.fetchone()
        except Exception as exc:
            raise BP33RequisitionProviderError("BP33 requisition fill transition unavailable") from exc
        if not row or len(row) != 3 or row[0] != requisition_id or row[1] != "filled" or type(row[2]) is not bool:
            raise BP33RequisitionProviderError("BP33 requisition fill transition returned an invalid result")
        return row[2]
