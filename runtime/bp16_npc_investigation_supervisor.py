"""Bounded BP16 NPC investigation assignment cycle for the Simulation Director."""
from __future__ import annotations

from typing import Any, Callable, Mapping


class BP16NPCInvestigationSupervisor:
    """Let the NPC Director propose work; BP16/BP06/BP08/BP30/BP42 validate it."""

    def __init__(self, assignment_service: Any,
                 next_assignment: Callable[[int], Mapping[str, Any] | None]):
        if not callable(getattr(assignment_service, "assign", None)):
            raise TypeError("assignment_service must provide assign")
        if not callable(next_assignment):
            raise TypeError("next_assignment must be the NPC Director proposal provider")
        self._service = assignment_service
        self._next_assignment = next_assignment
        self.last_result: dict | None = None
        self.last_blocker: str | None = None

    def run_cycle(self, *, world_tick: int) -> dict:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        self.last_result = None
        self.last_blocker = None
        proposal = self._next_assignment(world_tick)
        if proposal is None:
            return {"status": "NO_ASSIGNMENT_PROPOSED", "world_tick": world_tick}
        if not isinstance(proposal, Mapping):
            raise TypeError("NPC Director assignment proposal must be a mapping")
        required = {
            "investigation_id", "task_id", "npc_ref", "personnel_id",
            "actor_ref", "authority_ref", "reason", "event_id",
            "idempotency_key", "simulation_paused",
        }
        if set(proposal) != required:
            raise ValueError("NPC Director proposal must contain exactly the required assignment fields")
        try:
            self.last_result = self._service.assign(
                proposal["investigation_id"], proposal["task_id"],
                npc_ref=proposal["npc_ref"], personnel_id=proposal["personnel_id"],
                actor_ref=proposal["actor_ref"], authority_ref=proposal["authority_ref"],
                world_tick=world_tick, reason=proposal["reason"],
                event_id=proposal["event_id"], idempotency_key=proposal["idempotency_key"],
                simulation_paused=proposal["simulation_paused"],
            )
            return {"status": "ASSIGNED", "world_tick": world_tick, **self.last_result}
        except (PermissionError, RuntimeError, ValueError) as exc:
            # An ineligible NPC/task remains unassigned. The Director may propose
            # again on a later cycle; no fallback identity or capability is invented.
            self.last_blocker = str(exc)
            return {"status": "BLOCKED", "world_tick": world_tick,
                    "reason": self.last_blocker}
