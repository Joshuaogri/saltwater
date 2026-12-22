"""Canonical tick-based scheduling primitives for BP37-01.

No wall clock, calendar, timezone or tick-duration conversion exists here.
The runtime kernel owns clock advancement; this module owns schedule eligibility
and delegates actions exclusively to injected owner-domain handlers.
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from threading import RLock
from typing import Any, Callable, Protocol
from uuid import UUID, uuid4

from runtime.kernel import Lifecycle, RuntimeKernel

_OWNER = re.compile(r"^[a-z][a-z0-9_]{1,47}$")


class SchedulingError(RuntimeError):
    """A schedule definition or lifecycle operation violates an invariant."""


@dataclass(frozen=True, slots=True)
class ScheduleDefinition:
    owner_domain: str
    subject_ref: str
    due_tick: int
    idempotency_key: str
    interval_ticks: int | None = None
    priority: int = 0
    expires_at_tick: int | None = None

    def validate(self, current_tick: int) -> None:
        if not isinstance(self.owner_domain, str) or not _OWNER.fullmatch(self.owner_domain):
            raise SchedulingError("invalid owner domain")
        if not isinstance(self.subject_ref, str) or not 1 <= len(self.subject_ref) <= 128:
            raise SchedulingError("invalid schedule subject reference")
        if type(self.due_tick) is not int or self.due_tick < current_tick:
            raise SchedulingError("due tick must not precede the committed world tick")
        if self.interval_ticks is not None and (
            type(self.interval_ticks) is not int or self.interval_ticks <= 0
        ):
            raise SchedulingError("interval must be a positive number of ticks")
        if type(self.priority) is not int or not -1000 <= self.priority <= 1000:
            raise SchedulingError("priority is outside the supported range")
        if self.expires_at_tick is not None and (
            type(self.expires_at_tick) is not int or self.expires_at_tick < self.due_tick
        ):
            raise SchedulingError("expiry must not precede due tick")
        if not isinstance(self.idempotency_key, str) or not 1 <= len(self.idempotency_key) <= 128:
            raise SchedulingError("invalid schedule idempotency key")


@dataclass(frozen=True, slots=True)
class DueSchedule:
    schedule_id: int
    owner_domain: str
    subject_ref: str
    due_tick: int
    interval_ticks: int | None
    priority: int
    attempt_count: int
    claim_token: UUID
    idempotency_key: str


@dataclass(frozen=True, slots=True)
class ScheduleExecutionResult:
    success: bool
    error_code: str | None = None
    retry_after_tick: int | None = None


class OwnerScheduleHandler(Protocol):
    def __call__(self, schedule: DueSchedule, *, world_tick: int) -> ScheduleExecutionResult: ...


class ScheduleStore(Protocol):
    def create(self, definition: ScheduleDefinition, current_tick: int) -> int: ...
    def claim_due(self, world_tick: int) -> DueSchedule | None: ...
    def release_claim(self, schedule: DueSchedule) -> bool: ...
    def finish(
        self, schedule: DueSchedule, result: ScheduleExecutionResult, world_tick: int
    ) -> bool: ...


class InMemoryScheduleStore:
    """Deterministic test adapter; production uses PostgresScheduleStore."""

    def __init__(self) -> None:
        self._rows: dict[int, dict[str, Any]] = {}
        self._keys: dict[str, int] = {}
        self._next_id = 1
        self._lock = RLock()

    def create(self, definition: ScheduleDefinition, current_tick: int) -> int:
        definition.validate(current_tick)
        with self._lock:
            prior_id = self._keys.get(definition.idempotency_key)
            if prior_id is not None:
                prior = self._rows[prior_id]["definition"]
                if prior != definition:
                    raise SchedulingError("schedule idempotency key conflicts with prior definition")
                return prior_id
            schedule_id = self._next_id
            self._next_id += 1
            self._keys[definition.idempotency_key] = schedule_id
            self._rows[schedule_id] = {
                "definition": definition, "status": "pending", "attempt_count": 0,
                "retry_after_tick": 0, "claim_token": None, "claimed_at_tick": None,
                "completed_at_tick": None, "last_error_code": None,
            }
            return schedule_id

    def claim_due(self, world_tick: int) -> DueSchedule | None:
        with self._lock:
            eligible = [
                (sid, row) for sid, row in self._rows.items()
                if row["status"] in {"pending", "failed"}
                and row["definition"].due_tick <= world_tick
                and row["retry_after_tick"] <= world_tick
                and (row["definition"].expires_at_tick is None
                     or row["definition"].expires_at_tick >= world_tick)
            ]
            if not eligible:
                for row in self._rows.values():
                    definition = row["definition"]
                    if (row["status"] in {"pending", "failed"}
                            and definition.expires_at_tick is not None
                            and definition.expires_at_tick < world_tick):
                        row["status"] = "expired"
                return None
            schedule_id, row = min(
                eligible,
                key=lambda pair: (
                    pair[1]["definition"].due_tick,
                    -pair[1]["definition"].priority,
                    pair[0],
                ),
            )
            token = uuid4()
            row["status"] = "claimed"
            row["claim_token"] = token
            row["claimed_at_tick"] = world_tick
            row["attempt_count"] += 1
            d = row["definition"]
            return DueSchedule(
                schedule_id, d.owner_domain, d.subject_ref, d.due_tick,
                d.interval_ticks, d.priority, row["attempt_count"], token,
                d.idempotency_key,
            )

    def release_claim(self, schedule: DueSchedule) -> bool:
        """Return an unstarted claim to pending when the runtime pauses before handoff."""
        with self._lock:
            row = self._rows.get(schedule.schedule_id)
            if (row is None or row["status"] != "claimed"
                    or row["claim_token"] != schedule.claim_token):
                return False
            row["status"] = "pending"
            row["claim_token"] = None
            row["claimed_at_tick"] = None
            row["attempt_count"] -= 1
            return True

    def finish(
        self, schedule: DueSchedule, result: ScheduleExecutionResult, world_tick: int
    ) -> bool:
        with self._lock:
            row = self._rows.get(schedule.schedule_id)
            if (row is None or row["status"] != "claimed"
                    or row["claim_token"] != schedule.claim_token):
                return False
            if result.success:
                if schedule.interval_ticks is None:
                    row["status"] = "completed"
                    row["completed_at_tick"] = world_tick
                else:
                    d = row["definition"]
                    next_due_tick = world_tick + d.interval_ticks
                    if d.expires_at_tick is not None and next_due_tick > d.expires_at_tick:
                        row["status"] = "expired"
                    else:
                        row["definition"] = ScheduleDefinition(
                            d.owner_domain, d.subject_ref,
                            next_due_tick, d.idempotency_key,
                            d.interval_ticks, d.priority, d.expires_at_tick,
                        )
                        row["status"] = "pending"
                        row["retry_after_tick"] = 0
                row["last_error_code"] = None
            else:
                if (not result.error_code or len(result.error_code) > 64
                        or result.retry_after_tick is None
                        or result.retry_after_tick < world_tick):
                    raise SchedulingError("failed handler requires error code and retry tick")
                row["status"] = "failed"
                row["retry_after_tick"] = result.retry_after_tick
                row["last_error_code"] = result.error_code
            row["claim_token"] = None
            row["claimed_at_tick"] = None
            return True

    def inspect(self, schedule_id: int) -> dict[str, Any]:
        with self._lock:
            row = self._rows[schedule_id]
            return dict(row)


class PostgresScheduleStore:
    """Thin adapter over the BP37-01 disposable/approved PostgreSQL functions."""

    def __init__(self, connect: Callable[[], Any]):
        self._connect = connect
        # BP37's SQL functions are a disposable-database proposal and are not
        # installed in every playable database. Fall back only when PostgreSQL
        # explicitly reports the create function is absent; never hide other DB
        # errors or attempt to apply a migration from the game server.
        self._fallback_store: InMemoryScheduleStore | None = None

    def create(self, definition: ScheduleDefinition, current_tick: int) -> int:
        definition.validate(current_tick)
        if self._fallback_store is not None:
            return self._fallback_store.create(definition, current_tick)
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_runtime.create_schedule(%s,%s,%s,%s,%s,%s,%s)",
                        (definition.owner_domain, definition.subject_ref,
                         definition.due_tick, definition.interval_ticks,
                         definition.priority, definition.expires_at_tick,
                         definition.idempotency_key),
                    )
                    return cur.fetchone()[0]
        except Exception as exc:
            if getattr(exc, "sqlstate", None) != "42883":
                raise
            self._fallback_store = InMemoryScheduleStore()
            return self._fallback_store.create(definition, current_tick)
        finally:
            conn.close()

    def claim_due(self, world_tick: int) -> DueSchedule | None:
        if self._fallback_store is not None:
            return self._fallback_store.claim_due(world_tick)
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    # SQL re-reads and locks the authoritative runtime row; the
                    # argument is deliberately not trusted for eligibility.
                    cur.execute("SELECT * FROM sw_runtime.claim_due_schedule()")
                    row = cur.fetchone()
                    if row is None:
                        return None
                    return DueSchedule(*row)
        finally:
            conn.close()

    def release_claim(self, schedule: DueSchedule) -> bool:
        """Release only the claim whose owner handler has not yet been invoked."""
        if self._fallback_store is not None:
            return self._fallback_store.release_claim(schedule)
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_runtime.release_unstarted_schedule_claim(%s,%s)",
                        (schedule.schedule_id, schedule.claim_token),
                    )
                    return bool(cur.fetchone()[0])
        finally:
            conn.close()

    def finish(
        self, schedule: DueSchedule, result: ScheduleExecutionResult, world_tick: int
    ) -> bool:
        if self._fallback_store is not None:
            return self._fallback_store.finish(schedule, result, world_tick)
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_runtime.finish_schedule(%s,%s,%s,%s,%s)",
                        (schedule.schedule_id, schedule.claim_token, result.success,
                         result.retry_after_tick, result.error_code),
                    )
                    return bool(cur.fetchone()[0])
        finally:
            conn.close()


class TickScheduler:
    """Clock-gated scheduler; due status never conveys domain action authority."""

    def __init__(
        self,
        kernel: RuntimeKernel,
        store: ScheduleStore,
        handlers: dict[str, OwnerScheduleHandler],
    ) -> None:
        self.kernel = kernel
        self.store = store
        self.handlers = dict(handlers)
        self.subject_handlers: dict[tuple[str, str], OwnerScheduleHandler] = {}
        self.last_dispatch_succeeded: bool | None = None
        self.last_dispatch_schedule: DueSchedule | None = None
        self.last_dispatch_result: ScheduleExecutionResult | None = None
        self.last_failed_dispatch_schedule: DueSchedule | None = None
        self.last_failed_dispatch_result: ScheduleExecutionResult | None = None

    def register_owner_handler(
        self, owner_domain: str, handler: OwnerScheduleHandler
    ) -> None:
        """Register one domain fallback without silently replacing an existing owner."""
        if not isinstance(owner_domain, str) or not _OWNER.fullmatch(owner_domain):
            raise SchedulingError("invalid owner domain")
        if not callable(handler):
            raise SchedulingError("owner handler must be callable")
        if owner_domain in self.handlers:
            raise SchedulingError("owner handler is already registered")
        self.handlers[owner_domain] = handler

    def register_subject_handler(
        self, owner_domain: str, subject_ref: str, handler: OwnerScheduleHandler
    ) -> None:
        """Register a precise owner/subject handler without replacing its domain fallback."""
        if not isinstance(owner_domain, str) or not _OWNER.fullmatch(owner_domain):
            raise SchedulingError("invalid owner domain")
        if not isinstance(subject_ref, str) or not 1 <= len(subject_ref) <= 128:
            raise SchedulingError("invalid schedule subject reference")
        if not callable(handler):
            raise SchedulingError("subject handler must be callable")
        key = (owner_domain, subject_ref)
        if key in self.subject_handlers:
            raise SchedulingError("owner/subject handler is already registered")
        self.subject_handlers[key] = handler

    def register(self, definition: ScheduleDefinition) -> int:
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            raise SchedulingError("scheduling is frozen unless player is present and runtime is running")
        return self.store.create(definition, state.world_tick)

    def dispatch_one(self) -> bool:
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            return False
        schedule = self.store.claim_due(state.world_tick)
        if schedule is None:
            self.last_dispatch_succeeded = None
            self.last_dispatch_schedule = None
            self.last_dispatch_result = None
            return False
        self.last_dispatch_schedule = schedule
        self.last_dispatch_result = None
        # Re-check immediately before handing work to its owner domain.
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            # The owner handler has not been invoked, so this claim can be
            # safely released. If release loses a pause/resume race or fails,
            # retain it for BP39 reconciliation; never guess and dispatch it.
            try:
                self.store.release_claim(schedule)
            except Exception:
                pass
            return False
        handler = self.subject_handlers.get(
            (schedule.owner_domain, schedule.subject_ref)
        ) or self.handlers.get(schedule.owner_domain)
        if handler is None:
            result = ScheduleExecutionResult(
                False, error_code="owner_handler_missing",
                retry_after_tick=state.world_tick + 1,
            )
        else:
            try:
                result = handler(schedule, world_tick=state.world_tick)
                if not isinstance(result, ScheduleExecutionResult):
                    result = ScheduleExecutionResult(
                        False, error_code="invalid_handler_result",
                        retry_after_tick=state.world_tick + 1,
                    )
            except Exception:
                result = ScheduleExecutionResult(
                    False, error_code="owner_handler_error",
                    retry_after_tick=state.world_tick + 1,
                )
        if type(result.success) is not bool:
            result = ScheduleExecutionResult(
                False, error_code="invalid_handler_result",
                retry_after_tick=state.world_tick + 1,
            )
        elif not result.success and (
            not isinstance(result.error_code, str)
            or not 1 <= len(result.error_code) <= 64
            or type(result.retry_after_tick) is not int
            or result.retry_after_tick < state.world_tick
        ):
            result = ScheduleExecutionResult(
                False, error_code="invalid_handler_result",
                retry_after_tick=state.world_tick + 1,
            )
        # Re-check after handler return; the PostgreSQL store independently
        # revalidates lifecycle under its runtime-row lock during finalization.
        final_state = self.kernel.status()
        if final_state.lifecycle != Lifecycle.RUNNING or not final_state.player_present:
            return False
        finished = self.store.finish(schedule, result, final_state.world_tick)
        self.last_dispatch_result = result
        self.last_dispatch_succeeded = bool(finished and result.success)
        if not self.last_dispatch_succeeded:
            self.last_failed_dispatch_schedule = schedule
            self.last_failed_dispatch_result = result
        return finished
