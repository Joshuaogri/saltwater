"""BP16 lightweight, player-directed investigative work for Saltwater.

BP16 references BP15 cases and source-domain records; it never copies source
records or reads BP14 hidden occurrence truth. Immutable values make history
append-only. Persistence belongs to BP38/BP39.
"""
from __future__ import annotations
from dataclasses import dataclass, replace

ACTORS = ("player", "npc-director:")
INVESTIGATION_STATES = frozenset({"OPEN", "ACTIVE", "PAUSED", "BLOCKED", "DORMANT", "CLOSED"})
TASK_STATES = frozenset({"OPEN", "ASSIGNED", "IN_PROGRESS", "COMPLETED", "BLOCKED", "CANCELLED"})


class InvestigationError(ValueError):
    """Invalid investigative action or record."""


def _required(value: str, name: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise InvestigationError(f"{name} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[len("npc-director:"):].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


@dataclass(frozen=True, slots=True)
class InvestigationEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str
    subject_ref: str | None = None


@dataclass(frozen=True, slots=True)
class InvestigationTask:
    task_id: str
    description: str
    status: str
    owner_ref: str | None
    created_tick: int


@dataclass(frozen=True, slots=True)
class Investigation:
    investigation_id: str
    case_id: str
    title: str
    status: str
    created_by: str
    created_tick: int
    tasks: tuple[InvestigationTask, ...]
    source_refs: tuple[str, ...]
    events: tuple[InvestigationEvent, ...]


def _append(inv: Investigation, *, event_id: str, kind: str, actor_ref: str,
            tick: int, reason: str, subject_ref: str | None = None) -> tuple[InvestigationEvent, ...]:
    event_id = _required(event_id, "event_id")
    if type(tick) is not int or tick < inv.created_tick or (inv.events and tick < inv.events[-1].tick):
        raise InvestigationError("event tick must be monotonic and not precede creation")
    if any(e.event_id == event_id for e in inv.events):
        raise InvestigationError("event IDs must be unique")
    event = InvestigationEvent(event_id, kind, _actor(actor_ref), tick,
                               _required(reason, "reason"), subject_ref)
    return inv.events + (event,)


def create_investigation(*, investigation_id: str, case_id: str, title: str,
                          actor_ref: str, tick: int) -> Investigation:
    """Open investigative work under an existing BP15 case ID."""
    iid, cid, title = (_required(investigation_id, "investigation_id"),
                       _required(case_id, "case_id"), _required(title, "title"))
    actor = _actor(actor_ref)
    if type(tick) is not int or tick < 0:
        raise InvestigationError("tick must be a non-negative integer")
    inv = Investigation(iid, cid, title, "OPEN", actor, tick, (), (), ())
    return replace(inv, events=_append(inv, event_id=f"{iid}:E001",
        kind="INVESTIGATION_OPENED", actor_ref=actor, tick=tick, reason="Investigation opened"))


def add_task(inv: Investigation, *, task_id: str, description: str,
             actor_ref: str, tick: int, reason: str) -> Investigation:
    if not isinstance(inv, Investigation) or inv.status == "CLOSED":
        raise InvestigationError("an open investigation is required")
    task_id, description = _required(task_id, "task_id"), _required(description, "description")
    if any(t.task_id == task_id for t in inv.tasks):
        raise InvestigationError("task IDs must be unique within an investigation")
    events = _append(inv, event_id=f"{task_id}:CREATED", kind="TASK_CREATED",
                     actor_ref=actor_ref, tick=tick, reason=reason, subject_ref=task_id)
    task = InvestigationTask(task_id, description, "OPEN", None, tick)
    return replace(inv, status="ACTIVE", tasks=inv.tasks + (task,), events=events)


def update_task(inv: Investigation, *, task_id: str, new_status: str,
                actor_ref: str, tick: int, reason: str,
                owner_ref: str | None = None, event_id: str) -> Investigation:
    if not isinstance(inv, Investigation) or inv.status == "CLOSED":
        raise InvestigationError("an open investigation is required")
    if new_status not in TASK_STATES:
        raise InvestigationError("unknown task status")
    found = next((t for t in inv.tasks if t.task_id == task_id), None)
    if found is None:
        raise InvestigationError("task not found")
    allowed = {
        "OPEN": {"ASSIGNED", "CANCELLED"},
        "ASSIGNED": {"IN_PROGRESS", "BLOCKED", "CANCELLED"},
        "IN_PROGRESS": {"COMPLETED", "BLOCKED", "CANCELLED"},
        "BLOCKED": {"ASSIGNED", "IN_PROGRESS", "CANCELLED"},
        "COMPLETED": set(), "CANCELLED": set(),
    }
    if new_status not in allowed[found.status]:
        raise InvestigationError(f"invalid task transition: {found.status} -> {new_status}")
    owner = _actor(owner_ref) if owner_ref is not None else found.owner_ref
    if new_status == "ASSIGNED" and owner is None:
        raise InvestigationError("an assigned task requires an owner")
    events = _append(inv, event_id=event_id, kind="TASK_" + new_status,
                     actor_ref=actor_ref, tick=tick, reason=reason, subject_ref=task_id)
    changed = replace(found, status=new_status, owner_ref=owner)
    tasks = tuple(changed if t.task_id == task_id else t for t in inv.tasks)
    return replace(inv, status="ACTIVE", tasks=tasks, events=events)


def link_source(inv: Investigation, *, source_ref: str, actor_ref: str,
                tick: int, reason: str, event_id: str) -> Investigation:
    """Link an existing source record by reference; never copy or promote it."""
    source_ref = _required(source_ref, "source_ref")
    if source_ref in inv.source_refs:
        raise InvestigationError("source reference already linked")
    events = _append(inv, event_id=event_id, kind="SOURCE_LINKED",
                     actor_ref=actor_ref, tick=tick, reason=reason, subject_ref=source_ref)
    return replace(inv, source_refs=inv.source_refs + (source_ref,), events=events)


def record_action(inv: Investigation, *, action: str, actor_ref: str,
                  tick: int, reason: str, event_id: str) -> Investigation:
    """Append an attributed action/decision without asserting its success."""
    action = _required(action, "action")
    events = _append(inv, event_id=event_id, kind="INVESTIGATIVE_ACTION",
                     actor_ref=actor_ref, tick=tick, reason=f"{reason.strip()}: {action}")
    return replace(inv, events=events)


def set_investigation_status(inv: Investigation, *, new_status: str,
                             actor_ref: str, tick: int, reason: str,
                             event_id: str) -> Investigation:
    allowed = {
        "OPEN": {"ACTIVE", "PAUSED", "BLOCKED", "DORMANT", "CLOSED"},
        "ACTIVE": {"PAUSED", "BLOCKED", "DORMANT", "CLOSED"},
        "PAUSED": {"ACTIVE", "BLOCKED", "DORMANT", "CLOSED"},
        "BLOCKED": {"ACTIVE", "PAUSED", "DORMANT", "CLOSED"},
        "DORMANT": {"ACTIVE", "CLOSED"},
        "CLOSED": set(),
    }
    if new_status not in allowed.get(inv.status, set()):
        raise InvestigationError(f"invalid investigation transition: {inv.status} -> {new_status}")
    events = _append(inv, event_id=event_id, kind="INVESTIGATION_" + new_status,
                     actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(inv, status=new_status, events=events)
