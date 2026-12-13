"""Thin PostgreSQL adapter for BP33 explicit civilian weekly shifts.

Writes only through the controlled SECURITY DEFINER function introduced by
proposal 0289. Reads are scoped to an existing employment record and tick.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable

from runtime.bp33_civilian_roster import WeeklyShift


class CivilianRosterStoreError(RuntimeError):
    """Safe BP33 roster persistence failure."""


@dataclass(frozen=True, slots=True)
class WeeklyShiftRecordResult:
    shift_id: str
    replayed: bool


class PostgresCivilianRosterStore:
    _RECORD_SQL = """
        SELECT shift_id, replayed
        FROM sw_hr.record_civilian_weekly_shift(
            %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s
        )
    """
    _LIST_SQL = """
        SELECT s.shift_id, s.employment_id, e.person_id,
               COALESCE(e.employer_business_id, e.employer_organisation_id),
               s.day_of_week, s.start_minute, s.end_minute,
               s.effective_from_tick, s.effective_to_tick
        FROM sw_hr.employment_weekly_shift AS s
        JOIN sw_hr.employment AS e ON e.employment_id=s.employment_id
        WHERE s.employment_id=%s
          AND s.effective_from_tick<=%s
          AND (s.effective_to_tick IS NULL OR s.effective_to_tick>%s)
        ORDER BY s.day_of_week,s.start_minute,s.shift_id
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def record_shift(
        self,
        shift: WeeklyShift,
        *,
        recorded_tick: int,
        actor_ref: str,
        source_ref: str,
        evidence_class: str,
        idempotency_key: str,
    ) -> WeeklyShiftRecordResult:
        if not isinstance(shift, WeeklyShift):
            raise TypeError("shift must be a WeeklyShift record")
        if type(recorded_tick) is not int or recorded_tick < 0:
            raise ValueError("recorded_tick must be a non-negative simulation tick")
        for name, value in (
            ("actor_ref", actor_ref), ("source_ref", source_ref),
            ("evidence_class", evidence_class), ("idempotency_key", idempotency_key),
        ):
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"{name} is required")
        values = (
            shift.shift_id, shift.assignment_id, shift.day_of_week,
            shift.start_minute, shift.end_minute, shift.effective_from_tick,
            shift.effective_to_tick, recorded_tick, actor_ref.strip(),
            source_ref.strip(), evidence_class, idempotency_key.strip(),
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._RECORD_SQL, values)
                    row = cur.fetchone()
        except Exception as exc:
            raise CivilianRosterStoreError(
                "BP33 civilian weekly shift writer unavailable or request rejected"
            ) from exc
        if not row or len(row) != 2:
            raise CivilianRosterStoreError("BP33 weekly shift writer returned no valid result")
        shift_id, replayed = row
        if not isinstance(shift_id, str) or type(replayed) is not bool:
            raise CivilianRosterStoreError("BP33 weekly shift writer returned an invalid result")
        return WeeklyShiftRecordResult(shift_id=shift_id, replayed=replayed)

    def list_for_employment(
        self, employment_id: str, *, at_tick: int
    ) -> tuple[WeeklyShift, ...]:
        if not isinstance(employment_id, str) or not employment_id.strip():
            raise ValueError("employment_id is required")
        if type(at_tick) is not int or at_tick < 0:
            raise ValueError("at_tick must be a non-negative simulation tick")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._LIST_SQL, (employment_id.strip(), at_tick, at_tick))
                    rows = cur.fetchall()
        except Exception as exc:
            raise CivilianRosterStoreError(
                "BP33 civilian weekly shift reader unavailable"
            ) from exc
        result = []
        for row in rows:
            if not isinstance(row, (tuple, list)) or len(row) != 9:
                raise CivilianRosterStoreError("BP33 weekly shift reader returned an invalid row")
            (shift_id, assignment_id, person_id, employer_ref, day, start, end,
             effective_from, effective_to) = row
            if (
                not isinstance(shift_id, str) or not isinstance(assignment_id, str)
                or type(person_id) is not int or not isinstance(employer_ref, str)
                or any(type(value) is not int for value in (day, start, end, effective_from))
                or (effective_to is not None and type(effective_to) is not int)
            ):
                raise CivilianRosterStoreError("BP33 weekly shift reader returned invalid values")
            result.append(WeeklyShift(
                shift_id=shift_id, assignment_id=assignment_id,
                person_ref=str(person_id), employer_ref=employer_ref,
                day_of_week=day, start_minute=start, end_minute=end,
                effective_from_tick=effective_from, effective_to_tick=effective_to,
            ))
        return tuple(result)
