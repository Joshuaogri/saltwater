"""BP37 schedule handler for durable NPC-led BP11 dispatch assignment."""
from __future__ import annotations

from typing import Any, Callable

from runtime.bp11_dispatch_assignment import (
    DispatchAssignmentError,
    PostgresAutomaticDispatchAssignmentService,
)
from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler


class NPCDispatchAssignmentScheduleHandler:
    """Assign assessed BP12 incidents through the existing durable BP11 writer."""

    def __init__(
        self,
        connect: Callable[[], Any],
        assignment_service: PostgresAutomaticDispatchAssignmentService,
        credential: str,
        *,
        max_assignments_per_tick: int = 10,
    ):
        if not callable(connect):
            raise TypeError("connect must be callable")
        if not callable(getattr(assignment_service, "assign", None)):
            raise TypeError("assignment_service must implement assign")
        if not isinstance(credential, str) or not credential.strip():
            raise ValueError("a trusted NPC dispatcher credential is required")
        if type(max_assignments_per_tick) is not int or not 1 <= max_assignments_per_tick <= 100:
            raise ValueError("max_assignments_per_tick must be between 1 and 100")
        self._connect = connect
        self._assignment = assignment_service
        self._credential = credential
        self._limit = max_assignments_per_tick
        self.last_assigned: tuple[dict, ...] = ()

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain != "police" or schedule.subject_ref != "npc-dispatch-assignment":
            return ScheduleExecutionResult(
                False, error_code="npc_dispatch_assignment_schedule_mismatch",
                retry_after_tick=world_tick + 1,
            )
        categories = self._assignment.supported_category_codes()
        if not categories:
            self.last_assigned = ()
            return ScheduleExecutionResult(True)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT i.incident_id,
                               history.next_slot,
                               history.excluded_unit_ids
                        FROM sw_incident.incident_current i
                        CROSS JOIN LATERAL (
                          SELECT
                            COALESCE(max(
                              CASE
                                WHEN d.idempotency_key='dispatch:'||i.incident_ref THEN 1
                                ELSE substring(
                                  d.idempotency_key
                                  FROM length('dispatch:'||i.incident_ref||':additional:')+1
                                )::integer
                              END
                            ),0)+1 AS next_slot,
                            COALESCE(array_agg(DISTINCT d.unit_id),
                                     ARRAY[]::text[]) AS excluded_unit_ids,
                            (array_agg(
                              d.status ORDER BY
                              CASE
                                WHEN d.idempotency_key='dispatch:'||i.incident_ref THEN 1
                                ELSE substring(
                                  d.idempotency_key
                                  FROM length('dispatch:'||i.incident_ref||':additional:')+1
                                )::integer
                              END DESC
                            ))[1] AS latest_status
                          FROM sw_police.unit_deployment d
                          WHERE d.deployment_type='incident'
                            AND d.task_ref=i.incident_ref
                            AND (
                              d.idempotency_key='dispatch:'||i.incident_ref
                              OR left(
                                d.idempotency_key,
                                length('dispatch:'||i.incident_ref||':additional:')
                              )='dispatch:'||i.incident_ref||':additional:'
                            )
                        ) history
                        WHERE i.status IN ('ASSESSED', 'ALLOCATED')
                          AND i.category_code = ANY(%s)
                          -- A rejected unit is eligible for a fresh assignment
                          -- slot; cancellation/closure is not silently retried.
                          AND (history.latest_status IS NULL
                               OR history.latest_status='rejected')
                          AND history.next_slot<=10
                        ORDER BY i.priority ASC NULLS LAST, i.received_tick,
                                 i.incident_id
                        LIMIT %s
                        """,
                        (list(categories), self._limit),
                    )
                    assignments = cur.fetchall()
            assigned = []
            for incident_id, assignment_slot, excluded_unit_ids in assignments:
                try:
                    assigned.append(self._assignment.assign(
                        self._credential, incident_id,
                        assignment_slot=assignment_slot,
                        excluded_unit_ids=tuple(excluded_unit_ids or ()),
                    ))
                except DispatchAssignmentError as exc:
                    # A temporarily unstaffed/unready incident stays queued for a later tick.
                    if "No available, staffed, supervised and equipped unit" in str(exc):
                        continue
                    raise
            self.last_assigned = tuple(assigned)
            return ScheduleExecutionResult(True)
        except Exception:
            self.last_assigned = ()
            raise


def register_npc_dispatch_assignment_schedule(
    scheduler: TickScheduler,
    connect: Callable[[], Any],
    assignment_service: PostgresAutomaticDispatchAssignmentService,
    credential: str,
    *,
    interval_ticks: int = 1,
    max_assignments_per_tick: int = 10,
) -> tuple[int, NPCDispatchAssignmentScheduleHandler]:
    if type(interval_ticks) is not int or interval_ticks < 1:
        raise ValueError("interval_ticks must be positive")
    handler = NPCDispatchAssignmentScheduleHandler(
        connect, assignment_service, credential,
        max_assignments_per_tick=max_assignments_per_tick,
    )
    scheduler.register_subject_handler("police", "npc-dispatch-assignment", handler)
    schedule_id = scheduler.register(ScheduleDefinition(
        owner_domain="police",
        subject_ref="npc-dispatch-assignment",
        due_tick=scheduler.kernel.status().world_tick + interval_ticks,
        idempotency_key="saltwater:npc-dispatch-assignment:recurring-v1",
        interval_ticks=interval_ticks,
        priority=90,
    ))
    return schedule_id, handler
