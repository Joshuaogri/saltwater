"""BP28 compact courts and outcomes for fictional Saltwater.

BP28 alone owns court events, rulings, verdicts and orders.
BP27 owns party-side legal process; BP26/BP29 implement orders.
NPC court actors are controlled by the NPC Director. No I/O or persistence.
"""
from __future__ import annotations
from dataclasses import dataclass, replace


class CourtError(ValueError):
    """Invalid fictional court action."""


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise CourtError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


@dataclass(frozen=True, slots=True)
class CourtEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class CourtProceeding:
    proceeding_id: str
    court_ref: str
    legal_filing_ref: str
    charge_ref: str
    case_ref: str
    person_ref: str
    status: str
    hearing_refs: tuple[str, ...]
    material_refs: tuple[str, ...]
    rulings: tuple[str, ...]
    verdict: str | None
    sentence_ref: str | None
    order_refs: tuple[str, ...]
    events: tuple[CourtEvent, ...]


def _append(p: CourtProceeding, *, event_id: str, kind: str,
            actor_ref: str, tick: int, reason: str) -> tuple[CourtEvent, ...]:
    eid = _req(event_id, "event_id")
    actor = _actor(actor_ref)
    reason = _req(reason, "reason")
    last = p.events[-1].tick if p.events else -1
    if type(tick) is not int or tick < last:
        raise CourtError("tick must be a monotonic non-negative integer")
    if any(e.event_id == eid for e in p.events):
        raise CourtError("event IDs must be unique")
    return p.events + (CourtEvent(eid, kind, actor, tick, reason),)


