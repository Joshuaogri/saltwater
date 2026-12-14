"""BP37 tick-scheduled NPC patrol decision adapter for BP10."""
from __future__ import annotations

from typing import Any, Callable

from runtime.bp10_npc_patrol import NPCPatrolDecisionEngine, PatrolOpportunity
from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler


class NPCPatrolScheduleError(RuntimeError):
    """The scheduled NPC patrol decision could not be safely completed."""


class NPCPatrolDecisionScheduleHandler:
    """Read a trusted world snapshot, decide, then delegate to a durable BP10 writer.

    The input reader must return only facts available to the NPC at world_tick.
    The executor must use the authorised BP10 command boundary and honour the
    supplied idempotency key. This handler never mutates deployments directly.
    """

    def __init__(
        self,
        input_reader: Callable[[int], dict],
        activity_executor: Callable[..., dict],
        decision_engine: NPCPatrolDecisionEngine | None = None,
    ):
        if not callable(input_reader) or not callable(activity_executor):
            raise TypeError("trusted input_reader and activity_executor are required")
        self._read = input_reader
        self._execute = activity_executor
        self._engine = decision_engine or NPCPatrolDecisionEngine()
        self.last_decision = None
        self.last_execution = None

    def __call__(self, schedule: Any, *, world_tick: int) -> ScheduleExecutionResult:
        if getattr(schedule, "owner_domain", None) != "police" or getattr(schedule, "subject_ref", None) != "npc-patrol-decision":
            return ScheduleExecutionResult(
                False, error_code="npc_patrol_schedule_mismatch",
                retry_after_tick=world_tick + 1,
            )
        if type(world_tick) is not int or world_tick < 0:
            return ScheduleExecutionResult(False, error_code="invalid_world_tick")
        self.last_execution = None
        snapshot = self._read(world_tick)
        if not isinstance(snapshot, dict):
            raise NPCPatrolScheduleError("NPC patrol input reader returned an invalid snapshot")
        required = {
            "opportunities", "officer_present", "officer_qualified",
            "unit_available", "resources_ready", "known_information_refs",
        }
        if not required.issubset(snapshot):
            raise NPCPatrolScheduleError("NPC patrol snapshot is missing required authoritative fields")
        opportunities = snapshot["opportunities"]
        if not isinstance(opportunities, (list, tuple)) or any(
            not isinstance(item, PatrolOpportunity) for item in opportunities
        ):
            raise NPCPatrolScheduleError("NPC patrol opportunities are malformed")
        decision = self._engine.decide(
            opportunities,
            officer_present=snapshot["officer_present"],
            officer_qualified=snapshot["officer_qualified"],
            unit_available=snapshot["unit_available"],
            resources_ready=snapshot["resources_ready"],
            known_information_refs=snapshot["known_information_refs"],
            available_capabilities=snapshot.get("available_capabilities", ()),
            workload_limit=snapshot.get("workload_limit", 1.0),
        )
        self.last_decision = decision
        if decision.action == "remain_available":
            return ScheduleExecutionResult(True)
        key = f"saltwater:bp10:npc-patrol:{decision.beat_ref}:{world_tick}"
        result = self._execute(
            decision,
            world_tick=world_tick,
            idempotency_key=key,
        )
        if not isinstance(result, dict) or result.get("accepted") is not True:
            raise NPCPatrolScheduleError("BP10 NPC patrol executor did not confirm durable acceptance")
        self.last_execution = result
        return ScheduleExecutionResult(True)


def register_npc_patrol_decision_schedule(
    scheduler: TickScheduler,
    input_reader: Callable[[int], dict],
    activity_executor: Callable[..., dict],
    *,
    interval_ticks: int = 1,
    decision_engine: NPCPatrolDecisionEngine | None = None,
) -> tuple[int, NPCPatrolDecisionScheduleHandler]:
    if type(interval_ticks) is not int or interval_ticks < 1:
        raise ValueError("interval_ticks must be positive")
    handler = NPCPatrolDecisionScheduleHandler(input_reader, activity_executor, decision_engine)
    scheduler.register_subject_handler("police", "npc-patrol-decision", handler)
    schedule_id = scheduler.register(ScheduleDefinition(
        owner_domain="police",
        subject_ref="npc-patrol-decision",
        due_tick=scheduler.kernel.status().world_tick + interval_ticks,
        idempotency_key="saltwater:bp10:npc-patrol-decision:recurring-v1",
        interval_ticks=interval_ticks,
        priority=80,
    ))
    return schedule_id, handler
