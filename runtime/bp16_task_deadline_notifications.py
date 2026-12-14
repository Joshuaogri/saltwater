"""BP16 overdue investigative-task detection and BP35 notification bridge."""
from __future__ import annotations

import hashlib
from typing import Any, Callable, Mapping

from runtime.event_engine import (
    EventWork, HandlerReceipt, HandlerSpec,
)
from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler


_EVENT_CODE = "BP16_TASK_OVERDUE"
_HANDLER_KEY = "bp16:task:overdue"
_ACTOR = "SWPS:BP16:DEADLINE-SCHEDULER"
_OPEN_STATES = frozenset({"OPEN", "ASSIGNED", "IN_PROGRESS", "BLOCKED"})


def _task_digest(investigation_id: str, task_id: str, due_tick: int) -> str:
    raw = f"{investigation_id}\n{task_id}\n{due_tick}".encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


class BP16TaskDeadlineScheduleHandler:
    """Scan the authoritative BP16 snapshot and enqueue one event per overdue task."""

    def __init__(self, connect: Callable[[], Any], *, max_tasks_per_tick: int = 100):
        if not callable(connect):
            raise TypeError("trusted PostgreSQL connection factory required")
        if type(max_tasks_per_tick) is not int or not 1 <= max_tasks_per_tick <= 500:
            raise ValueError("max_tasks_per_tick must be between 1 and 500")
        self._connect = connect
        self._limit = max_tasks_per_tick
        self.last_queued: tuple[str, ...] = ()

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain != "police" or schedule.subject_ref != "bp16-task-deadline-scan":
            return ScheduleExecutionResult(
                False, error_code="bp16_deadline_schedule_mismatch",
                retry_after_tick=world_tick + 1,
            )
        queued = []
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT r.investigation_id, task->>'task_id',
                               (task->>'due_tick')::bigint
                        FROM sw_police.investigation_record r
                        CROSS JOIN LATERAL jsonb_array_elements(r.snapshot->'tasks') task
                        WHERE jsonb_typeof(task->'due_tick')='number'
                          AND (task->>'due_tick') ~ '^[0-9]+$'
                          AND (task->>'due_tick')::bigint < %s
                          AND task->>'status' = ANY(%s)
                        ORDER BY r.investigation_id, task->>'task_id'
                        LIMIT %s
                        """,
                        (world_tick, list(_OPEN_STATES), self._limit),
                    )
                    overdue = cur.fetchall()
                    for investigation_id, task_id, due_tick in overdue:
                        digest = _task_digest(str(investigation_id), str(task_id), int(due_tick))
                        source_ref = f"bp16-task-overdue:{digest}"
                        key = f"bp16:task-overdue:{digest}"
                        cur.execute(
                            """
                            SELECT sw_runtime.submit_event_work(
                              %s,'police',%s,1,1,%s,10,%s,%s,'bp16',%s,
                              NULL,NULL,'internal',5
                            )
                            """,
                            (_EVENT_CODE, _HANDLER_KEY, world_tick, key, _ACTOR, source_ref),
                        )
                        if cur.fetchone() is None:
                            raise RuntimeError("BP35 did not accept BP16 overdue-task work")
                        queued.append(source_ref)
            self.last_queued = tuple(queued)
            return ScheduleExecutionResult(True)
        except Exception:
            self.last_queued = ()
            raise
        finally:
            conn.close()


def register_bp16_task_deadline_schedule(
    scheduler: TickScheduler, connect: Callable[[], Any], *, interval_ticks: int = 1,
    max_tasks_per_tick: int = 100,
) -> tuple[int, BP16TaskDeadlineScheduleHandler]:
    if type(interval_ticks) is not int or interval_ticks < 1:
        raise ValueError("interval_ticks must be positive")
    handler = BP16TaskDeadlineScheduleHandler(
        connect, max_tasks_per_tick=max_tasks_per_tick,
    )
    scheduler.register_subject_handler("police", "bp16-task-deadline-scan", handler)
    schedule_id = scheduler.register(ScheduleDefinition(
        owner_domain="police",
        subject_ref="bp16-task-deadline-scan",
        due_tick=scheduler.kernel.status().world_tick + interval_ticks,
        idempotency_key="saltwater:bp16-task-deadline-scan:recurring-v1",
        interval_ticks=interval_ticks,
        priority=80,
    ))
    return schedule_id, handler


class PostgresBP16TaskDeadlineReader:
    """Read-only resolver for one overdue task from the durable BP16 snapshots."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("trusted PostgreSQL connection factory required")
        self._connect = connect

    def find_overdue_task(self, digest: str, current_tick: int) -> Mapping[str, Any] | None:
        if not isinstance(digest, str) or len(digest) != 64:
            raise ValueError("task digest must be a SHA-256 hex digest")
        if type(current_tick) is not int or current_tick < 0:
            raise ValueError("current_tick must be non-negative")
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT investigation_id,snapshot FROM sw_police.investigation_record ORDER BY investigation_id"
                    )
                    rows = cur.fetchall()
            import json
            for investigation_id, snapshot in rows:
                if isinstance(snapshot, str):
                    snapshot = json.loads(snapshot)
                if not isinstance(snapshot, Mapping):
                    continue
                for task in snapshot.get("tasks", ()):
                    if not isinstance(task, Mapping):
                        continue
                    task_id = task.get("task_id")
                    due_tick = task.get("due_tick")
                    status = task.get("status")
                    if (
                        isinstance(task_id, str)
                        and type(due_tick) is int
                        and due_tick < current_tick
                        and status in _OPEN_STATES
                        and _task_digest(str(investigation_id), task_id, due_tick) == digest
                    ):
                        return {
                            "investigation_id": str(investigation_id),
                            "task_id": task_id,
                            "due_tick": due_tick,
                            "status": status,
                            "description": task.get("description", ""),
                            "owner_ref": task.get("owner_ref"),
                        }
            return None
        finally:
            conn.close()


