"""Bounded BP16 NPC Director assignment and task-lifecycle cycle."""
from __future__ import annotations

from typing import Any, Callable, Mapping


class BP16NPCInvestigationSupervisor:
    """Let the Director propose one assignment or task transition per world tick."""

    def __init__(
        self,
        assignment_service: Any,
        next_assignment: Callable[[int], Mapping[str, Any] | None],
        *,
        task_service: Any | None = None,
        next_task_action: Callable[[int], Mapping[str, Any] | None] | None = None,
    ):
        if not callable(getattr(assignment_service, "assign", None)):
            raise TypeError("assignment_service must provide assign")
        if not callable(next_assignment):
            raise TypeError("next_assignment must be the NPC Director proposal provider")
        if (task_service is None) != (next_task_action is None):
            raise TypeError("task_service and next_task_action must be supplied together")
        if task_service is not None and not all(
            callable(getattr(task_service, name, None))
            for name in ("start_task", "record_result")
        ):
            raise TypeError("task_service must provide start_task and record_result")
        if next_task_action is not None and not callable(next_task_action):
            raise TypeError("next_task_action must be the NPC Director task-action provider")
        self._service = assignment_service
        self._next_assignment = next_assignment
        self._task_service = task_service
        self._next_task_action = next_task_action
        self.last_result: dict | None = None
        self.last_blocker: str | None = None

    def run_cycle(self, *, world_tick: int, simulation_paused: bool = False,
                  player_present: bool = True) -> dict:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        if type(simulation_paused) is not bool or type(player_present) is not bool:
            raise ValueError("pause and player-presence states must be explicit booleans")
        self.last_result = None
        self.last_blocker = None
        if simulation_paused or not player_present:
            return {"status": "FROZEN", "world_tick": world_tick,
                    "reason": "Simulation paused or player absent; NPC work does not advance."}
        proposal = self._next_assignment(world_tick)
        if proposal is not None:
            if not isinstance(proposal, Mapping):
                raise TypeError("NPC Director assignment proposal must be a mapping")
            required = {
                "investigation_id", "task_id", "npc_ref", "personnel_id",
                "actor_ref", "authority_ref", "reason", "event_id",
                "idempotency_key", "simulation_paused",
            }
            allowed = required | {"asset_reservations"}
            if not required.issubset(proposal) or not set(proposal).issubset(allowed):
                raise ValueError("NPC Director assignment proposal has missing or unexpected fields")
            asset_reservations = proposal.get("asset_reservations", ())
            if not isinstance(asset_reservations, tuple):
                raise ValueError("NPC Director asset reservations must be an explicit tuple")
            try:
                self.last_result = self._service.assign(
                    proposal["investigation_id"], proposal["task_id"],
                    npc_ref=proposal["npc_ref"], personnel_id=proposal["personnel_id"],
                    actor_ref=proposal["actor_ref"], authority_ref=proposal["authority_ref"],
                    world_tick=world_tick, reason=proposal["reason"],
                    event_id=proposal["event_id"], idempotency_key=proposal["idempotency_key"],
                    simulation_paused=proposal["simulation_paused"],
                    asset_reservations=asset_reservations,
                )
                return {"status": "ASSIGNED", "world_tick": world_tick, **self.last_result}
            except (PermissionError, RuntimeError, ValueError) as exc:
                self.last_blocker = str(exc)
                return {"status": "BLOCKED", "world_tick": world_tick, "reason": self.last_blocker}

        if self._task_service is None:
            return {"status": "NO_ASSIGNMENT_PROPOSED", "world_tick": world_tick}
        action = self._next_task_action(world_tick)
        if action is None:
            return {"status": "NO_INVESTIGATION_ACTION_PROPOSED", "world_tick": world_tick}
        if not isinstance(action, Mapping):
            raise TypeError("NPC Director task-action proposal must be a mapping")
        kind = action.get("action")
        common = {
            "action", "investigation_id", "task_id", "npc_ref", "personnel_id",
            "authority_ref", "reason", "event_id", "idempotency_key",
            "simulation_paused",
        }
        if kind == "START_TASK":
            required = common
            method = self._task_service.start_task
            kwargs = {}
        elif kind == "RECORD_RESULT":
            required = common | {"result_category", "result_summary", "result_source_refs"}
            method = self._task_service.record_result
            kwargs = {
                "result_category": action.get("result_category"),
                "result_summary": action.get("result_summary"),
                "result_source_refs": tuple(action.get("result_source_refs", ())),
            }
        else:
            raise ValueError("NPC Director task action must be START_TASK or RECORD_RESULT")
        if set(action) != required:
            raise ValueError("NPC Director task-action proposal has missing or unexpected fields")
        try:
            self.last_result = method(
                action["investigation_id"], action["task_id"],
                npc_ref=action["npc_ref"], personnel_id=action["personnel_id"],
                authority_ref=action["authority_ref"], world_tick=world_tick,
                reason=action["reason"], event_id=action["event_id"],
                idempotency_key=action["idempotency_key"],
                simulation_paused=action["simulation_paused"], **kwargs,
            )
            status = "STARTED" if kind == "START_TASK" else "RESULT_RECORDED"
            return {"status": status, "world_tick": world_tick, **self.last_result}
        except (PermissionError, RuntimeError, ValueError) as exc:
            self.last_blocker = str(exc)
            return {"status": "BLOCKED", "world_tick": world_tick, "reason": self.last_blocker}
