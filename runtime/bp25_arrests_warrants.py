"""BP25 compact arrest, warrant, search and seizure records for fictional Saltwater.

This is a game record system, not real-world legal guidance. Every action
requires an explicit fictional authority reference. BP18 owns suspect roles,
BP23 owns exhibit custody, and BP26 owns post-handover detention.
"""
from __future__ import annotations
from dataclasses import dataclass, replace

ARREST_STATES = frozenset({"CONSIDERED", "AUTHORISED", "NOT_AUTHORISED", "DEFERRED", "ATTEMPTED", "COMPLETED", "FAILED", "CANCELLED"})
WARRANT_STATES = frozenset({"DRAFT", "SUBMITTED", "ISSUED", "PARTIALLY_ISSUED", "REFUSED", "SUSPENDED", "REVOKED", "EXPIRED", "SERVED", "EXECUTED", "PARTIALLY_EXECUTED", "UNSUCCESSFUL", "CANCELLED"})
SEARCH_STATES = frozenset({"PLANNED", "AUTHORISED", "IN_PROGRESS", "COMPLETED", "PARTIAL", "ABANDONED", "CANCELLED"})


class ActionError(ValueError):
    """Invalid fictional arrest, warrant, search or seizure action."""


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ActionError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


@dataclass(frozen=True, slots=True)
class ActionEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class ArrestRecord:
    arrest_id: str
    case_ref: str
    person_ref: str
    grounds_refs: tuple[str, ...]
    authority_ref: str
    purpose: str
    status: str
    decision_ref: str | None
    execution_outcome: str | None
    events: tuple[ActionEvent, ...]
    safeguard_notice_refs: tuple[str, ...] = ()
    safeguard_support_refs: tuple[str, ...] = ()
    interpreter_ref: str | None = None
    welfare_ref: str | None = None
    execution_location_ref: str | None = None
    execution_person_refs: tuple[str, ...] = ()
    execution_deviations: tuple[str, ...] = ()
    personal_property_refs: tuple[str, ...] = ()


@dataclass(frozen=True, slots=True)
class WarrantRecord:
    warrant_id: str
    case_ref: str
    target_ref: str
    target_kind: str
    scope: tuple[str, ...]
    authority_ref: str
    status: str
    version: int
    expiry_ref: str
    events: tuple[ActionEvent, ...]
    conditions: tuple[str, ...] = ()
    service_ref: str | None = None
    execution_location_ref: str | None = None
    execution_person_refs: tuple[str, ...] = ()
    execution_deviations: tuple[str, ...] = ()


@dataclass(frozen=True, slots=True)
class SearchRecord:
    search_id: str
    case_ref: str
    target_ref: str
    target_kind: str
    authority_ref: str
    scope: tuple[str, ...]
    status: str
    seized_exhibit_refs: tuple[str, ...]
    events: tuple[ActionEvent, ...]


def _event(events: tuple[ActionEvent, ...], *, event_id: str, kind: str,
           actor_ref: str, tick: int, reason: str) -> tuple[ActionEvent, ...]:
    eid = _required(event_id, "event_id")
    if type(tick) is not int or tick < (events[-1].tick if events else 0):
        raise ActionError("tick must be a non-negative monotonic integer")
    if any(e.event_id == eid for e in events):
        raise ActionError("event IDs must be unique")
    return events + (ActionEvent(eid, kind, _actor(actor_ref), tick,
                                 _required(reason, "reason")),)


def consider_arrest(*, arrest_id: str, case_ref: str, person_ref: str,
                    grounds_refs: tuple[str, ...], authority_ref: str,
                    purpose: str, actor_ref: str, tick: int,
                    event_id: str) -> ArrestRecord:
    grounds = tuple(_required(x, "grounds_ref") for x in grounds_refs)
    if not grounds or len(set(grounds)) != len(grounds):
        raise ActionError("unique grounds/source references are required")
    record = ArrestRecord(_required(arrest_id, "arrest_id"),
        _required(case_ref, "case_ref"), _required(person_ref, "person_ref"),
        grounds, _required(authority_ref, "authority_ref"),
        _required(purpose, "purpose"), "CONSIDERED", None, None, ())
    events = _event((), event_id=event_id, kind="ARREST_CONSIDERED",
        actor_ref=actor_ref, tick=tick, reason=purpose)
    return replace(record, events=events)


