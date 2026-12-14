"""Thin BP33 adapter for the controlled civilian employment database writer.

This adapter calls only the approved SECURITY DEFINER function. It never writes
employment tables directly and is intentionally not composed into the live player
application until proposal 0285/0286 are separately authorised and installed.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable


class CivilianEmploymentStoreError(RuntimeError):
    """A safe, non-sensitive failure from the BP33 employment writer."""


@dataclass(frozen=True, slots=True)
class EmploymentStartResult:
    employment_id: str
    employment_status: str
    replayed: bool


class PostgresCivilianEmploymentWriter:
    """Call the canonical BP33 start function through a trusted connection factory.

    The connection must already run with the restricted sw_game_command role.
    No role changes, table DML, identity creation, or implicit BP03/BP04 lookup
    are performed here; the database function validates canonical references.
    """

    _SQL = """
        SELECT employment_id, employment_status, replayed
        FROM sw_hr.start_civilian_employment(
            %s, %s::integer, %s, %s, %s, %s, %s, %s::bigint, %s::bigint, %s,
            %s, %s, %s, %s, %s, %s, %s::text[], %s::text[], %s, %s::numeric
        )
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def start(
        self,
        *,
        employment_id: str,
        person_id: int,
        employer_business_id: str | None,
        employer_organisation_id: str | None,
        establishment_id: str | None,
        role_title: str,
        employment_status: str,
        effective_from_tick: int,
        recorded_tick: int,
        source_ref: str,
        actor_ref: str,
        evidence_class: str,
        idempotency_key: str,
        occupation_id: str,
        specialisation: str,
        career_level: str,
        skill_ids: tuple[str, ...],
        qualification_refs: tuple[str, ...],
        schedule_template_id: str,
        weekly_hours: float,
    ) -> EmploymentStartResult:
        """Start or idempotently replay one employment through the DB function."""
        values = (
            employment_id, person_id, employer_business_id,
            employer_organisation_id, establishment_id, role_title,
            employment_status, effective_from_tick, recorded_tick, source_ref,
            actor_ref, evidence_class, idempotency_key, occupation_id,
            specialisation, career_level, list(skill_ids),
            list(qualification_refs), schedule_template_id, weekly_hours,
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._SQL, values)
                    row = cur.fetchone()
        except Exception as exc:
            # Database messages may contain protected values; callers receive
            # a stable error and can log only the exception type if required.
            raise CivilianEmploymentStoreError(
                "BP33 civilian employment writer unavailable or request rejected"
            ) from exc
        if not row or len(row) != 3:
            raise CivilianEmploymentStoreError(
                "BP33 civilian employment writer returned no valid result"
            )
        employment_id_result, status_result, replayed = row
        if not isinstance(employment_id_result, str) or not isinstance(status_result, str) or type(replayed) is not bool:
            raise CivilianEmploymentStoreError(
                "BP33 civilian employment writer returned an invalid result"
            )
        return EmploymentStartResult(
            employment_id=employment_id_result,
            employment_status=status_result,
            replayed=replayed,
        )
