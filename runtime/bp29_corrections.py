"""BP29 compact sentence execution for fictional Saltwater.

BP28 owns sentence/order terms. BP29 records execution and supervision only.
NPC correctional staff are controlled by the NPC Director. No I/O or persistence.
"""
from __future__ import annotations
from dataclasses import dataclass, replace


class CorrectionsError(ValueError):
    """Invalid correctional action."""


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise CorrectionsError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or NPC Director")


@dataclass(frozen=True, slots=True)
class CorrectionalEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class SentenceExecution:
    execution_id: str
    person_ref: str
    proceeding_ref: str
    court_sentence_ref: str
    sentence_type: str
    institution_ref: str | None
    status: str
    admission_ref: str | None
    supervision_ref: str | None
    release_ref: str | None
    events: tuple[CorrectionalEvent, ...]


def _append(s: SentenceExecution, *, event_id: str, kind: str,
            actor_ref: str, tick: int, reason: str) -> tuple[CorrectionalEvent, ...]:
    eid, actor, why = _req(event_id, "event_id"), _actor(actor_ref), _req(reason, "reason")
    last = s.events[-1].tick if s.events else -1
    if type(tick) is not int or tick < last:
        raise CorrectionsError("tick must be monotonic and non-negative")
    if any(e.event_id == eid for e in s.events):
        raise CorrectionsError("event IDs must be unique")
    return s.events + (CorrectionalEvent(eid, kind, actor, tick, why),)


def receive_sentence(*, execution_id: str, person_ref: str,
                     proceeding_ref: str, court_sentence_ref: str,
                     court_verdict: str, sentence_type: str,
                     institution_ref: str | None, actor_ref: str,
                     tick: int, event_id: str, reason: str) -> SentenceExecution:
    if court_verdict != "GUILTY":
        raise CorrectionsError("correctional sentence requires BP28 guilty verdict")
    if sentence_type not in {"CUSTODIAL", "COMMUNITY"}:
        raise CorrectionsError("sentence type must be CUSTODIAL or COMMUNITY")
    institution = _req(institution_ref, "institution_ref") if sentence_type == "CUSTODIAL" else None
    s = SentenceExecution(_req(execution_id, "execution_id"),
        _req(person_ref, "person_ref"), _req(proceeding_ref, "proceeding_ref"),
        _req(court_sentence_ref, "court_sentence_ref"), sentence_type,
        institution, "RECEIVED", None, None, None, ())
    events = _append(s, event_id=event_id, kind="SENTENCE_RECEIVED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(s, events=events)


def admit_custodial_sentence(s: SentenceExecution, *, admission_ref: str,
                             receiving_acknowledged: bool, actor_ref: str,
                             tick: int, event_id: str, reason: str) -> SentenceExecution:
    if s.sentence_type != "CUSTODIAL" or s.status != "RECEIVED":
        raise CorrectionsError("only a received custodial sentence can be admitted")
    if not receiving_acknowledged:
        raise CorrectionsError("receiving institution must acknowledge admission")
    ref = _req(admission_ref, "admission_ref")
    events = _append(s, event_id=event_id, kind="CUSTODY_ADMISSION_ACCEPTED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(s, status="ACTIVE", admission_ref=ref, events=events)


def start_community_supervision(s: SentenceExecution, *, supervision_ref: str,
                                actor_ref: str, tick: int, event_id: str,
                                reason: str) -> SentenceExecution:
    if s.sentence_type != "COMMUNITY" or s.status != "RECEIVED":
        raise CorrectionsError("only a received community sentence can start supervision")
    ref = _req(supervision_ref, "supervision_ref")
    events = _append(s, event_id=event_id, kind="COMMUNITY_SUPERVISION_STARTED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(s, status="ACTIVE", supervision_ref=ref, events=events)


def complete_execution(s: SentenceExecution, *, completion_authority_ref: str,
                       actor_ref: str, tick: int, event_id: str,
                       reason: str) -> SentenceExecution:
    if s.status != "ACTIVE":
        raise CorrectionsError("only an active sentence can be completed")
    authority = _req(completion_authority_ref, "completion_authority_ref")
    events = _append(s, event_id=event_id, kind="SENTENCE_COMPLETED",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; authority: {authority}")
    return replace(s, status="COMPLETED", events=events)


def record_release(s: SentenceExecution, *, release_ref: str,
                   court_release_order_ref: str, actor_ref: str,
                   tick: int, event_id: str, reason: str) -> SentenceExecution:
    if s.sentence_type != "CUSTODIAL" or s.status != "ACTIVE":
        raise CorrectionsError("release requires an active custodial sentence")
    release, order = _req(release_ref, "release_ref"), _req(court_release_order_ref, "court_release_order_ref")
    events = _append(s, event_id=event_id, kind="RELEASE_EXECUTED",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; court order: {order}")
    return replace(s, status="RELEASED", release_ref=release, events=events)



class BP29AccessError(PermissionError):
    """Corrections and sentence-execution disclosure was denied."""


def prepare_corrections_output(policy, *, actor, execution: SentenceExecution,
                               action: str, purpose: str,
                               fields: tuple[str, ...]) -> dict:
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, prepare_authorized_projection,
    )
    if not isinstance(execution, SentenceExecution):
        raise BP29AccessError("a canonical BP29 sentence execution is required")
    sources = tuple(dict.fromkeys(
        (execution.person_ref, execution.proceeding_ref,
         execution.court_sentence_ref)
        + tuple(ref for ref in (
            execution.institution_ref, execution.admission_ref,
            execution.supervision_ref, execution.release_ref,
        ) if ref)
    ))
    try:
        return prepare_authorized_projection(
            policy, actor, action=action,
            resource=f"sentence-execution:{execution.execution_id}",
            purpose=purpose, source_refs=sources, payload=asdict(execution),
            fields=fields, field_action="corrections.read_field",
        )
    except GameAccessError as exc:
        raise BP29AccessError("BP42 denied corrections disclosure") from exc
