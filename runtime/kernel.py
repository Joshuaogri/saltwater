"""Deterministic Saltwater runtime kernel and PostgreSQL persistence adapter."""
from __future__ import annotations

from dataclasses import dataclass, field, replace
import json
from datetime import datetime, timezone
from enum import StrEnum
from threading import RLock
from typing import Any, Callable, Protocol
from uuid import UUID, uuid4


class Lifecycle(StrEnum):
    STOPPED = "stopped"
    READY = "ready"
    RUNNING = "running"
    PAUSED = "paused"
    RECOVERING = "recovering"
    SAFE_HALT = "safe_halt"


TRANSITIONS = {
    Lifecycle.STOPPED: {Lifecycle.READY},
    Lifecycle.READY: {Lifecycle.STOPPED, Lifecycle.RUNNING, Lifecycle.RECOVERING},
    Lifecycle.RUNNING: {Lifecycle.STOPPED, Lifecycle.PAUSED, Lifecycle.RECOVERING},
    Lifecycle.PAUSED: {Lifecycle.STOPPED, Lifecycle.RUNNING, Lifecycle.RECOVERING},
    Lifecycle.RECOVERING: {Lifecycle.READY, Lifecycle.SAFE_HALT},
    Lifecycle.SAFE_HALT: {Lifecycle.RECOVERING},
}

LIFECYCLE_EVENT = {
    (Lifecycle.STOPPED, Lifecycle.READY): "RUNTIME_READY",
    (Lifecycle.READY, Lifecycle.RUNNING): "RUNTIME_START",
    (Lifecycle.PAUSED, Lifecycle.RUNNING): "RUNTIME_RESUME",
    (Lifecycle.RUNNING, Lifecycle.PAUSED): "RUNTIME_PAUSE",
    (Lifecycle.RUNNING, Lifecycle.STOPPED): "RUNTIME_STOP",
    (Lifecycle.READY, Lifecycle.STOPPED): "RUNTIME_STOP",
    (Lifecycle.PAUSED, Lifecycle.STOPPED): "RUNTIME_STOP",
    (Lifecycle.READY, Lifecycle.RECOVERING): "RUNTIME_RECOVERY",
    (Lifecycle.RUNNING, Lifecycle.RECOVERING): "RUNTIME_RECOVERY",
    (Lifecycle.PAUSED, Lifecycle.RECOVERING): "RUNTIME_RECOVERY",
    (Lifecycle.RECOVERING, Lifecycle.READY): "RUNTIME_RECOVERY",
    (Lifecycle.RECOVERING, Lifecycle.SAFE_HALT): "RUNTIME_RECOVERY",
    (Lifecycle.SAFE_HALT, Lifecycle.RECOVERING): "RUNTIME_RECOVERY",
}


class KernelError(RuntimeError):
    """A requested operation violates a runtime invariant."""


@dataclass(frozen=True, slots=True)
class Event:
    event_id: int
    code: str
    world_tick: int
    occurred_at_tick: int
    causation_id: int | None = None
    correlation_id: UUID | None = None
    idempotency_key: str | None = None
    subject_kind: str | None = None
    subject_id: int | None = None
    source_ref: str | None = None
    attributes: dict[str, Any] = field(default_factory=dict)

    def __post_init__(self) -> None:
        if not isinstance(self.attributes, dict):
            raise TypeError("event attributes must be a JSON object")
        object.__setattr__(self, "attributes", dict(self.attributes))


@dataclass(slots=True)
class RuntimeState:
    lifecycle: Lifecycle = Lifecycle.STOPPED
    player_present: bool = False
    bootstrap_open: bool = True
    world_tick: int = 0
    calendar_day: int = 0
    minute_of_day: int = 0
    last_event_id: int | None = None


class RuntimeStore(Protocol):
    """Atomic persistence boundary implemented by a durable store."""

    def snapshot(self) -> RuntimeState: ...
    def transition(self, target: Lifecycle, player_present: bool) -> RuntimeState: ...
    def append_tick(self, event: Event) -> RuntimeState: ...
    def append_event(self, event: Event) -> Event: ...
    def close_bootstrap(self) -> RuntimeState: ...


