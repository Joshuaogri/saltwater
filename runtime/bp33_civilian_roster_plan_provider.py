"""Trusted read-port adapter that turns one canonical BP33/BP04 snapshot into a roster plan.

This adapter deliberately owns no SQL and opens no connections. The host supplies
least-privilege readers for one active employment, its BP04 employer operating
hours, and existing employee shifts. It never fabricates missing data.
"""
from __future__ import annotations

from collections.abc import Callable, Mapping
from typing import Any

from runtime.bp33_civilian_employment import EmploymentAssignment
from runtime.bp33_civilian_roster import WeeklyShift
from runtime.bp33_civilian_roster_planner import plan_explicit_weekly_roster


class BP33CivilianRosterPlanProviderError(RuntimeError):
    """Safe failure for an invalid or unavailable canonical roster read."""


class BP33CivilianRosterPlanProvider:
    """Build at most one explicit roster plan from authoritative read ports.

    next_employment returns either None or a mapping with:
      assignment: existing EmploymentAssignment
      employer_status: canonical BP04 status string
      employer_operating_hours: ISO weekday -> (open minute, close minute)
      existing_shifts: employee-wide tuple/list of WeeklyShift records

    The callback must scope the assignment to world_tick and use read-only,
    least-privilege connections. This class does not infer staffing demand:
    it only plans an existing active employment whose data is already supplied.
    """

    def __init__(self, *, next_employment: Callable[..., Mapping[str, Any] | None]):
        if not callable(next_employment):
            raise TypeError("next_employment must be a trusted read-only provider")
        self._next_employment = next_employment

    def __call__(self, *, world_tick: int) -> Mapping[str, Any] | None:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33CivilianRosterPlanProviderError(
                "world_tick must be a non-negative integer"
            )
        try:
            snapshot = self._next_employment(world_tick=world_tick)
        except Exception as exc:
            raise BP33CivilianRosterPlanProviderError(
                "canonical BP33/BP04 roster inputs are unavailable"
            ) from exc
        if snapshot is None:
            return None
        if not isinstance(snapshot, Mapping):
            raise BP33CivilianRosterPlanProviderError(
                "canonical roster snapshot must be a mapping"
            )
        assignment = snapshot.get("assignment")
        employer_status = snapshot.get("employer_status")
        operating_hours = snapshot.get("employer_operating_hours")
        existing_shifts = snapshot.get("existing_shifts", ())
        if not isinstance(assignment, EmploymentAssignment):
            raise BP33CivilianRosterPlanProviderError(
                "roster snapshot must reference an existing BP33 employment assignment"
            )
        if not isinstance(employer_status, str) or not employer_status.strip():
            raise BP33CivilianRosterPlanProviderError(
                "canonical BP04 employer status is required"
            )
        if not isinstance(operating_hours, Mapping):
            raise BP33CivilianRosterPlanProviderError(
                "explicit BP04 daily operating hours are required"
            )
        if not isinstance(existing_shifts, (tuple, list)) or any(
            not isinstance(item, WeeklyShift) for item in existing_shifts
        ):
            raise BP33CivilianRosterPlanProviderError(
                "existing employee shifts must be explicit WeeklyShift records"
            )
        try:
            return plan_explicit_weekly_roster(
                assignment,
                employer_status=employer_status,
                employer_operating_hours=operating_hours,
                effective_from_tick=world_tick,
                existing_shifts=existing_shifts,
            )
        except Exception as exc:
            raise BP33CivilianRosterPlanProviderError(
                "canonical BP33/BP04 roster snapshot failed validation"
            ) from exc
