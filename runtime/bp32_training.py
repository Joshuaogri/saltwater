"""BP32 compact police training and qualification records for fictional Saltwater.

Course completion, assessment and qualification award are distinct. BP32 never
grants rank, legal authority, appointment or deployment readiness. No I/O.
"""
from __future__ import annotations
from dataclasses import dataclass, replace


class TrainingError(ValueError):
    pass


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise TrainingError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or NPC Director")


@dataclass(frozen=True, slots=True)
class TrainingEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class Course:
    course_ref: str
    version: str
    title: str
    qualification_ref: str | None
    qualification_version: str | None
    approval_ref: str
    events: tuple[TrainingEvent, ...]


@dataclass(frozen=True, slots=True)
class LearnerRecord:
    record_id: str
    person_ref: str
    course_ref: str
    course_version: str
    status: str
    attendance: tuple[str, ...]
    assessment_outcome: str | None
    assessment_ref: str | None
    qualification_award_ref: str | None
    qualification_valid_to_tick: int | None
    events: tuple[TrainingEvent, ...]
    completion_authority_ref: str | None = None
    assessment_evidence_ref: str | None = None
    assessor_ref: str | None = None
    qualification_authority_ref: str | None = None
    qualification_issuer_ref: str | None = None
    qualification_action_ref: str | None = None
    qualification_action_reason: str | None = None


def _append(events: tuple[TrainingEvent, ...], *, event_id: str,
            kind: str, actor_ref: str, tick: int, reason: str) -> tuple[TrainingEvent, ...]:
    eid, actor, why = _req(event_id, "event_id"), _actor(actor_ref), _req(reason, "reason")
    last = events[-1].tick if events else -1
    if type(tick) is not int or tick < last:
        raise TrainingError("tick must be monotonic and non-negative")
    if any(e.event_id == eid for e in events):
        raise TrainingError("event IDs must be unique")
    return events + (TrainingEvent(eid, kind, actor, tick, why),)


