"""BP31 compact professional-standards workflow for fictional Saltwater.

Owns standards matters and findings; source divisions retain source records.
NPC Director controls NPC complainants, investigators and reviewers. No I/O.
"""
from __future__ import annotations
from dataclasses import dataclass, replace


class StandardsError(ValueError):
    pass


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise StandardsError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or NPC Director")


@dataclass(frozen=True, slots=True)
class StandardsEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class StandardsFinding:
    allegation_ref: str
    finding: str
    rationale: str
    source_refs: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class StandardsMatter:
    matter_id: str
    matter_type: str
    subject_refs: tuple[str, ...]
    status: str
    allegations: tuple[str, ...]
    source_refs: tuple[str, ...]
    findings: tuple[StandardsFinding, ...]
    outcome: str | None
    events: tuple[StandardsEvent, ...]


def _append(m: StandardsMatter, *, event_id: str, kind: str,
            actor_ref: str, tick: int, reason: str) -> tuple[StandardsEvent, ...]:
    eid, actor, why = _req(event_id, "event_id"), _actor(actor_ref), _req(reason, "reason")
    last = m.events[-1].tick if m.events else -1
    if type(tick) is not int or tick < last:
        raise StandardsError("tick must be monotonic and non-negative")
    if any(e.event_id == eid for e in m.events):
        raise StandardsError("event IDs must be unique")
    return m.events + (StandardsEvent(eid, kind, actor, tick, why),)


def create_matter(*, matter_id: str, matter_type: str,
                  subject_refs: tuple[str, ...], actor_ref: str,
                  tick: int, event_id: str, reason: str) -> StandardsMatter:
    subjects = tuple(dict.fromkeys(_req(x, "subject_ref") for x in subject_refs))
    m = StandardsMatter(_req(matter_id, "matter_id"), _req(matter_type, "matter_type"),
        subjects, "RECEIVED", (), (), (), None, ())
    events = _append(m, event_id=event_id, kind="MATTER_RECEIVED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(m, events=events)


def add_allegation(m: StandardsMatter, *, allegation_ref: str,
                   actor_ref: str, tick: int, event_id: str,
                   reason: str) -> StandardsMatter:
    if m.status not in {"RECEIVED", "SCREENING", "ACCEPTED"}:
        raise StandardsError("allegations can only be added before investigation")
    ref = _req(allegation_ref, "allegation_ref")
    if ref in m.allegations:
        raise StandardsError("allegation reference already exists")
    events = _append(m, event_id=event_id, kind="ALLEGATION_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(m, allegations=m.allegations + (ref,), events=events)


def add_source_reference(m: StandardsMatter, *, source_ref: str,
                         actor_ref: str, tick: int, event_id: str,
                         reason: str) -> StandardsMatter:
    ref = _req(source_ref, "source_ref")
    if ref in m.source_refs:
        raise StandardsError("source reference already linked")
    events = _append(m, event_id=event_id, kind="SOURCE_LINKED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(m, source_refs=m.source_refs + (ref,), events=events)


def set_status(m: StandardsMatter, *, status: str, actor_ref: str,
               tick: int, event_id: str, reason: str) -> StandardsMatter:
    allowed = {
        "RECEIVED": {"SCREENING", "REFERRED", "CLOSED"},
        "SCREENING": {"ACCEPTED", "REFERRED", "CLOSED"},
        "ACCEPTED": {"INVESTIGATING", "REFERRED", "CLOSED"},
        "INVESTIGATING": {"REVIEW", "REFERRED"},
        "REVIEW": {"INVESTIGATING", "DECIDED"},
        "DECIDED": {"CLOSED", "REVIEW"},
        "REFERRED": {"CLOSED"},
        "CLOSED": set(),
    }
    if status not in allowed.get(m.status, set()):
        raise StandardsError(f"invalid matter transition: {m.status} -> {status}")
    if status == "INVESTIGATING" and not m.allegations:
        raise StandardsError("at least one allegation is required")
    if status == "DECIDED" and not m.findings:
        raise StandardsError("at least one finding is required")
    events = _append(m, event_id=event_id, kind=f"STATUS_{status}",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(m, status=status, events=events)


def record_finding(m: StandardsMatter, *, allegation_ref: str,
                   finding: str, rationale: str, source_refs: tuple[str, ...],
                   actor_ref: str, tick: int, event_id: str,
                   reason: str) -> StandardsMatter:
    if m.status != "REVIEW":
        raise StandardsError("findings can only be recorded during review")
    if allegation_ref not in m.allegations:
        raise StandardsError("finding must refer to a recorded allegation")
    if finding not in {"SUBSTANTIATED", "NOT_SUBSTANTIATED", "INCONCLUSIVE"}:
        raise StandardsError("unsupported finding")
    refs = tuple(dict.fromkeys(_req(x, "source_ref") for x in source_refs))
    if not refs or any(x not in m.source_refs for x in refs):
        raise StandardsError("finding requires linked source references")
    item = StandardsFinding(allegation_ref, finding, _req(rationale, "rationale"), refs)
    events = _append(m, event_id=event_id, kind="FINDING_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(m, findings=m.findings + (item,), events=events)


def record_outcome(m: StandardsMatter, *, outcome: str, authority_ref: str,
                   actor_ref: str, tick: int, event_id: str,
                   reason: str) -> StandardsMatter:
    if m.status != "DECIDED":
        raise StandardsError("matter must reach DECIDED before outcome")
    if outcome not in {"NO_ACTION", "GUIDANCE", "REFERRAL_TO_DISCIPLINE", "REMEDIAL_RECOMMENDATION"}:
        raise StandardsError("unsupported professional-standards outcome")
    _req(authority_ref, "authority_ref")
    events = _append(m, event_id=event_id, kind=f"OUTCOME_{outcome}",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(m, outcome=outcome, events=events)



class BP31AccessError(PermissionError):
    """Professional-standards information disclosure was denied."""


def prepare_standards_output(policy, *, actor, matter: StandardsMatter,
                             action: str, purpose: str,
                             fields: tuple[str, ...]) -> dict:
    """Return only BP42-authorised professional-standards fields."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor,
    )
    if not isinstance(policy, GameAccessPolicy) or not isinstance(actor, GameActor):
        raise BP31AccessError("canonical BP42 policy and actor are required")
    if not isinstance(matter, StandardsMatter):
        raise BP31AccessError("a canonical standards matter is required")
    if action not in {"read", "export"}:
        raise BP31AccessError("unsupported standards output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP31AccessError("a declared standards access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP31AccessError("an explicit unique field projection is required")
    payload = asdict(matter)
    if any(name not in payload for name in fields):
        raise BP31AccessError("requested standards field is not part of the matter")
    sources = tuple(dict.fromkeys(tuple(matter.subject_refs) + tuple(matter.source_refs)))
    try:
        policy.require(actor, action=action,
                       resource=f"standards:{matter.matter_id}", purpose=purpose)
        if sources:
            policy.require_sources(
                actor, sources, action="read", purpose=f"{purpose}:source",
            )
        return policy.filter_fields(
            actor, {name: payload[name] for name in fields},
            action="standards.read_field",
            resource=f"standards:{matter.matter_id}", purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP31AccessError("BP42 denied professional-standards disclosure") from exc
