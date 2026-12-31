"""Bounded BP04 business lifecycle cycle owned by the Simulation Director.

The provider must supply one existing business and verified economic signals.
No signals means no event; this supervisor never infers demand, costs, status,
staffing or capacity from opening schedules.
"""
from __future__ import annotations

from typing import Any, Callable, Mapping


class BP04BusinessLifecycleSupervisorError(RuntimeError):
    """A safe failure in the BP04 NPC Director lifecycle cycle."""


class BP04BusinessLifecycleSupervisor:
    """Process at most one provider-verified business transition per tick."""

    def __init__(
        self,
        *,
        lifecycle_service: Any,
        next_business_inputs: Callable[..., Mapping[str, Any] | None],
        director_actor_ref: str = "npc-director:main",
    ) -> None:
        if not callable(getattr(lifecycle_service, "process", None)):
            raise TypeError("lifecycle_service must expose process")
        if not callable(next_business_inputs):
            raise TypeError("next_business_inputs must be callable")
        if (
            not isinstance(director_actor_ref, str)
            or not director_actor_ref.startswith("npc-director:")
            or len(director_actor_ref) <= len("npc-director:")
        ):
            raise ValueError("a canonical NPC Director actor reference is required")
        self._service = lifecycle_service
        self._next_business_inputs = next_business_inputs
        self._actor_ref = director_actor_ref

    def run_cycle(self, *, world_tick: int) -> dict[str, Any]:
        if type(world_tick) is not int or world_tick < 0:
            raise BP04BusinessLifecycleSupervisorError(
                "world_tick must be a non-negative integer"
            )
        try:
            candidate = self._next_business_inputs(world_tick=world_tick)
        except Exception as exc:
            raise BP04BusinessLifecycleSupervisorError(
                "verified BP04 business economy input is unavailable"
            ) from exc
        if candidate is None:
            return {
                "world_tick": world_tick,
                "status": "idle",
                "events_written": 0,
                "reason": "no_verified_economic_signal",
            }
        if not isinstance(candidate, Mapping):
            raise BP04BusinessLifecycleSupervisorError(
                "BP04 business input must be a mapping"
            )
        payload = dict(candidate)
        if {"actor_kind", "actor_ref", "world_tick"} & payload.keys():
            raise BP04BusinessLifecycleSupervisorError(
                "business input cannot override Director identity or simulation time"
            )
        try:
            result = self._service.process(
                payload,
                actor_kind="npc_director",
                actor_ref=self._actor_ref,
                world_tick=world_tick,
            )
        except Exception as exc:
            raise BP04BusinessLifecycleSupervisorError(
                "BP04 business lifecycle event was rejected or could not be persisted"
            ) from exc
        if result is None:
            return {
                "world_tick": world_tick,
                "status": "no_change",
                "events_written": 0,
                "business_id": payload.get("business_id"),
            }
        return {
            "world_tick": world_tick,
            "status": "recorded",
            "events_written": 1,
            "business_id": payload.get("business_id"),
            "event_id": result.event_id,
            "replayed": result.replayed,
        }