def receive_filing(*, proceeding_id: str, court_ref: str,
                   legal_filing_ref: str, legal_status: str,
                   charge_ref: str, case_ref: str, person_ref: str,
                   actor_ref: str, tick: int, event_id: str,
                   reason: str) -> CourtProceeding:
    """Register a BP27 filing; a draft/referral is not sufficient."""
    if legal_status != "FILED":
        raise CourtError("court can receive only a BP27 filing marked FILED")
    p = CourtProceeding(_req(proceeding_id, "proceeding_id"),
        _req(court_ref, "court_ref"), _req(legal_filing_ref, "legal_filing_ref"),
        _req(charge_ref, "charge_ref"), _req(case_ref, "case_ref"),
        _req(person_ref, "person_ref"), "REGISTERED", (), (), (), None,
        None, (), ())
    events = _append(p, event_id=event_id, kind="FILING_RECEIVED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(p, events=events)


def list_hearing(p: CourtProceeding, *, hearing_ref: str,
                 actor_ref: str, tick: int, event_id: str,
                 reason: str) -> CourtProceeding:
    if p.status not in {"REGISTERED", "LISTED", "ADJOURNED"}:
        raise CourtError("proceeding is not available for listing")
    ref = _req(hearing_ref, "hearing_ref")
    if ref in p.hearing_refs:
        raise CourtError("hearing reference already exists")
    events = _append(p, event_id=event_id, kind="HEARING_LISTED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(p, status="LISTED", hearing_refs=p.hearing_refs + (ref,), events=events)


def record_hearing(p: CourtProceeding, *, outcome: str,
                   actor_ref: str, tick: int, event_id: str,
                   reason: str) -> CourtProceeding:
    if p.status != "LISTED":
        raise CourtError("only a listed hearing can be recorded")
    if outcome not in {"HELD", "ADJOURNED", "CANCELLED"}:
        raise CourtError("hearing outcome must be HELD, ADJOURNED or CANCELLED")
    events = _append(p, event_id=event_id, kind="HEARING_" + outcome,
        actor_ref=actor_ref, tick=tick, reason=reason)
    status = {"HELD":"HEARD", "ADJOURNED":"ADJOURNED", "CANCELLED":"REGISTERED"}[outcome]
    return replace(p, status=status, events=events)


def receive_material(p: CourtProceeding, *, source_ref: str,
                     treatment: str, actor_ref: str, tick: int,
                     event_id: str, reason: str) -> CourtProceeding:
    if p.status not in {"REGISTERED", "LISTED", "HEARD", "ADJOURNED"}:
        raise CourtError("material cannot be received at this stage")
    if treatment not in {"RECEIVED", "ADMITTED", "LIMITED", "EXCLUDED", "DISPUTED"}:
        raise CourtError("unsupported material treatment")
    ref = _req(source_ref, "source_ref")
    if ref in p.material_refs:
        raise CourtError("material reference already recorded")
    events = _append(p, event_id=event_id, kind="MATERIAL_" + treatment,
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; source: {ref}")
    return replace(p, material_refs=p.material_refs + (ref,),
                   rulings=p.rulings + ((treatment + ":" + ref),), events=events)


def record_verdict(p: CourtProceeding, *, verdict: str,
                   judicial_decision_ref: str, actor_ref: str,
                   tick: int, event_id: str, reason: str) -> CourtProceeding:
    if p.status not in {"HEARD", "ADJOURNED"}:
        raise CourtError("a hearing must have occurred before verdict")
    if verdict not in {"GUILTY", "NOT_GUILTY", "DISMISSED", "UNRESOLVED"}:
        raise CourtError("unsupported verdict")
    decision = _req(judicial_decision_ref, "judicial_decision_ref")
    events = _append(p, event_id=event_id, kind="VERDICT_" + verdict,
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; decision: {decision}")
    return replace(p, status="DECIDED", verdict=verdict, events=events)


def issue_order(p: CourtProceeding, *, order_ref: str, order_type: str,
                actor_ref: str, tick: int, event_id: str,
                reason: str, sentence_ref: str | None = None) -> CourtProceeding:
    if p.status not in {"HEARD", "DECIDED", "SENTENCED"}:
        raise CourtError("court order requires a heard proceeding")
    allowed = {"BAIL", "REMAND", "RELEASE", "SENTENCE", "OTHER"}
    if order_type not in allowed:
        raise CourtError("unsupported order type")
    ref = _req(order_ref, "order_ref")
    if ref in p.order_refs:
        raise CourtError("order reference already exists")
    sentence = p.sentence_ref
    if order_type == "SENTENCE":
        if p.verdict != "GUILTY":
            raise CourtError("sentence requires a guilty verdict")
        sentence = _req(sentence_ref, "sentence_ref")
    events = _append(p, event_id=event_id, kind="COURT_ORDER_" + order_type,
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; order_ref: {ref}")
    return replace(p, status="SENTENCED" if order_type == "SENTENCE" else p.status,
        sentence_ref=sentence, order_refs=p.order_refs + (ref,), events=events)



class BP28AccessError(PermissionError):
    """Court proceeding disclosure was denied."""


def prepare_court_output(policy, *, actor, proceeding: CourtProceeding,
                         action: str, purpose: str,
                         fields: tuple[str, ...]) -> dict:
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, prepare_authorized_projection,
    )
    if not isinstance(proceeding, CourtProceeding):
        raise BP28AccessError("a canonical BP28 court proceeding is required")
    sources = tuple(dict.fromkeys(
        (proceeding.court_ref, proceeding.legal_filing_ref,
         proceeding.charge_ref, proceeding.case_ref, proceeding.person_ref)
        + tuple(proceeding.hearing_refs) + tuple(proceeding.material_refs)
        + tuple(proceeding.rulings)
        + tuple(ref for ref in (proceeding.sentence_ref,) if ref)
        + tuple(proceeding.order_refs)
    ))
    try:
        return prepare_authorized_projection(
            policy, actor, action=action,
            resource=f"court-proceeding:{proceeding.proceeding_id}",
            purpose=purpose, source_refs=sources, payload=asdict(proceeding),
            fields=fields, field_action="court.read_field",
        )
    except GameAccessError as exc:
        raise BP28AccessError("BP42 denied court proceeding disclosure") from exc