@dataclass
class InMemoryRuntimeStore:
    """Test-only store; never use this adapter for an authoritative game session."""

    state: RuntimeState = field(default_factory=RuntimeState)
    events: list[Event] = field(default_factory=list)
    idempotency: dict[str, Event] = field(default_factory=dict)
    _next_event_id: int = 1
    _lock: RLock = field(default_factory=RLock, repr=False)

    def snapshot(self) -> RuntimeState:
        with self._lock:
            return replace(self.state)

    def _append(self, event: Event) -> Event:
        stored = replace(event, event_id=self._next_event_id)
        self._next_event_id += 1
        self.events.append(stored)
        if stored.idempotency_key:
            self.idempotency[stored.idempotency_key] = stored
        self.state.last_event_id = stored.event_id
        return stored

    def close_bootstrap(self) -> RuntimeState:
        with self._lock:
            if not self.state.bootstrap_open:
                return self.snapshot()
            if self.state.lifecycle != Lifecycle.READY or self.state.world_tick != 0:
                raise KernelError("bootstrap can close only in ready state at world tick zero")
            self.state.bootstrap_open = False
            return self.snapshot()

    def transition(self, target: Lifecycle, player_present: bool) -> RuntimeState:
        with self._lock:
            old = self.state.lifecycle
            if target != old and target not in TRANSITIONS[old]:
                raise KernelError(f"invalid lifecycle transition: {old} -> {target}")
            if target == old:
                if player_present != self.state.player_present:
                    raise KernelError("presence changes require a lifecycle transition")
                return self.snapshot()
            if target == Lifecycle.RUNNING and (self.state.bootstrap_open or not player_present):
                raise KernelError("runtime requires closed bootstrap and a present player")
            if target == Lifecycle.STOPPED and player_present:
                raise KernelError("stopped runtime cannot have a present player")
            self.state.lifecycle = target
            self.state.player_present = player_present
            code = LIFECYCLE_EVENT.get((old, target))
            if code:
                self._append(Event(0, code, self.state.world_tick, self.state.world_tick))
            return self.snapshot()

    @staticmethod
    def _same_event(existing: Event, requested: Event) -> bool:
        return (
            existing.code == requested.code
            and existing.subject_kind == requested.subject_kind
            and existing.subject_id == requested.subject_id
            and existing.source_ref == requested.source_ref
            and existing.attributes == requested.attributes
            and existing.correlation_id == requested.correlation_id
        )

    def append_event(self, event: Event) -> Event:
        with self._lock:
            if event.idempotency_key and event.idempotency_key in self.idempotency:
                existing = self.idempotency[event.idempotency_key]
                if not self._same_event(existing, event):
                    raise KernelError("idempotency key was already used for a different event payload")
                return existing
            if event.world_tick != self.state.world_tick:
                raise KernelError("event tick must equal committed runtime tick")
            if self.state.lifecycle != Lifecycle.RUNNING or not self.state.player_present:
                raise KernelError("world events require a running, player-present runtime")
            if event.causation_id and event.causation_id not in {e.event_id for e in self.events}:
                raise KernelError("causation event does not exist")
            return self._append(event)

    def append_tick(self, event: Event) -> RuntimeState:
        with self._lock:
            if event.idempotency_key and event.idempotency_key in self.idempotency:
                existing = self.idempotency[event.idempotency_key]
                if not self._same_event(existing, event) or existing.code != "CLOCK_ADVANCE":
                    raise KernelError("idempotency key was already used for a different event payload")
                return self.snapshot()
            if self.state.lifecycle != Lifecycle.RUNNING or not self.state.player_present:
                raise KernelError("world time is frozen unless player is present and runtime is running")
            if event.world_tick != self.state.world_tick + 1:
                raise KernelError("tick must advance exactly once")
            self.state.world_tick += 1
            self._append(event)
            return self.snapshot()


