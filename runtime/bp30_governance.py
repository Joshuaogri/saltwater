"""BP30 compact institutional governance for fictional Saltwater.

Governance records authority and policy decisions; operational divisions execute them.
No I/O, hidden-truth access or persistence.
"""
from __future__ import annotations
from dataclasses import dataclass, replace


class GovernanceError(ValueError):
    pass


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise GovernanceError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or NPC Director")


@dataclass(frozen=True, slots=True)
class GovernanceEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class GovernanceDecision:
    decision_id: str
    decision_type: str
    scope_ref: str
    status: str
    authority_ref: str
    effective_tick: int
    events: tuple[GovernanceEvent, ...]


def _append(d: GovernanceDecision, *, event_id: str, kind: str,
            actor_ref: str, tick: int, reason: str) -> tuple[GovernanceEvent, ...]:
    eid, actor, why = _req(event_id, "event_id"), _actor(actor_ref), _req(reason, "reason")
    last = d.events[-1].tick if d.events else d.effective_tick
    if type(tick) is not int or tick < last:
        raise GovernanceError("tick must be monotonic and non-negative")
    if any(e.event_id == eid for e in d.events):
        raise GovernanceError("event IDs must be unique")
    return d.events + (GovernanceEvent(eid, kind, actor, tick, why),)


def record_decision(*, decision_id: str, decision_type: str, scope_ref: str,
                    status: str, authority_ref: str, effective_tick: int,
                    actor_ref: str, event_id: str, reason: str) -> GovernanceDecision:
    if status not in {"APPROVED", "APPROVED_WITH_CONDITIONS", "REFUSED", "DEFERRED"}:
        raise GovernanceError("unsupported governance decision status")
    if type(effective_tick) is not int or effective_tick < 0:
        raise GovernanceError("effective_tick must be a non-negative integer")
    d = GovernanceDecision(_req(decision_id, "decision_id"),
        _req(decision_type, "decision_type"), _req(scope_ref, "scope_ref"),
        status, _req(authority_ref, "authority_ref"), effective_tick, ())
    events = _append(d, event_id=event_id, kind="DECISION_RECORDED",
        actor_ref=actor_ref, tick=effective_tick, reason=reason)
    return replace(d, events=events)


def change_decision_status(d: GovernanceDecision, *, status: str,
                           authority_ref: str, actor_ref: str, tick: int,
                           event_id: str, reason: str) -> GovernanceDecision:
    allowed = {
        "APPROVED": {"SUSPENDED", "REVOKED"},
        "APPROVED_WITH_CONDITIONS": {"SUSPENDED", "REVOKED"},
        "SUSPENDED": {"APPROVED", "REVOKED"},
        "DEFERRED": {"APPROVED", "APPROVED_WITH_CONDITIONS", "REFUSED"},
    }
    if status not in allowed.get(d.status, set()):
        raise GovernanceError(f"invalid decision transition: {d.status} -> {status}")
    _req(authority_ref, "authority_ref")
    events = _append(d, event_id=event_id, kind=f"DECISION_{status}",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(d, status=status, events=events)


def decision_is_active(d: GovernanceDecision, *, tick: int) -> bool:
    if type(tick) is not int or tick < 0:
        raise GovernanceError("tick must be non-negative")
    if d.status not in {"APPROVED", "APPROVED_WITH_CONDITIONS"} or tick < d.effective_tick:
        return False
    state = d.status
    for event in d.events[1:]:
        if event.tick > tick:
            break
        state = event.kind.removeprefix("DECISION_")
    return state in {"APPROVED", "APPROVED_WITH_CONDITIONS"}