def decide_arrest(record: ArrestRecord, *, decision: str, decision_ref: str,
                  actor_ref: str, tick: int, event_id: str, reason: str) -> ArrestRecord:
    if record.status != "CONSIDERED" or decision not in {"AUTHORISED", "NOT_AUTHORISED", "DEFERRED"}:
        raise ActionError("invalid arrest decision")
    ref = _required(decision_ref, "decision_ref")
    events = _event(record.events, event_id=event_id, kind="ARREST_" + decision,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, status=decision, decision_ref=ref, events=events)


def record_arrest_execution(record: ArrestRecord, *, outcome: str,
                            actor_ref: str, tick: int, event_id: str,
                            reason: str) -> ArrestRecord:
    if record.status != "AUTHORISED" or outcome not in {"COMPLETED", "FAILED", "CANCELLED"}:
        raise ActionError("only an authorised arrest can receive an execution outcome")
    events = _event(record.events, event_id=event_id, kind="ARREST_" + outcome,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, status=outcome, execution_outcome=outcome, events=events)


def record_arrest_safeguards(record: ArrestRecord, *,
                             notice_refs: tuple[str, ...],
                             support_refs: tuple[str, ...] = (),
                             interpreter_ref: str | None = None,
                             welfare_ref: str | None = None,
                             actor_ref: str, tick: int, event_id: str,
                             reason: str) -> ArrestRecord:
    if record.status not in {"AUTHORISED", "COMPLETED"}:
        raise ActionError("arrest safeguards can only be recorded for an authorised or completed arrest")
    notices = tuple(_required(x, "safeguard_notice_ref") for x in notice_refs)
    supports = tuple(_required(x, "safeguard_support_ref") for x in support_refs)
    if not notices or len(set(notices)) != len(notices) or len(set(supports)) != len(supports):
        raise ActionError("unique notice references and unique support references are required")
    interpreter = _required(interpreter_ref, "interpreter_ref") if interpreter_ref else None
    welfare = _required(welfare_ref, "welfare_ref") if welfare_ref else None
    events = _event(record.events, event_id=event_id, kind="ARREST_SAFEGUARDS_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, safeguard_notice_refs=notices,
        safeguard_support_refs=supports, interpreter_ref=interpreter,
        welfare_ref=welfare, events=events)


def record_arrest_execution_detail(record: ArrestRecord, *,
                                   location_ref: str,
                                   persons_present_refs: tuple[str, ...],
                                   deviations: tuple[str, ...] = (),
                                   actor_ref: str, tick: int, event_id: str,
                                   reason: str) -> ArrestRecord:
    if record.execution_outcome not in {"COMPLETED", "FAILED", "CANCELLED"}:
        raise ActionError("arrest execution details require a recorded execution outcome")
    location = _required(location_ref, "execution_location_ref")
    people = tuple(_required(x, "person_present_ref") for x in persons_present_refs)
    exceptions = tuple(_required(x, "execution_deviation") for x in deviations)
    if not people or len(set(people)) != len(people) or len(set(exceptions)) != len(exceptions):
        raise ActionError("unique persons-present references and unique deviations are required")
    events = _event(record.events, event_id=event_id, kind="ARREST_EXECUTION_DETAIL_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, execution_location_ref=location,
        execution_person_refs=people, execution_deviations=exceptions, events=events)


def record_personal_property(record: ArrestRecord, *, property_ref: str,
                             actor_ref: str, tick: int, event_id: str,
                             reason: str) -> ArrestRecord:
    if record.status != "COMPLETED":
        raise ActionError("personal property can only be recorded against a completed arrest")
    ref = _required(property_ref, "personal_property_ref")
    if ref in record.personal_property_refs:
        raise ActionError("personal property reference already recorded")
    events = _event(record.events, event_id=event_id, kind="ARREST_PERSONAL_PROPERTY_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, personal_property_refs=record.personal_property_refs + (ref,),
        events=events)


