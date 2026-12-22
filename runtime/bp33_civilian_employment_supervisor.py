"""Bounded BP33 civilian hiring cycle owned by the Simulation Director.

The provider supplies one NPC Director-approved requisition candidate per
cycle. This module does not invent people, employers, vacancies or qualifications.
"""
from __future__ import annotations

from typing import Any, Callable, Mapping


class BP33CivilianEmploymentSupervisorError(RuntimeError):
    pass


class BP33CivilianEmploymentSupervisor:
    def __init__(
        self,
        *,
        employment_service: Any,
        next_assignment: Callable[..., Mapping[str, Any] | None],
        director_actor_ref: str,
        complete_assignment: Callable[..., Any] | None = None,
    ) -> None:
        if not callable(getattr(employment_service, "assign_npc", None)):
            raise TypeError("employment_service must expose assign_npc")
        if not callable(next_assignment):
            raise TypeError("next_assignment must be callable")
        if (
            not isinstance(director_actor_ref, str)
            or not director_actor_ref.startswith("npc-director:")
            or len(director_actor_ref) <= len("npc-director:")
        ):
            raise ValueError("a canonical NPC Director actor reference is required")
        self._service = employment_service
        self._next_assignment = next_assignment
        if complete_assignment is not None and not callable(complete_assignment):
            raise TypeError("complete_assignment must be callable when supplied")
        self._actor_ref = director_actor_ref
        self._complete_assignment = complete_assignment

    def run_cycle(self, *, world_tick: int) -> dict[str, Any]:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33CivilianEmploymentSupervisorError("world_tick must be a non-negative integer")
        try:
            candidate = self._next_assignment(world_tick=world_tick)
        except Exception as exc:
            raise BP33CivilianEmploymentSupervisorError(
                "NPC Director hiring queue is unavailable"
            ) from exc
        if candidate is None:
            return {"world_tick": world_tick, "status": "idle", "assigned": 0}
        if not isinstance(candidate, Mapping):
            raise BP33CivilianEmploymentSupervisorError(
                "NPC Director hiring candidate must be a mapping"
            )
        payload = dict(candidate)
        forbidden = {"actor_kind", "actor_ref"} & payload.keys()
        if forbidden:
            raise BP33CivilianEmploymentSupervisorError(
                "Hiring queue cannot override the NPC Director identity"
            )
        # Requisition identity belongs to the hiring queue/lifecycle boundary,
        # not to the employment-start service. Keep it on the original candidate
        # for the post-persistence vacancy-completion callback.
        service_payload = dict(payload)
        service_payload.pop("requisition_id", None)
        try:
            result = self._service.assign_npc(
                actor_kind="npc_director",
                actor_ref=self._actor_ref,
                **service_payload,
            )
        except Exception as exc:
            raise BP33CivilianEmploymentSupervisorError(
                "Civilian NPC assignment was rejected or could not be persisted"
            ) from exc
        if self._complete_assignment is not None:
            try:
                self._complete_assignment(candidate=candidate, result=result, world_tick=world_tick)
            except Exception as exc:
                raise BP33CivilianEmploymentSupervisorError(
                    "Employment was persisted but its vacancy could not be closed; retry is safe"
                ) from exc
        return {
            "world_tick": world_tick,
            "status": "assigned",
            "assigned": 1,
            "result": result,
        }
