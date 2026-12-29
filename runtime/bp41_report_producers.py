"""BP41 scheduled report producers over authoritative owner-domain snapshots.

The producer emits a bounded, redacted daily overdue-investigation summary.
BP16 remains the owner of task state; BP37 owns recurrence and pause-aware dispatch.
"""
from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
import hashlib
import json
from typing import Any, Callable, Mapping

from runtime.scheduling import (
    ScheduleDefinition,
    ScheduleExecutionResult,
    TickScheduler,
)

_OPEN_STATES = frozenset({"OPEN", "ASSIGNED", "IN_PROGRESS", "BLOCKED"})
_OWNER = "bp41"
_SUBJECT = "daily-investigation-overdue"
_INTERVAL_TICKS = 1440
_SCAN_LIMIT = 5001
_SOURCE_LIMIT = 500


@dataclass(frozen=True, slots=True)
class BP41InvestigationReportDataset:
    source_refs: tuple[str, ...]
    source_versions: tuple[str, ...]
    content: str
    limitations: tuple[str, ...]
    reconciliation_state: str
    query_definition: str


class PostgresBP41InvestigationReportReader:
    """Read-only, bounded projection of BP16's authoritative investigation snapshots."""

    def __init__(self, connect: Callable[[], Any], *, scan_limit: int = _SCAN_LIMIT):
        if not callable(connect):
            raise TypeError("trusted PostgreSQL connection factory required")
        if type(scan_limit) is not int or not 1 <= scan_limit <= 10000:
            raise ValueError("scan_limit must be between 1 and 10000")
        self._connect = connect
        self._scan_limit = scan_limit

    @staticmethod
    def _digest(investigation_id: str, task_id: str, due_tick: int) -> str:
        value = f"{investigation_id}\n{task_id}\n{due_tick}".encode("utf-8")
        return hashlib.sha256(value).hexdigest()

    def read_overdue(self, world_tick: int) -> BP41InvestigationReportDataset:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a nonnegative integer")
        conn = self._connect()
        overdue: list[tuple[str, str, int, int, str]] = []
        capped = False
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT investigation_id, record_version, snapshot
                        FROM sw_police.investigation_record
                        WHERE investigation_state IN ('OPEN','ACTIVE','PAUSED','BLOCKED','DORMANT')
                        ORDER BY investigation_id
                        """
                    )
                    for investigation_id, record_version, snapshot in cur.fetchall():
                        if isinstance(snapshot, str):
                            snapshot = json.loads(snapshot)
                        if not isinstance(snapshot, Mapping):
                            continue
                        tasks = snapshot.get("tasks", ())
                        if not isinstance(tasks, (list, tuple)):
                            continue
                        for task in tasks:
                            if not isinstance(task, Mapping):
                                continue
                            task_id = task.get("task_id")
                            due_tick = task.get("due_tick")
                            status = task.get("status")
                            if (
                                isinstance(task_id, str) and task_id.strip()
                                and type(due_tick) is int and due_tick < world_tick
                                and status in _OPEN_STATES
                            ):
                                overdue.append((
                                    str(investigation_id), task_id, due_tick,
                                    int(record_version), status,
                                ))
                                if len(overdue) >= self._scan_limit:
                                    capped = True
                                    break
                        if capped:
                            break
        finally:
            conn.close()

        # Only counts and opaque task digests enter the report; descriptions,
        # names and narrative task data remain in BP16.
        status_counts: Counter[str] = Counter(
            status for _inv, _task, _due, _version, status in overdue
        )
        source_rows = overdue[:_SOURCE_LIMIT]
        refs = tuple(
            "bp16-task-overdue:" + self._digest(investigation_id, task_id, due_tick)
            for investigation_id, task_id, due_tick, _version, _status in source_rows
        )
        versions = tuple(
            f"v{version}" for _inv, _task, _due, version, _status in source_rows
        )
        limitations = ()
        breakdown = ", ".join(
            f"{state}: {status_counts[state]}"
            for state in sorted(_OPEN_STATES) if status_counts[state]
        ) or "none"
        if capped:
            limitations = (
                f"Scan reached the {self._scan_limit}-task safety cap; results are lower bounds.",
                f"Source references are capped at {_SOURCE_LIMIT} task records.",
            )
            content = (
                f"At least {len(overdue)} overdue investigative tasks were observed.\n"
                f"Observed status breakdown: {breakdown}.\n"
                f"Detailed source references: {len(refs)} (cap {_SOURCE_LIMIT})."
            )
        else:
            content = (
                f"Overdue investigative tasks: {len(overdue)}.\n"
                f"Status breakdown: {breakdown}.\n"
                f"Source references: {len(refs)}."
            )
        if not refs:
            # The scan itself is an explicit source reference for a valid zero-result
            # report; the wildcard grant is already part of BP42's BP41 report scope.
            refs = (f"bp16-task-overdue:scan:{world_tick}",)
            versions = ("bp16-investigation-record-scan-v1",)
        return BP41InvestigationReportDataset(
            refs, versions, content, limitations,
            "partial" if capped else "reconciled",
            (
                "SELECT sw_police.investigation_record.snapshot->tasks; "
                "include task status in OPEN, ASSIGNED, IN_PROGRESS or BLOCKED; "
                "due_tick < report tick; deterministic investigation/task order; "
                f"bounded at {self._scan_limit} overdue tasks"
            ),
        )


class BP41DailyInvestigationReportHandler:
    """Issue one idempotent, redacted overdue-task report for each BP37 period."""

    def __init__(self, reader: PostgresBP41InvestigationReportReader,
                 reports: Any, director: Any):
        if not callable(getattr(reader, "read_overdue", None)):
            raise TypeError("BP41 investigation report reader is required")
        if not callable(getattr(reports, "list_reports", None)):
            raise TypeError("durable BP41 report service is required")
        if not callable(getattr(director, "issue_report_snapshot", None)):
            raise TypeError("authorised Simulation Director report issuer is required")
        self._reader = reader
        self._reports = reports
        self._director = director
        self.last_report_id = None

    @staticmethod
    def _authorize(scope: str, source_refs: tuple[str, ...]) -> bool:
        return (
            scope == "police:investigations"
            and bool(source_refs)
            and all(ref.startswith("bp16-task-overdue:") for ref in source_refs)
        )

    @staticmethod
    def _redact(content: str, source_refs: tuple[str, ...]) -> str:
        if not BP41DailyInvestigationReportHandler._authorize(
            "police:investigations", source_refs
        ):
            raise ValueError("report source set is outside the approved BP16 scope")
        if not isinstance(content, str) or len(content) > 50000:
            raise ValueError("report content is invalid")
        return content

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if (
            schedule.owner_domain != _OWNER
            or schedule.subject_ref != _SUBJECT
            or type(world_tick) is not int
            or world_tick < schedule.due_tick
        ):
            return ScheduleExecutionResult(
                False, error_code="bp41_report_schedule_mismatch",
                retry_after_tick=max(0, world_tick) + 1,
            )
        stable_key = f"saltwater:bp41:daily-investigation-overdue:{schedule.due_tick}"
        actor_ref = getattr(getattr(self._director, "director_actor", None), "ref", None)
        if not isinstance(actor_ref, str):
            return ScheduleExecutionResult(
                False, error_code="bp41_report_director_unavailable",
                retry_after_tick=world_tick + 1,
            )
        try:
            # A prior durable report means a previous attempt completed the owner
            # write but may have lost the scheduler acknowledgement. Do not issue
            # a second report or duplicate the period.
            existing = next((
                item for item in self._reports.list_reports(actor_ref=actor_ref)
                if item.idempotency_key == stable_key
            ), None)
            if existing is not None:
                self.last_report_id = existing.report_id
                return ScheduleExecutionResult(True)

            dataset = self._reader.read_overdue(world_tick)
            period = schedule.interval_ticks or _INTERVAL_TICKS
            start_tick = max(0, schedule.due_tick - period + 1)
            report = self._director.issue_report_snapshot(
                report_type="daily-investigation-overdue",
                scope="police:investigations",
                period_label=f"ticks {start_tick}-{schedule.due_tick}",
                source_refs=dataset.source_refs,
                source_versions=dataset.source_versions,
                content=dataset.content,
                generated_tick=world_tick,
                template_version=1,
                limitations=dataset.limitations,
                partial=dataset.reconciliation_state == "partial",
                idempotency_key=stable_key,
                query_definition=dataset.query_definition,
                reconciliation_state=dataset.reconciliation_state,
                authorize=self._authorize,
                redact=self._redact,
            )
            self.last_report_id = report.report_id
            return ScheduleExecutionResult(True)
        except Exception:
            return ScheduleExecutionResult(
                False, error_code="bp41_daily_report_failed",
                retry_after_tick=world_tick + 1,
            )


class BP41DailyInvestigationReportScheduleRegistrar:
    """Register recurring report work only after the canonical runtime is active."""

    def __init__(
        self, scheduler: TickScheduler, reader: PostgresBP41InvestigationReportReader,
        reports: Any, director: Any, *, interval_ticks: int = _INTERVAL_TICKS,
    ):
        if type(interval_ticks) is not int or interval_ticks < 1:
            raise ValueError("interval_ticks must be positive")
        self._scheduler = scheduler
        self._interval_ticks = interval_ticks
        self.handler = BP41DailyInvestigationReportHandler(reader, reports, director)
        self.schedule_id: int | None = None
        scheduler.register_subject_handler(_OWNER, _SUBJECT, self.handler)

    def schedule_due_terms(self) -> int | None:
        state = self._scheduler.kernel.status()
        if state.lifecycle.value != "running" or not state.player_present:
            return self.schedule_id
        if self.schedule_id is None:
            self.schedule_id = self._scheduler.register(ScheduleDefinition(
                owner_domain=_OWNER,
                subject_ref=_SUBJECT,
                due_tick=state.world_tick + self._interval_ticks,
                interval_ticks=self._interval_ticks,
                idempotency_key="saltwater:bp41:daily-investigation-overdue:recurring-v1",
                priority=60,
            ))
        return self.schedule_id


def register_bp41_daily_investigation_report_schedule(
    scheduler: TickScheduler, reader: PostgresBP41InvestigationReportReader,
    reports: Any, director: Any, *, interval_ticks: int = _INTERVAL_TICKS,
) -> tuple[int, BP41DailyInvestigationReportHandler]:
    registrar = BP41DailyInvestigationReportScheduleRegistrar(
        scheduler, reader, reports, director, interval_ticks=interval_ticks,
    )
    schedule_id = registrar.schedule_due_terms()
    if schedule_id is None:
        raise ValueError("runtime must be running before immediate BP41 schedule registration")
    return schedule_id, registrar.handler