def create_warrant(*, warrant_id: str, case_ref: str, target_ref: str,
                   target_kind: str, scope: tuple[str, ...], authority_ref: str,
                   expiry_ref: str, actor_ref: str, tick: int,
                   event_id: str, conditions: tuple[str, ...] = ()) -> WarrantRecord:
    scopes = tuple(_required(x, "scope") for x in scope)
    conditions = tuple(_required(x, "warrant_condition") for x in conditions)
    if len(set(conditions)) != len(conditions):
        raise ActionError("warrant conditions must be unique")
    if not scopes or len(set(scopes)) != len(scopes):
        raise ActionError("one or more unique, explicit warrant scope entries are required")
    if target_kind not in {"PERSON", "PREMISES", "VEHICLE", "PROPERTY"}:
        raise ActionError("unknown warrant target kind")
    record = WarrantRecord(_required(warrant_id, "warrant_id"),
        _required(case_ref, "case_ref"), _required(target_ref, "target_ref"),
        target_kind, scopes, _required(authority_ref, "authority_ref"),
        "DRAFT", 1, _required(expiry_ref, "expiry_ref"), (), conditions=conditions)
    events = _event((), event_id=event_id, kind="WARRANT_DRAFTED",
        actor_ref=actor_ref, tick=tick, reason="Warrant application drafted")
    return replace(record, events=events)


def decide_warrant(record: WarrantRecord, *, decision: str, actor_ref: str,
                   tick: int, event_id: str, reason: str) -> WarrantRecord:
    if record.status not in {"DRAFT", "SUBMITTED"} or decision not in {"ISSUED", "PARTIALLY_ISSUED", "REFUSED"}:
        raise ActionError("invalid warrant decision")
    events = _event(record.events, event_id=event_id, kind="WARRANT_" + decision,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, status=decision, events=events)


