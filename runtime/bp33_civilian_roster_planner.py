"""Deterministic BP33 roster planner using explicit BP04 hours and BP33 templates.

This is pure game-domain logic. It creates no records and performs no database I/O.
Only templates with fixed times are eligible; rotating/flexible patterns remain
unscheduled until explicit slots are supplied by a trusted gameplay action.
"""
from __future__ import annotations

from collections.abc import Mapping, Iterable
from typing import Any

from runtime.bp33_civilian_employment import EmploymentAssignment, SCHEDULE_TEMPLATES
from runtime.bp33_civilian_roster import WeeklyShift, create_weekly_roster


class BP33RosterPlanningError(ValueError):
    """Raised when the supplied canonical employment or operating hours are invalid."""


def plan_explicit_weekly_roster(
    assignment: EmploymentAssignment,
    *,
    employer_status: str,
    employer_operating_hours: Mapping[int, tuple[int, int]],
    effective_from_tick: int,
    existing_shifts: Iterable[WeeklyShift] = (),
) -> dict[str, Any] | None:
    """Build one deterministic roster only when template, contract and BP04 hours agree.

    employer_operating_hours uses ISO weekdays (1=Monday ... 7=Sunday) and
    explicit minute-of-day intervals. Every template day must be open for the
    full template interval. Contracted hours must exactly match the template's
    full weekly hours; the planner does not guess which days to omit or shorten.
    """
    if not isinstance(assignment, EmploymentAssignment):
        raise BP33RosterPlanningError("an existing BP33 employment assignment is required")
    if assignment.status != "active" or employer_status != "active":
        return None
    if type(effective_from_tick) is not int or effective_from_tick < assignment.start_tick:
        raise BP33RosterPlanningError("effective_from_tick must be at or after employment start")
    if not isinstance(employer_operating_hours, Mapping):
        raise BP33RosterPlanningError("explicit BP04 employer operating hours are required")

    template = SCHEDULE_TEMPLATES.get(assignment.schedule_template_id)
    if template is None:
        raise BP33RosterPlanningError("employment references an unknown BP33 schedule template")
    start_hour, end_hour = template["start_hour"], template["end_hour"]
    if start_hour is None or end_hour is None:
        return None

    days = tuple(template["days"])
    start_minute, end_minute = start_hour * 60, end_hour * 60
    shift_minutes = end_minute - start_minute
    if assignment.weekly_hours * 60 != len(days) * shift_minutes:
        return None

    shifts: list[WeeklyShift] = []
    for day in days:
        hours = employer_operating_hours.get(day)
        if hours is None:
            return None
        if (
            not isinstance(hours, (tuple, list)) or len(hours) != 2
            or type(hours[0]) is not int or type(hours[1]) is not int
            or not 0 <= hours[0] < hours[1] <= 1440
        ):
            raise BP33RosterPlanningError("BP04 operating hours must be valid same-day minute intervals")
        if hours[0] > start_minute or hours[1] < end_minute:
            return None
        shifts.append(WeeklyShift(
            shift_id=f"BP33-{assignment.assignment_id}-{effective_from_tick}-D{day}",
            assignment_id=assignment.assignment_id,
            person_ref=assignment.person_ref,
            employer_ref=assignment.employer_ref,
            day_of_week=day,
            start_minute=start_minute,
            end_minute=end_minute,
            effective_from_tick=effective_from_tick,
        ))

    validated = create_weekly_roster(
        assignment, shifts, existing_shifts=tuple(existing_shifts)
    )
    return {
        "assignment": assignment,
        "shifts": validated,
        "source_ref": f"bp33:bp04-hours+template:{assignment.assignment_id}:{effective_from_tick}",
        "evidence_class": "generated_fictional_canon",
        "idempotency_key_prefix": f"bp33:roster:{assignment.assignment_id}:{effective_from_tick}",
    }