def register_course(*, course_ref: str, version: str, title: str,
                    approval_ref: str, actor_ref: str, tick: int,
                    event_id: str, reason: str,
                    qualification_ref: str | None = None,
                    qualification_version: str | None = None) -> Course:
    if (qualification_ref is None) != (qualification_version is None):
        raise TrainingError("qualification reference and version must be supplied together")
    c = Course(_req(course_ref, "course_ref"), _req(version, "version"),
        _req(title, "title"), _req(qualification_ref, "qualification_ref") if qualification_ref else None,
        _req(qualification_version, "qualification_version") if qualification_version else None,
        _req(approval_ref, "approval_ref"), ())
    events = _append((), event_id=event_id, kind="COURSE_VERSION_REGISTERED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(c, events=events)


def enrol(*, record_id: str, person_ref: str, course: Course,
          actor_ref: str, tick: int, event_id: str, reason: str) -> LearnerRecord:
    r = LearnerRecord(_req(record_id, "record_id"), _req(person_ref, "person_ref"),
        course.course_ref, course.version, "ENROLLED", (), None, None, None, None, ())
    events = _append((), event_id=event_id, kind="LEARNER_ENROLLED",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(r, events=events)


def record_attendance(r: LearnerRecord, *, session_ref: str, attended: bool,
                      actor_ref: str, tick: int, event_id: str,
                      reason: str) -> LearnerRecord:
    if r.status not in {"ENROLLED", "IN_PROGRESS"}:
        raise TrainingError("attendance can only be recorded for an active enrolment")
    session = _req(session_ref, "session_ref")
    if any(item.split(":", 1)[0] == session for item in r.attendance):
        raise TrainingError("session attendance already recorded")
    kind = "SESSION_ATTENDED" if attended else "SESSION_MISSED"
    events = _append(r.events, event_id=event_id, kind=kind,
        actor_ref=actor_ref, tick=tick, reason=reason)
    status = "IN_PROGRESS" if attended else r.status
    return replace(r, status=status, attendance=r.attendance + ((session + (":ATTENDED" if attended else ":MISSED")),), events=events)


def complete_course(r: LearnerRecord, *, completion_authority_ref: str,
                    actor_ref: str, tick: int, event_id: str,
                    reason: str) -> LearnerRecord:
    if r.status != "IN_PROGRESS" or not r.attendance:
        raise TrainingError("course completion requires recorded attendance")
    authority = _req(completion_authority_ref, "completion_authority_ref")
    events = _append(r.events, event_id=event_id, kind="COURSE_COMPLETED",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; authority: {authority}")
    return replace(r, status="COMPLETED", completion_authority_ref=authority, events=events)


def assess(r: LearnerRecord, *, assessment_ref: str, outcome: str,
           evidence_ref: str, assessor_ref: str, actor_ref: str,
           tick: int, event_id: str, reason: str) -> LearnerRecord:
    if r.status != "COMPLETED":
        raise TrainingError("assessment requires course completion")
    if outcome not in {"PASS", "FAIL", "DEFERRED"}:
        raise TrainingError("unsupported assessment outcome")
    evidence = _req(evidence_ref, "evidence_ref")
    assessor = _req(assessor_ref, "assessor_ref")
    ref = _req(assessment_ref, "assessment_ref")
    events = _append(r.events, event_id=event_id, kind=f"ASSESSMENT_{outcome}",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; assessor: {assessor}; evidence: {evidence}")
    status = "PASSED" if outcome == "PASS" else "FAILED" if outcome == "FAIL" else "DEFERRED"
    return replace(r, status=status, assessment_outcome=outcome,
        assessment_ref=ref, assessment_evidence_ref=evidence,
        assessor_ref=assessor, events=events)


def award_qualification(r: LearnerRecord, *, course: Course,
                        award_ref: str, authority_ref: str, issuer_ref: str,
                        valid_to_tick: int | None, actor_ref: str, tick: int,
                        event_id: str, reason: str) -> LearnerRecord:
    if r.status != "PASSED" or r.assessment_outcome != "PASS":
        raise TrainingError("qualification award requires a passing assessment")
    if not course.qualification_ref or not course.qualification_version:
        raise TrainingError("course has no linked qualification")
    if (r.course_ref, r.course_version) != (course.course_ref, course.version):
        raise TrainingError("course version does not match learner record")
    if type(tick) is not int or (valid_to_tick is not None and
       (type(valid_to_tick) is not int or valid_to_tick <= tick)):
        raise TrainingError("qualification validity end must be after award tick")
    authority = _req(authority_ref, "authority_ref")
    issuer = _req(issuer_ref, "issuer_ref")
    ref = _req(award_ref, "award_ref")
    events = _append(r.events, event_id=event_id, kind="QUALIFICATION_AWARDED",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; authority: {authority}; issuer: {issuer}")
    return replace(r, status="QUALIFIED", qualification_award_ref=ref,
        qualification_valid_to_tick=valid_to_tick,
        qualification_authority_ref=authority, qualification_issuer_ref=issuer,
        events=events)


def qualification_is_valid(r: LearnerRecord, *, tick: int) -> bool:
    if type(tick) is not int or tick < 0:
        raise TrainingError("tick must be a non-negative integer")
    return (r.status == "QUALIFIED" and r.qualification_award_ref is not None
        and (r.qualification_valid_to_tick is None or tick < r.qualification_valid_to_tick))


def withdraw_enrolment(r: LearnerRecord, *, authority_ref: str, actor_ref: str,
                       tick: int, event_id: str, reason: str) -> LearnerRecord:
    if r.status not in {"ENROLLED", "IN_PROGRESS", "DEFERRED", "FAILED"}:
        raise TrainingError("only an active, deferred or failed enrolment can be withdrawn")
    authority = _req(authority_ref, "withdrawal_authority_ref")
    events = _append(
        r.events, event_id=event_id, kind="LEARNER_WITHDRAWN",
        actor_ref=actor_ref, tick=tick, reason=f"{reason}; authority: {authority}",
    )
    return replace(r, status="WITHDRAWN", events=events)


def change_qualification_status(r: LearnerRecord, *, action: str,
                                authority_ref: str, evidence_ref: str,
                                actor_ref: str, tick: int, event_id: str,
                                reason: str) -> LearnerRecord:
    action = action.upper()
    transitions = {
        "SUSPEND": ({"QUALIFIED"}, "SUSPENDED"),
        "REVOKE": ({"QUALIFIED", "SUSPENDED"}, "REVOKED"),
        "REINSTATE": ({"SUSPENDED"}, "QUALIFIED"),
    }
    if action not in transitions:
        raise TrainingError("qualification action must be SUSPEND, REVOKE or REINSTATE")
    allowed, new_status = transitions[action]
    if r.status not in allowed or r.qualification_award_ref is None:
        raise TrainingError(f"{action} requires a current awarded qualification in an eligible state")
    authority = _req(authority_ref, "authority_ref")
    evidence = _req(evidence_ref, "evidence_ref")
    events = _append(
        r.events, event_id=event_id, kind=f"QUALIFICATION_{action}",
        actor_ref=actor_ref, tick=tick,
        reason=f"{reason}; authority: {authority}; evidence: {evidence}",
    )
    return replace(
        r, status=new_status, qualification_action_ref=action,
        qualification_action_reason=f"{authority} | {evidence} | {reason}",
        events=events,
    )



class BP32AccessError(PermissionError):
    """Training or qualification information disclosure was denied."""


def prepare_learner_output(policy, *, actor, record: LearnerRecord,
                           action: str, purpose: str,
                           fields: tuple[str, ...]) -> dict:
    """Return only BP42-authorised learner, assessment and qualification fields."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor,
    )
    if not isinstance(policy, GameAccessPolicy) or not isinstance(actor, GameActor):
        raise BP32AccessError("canonical BP42 policy and actor are required")
    if not isinstance(record, LearnerRecord):
        raise BP32AccessError("a canonical BP32 learner record is required")
    if action not in {"read", "export"}:
        raise BP32AccessError("unsupported training output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP32AccessError("a declared training access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP32AccessError("an explicit unique field projection is required")
    payload = asdict(record)
    if any(name not in payload for name in fields):
        raise BP32AccessError("requested training field is not part of the record")
    sources = tuple(dict.fromkeys(
        value for value in (
            record.person_ref, record.course_ref, record.assessment_ref,
            record.qualification_award_ref, record.completion_authority_ref,
            record.assessment_evidence_ref, record.assessor_ref,
            record.qualification_authority_ref, record.qualification_issuer_ref,
            record.qualification_action_ref,
        ) if value
    ))
    try:
        policy.require(actor, action=action,
                       resource=f"training:{record.record_id}", purpose=purpose)
        policy.require_sources(
            actor, sources, action="read", purpose=f"{purpose}:source",
        )
        return policy.filter_fields(
            actor, {name: payload[name] for name in fields},
            action="training.read_field",
            resource=f"training:{record.record_id}", purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP32AccessError("BP42 denied training record disclosure") from exc