def submit_warrant(record: WarrantRecord, *, actor_ref: str, tick: int,
                   event_id: str, reason: str) -> WarrantRecord:
    if record.status != "DRAFT":
        raise ActionError("only a draft warrant can be submitted")
    events = _event(record.events, event_id=event_id, kind="WARRANT_SUBMITTED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, status="SUBMITTED", events=events)


def record_warrant_service(record: WarrantRecord, *, service_ref: str,
                           actor_ref: str, tick: int, event_id: str,
                           reason: str) -> WarrantRecord:
    if record.status not in {"ISSUED", "PARTIALLY_ISSUED"}:
        raise ActionError("only an issued warrant can be served")
    ref = _required(service_ref, "service_ref")
    events = _event(record.events, event_id=event_id, kind="WARRANT_SERVED",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; service reference: {ref}")
    return replace(record, status="SERVED", service_ref=ref, events=events)


def record_warrant_execution(record: WarrantRecord, *, outcome: str,
                             location_ref: str, persons_present_refs: tuple[str, ...],
                             deviations: tuple[str, ...] = (),
                             actor_ref: str, tick: int, event_id: str,
                             reason: str) -> WarrantRecord:
    if record.status != "SERVED":
        raise ActionError("a warrant must be served before execution")
    if outcome not in {"EXECUTED", "PARTIALLY_EXECUTED", "UNSUCCESSFUL"}:
        raise ActionError("unknown warrant execution outcome")
    location = _required(location_ref, "execution_location_ref")
    people = tuple(_required(x, "person_present_ref") for x in persons_present_refs)
    if not people or len(set(people)) != len(people):
        raise ActionError("one or more unique persons-present references are required")
    exceptions = tuple(_required(x, "deviation") for x in deviations)
    events = _event(record.events, event_id=event_id, kind="WARRANT_" + outcome,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, status=outcome, execution_location_ref=location,
        execution_person_refs=people, execution_deviations=exceptions, events=events)


def update_warrant(record: WarrantRecord, *, new_status: str, actor_ref: str,
                   tick: int, event_id: str, reason: str,
                   new_expiry_ref: str | None = None) -> WarrantRecord:
    allowed = {
        "ISSUED": {"SUSPENDED", "REVOKED", "EXPIRED"},
        "PARTIALLY_ISSUED": {"SUSPENDED", "REVOKED", "EXPIRED"},
        "SERVED": {"SUSPENDED", "REVOKED", "EXPIRED"},
        "SUSPENDED": {"ISSUED", "REVOKED", "EXPIRED"},
    }
    if new_status not in allowed.get(record.status, set()):
        raise ActionError("invalid warrant lifecycle transition")
    expiry = record.expiry_ref
    version = record.version
    if new_expiry_ref is not None:
        if new_status != "ISSUED":
            raise ActionError("only an explicit variation returning to ISSUED may change expiry")
        expiry = _required(new_expiry_ref, "new_expiry_ref")
        version += 1
    events = _event(record.events, event_id=event_id, kind="WARRANT_" + new_status,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, status=new_status, expiry_ref=expiry,
                   version=version, events=events)


def create_search(*, search_id: str, case_ref: str, target_ref: str,
                  target_kind: str, authority_ref: str, scope: tuple[str, ...],
                  actor_ref: str, tick: int, event_id: str) -> SearchRecord:
    scopes = tuple(_required(x, "scope") for x in scope)
    if not scopes or len(set(scopes)) != len(scopes):
        raise ActionError("explicit unique search scope is required")
    if target_kind not in {"PERSON", "PREMISES", "VEHICLE", "PROPERTY"}:
        raise ActionError("unknown search target kind")
    record = SearchRecord(_required(search_id, "search_id"),
        _required(case_ref, "case_ref"), _required(target_ref, "target_ref"),
        target_kind, _required(authority_ref, "authority_ref"), scopes,
        "PLANNED", (), ())
    events = _event((), event_id=event_id, kind="SEARCH_PLANNED",
        actor_ref=actor_ref, tick=tick, reason="Search planned")
    return replace(record, events=events)


def update_search(record: SearchRecord, *, new_status: str, actor_ref: str,
                  tick: int, event_id: str, reason: str) -> SearchRecord:
    allowed = {
        "PLANNED": {"AUTHORISED", "CANCELLED"},
        "AUTHORISED": {"IN_PROGRESS", "CANCELLED"},
        "IN_PROGRESS": {"COMPLETED", "PARTIAL", "ABANDONED"},
    }
    if new_status not in allowed.get(record.status, set()):
        raise ActionError("invalid search lifecycle transition")
    events = _event(record.events, event_id=event_id, kind="SEARCH_" + new_status,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(record, status=new_status, events=events)


def record_seizure(record: SearchRecord, *, exhibit_ref: str,
                   authority_ref: str, actor_ref: str, tick: int,
                   event_id: str, reason: str) -> SearchRecord:
    ref = _required(exhibit_ref, "exhibit_ref")
    if record.status != "IN_PROGRESS":
        raise ActionError("seizure can only be recorded during an active search")
    if ref in record.seized_exhibit_refs:
        raise ActionError("exhibit reference already recorded for this search")
    if _required(authority_ref, "authority_ref") != record.authority_ref:
        raise ActionError("seizure authority must match the recorded search authority")
    events = _event(record.events, event_id=event_id, kind="ITEM_SEIZURE_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; BP23 exhibit reference: {ref}")
    return replace(record, seized_exhibit_refs=record.seized_exhibit_refs + (ref,),
                   events=events)



class BP25AccessError(PermissionError):
    """Arrest, warrant or search disclosure was denied."""


def prepare_action_output(policy, *, actor, record,
                          action: str, purpose: str,
                          fields: tuple[str, ...]) -> dict:
    """Project BP25 arrest/warrant/search records through the shared BP42 gate."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, prepare_authorized_projection,
    )
    if isinstance(record, ArrestRecord):
        record_type, record_id = "arrest", record.arrest_id
        sources = ((record.case_ref, record.person_ref, record.authority_ref)
                   + tuple(record.grounds_refs) + tuple(record.safeguard_notice_refs)
                   + tuple(record.safeguard_support_refs) + tuple(record.execution_person_refs)
                   + tuple(record.execution_deviations) + tuple(record.personal_property_refs)
                   + tuple(x for x in (record.decision_ref, record.interpreter_ref,
                       record.welfare_ref, record.execution_location_ref) if x))
    elif isinstance(record, WarrantRecord):
        record_type, record_id = "warrant", record.warrant_id
        sources = (record.case_ref, record.target_ref, record.authority_ref, record.expiry_ref)
    elif isinstance(record, SearchRecord):
        record_type, record_id = "search", record.search_id
        sources = ((record.case_ref, record.target_ref, record.authority_ref)
                   + tuple(record.seized_exhibit_refs))
    else:
        raise BP25AccessError("a canonical BP25 arrest, warrant or search record is required")
    try:
        return prepare_authorized_projection(
            policy, actor, action=action,
            resource=f"{record_type}:{record_id}", purpose=purpose,
            source_refs=tuple(dict.fromkeys(source for source in sources if source)),
            payload=asdict(record), fields=fields,
            field_action=f"{record_type}.read_field",
        )
    except GameAccessError as exc:
        raise BP25AccessError("BP42 denied BP25 action-record disclosure") from exc
