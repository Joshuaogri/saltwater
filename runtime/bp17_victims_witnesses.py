"""BP17 compact victim/witness participation records for fictional Saltwater.

Person and case identity remain BP03/BP15-owned. This module stores case-role
episodes and participant-facing preferences as references and immutable events.
It never creates people, converts accounts into evidence, or infers guilt.
"""
from dataclasses import dataclass, replace

ROLES = frozenset({"ALLEGED_VICTIM", "AFFECTED_PERSON", "WITNESS",
                   "POTENTIAL_WITNESS", "REPORTING_PERSON", "CALLER",
                   "INDIRECTLY_AFFECTED", "EXPERT_WITNESS",
                   "REPRESENTATIVE", "SUPPORT_PERSON", "CONFIDENTIAL_PARTICIPANT"})
ROLE_STATES = frozenset({"PROPOSED", "ACTIVE", "DISPUTED", "WITHDRAWN",
                         "ENDED", "MISTAKEN", "REOPENED"})
CONTACT_OUTCOMES = frozenset({"ATTEMPTED", "CONNECTED", "REFUSED",
                              "INTERRUPTED", "UNSAFE", "UNSUCCESSFUL", "DEFERRED"})


class ParticipantError(ValueError):
    """Invalid participant record or action."""


def _required(value, name):
    if not isinstance(value, str) or not value.strip():
        raise ParticipantError(f"{name} is required")
    return value.strip()


def _actor(value):
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be player or NPC Director")


@dataclass(frozen=True, slots=True)
class ParticipantEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str
    participant_id: str


@dataclass(frozen=True, slots=True)
class ParticipantRole:
    participant_id: str
    person_ref: str
    case_id: str
    role: str
    status: str
    source_ref: str
    created_tick: int


@dataclass(frozen=True, slots=True)
class ParticipantRecord:
    roles: tuple[ParticipantRole, ...]
    safe_contact_ref: str | None
    allowed_contact_methods: tuple[str, ...]
    needs_state: str
    source_refs: tuple[str, ...]
    events: tuple[ParticipantEvent, ...]


def create_participant(*, participant_id, person_ref, case_id, role,
                       source_ref, actor_ref, tick):
    pid, person, case, source = (_required(participant_id, "participant_id"),
        _required(person_ref, "person_ref"), _required(case_id, "case_id"),
        _required(source_ref, "source_ref"))
    if role not in ROLES:
        raise ParticipantError("unsupported participant role")
    actor = _actor(actor_ref)
    if type(tick) is not int or tick < 0:
        raise ParticipantError("tick must be a non-negative integer")
    item = ParticipantRole(pid, person, case, role, "PROPOSED", source, tick)
    event = ParticipantEvent(f"{pid}:E001", "ROLE_PROPOSED", actor, tick,
                              "Participant role recorded as provisional", pid)
    return ParticipantRecord((item,), None, (), "NOT_ASSESSED", (source,), (event,))


def _append(record, *, event_id, kind, actor_ref, tick, reason, participant_id):
    event_id = _required(event_id, "event_id")
    if type(tick) is not int or (record.events and tick < record.events[-1].tick):
        raise ParticipantError("event tick must be monotonic")
    if any(e.event_id == event_id for e in record.events):
        raise ParticipantError("event IDs must be unique")
    return record.events + (ParticipantEvent(event_id, kind, _actor(actor_ref),
        tick, _required(reason, "reason"), participant_id),)


def change_role_status(record, *, participant_id, new_status, actor_ref,
                       tick, reason, event_id):
    if new_status not in ROLE_STATES:
        raise ParticipantError("unknown role status")
    role = next((r for r in record.roles if r.participant_id == participant_id), None)
    if role is None:
        raise ParticipantError("participant role not found")
    allowed = {
        "PROPOSED": {"ACTIVE", "DISPUTED", "WITHDRAWN", "MISTAKEN"},
        "ACTIVE": {"DISPUTED", "WITHDRAWN", "ENDED", "MISTAKEN"},
        "DISPUTED": {"ACTIVE", "WITHDRAWN", "ENDED", "MISTAKEN"},
        "WITHDRAWN": {"REOPENED"}, "ENDED": {"REOPENED"},
        "MISTAKEN": set(), "REOPENED": {"ACTIVE", "DISPUTED", "WITHDRAWN"},
    }
    if new_status not in allowed[role.status]:
        raise ParticipantError(f"invalid role transition: {role.status} -> {new_status}")
    events = _append(record, event_id=event_id, kind="ROLE_" + new_status,
        actor_ref=actor_ref, tick=tick, reason=reason, participant_id=participant_id)
    roles = tuple(replace(r, status=new_status) if r.participant_id == participant_id else r
                  for r in record.roles)
    return replace(record, roles=roles, events=events)


def add_role(record, *, participant_id, person_ref, case_id, role, source_ref,
             actor_ref, tick, reason, event_id):
    if role not in ROLES:
        raise ParticipantError("unsupported participant role")
    pid = _required(participant_id, "participant_id")
    if any(r.participant_id == pid for r in record.roles):
        raise ParticipantError("participant IDs must be unique")
    if any(r.person_ref == person_ref and r.case_id == case_id and r.role == role
           and r.status in {"PROPOSED", "ACTIVE", "DISPUTED", "REOPENED"}
           for r in record.roles):
        raise ParticipantError("equivalent active role already exists")
    item = ParticipantRole(pid, _required(person_ref, "person_ref"),
        _required(case_id, "case_id"), role, "PROPOSED",
        _required(source_ref, "source_ref"), tick)
    events = _append(record, event_id=event_id, kind="ROLE_PROPOSED",
        actor_ref=actor_ref, tick=tick, reason=reason, participant_id=pid)
    return replace(record, roles=record.roles + (item,),
                   source_refs=record.source_refs + (item.source_ref,), events=events)


def set_contact_preferences(record, *, safe_contact_ref, allowed_methods,
                             actor_ref, tick, reason, event_id):
    """Store a restricted reference, never raw phone/email/address values."""
    safe_ref = _required(safe_contact_ref, "safe_contact_ref") if safe_contact_ref else None
    methods = tuple(dict.fromkeys(_required(x, "contact_method") for x in allowed_methods))
    events = _append(record, event_id=event_id, kind="CONTACT_PREFERENCE_CHANGED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id)
    return replace(record, safe_contact_ref=safe_ref,
                   allowed_contact_methods=methods, events=events)


def record_contact_outcome(record, *, outcome, actor_ref, tick, reason, event_id):
    if outcome not in CONTACT_OUTCOMES:
        raise ParticipantError("unknown contact outcome")
    events = _append(record, event_id=event_id, kind="CONTACT_" + outcome,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id)
    return replace(record, events=events)


def set_needs_state(record, *, state, actor_ref, tick, reason, event_id):
    if state not in {"NOT_ASSESSED", "ASSESSED_NONE", "NEEDS_RECORDED", "DECLINED"}:
        raise ParticipantError("unknown needs state")
    events = _append(record, event_id=event_id, kind="NEEDS_" + state,
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id)
    return replace(record, needs_state=state, events=events)


def link_source(record, *, source_ref, actor_ref, tick, reason, event_id):
    source = _required(source_ref, "source_ref")
    if source in record.source_refs:
        raise ParticipantError("source already linked")
    events = _append(record, event_id=event_id, kind="SOURCE_LINKED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        participant_id=record.roles[0].participant_id)
    return replace(record, source_refs=record.source_refs + (source,), events=events)
