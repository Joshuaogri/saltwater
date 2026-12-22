"""BP37 automation for the non-outcome stages of NPC-led BP11 deployments.

The Director may issue, acknowledge and mobilise NPC deployments. It never
marks a unit on-scene or completes an incident: those require field evidence.
"""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.bp11_dispatch_lifecycle import PostgresDispatchLifecycle
from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler


_NEXT = {
    "authorised": ("issue", "issued"),
    "issued": ("acknowledge", "acknowledged"),
    "acknowledged": ("mobilise", "mobilising"),
}


class NPCDeploymentProgressionScheduleHandler:
    """Progress one tick-separated, non-terminal NPC deployment stage at a time."""

    def __init__(
        self,
        connect: Callable[[], Any],
        lifecycle: PostgresDispatchLifecycle,
        credential: str,
        *,
        max_transitions_per_tick: int = 20,
    ):
        if not callable(connect):
            raise TypeError("connect must be callable")
        if not callable(getattr(lifecycle, "transition", None)):
            raise TypeError("lifecycle must implement transition")
        if not isinstance(credential, str) or not credential.strip():
            raise ValueError("a trusted NPC lifecycle credential is required")
        if type(max_transitions_per_tick) is not int or not 1 <= max_transitions_per_tick <= 100:
            raise ValueError("max_transitions_per_tick must be between 1 and 100")
        self._connect = connect
        self._lifecycle = lifecycle
        self._credential = credential
        self._limit = max_transitions_per_tick
        self.last_transitions: tuple[dict, ...] = ()

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain != "police" or schedule.subject_ref != "npc-deployment-progression":
            return ScheduleExecutionResult(
                False, error_code="npc_deployment_schedule_mismatch",
                retry_after_tick=world_tick + 1,
            )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT d.deployment_id, d.status, d.start_tick,
                               e.effective_tick, d.source_ref, d.task_ref
                        FROM sw_police.unit_deployment d
                        JOIN LATERAL (
                          SELECT effective_tick
                          FROM sw_police.unit_deployment_event
                          WHERE deployment_id=d.deployment_id
                          ORDER BY effective_tick DESC, deployment_event_id DESC
                          LIMIT 1
                        ) e ON true
                        WHERE d.deployment_type='incident'
                          AND d.status IN ('authorised','issued','acknowledged')
                          AND e.effective_tick < %s
                        ORDER BY d.priority DESC, d.start_tick, d.deployment_id
                        LIMIT %s
                        """,
                        (world_tick, self._limit),
                    )
                    rows = cur.fetchall()
            changed = []
            for deployment_id, status, start_tick, prior_tick, source_ref, task_ref in rows:
                command, resulting = _NEXT[status]
                deployment_id = deployment_id if isinstance(deployment_id, UUID) else UUID(str(deployment_id))
                changed.append(self._lifecycle.transition(
                    self._credential,
                    deployment_id,
                    command=command,
                    expected_status=status,
                    reason=f"NPC unit progression: {status} to {resulting}",
                    source_ref=f"BP11:NPC:{source_ref or task_ref or deployment_id}",
                    idempotency_key=f"npc-deployment:{deployment_id}:{resulting}",
                    effective_tick=world_tick,
                ))
            self.last_transitions = tuple(changed)
            return ScheduleExecutionResult(True)
        except Exception:
            self.last_transitions = ()
            raise


def register_npc_deployment_progression_schedule(
    scheduler: TickScheduler,
    connect: Callable[[], Any],
    lifecycle: PostgresDispatchLifecycle,
    credential: str,
    *,
    interval_ticks: int = 1,
    max_transitions_per_tick: int = 20,
) -> tuple[int, NPCDeploymentProgressionScheduleHandler]:
    if type(interval_ticks) is not int or interval_ticks < 1:
        raise ValueError("interval_ticks must be positive")
    handler = NPCDeploymentProgressionScheduleHandler(
        connect, lifecycle, credential,
        max_transitions_per_tick=max_transitions_per_tick,
    )
    scheduler.register_subject_handler("police", "npc-deployment-progression", handler)
    schedule_id = scheduler.register(ScheduleDefinition(
        owner_domain="police",
        subject_ref="npc-deployment-progression",
        due_tick=scheduler.kernel.status().world_tick + interval_ticks,
        idempotency_key="saltwater:npc-deployment-progression:recurring-v1",
        interval_ticks=interval_ticks,
        priority=85,
    ))
    return schedule_id, handler
