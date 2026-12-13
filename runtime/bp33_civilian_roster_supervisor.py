"""Bounded NPC Director workflow for explicit BP33 civilian shift plans."""
from __future__ import annotations

from typing import Any, Callable, Mapping

from runtime.bp33_civilian_employment import EmploymentAssignment
from runtime.bp33_civilian_roster import WeeklyShift, create_weekly_roster


class BP33CivilianRosterSupervisorError(RuntimeError):
    """Safe failure for one NPC Director civilian roster cycle."""


class BP33CivilianRosterSupervisor:
    """Persist at most one provider-approved, fully specified roster per cycle.

    The provider owns selecting an existing employment and supplying explicit
    shift times. This supervisor never infers times from schedule templates.
    """

    def __init__(
        self,
        *,
        roster_store: Any,
        next_roster: Callable[..., Mapping[str, Any] | None],
        authorize: Callable[[str, str, str], bool],
        director_actor_ref: str = "npc-director:main",
    ) -> None:
        if not callable(getattr(roster_store, "record_roster", None)):
            raise TypeError("roster_store must expose atomic record_roster")
        if not callable(next_roster) or not callable(authorize):
            raise TypeError("next_roster and BP42 authorize callbacks are required")
        if (
            not isinstance(director_actor_ref, str)
            or not director_actor_ref.startswith("npc-director:")
            or len(director_actor_ref) <= len("npc-director:")
        ):
            raise ValueError("a canonical NPC Director actor reference is required")
        self._store = roster_store
        self._next_roster = next_roster
        self._authorize = authorize
        self._actor_ref = director_actor_ref

    def run_cycle(self, *, world_tick: int) -> dict[str, Any]:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33CivilianRosterSupervisorError(
                "world_tick must be a non-negative integer"
            )
        try:
            plan = self._next_roster(world_tick=world_tick)
        except Exception as exc:
            raise BP33CivilianRosterSupervisorError(
                "NPC Director civilian roster queue is unavailable"
            ) from exc
        if plan is None:
            return {"world_tick": world_tick, "status": "idle", "rosters_recorded": 0}
        if not isinstance(plan, Mapping):
            raise BP33CivilianRosterSupervisorError(
                "NPC Director roster plan must be a mapping"
            )
        payload = dict(plan)
        if {"actor_ref", "actor_kind", "recorded_tick"} & payload.keys():
            raise BP33CivilianRosterSupervisorError(
                "Roster queue cannot override Director identity or simulation time"
            )
        assignment = payload.get("assignment")
        shifts = payload.get("shifts")
        source_ref = payload.get("source_ref")
        evidence_class = payload.get("evidence_class")
        idempotency_key_prefix = payload.get("idempotency_key_prefix")
        if not isinstance(assignment, EmploymentAssignment):
            raise BP33CivilianRosterSupervisorError(
                "Roster plan must reference an existing BP33 EmploymentAssignment"
            )
        if not isinstance(shifts, (tuple, list)) or not shifts:
            raise BP33CivilianRosterSupervisorError(
                "Roster plan must contain explicit weekly shift slots"
            )
        if any(not isinstance(shift, WeeklyShift) for shift in shifts):
            raise BP33CivilianRosterSupervisorError(
                "Roster plan contains an invalid weekly shift"
            )
        if any(shift.effective_from_tick < world_tick for shift in shifts):
            raise BP33CivilianRosterSupervisorError(
                "new civilian roster shifts cannot be backdated before the current simulation tick"
            )
        resource = f"employment:{assignment.assignment_id}"
        try:
            if self._authorize(
                "npc.employment.roster", resource, "bp33_civilian_roster"
            ) is not True:
                raise PermissionError("BP42 denied civilian roster persistence")
            validated = create_weekly_roster(assignment, shifts)
            results = self._store.record_roster(
                validated,
                recorded_tick=world_tick,
                actor_ref=self._actor_ref,
                source_ref=source_ref,
                evidence_class=evidence_class,
                idempotency_key_prefix=idempotency_key_prefix,
            )
        except Exception as exc:
            raise BP33CivilianRosterSupervisorError(
                "Civilian NPC roster was rejected or could not be persisted"
            ) from exc
        return {
            "world_tick": world_tick,
            "status": "recorded",
            "rosters_recorded": 1,
            "shifts_recorded": len(results),
            "replayed_shifts": sum(1 for item in results if item.replayed),
            "employment_id": assignment.assignment_id,
        }
