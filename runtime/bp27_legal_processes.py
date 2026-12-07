"""BP27 compact legal-process workflow for fictional Saltwater.

BP27 records legal referrals, charge decisions and disclosure references.
BP28 alone owns courts, hearings, verdicts and judicial orders.
All NPC legal actors are controlled by the NPC Director. No I/O or persistence.
"""
from __future__ import annotations
from dataclasses import dataclass, replace


class LegalProcessError(ValueError):
    """Invalid legal-process action."""


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise LegalProcessError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


@dataclass(frozen=True, slots=True)
class LegalEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class LegalProcess:
    referral_id: str
    case_ref: str
    person_ref: str
    offence_ref: str
    source_refs: tuple[str, ...]
    status: str
    decision_ref: str | None
    charge_ref: str | None
    disclosure_refs: tuple[str, ...]
    court_ref: str | None
    events: tuple[LegalEvent, ...]


def _event(process: LegalProcess, *, event_id: str, kind: str,
           actor_ref: str, tick: int, reason: str) -> tuple[LegalEvent, ...]:
    eid = _req(event_id, "event_id")
    actor = _actor(actor_ref)
    reason = _req(reason, "reason")
    last_tick = process.events[-1].tick if process.events else -1
    if type(tick) is not int or tick < last_tick:
        raise LegalProcessError("tick must be a monotonic non-negative integer")
    if any(e.event_id == eid for e in process.events):
        raise LegalProcessError("event IDs must be unique")
    return process.events + (LegalEvent(eid, kind, actor, tick, reason),)


def create_referral(*, referral_id: str, case_ref: str, person_ref: str,
                    offence_ref: str, source_refs: tuple[str, ...],
                    actor_ref: str, tick: int, event_id: str,
                    reason: str) -> LegalProcess:
    sources = tuple(dict.fromkeys(_req(x, "source_ref") for x in source_refs))
    if not sources:
        raise LegalProcessError("at least one source reference is required")
    p = LegalProcess(_req(referral_id, "referral_id"), _req(case_ref, "case_ref"),
        _req(person_ref, "person_ref"), _req(offence_ref, "offence_ref"),
        sources, "DRAFT", None, None, (), None, ())
    events = _event(p, event_id=event_id, kind="REFERRAL_CREATED",
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(p, events=events)


def submit_referral(p: LegalProcess, *, actor_ref: str, tick: int,
                    event_id: str, reason: str) -> LegalProcess:
    if p.status != "DRAFT":
        raise LegalProcessError("only a draft referral can be submitted")
    events = _event(p, event_id=event_id, kind="REFERRAL_SUBMITTED",
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(p, status="SUBMITTED", events=events)


def decide_referral(p: LegalProcess, *, decision: str, decision_ref: str,
                    actor_ref: str, tick: int, event_id: str,
                    reason: str, charge_ref: str | None = None) -> LegalProcess:
    if p.status != "SUBMITTED":
        raise LegalProcessError("only a submitted referral can receive a decision")
    if decision not in {"CHARGE", "NO_CHARGE", "DEFER"}:
        raise LegalProcessError("decision must be CHARGE, NO_CHARGE or DEFER")
    charge = _req(charge_ref, "charge_ref") if decision == "CHARGE" else None
    if decision == "CHARGE" and charge is None:
        raise LegalProcessError("a charge reference is required")
    events = _event(p, event_id=event_id, kind="LEGAL_DECISION_" + decision,
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(p, status={"CHARGE":"CHARGE_AUTHORISED",
        "NO_CHARGE":"NO_CHARGE", "DEFER":"DEFERRED"}[decision],
        decision_ref=_req(decision_ref, "decision_ref"),
        charge_ref=charge, events=events)


def add_disclosure_reference(p: LegalProcess, *, source_ref: str,
                             actor_ref: str, tick: int, event_id: str,
                             reason: str) -> LegalProcess:
    if p.status not in {"CHARGE_AUTHORISED", "NO_CHARGE", "DEFERRED", "FILED"}:
        raise LegalProcessError("disclosure references require a legal review decision")
    ref = _req(source_ref, "source_ref")
    if ref in p.disclosure_refs:
        raise LegalProcessError("disclosure reference already exists")
    events = _event(p, event_id=event_id, kind="DISCLOSURE_REFERENCE_ADDED",
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(p, disclosure_refs=p.disclosure_refs + (ref,), events=events)


def file_with_court(p: LegalProcess, *, court_ref: str, filing_ref: str,
                    actor_ref: str, tick: int, event_id: str,
                    reason: str) -> LegalProcess:
    if p.status != "CHARGE_AUTHORISED":
        raise LegalProcessError("only an authorised charge can be filed")
    court = _req(court_ref, "court_ref")
    _req(filing_ref, "filing_ref")
    events = _event(p, event_id=event_id, kind="FILED_WITH_BP28",
                    actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(p, status="FILED", court_ref=court, events=events)