class PostgresRuntimeStore:
    """Transactional PostgreSQL adapter using a psycopg-compatible connection factory.

    The adapter never creates schemas or seeds world data. Apply the approved
    schema proposal separately to a disposable database before using this class.
    """

    def __init__(self, connect: Callable[[], Any]):
        self._connect = connect

    def _open(self):
        conn = self._connect()
        return conn

    @staticmethod
    def _state(cur) -> RuntimeState:
        cur.execute(
            "SELECT state,player_present,bootstrap_open,world_tick,calendar_day,minute_of_day,last_event_id "
            "FROM sw_runtime.state WHERE singleton=1"
        )
        row = cur.fetchone()
        if row is None:
            raise KernelError("runtime singleton is missing")
        return RuntimeState(
            lifecycle=list(Lifecycle)[int(row[0])],
            player_present=row[1],
            bootstrap_open=row[2],
            world_tick=row[3],
            calendar_day=row[4],
            minute_of_day=row[5],
            last_event_id=row[6],
        )

    def snapshot(self) -> RuntimeState:
        conn = self._open()
        try:
            with conn:
                with conn.cursor() as cur:
                    return self._state(cur)
        finally:
            conn.close()

    def close_bootstrap(self) -> RuntimeState:
        conn = self._open()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT state,bootstrap_open,world_tick FROM sw_runtime.state "
                        "WHERE singleton=1 FOR UPDATE"
                    )
                    row = cur.fetchone()
                    if row is None:
                        raise KernelError("runtime singleton is missing")
                    if row[1]:
                        if row[0] != 1 or row[2] != 0:
                            raise KernelError("bootstrap can close only in ready state at world tick zero")
                        cur.execute("UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1")
                    return self._state(cur)
        finally:
            conn.close()

    def transition(self, target: Lifecycle, player_present: bool) -> RuntimeState:
        conn = self._open()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT state,player_present,bootstrap_open,world_tick "
                        "FROM sw_runtime.state WHERE singleton=1 FOR UPDATE"
                    )
                    row = cur.fetchone()
                    if row is None:
                        raise KernelError("runtime singleton is missing")
                    old = list(Lifecycle)[int(row[0])]
                    if target == old:
                        if player_present != row[1]:
                            raise KernelError("presence changes require a lifecycle transition")
                        return self._state(cur)
                    if target not in TRANSITIONS[old]:
                        raise KernelError(f"invalid lifecycle transition: {old} -> {target}")
                    if target == Lifecycle.RUNNING and (row[2] or not player_present):
                        raise KernelError("runtime requires closed bootstrap and a present player")
                    if target == Lifecycle.STOPPED and player_present:
                        raise KernelError("stopped runtime cannot have a present player")
                    code = LIFECYCLE_EVENT.get((old, target))
                    cur.execute(
                        "UPDATE sw_runtime.state SET state=%s,player_present=%s WHERE singleton=1",
                        (list(Lifecycle).index(target), player_present),
                    )
                    if code:
                        event_id = self._insert_event(cur, code, row[3], None, None, None)
                        cur.execute(
                            "UPDATE sw_runtime.state SET last_event_id=%s WHERE singleton=1",
                            (event_id,),
                        )
                    return self._state(cur)
        finally:
            conn.close()

    def _insert_event(self, cur, code: str, tick: int, causation_id: int | None,
                      correlation_id: UUID | None, idempotency_key: str | None, *,
                      subject_kind: str | None = None, subject_id: int | None = None,
                      source_ref: str | None = None, attributes: dict[str, Any] | None = None) -> int:
        cur.execute("SELECT event_type_id FROM sw_core.event_type WHERE event_code=%s", (code,))
        type_row = cur.fetchone()
        if type_row is None:
            raise KernelError(f"unknown event code: {code}")
        payload = attributes or {}
        try:
            encoded = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        except (TypeError, ValueError) as exc:
            raise KernelError("event attributes must contain JSON-compatible values") from exc
        cur.execute(
            "INSERT INTO sw_core.simulation_event "
            "(event_type_id,occurred_at,world_tick,causation_event_id,correlation_id,idempotency_key,"
            "subject_kind,subject_id,source_ref,attributes) "
            "VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s::jsonb) RETURNING event_id",
            (type_row[0], datetime.now(timezone.utc), tick, causation_id, correlation_id,
             idempotency_key, subject_kind, subject_id, source_ref, encoded),
        )
        return cur.fetchone()[0]

    def append_event(self, event: Event) -> Event:
        conn = self._open()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT state,player_present,world_tick FROM sw_runtime.state "
                        "WHERE singleton=1 FOR UPDATE"
                    )
                    row = cur.fetchone()
                    if row is None:
                        raise KernelError("runtime singleton is missing")
                    if event.idempotency_key:
                        cur.execute(
                            "SELECT e.event_id,t.event_code,e.world_tick,e.causation_event_id,e.correlation_id,e.idempotency_key,"
                            "e.subject_kind,e.subject_id,e.source_ref,e.attributes "
                            "FROM sw_core.simulation_event e JOIN sw_core.event_type t USING(event_type_id) "
                            "WHERE e.idempotency_key=%s",
                            (event.idempotency_key,),
                        )
                        prior = cur.fetchone()
                        if prior:
                            stored_attributes = dict(prior[9] or {})
                            if (
                                prior[1] != event.code
                                or prior[4] != event.correlation_id
                                or prior[6] != event.subject_kind
                                or prior[7] != event.subject_id
                                or prior[8] != event.source_ref
                                or stored_attributes != event.attributes
                            ):
                                raise KernelError("idempotency key was already used for a different event payload")
                            return Event(
                                prior[0], prior[1], prior[2], prior[2], prior[3], prior[4], prior[5],
                                prior[6], prior[7], prior[8], stored_attributes,
                            )
                    if row[0] != 2 or not row[1]:
                        raise KernelError("world events require a running, player-present runtime")
                    if event.world_tick != row[2]:
                        raise KernelError("event tick must equal committed runtime tick")
                    event_id = self._insert_event(
                        cur, event.code, row[2], event.causation_id,
                        event.correlation_id, event.idempotency_key,
                        subject_kind=event.subject_kind, subject_id=event.subject_id,
                        source_ref=event.source_ref, attributes=event.attributes,
                    )
                    cur.execute("UPDATE sw_runtime.state SET last_event_id=%s WHERE singleton=1", (event_id,))
                    return replace(event, event_id=event_id)
        finally:
            conn.close()

    def append_tick(self, event: Event) -> RuntimeState:
        conn = self._open()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT state,player_present,world_tick FROM sw_runtime.state "
                        "WHERE singleton=1 FOR UPDATE"
                    )
                    row = cur.fetchone()
                    if row is None:
                        raise KernelError("runtime singleton is missing")
                    if event.idempotency_key:
                        cur.execute(
                            "SELECT t.event_code,e.correlation_id,e.subject_kind,e.subject_id,e.source_ref,e.attributes "
                            "FROM sw_core.simulation_event e "
                            "JOIN sw_core.event_type t USING(event_type_id) WHERE e.idempotency_key=%s",
                            (event.idempotency_key,),
                        )
                        prior = cur.fetchone()
                        if prior:
                            if (
                                prior[0] != "CLOCK_ADVANCE"
                                or prior[1] != event.correlation_id
                                or prior[2] != event.subject_kind
                                or prior[3] != event.subject_id
                                or prior[4] != event.source_ref
                                or dict(prior[5] or {}) != event.attributes
                            ):
                                raise KernelError("idempotency key was already used for a different event payload")
                            return self._state(cur)
                    if row[0] != 2 or not row[1]:
                        raise KernelError("world time is frozen unless player is present and runtime is running")
                    next_tick = row[2] + 1
                    if event.world_tick != next_tick:
                        raise KernelError("tick must advance exactly once")
                    cur.execute("UPDATE sw_runtime.state SET world_tick=%s WHERE singleton=1", (next_tick,))
                    event_id = self._insert_event(
                        cur, "CLOCK_ADVANCE", next_tick, None, event.correlation_id,
                        event.idempotency_key, subject_kind=event.subject_kind,
                        subject_id=event.subject_id, source_ref=event.source_ref,
                        attributes=event.attributes,
                    )
                    cur.execute("UPDATE sw_runtime.state SET last_event_id=%s WHERE singleton=1", (event_id,))
                    # The BP03 movement write is deliberately inside the same
                    # transaction as CLOCK_ADVANCE. Any failure rolls both back.
                    movement = event.attributes.get("bp03_movement")
                    if movement is not None:
                        if event.subject_kind != "person" or type(event.subject_id) is not int or event.subject_id < 1:
                            raise KernelError("BP03 movement requires the authenticated canonical person subject")
                        if not isinstance(movement, dict):
                            raise KernelError("BP03 movement metadata must be an object")
                        required = {
                            "from_location_ref", "to_location_ref", "movement_kind",
                            "travel_mode", "confidence", "occurred_tick", "source_ref",
                            "actor_ref", "reason",
                        }
                        if set(movement) != required:
                            raise KernelError("BP03 movement metadata is incomplete or contains unsupported fields")
                        for key in ("from_location_ref", "to_location_ref", "source_ref", "actor_ref", "reason"):
                            value = movement[key]
                            limit = 200 if key in {"from_location_ref", "to_location_ref", "source_ref"} else 120 if key == "actor_ref" else 240
                            if not isinstance(value, str) or not value.strip() or len(value) > limit:
                                raise KernelError(f"BP03 movement {key} is invalid")
                        if movement["from_location_ref"] == movement["to_location_ref"]:
                            raise KernelError("BP03 movement must connect two different road junctions")
                        if movement["movement_kind"] != "estimated":
                            raise KernelError("player road travel must be recorded as an estimated movement")
                        if movement["travel_mode"] not in {"walking", "driving"}:
                            raise KernelError("player road travel mode is unsupported")
                        confidence = movement["confidence"]
                        if isinstance(confidence, bool) or not isinstance(confidence, (int, float)) or not 0 <= confidence <= 1:
                            raise KernelError("BP03 movement confidence must be between zero and one")
                        if type(movement["occurred_tick"]) is not int or movement["occurred_tick"] != next_tick:
                            raise KernelError("BP03 movement must be recorded at the exact clock tick being committed")
                        if not movement["source_ref"].startswith("player-road-step:") or movement["source_ref"] != event.idempotency_key:
                            raise KernelError("BP03 movement source reference must match the player road step idempotency key")
                        if not movement["actor_ref"].startswith("player:"):
                            raise KernelError("BP03 movement actor must be the authenticated player")
                        cur.execute(
                            """SELECT sw_people.record_person_movement(
                                %s::integer,%s::text,%s::text,%s::text,%s::text,
                                %s::numeric,%s::bigint,%s::text,%s::text,%s::text
                            )""",
                            (
                                event.subject_id,
                                movement["from_location_ref"],
                                movement["to_location_ref"],
                                movement["movement_kind"],
                                movement["travel_mode"],
                                confidence,
                                movement["occurred_tick"],
                                movement["source_ref"],
                                movement["actor_ref"],
                                movement["reason"],
                            ),
                        )
                        cur.execute(
                            "SELECT event_id FROM sw_people.person_movement_event WHERE person_id=%s AND source_ref=%s",
                            (event.subject_id, movement["source_ref"]),
                        )
                        movement_row = cur.fetchone()
                        if movement_row is None:
                            raise KernelError("BP03 movement record could not be verified")
                        cur.execute(
                            "UPDATE sw_runtime.state SET last_event_id=%s WHERE singleton=1",
                            (movement_row[0],),
                        )
                    return self._state(cur)
        finally:
            conn.close()


