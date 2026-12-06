"""Compact BP18 suspect/offender role records for fictional Saltwater.
References BP03 people and BP15 cases; never creates either. Suspicion is not
proof. BP17 victim/witness roles remain independent. No hidden-truth access.
"""
from dataclasses import dataclass, replace

ROLES = frozenset({"PERSON_OF_INTEREST", "SUSPECT", "ACCUSED_PERSON", "ADJUDICATED_OFFENDER"})
STATES = frozenset({"PROPOSED", "ACTIVE", "DISPUTED", "EXCLUDED", "WITHDRAWN", "ENDED", "REOPENED"})
_ALLOWED = {
    "PROPOSED": {"ACTIVE", "DISPUTED", "WITHDRAWN", "ENDED"},
    "ACTIVE": {"DISPUTED", "EXCLUDED", "WITHDRAWN", "ENDED"},
    "DISPUTED": {"ACTIVE", "EXCLUDED", "WITHDRAWN", "ENDED"},
    "EXCLUDED": {"REOPENED", "ENDED"}, "WITHDRAWN": {"REOPENED", "ENDED"},
    "ENDED": {"REOPENED"}, "REOPENED": {"ACTIVE", "DISPUTED", "ENDED"},
}


class SuspectError(ValueError):
    """Invalid suspect/offender role or history event."""


@dataclass(frozen=True)
class RoleEvent:
    event_id: str
    actor: str
    tick: int
    action: str
    detail: str = ""


@dataclass(frozen=True)
class SuspectRole:
    role_id: str
    person_ref: str
    case_id: str
    role: str
    state: str
    basis: str
    source_refs: tuple[str, ...]
    created_actor: str
    created_tick: int
    events: tuple[RoleEvent, ...]


def _actor(value):
    if value != "player" and not (isinstance(value, str) and value.startswith("npc-director:") and value.split(":", 1)[1].strip()):
        raise SuspectError("actor must be player or NPC Director")


def create_role(*, role_id, person_ref, case_id, role, basis, source_refs, actor, tick, event_id):
    _actor(actor)
    if not all(isinstance(x, str) and x.strip() for x in (role_id, person_ref, case_id, basis, event_id)):
        raise SuspectError("stable IDs and documented basis are required")
    if role not in ROLES:
        raise SuspectError("unknown role")
    if isinstance(tick, bool) or not isinstance(tick, int) or tick < 0:
        raise SuspectError("tick must be a non-negative integer")
    refs = tuple(source_refs)
    if not refs or any(not isinstance(x, str) or not x.strip() for x in refs) or len(set(refs)) != len(refs):
        raise SuspectError("unique source references are required")
    event = RoleEvent(event_id, actor, tick, "CREATED", basis)
    return SuspectRole(role_id, person_ref, case_id, role, "PROPOSED", basis, refs, actor, tick, (event,))


def transition(role_record, *, state, actor, tick, event_id, source_refs=(), detail=""):
    _actor(actor)
    if state not in STATES or state not in _ALLOWED.get(role_record.state, set()):
        raise SuspectError("invalid role-state transition")
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= role_record.events[-1].tick:
        raise SuspectError("event tick must increase")
    if not isinstance(event_id, str) or not event_id.strip() or event_id in {e.event_id for e in role_record.events}:
        raise SuspectError("event ID must be new and non-empty")
    refs = tuple(source_refs)
    if any(not isinstance(x, str) or not x.strip() for x in refs) or len(set(refs)) != len(refs):
        raise SuspectError("source references must be unique non-empty IDs")
    event = RoleEvent(event_id, actor, tick, "STATE_CHANGED", detail or state)
    return replace(role_record, state=state, source_refs=tuple(dict.fromkeys(role_record.source_refs + refs)),
                   events=role_record.events + (event,))


def add_source(role_record, *, source_ref, actor, tick, event_id, detail=""):
    _actor(actor)
    if not isinstance(source_ref, str) or not source_ref.strip() or source_ref in role_record.source_refs:
        raise SuspectError("source must be new and non-empty")
    if isinstance(tick, bool) or not isinstance(tick, int) or tick <= role_record.events[-1].tick:
        raise SuspectError("event tick must increase")
    if not isinstance(event_id, str) or not event_id.strip() or event_id in {e.event_id for e in role_record.events}:
        raise SuspectError("event ID must be new and non-empty")
    event = RoleEvent(event_id, actor, tick, "SOURCE_ADDED", detail or source_ref)
    return replace(role_record, source_refs=role_record.source_refs + (source_ref,), events=role_record.events + (event,))