class BP16TaskOverdueReconciler:
    """Verify a current BP16 task is genuinely overdue before notification delivery."""

    def __init__(self, reader: PostgresBP16TaskDeadlineReader):
        if not callable(getattr(reader, "find_overdue_task", None)):
            raise TypeError("BP16 overdue-task reader is required")
        self.reader = reader

    def handle(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        prefix = "bp16-task-overdue:"
        if (
            work.owner_domain != "police"
            or work.handler_key != _HANDLER_KEY
            or work.handler_version != 1
            or work.schema_version != 1
            or work.event_code != _EVENT_CODE
            or work.source_division != "bp16"
            or not isinstance(work.source_ref, str)
            or not work.source_ref.startswith(prefix)
            or work.actor_ref != _ACTOR
            or work.causation_event_id is not None
        ):
            return HandlerReceipt(
                False, error_code="bp16_task_overdue_contract_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        digest = work.source_ref[len(prefix):]
        if (
            len(digest) != 64
            or any(ch not in "0123456789abcdef" for ch in digest)
            or work.idempotency_key != f"bp16:task-overdue:{digest}"
        ):
            return HandlerReceipt(
                False, error_code="bp16_task_overdue_reference_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        task = self.reader.find_overdue_task(digest, world_tick)
        if task is None:
            return HandlerReceipt(
                False, error_code="bp16_task_no_longer_overdue",
                retry_after_tick=world_tick, retryable=False,
            )
        return HandlerReceipt(
            True,
            outcome_ref=f"bp16:overdue:{task['investigation_id']}:{task['task_id']}",
        )


def bp16_task_overdue_handler_spec(reader: PostgresBP16TaskDeadlineReader) -> HandlerSpec:
    reconciler = BP16TaskOverdueReconciler(reader)
    return HandlerSpec(
        owner_domain="police",
        handler_key=_HANDLER_KEY,
        handler_version=1,
        event_codes=frozenset({_EVENT_CODE}),
        schema_versions=frozenset({1}),
        permission_action="reconcile_bp16_task_overdue",
        handle=reconciler.handle,
    )