class RuntimeKernel:
    def __init__(self, store: RuntimeStore):
        self.store = store

    def status(self) -> RuntimeState:
        return self.store.snapshot()

    def close_bootstrap(self) -> RuntimeState:
        return self.store.close_bootstrap()

    def transition(self, target: Lifecycle, *, player_present: bool = False) -> RuntimeState:
        return self.store.transition(target, player_present)

    def record(self, code: str, *, idempotency_key: str | None = None,
               causation_id: int | None = None, correlation_id: UUID | None = None,
               subject_kind: str | None = None, subject_id: int | None = None,
               source_ref: str | None = None, attributes: dict[str, Any] | None = None) -> Event:
        state = self.store.snapshot()
        event = Event(
            0, code, state.world_tick, state.world_tick,
            causation_id, correlation_id, idempotency_key,
            subject_kind, subject_id, source_ref, attributes or {},
        )
        return self.store.append_event(event)

    def advance_tick(self, *, idempotency_key: str | None = None,
                     correlation_id: UUID | None = None,
                     subject_kind: str | None = None, subject_id: int | None = None,
                     source_ref: str | None = None,
                     attributes: dict[str, Any] | None = None) -> RuntimeState:
        state = self.store.snapshot()
        event = Event(
            0, "CLOCK_ADVANCE", state.world_tick + 1, state.world_tick + 1,
            correlation_id=correlation_id, idempotency_key=idempotency_key,
            subject_kind=subject_kind, subject_id=subject_id,
            source_ref=source_ref, attributes=attributes or {},
        )
        return self.store.append_tick(event)
