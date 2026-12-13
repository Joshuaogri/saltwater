"""Compact recurring civilian employee roster rules for fictional Saltwater.

BP33 owns civilian work rosters. Templates describe defaults only; this module
records explicit weekly shift slots and checks conflicts across employers.
It is pure domain logic and performs no database I/O or simulation-time advance.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable

from runtime.bp33_civilian_employment import EmploymentAssignment


class RosterError(ValueError):
    """Raised when a civilian weekly roster is invalid or conflicts."""


@dataclass(frozen=True, slots=True)
class WeeklyShift:
    shift_id: str
    assignment_id: str
    person_ref: str
    employer_ref: str
    day_of_week: int                 # 1=Monday ... 7=Sunday
    start_minute: int                # minute after midnight, inclusive
    end_minute: int                  # minute after midnight, exclusive
    effective_from_tick: int
    effective_to_tick: int | None = None


def _effective_periods_overlap(left: WeeklyShift, right: WeeklyShift) -> bool:
    left_end = left.effective_to_tick
    right_end = right.effective_to_tick
    return (
        (right_end is None or left.effective_from_tick < right_end)
        and (left_end is None or right.effective_from_tick < left_end)
    )


def _weekly_slots_overlap(left: WeeklyShift, right: WeeklyShift) -> bool:
    return (
        left.day_of_week == right.day_of_week
        and left.start_minute < right.end_minute
        and right.start_minute < left.end_minute
    )


def create_weekly_roster(
    assignment: EmploymentAssignment,
    shifts: Iterable[WeeklyShift],
    *,
    existing_shifts: Iterable[WeeklyShift] = (),
) -> tuple[WeeklyShift, ...]:
    """Validate explicit recurring shifts for one existing employment assignment.

    A shift ending at 10:00 and another beginning at 10:00 are compatible.
    Rotating/flexible patterns must supply their actual shift slots; no times
    are fabricated from a template. Existing shifts for the same person are
    checked even when they belong to another employer.
    """
    if assignment.status != "active":
        raise RosterError("only an active employment assignment can receive a roster")
    proposed = tuple(shifts)
    if not proposed:
        raise RosterError("at least one explicit weekly shift is required")

    seen_ids: set[str] = set()
    total_minutes = 0
    for shift in proposed:
        if not isinstance(shift, WeeklyShift):
            raise RosterError("roster entries must be WeeklyShift records")
        if not isinstance(shift.shift_id, str) or not shift.shift_id.strip():
            raise RosterError("shift_id is required")
        if shift.shift_id in seen_ids:
            raise RosterError("duplicate shift_id in roster")
        seen_ids.add(shift.shift_id)
        if shift.assignment_id != assignment.assignment_id:
            raise RosterError("shift assignment_id does not match the employment")
        if shift.person_ref != assignment.person_ref or shift.employer_ref != assignment.employer_ref:
            raise RosterError("shift person/employer references do not match the employment")
        if type(shift.day_of_week) is not int or not 1 <= shift.day_of_week <= 7:
            raise RosterError("day_of_week must be an integer from 1 to 7")
        if (
            type(shift.start_minute) is not int
            or type(shift.end_minute) is not int
            or not 0 <= shift.start_minute < shift.end_minute <= 1440
        ):
            raise RosterError("shift times must be a same-day interval within 00:00–24:00")
        if type(shift.effective_from_tick) is not int or shift.effective_from_tick < assignment.start_tick:
            raise RosterError("effective_from_tick must be at or after employment start")
        if shift.effective_to_tick is not None and (
            type(shift.effective_to_tick) is not int
            or shift.effective_to_tick <= shift.effective_from_tick
        ):
            raise RosterError("effective_to_tick must be later than effective_from_tick")
        total_minutes += shift.end_minute - shift.start_minute

    contracted_minutes = round(assignment.weekly_hours * 60)
    if total_minutes > contracted_minutes:
        raise RosterError("rostered hours exceed contracted weekly hours")

    all_existing = tuple(existing_shifts)
    all_ids = {shift.shift_id for shift in all_existing}
    if seen_ids & all_ids:
        raise RosterError("shift_id already exists")

    for index, shift in enumerate(proposed):
        for other in proposed[index + 1:]:
            if _weekly_slots_overlap(shift, other) and _effective_periods_overlap(shift, other):
                raise RosterError("proposed shifts overlap")
        for other in all_existing:
            if (
                other.person_ref == shift.person_ref
                and _weekly_slots_overlap(shift, other)
                and _effective_periods_overlap(shift, other)
            ):
                raise RosterError("employee already has an overlapping shift at another or the same employer")

    return tuple(sorted(proposed, key=lambda item: (item.day_of_week, item.start_minute, item.shift_id)))
