"""Compact BP15 case lifecycle for the fictional Saltwater game.

BP15 owns case identity and lifecycle only. BP12 incidents and BP13
classification decisions are linked by reference and never copied or rewritten.
Persistence is intentionally left to BP38/BP39; this module has no I/O.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
from typing import Iterable


CASE_STATES = frozenset({
    "REGISTERED", "TRIAGE", "ALLOCATED", "ACTIVE", "SUSPENDED",
    "DORMANT", "COLD", "REVIEW", "REFERRED", "CLOSED",
})
_ALLOWED = {
    "REGISTERED": {"TRIAGE", "ALLOCATED", "ACTIVE", "CLOSED"},
    "TRIAGE": {"ALLOCATED", "ACTIVE", "SUSPENDED", "CLOSED"},
    "ALLOCATED": {"ACTIVE", "SUSPENDED", "CLOSED"},
    "ACTIVE": {"SUSPENDED", "DORMANT", "COLD", "REVIEW", "REFERRED", "CLOSED"},
    "SUSPENDED": {"ACTIVE", "DORMANT", "COLD", "REVIEW", "CLOSED"},
    "DORMANT": {"ACTIVE", "COLD", "REVIEW", "CLOSED"},
    "COLD": {"ACTIVE", "REVIEW", "CLOSED"},
    "REVIEW": {"ACTIVE", "SUSPENDED", "DORMANT", "COLD", "REFERRED", "CLOSED"},
    "REFERRED": {"ACTIVE", "CLOSED"},
    "CLOSED": {"ACTIVE"},
}


class CaseManagementError(ValueError):
    """A case request or lifecycle transition is invalid."""


@dataclass(frozen=True, slots=True)
class CaseEvent:
    event_id: str
    event_type: str
    actor_ref: str
    tick: int
    reason: str
    previous_state: str | None = None
    new_state: str | None = None


@dataclass(frozen=True, slots=True)
class PoliceCase:
    case_id: str
    title: str
    creation_basis: str
    created_by: str
    created_tick: int
    state: str
    owner_ref: str | None
    incident_refs: tuple[str, ...]
    classification_decision_id: str | None
    events: tuple[CaseEvent, ...]


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise CaseManagementError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (
        value.startswith("npc-director:") and value.removeprefix("npc-director:").strip()
    ):
        return value
    raise PermissionError("case actions must be performed by the player or NPC Director")


def create_case(
    *,
    case_id: str,
    title: str,
    creation_basis: str,
    actor_ref: str,
    tick: int,
    owner_ref: str | None = None,
    incident_refs: Iterable[str] = (),
    classification_decision_id: str | None = None,
) -> PoliceCase:
    """Create a case record; source incidents/classification remain BP12/BP13-owned."""
    case_id = _required(case_id, "case_id")
    title = _required(title, "title")
    basis = _required(creation_basis, "creation_basis")
    actor = _actor(actor_ref)
    if type(tick) is not int or tick < 0:
        raise CaseManagementError("tick must be a non-negative integer")
    owner = _actor(owner_ref) if owner_ref is not None else None
    incidents = tuple(dict.fromkeys(_required(ref, "incident_ref") for ref in incident_refs))
    classification = (
        _required(classification_decision_id, "classification_decision_id")
        if classification_decision_id is not None else None
    )
    event = CaseEvent(
        event_id=f"{case_id}:E001", event_type="CASE_REGISTERED",
        actor_ref=actor, tick=tick, reason=basis,
        previous_state=None, new_state="REGISTERED",
    )
    return PoliceCase(
        case_id, title, basis, actor, tick, "REGISTERED", owner,
        incidents, classification, (event,),
    )


def transition_case(
    case: PoliceCase,
    *,
    event_id: str,
    new_state: str,
    actor_ref: str,
    tick: int,
    reason: str,
) -> PoliceCase:
    """Append one valid state event; CLOSED -> ACTIVE is an explicit reopening."""
    if not isinstance(case, PoliceCase):
        raise TypeError("case must be a PoliceCase")
    event_id = _required(event_id, "event_id")
    actor = _actor(actor_ref)
    reason = _required(reason, "reason")
    if type(tick) is not int or tick < case.created_tick:
        raise CaseManagementError("transition tick cannot precede case creation")
    if new_state not in _ALLOWED.get(case.state, set()):
        raise CaseManagementError(f"invalid case transition: {case.state} -> {new_state}")
    if any(event.event_id == event_id for event in case.events):
        raise CaseManagementError("case event IDs must be unique")
    event_type = "CASE_REOPENED" if case.state == "CLOSED" and new_state == "ACTIVE" else "CASE_STATE_CHANGED"
    event = CaseEvent(
        event_id, event_type, actor, tick, reason, case.state, new_state,
    )
    return replace(case, state=new_state, events=case.events + (event,))


def assign_case(
    case: PoliceCase, *, owner_ref: str, actor_ref: str, tick: int, reason: str,
    event_id: str,
) -> PoliceCase:
    """Transfer case ownership with an attributable history event."""
    if not isinstance(case, PoliceCase):
        raise TypeError("case must be a PoliceCase")
    owner = _actor(owner_ref)
    actor = _actor(actor_ref)
    event_id = _required(event_id, "event_id")
    reason = _required(reason, "reason")
    if type(tick) is not int or tick < case.created_tick:
        raise CaseManagementError("assignment tick cannot precede case creation")
    if any(event.event_id == event_id for event in case.events):
        raise CaseManagementError("case event IDs must be unique")
    event = CaseEvent(event_id, "CASE_OWNER_ASSIGNED", actor, tick, reason)
    return replace(case, owner_ref=owner, events=case.events + (event,))
