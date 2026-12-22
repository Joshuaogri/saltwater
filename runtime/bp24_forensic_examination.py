"""BP24 compact, text-first forensic examination records for fictional Saltwater.

BP24 owns examination work and findings. BP23 owns exhibit identity and custody.
All source records are linked by reference; no hidden truth, media, persistence,
or Neon writes are used. NPC work is attributed to the NPC Director.
"""
from __future__ import annotations
from dataclasses import dataclass, replace

STATES = frozenset({"REQUESTED", "ACCEPTED", "IN_PROGRESS", "PAUSED", "COMPLETED", "REVIEWED", "ISSUED", "REJECTED", "CANCELLED"})
FINDING_KINDS = frozenset({"OBSERVATION", "RESULT", "INTERPRETATION", "LIMITATION"})


class ForensicError(ValueError):
    """Invalid forensic examination action."""


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ForensicError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


@dataclass(frozen=True, slots=True)
class ForensicEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class Finding:
    finding_id: str
    kind: str
    text: str
    method_ref: str
    author_ref: str
    tick: int
    limitation: str
    raw_result: str | None = None


@dataclass(frozen=True, slots=True)
class ForensicReport:
    report_id: str
    version: int
    finding_ids: tuple[str, ...]
    author_ref: str
    tick: int
    status: str
    addenda: tuple[str, ...]


@dataclass(frozen=True, slots=True)
class Examination:
    examination_id: str
    case_ref: str
    exhibit_refs: tuple[str, ...]
    purpose: str
    question: str
    discipline: str
    requested_method_ref: str
    authority_ref: str
    status: str
    examiner_ref: str | None
    accepted_method_ref: str | None
    findings: tuple[Finding, ...]
    reports: tuple[ForensicReport, ...]
    events: tuple[ForensicEvent, ...]


def _append(exam: Examination, *, event_id: str, kind: str, actor_ref: str,
            tick: int, reason: str) -> tuple[ForensicEvent, ...]:
    event_id = _required(event_id, "event_id")
    if type(tick) is not int or tick < (exam.events[-1].tick if exam.events else 0):
        raise ForensicError("event tick must be a non-negative monotonic integer")
    if any(e.event_id == event_id for e in exam.events):
        raise ForensicError("event IDs must be unique")
    return exam.events + (ForensicEvent(event_id, kind, _actor(actor_ref), tick,
                                         _required(reason, "reason")),)


def request_examination(*, examination_id: str, case_ref: str,
                        exhibit_refs: tuple[str, ...], purpose: str,
                        question: str, discipline: str, method_ref: str,
                        authority_ref: str, actor_ref: str, tick: int,
                        event_id: str) -> Examination:
    actor = _actor(actor_ref)
    exhibits = tuple(_required(x, "exhibit_ref") for x in exhibit_refs)
    if not exhibits or len(set(exhibits)) != len(exhibits):
        raise ForensicError("one or more unique BP23 exhibit references are required")
    if type(tick) is not int or tick < 0:
        raise ForensicError("tick must be a non-negative integer")
    exam = Examination(_required(examination_id, "examination_id"),
        _required(case_ref, "case_ref"), exhibits, _required(purpose, "purpose"),
        _required(question, "question"), _required(discipline, "discipline"),
        _required(method_ref, "method_ref"), _required(authority_ref, "authority_ref"),
        "REQUESTED", None, None, (), (), ())
    return replace(exam, events=_append(exam, event_id=event_id,
        kind="REQUESTED", actor_ref=actor, tick=tick, reason="Examination requested"))


def set_status(exam: Examination, *, new_status: str, actor_ref: str,
               tick: int, event_id: str, reason: str,
               examiner_ref: str | None = None,
               method_ref: str | None = None) -> Examination:
    allowed = {
        "REQUESTED": {"ACCEPTED", "REJECTED", "CANCELLED"},
        "ACCEPTED": {"IN_PROGRESS", "CANCELLED"},
        "IN_PROGRESS": {"PAUSED", "COMPLETED", "CANCELLED"},
        "PAUSED": {"IN_PROGRESS", "CANCELLED"},
        "COMPLETED": {"REVIEWED"},
        "REVIEWED": {"ISSUED"},
        "ISSUED": set(), "REJECTED": set(), "CANCELLED": set(),
    }
    if new_status not in allowed.get(exam.status, set()):
        raise ForensicError(f"invalid examination transition: {exam.status} -> {new_status}")
    owner = exam.examiner_ref
    method = exam.accepted_method_ref
    if new_status == "ACCEPTED":
        owner = _actor(examiner_ref or "")
        method = _required(method_ref or exam.requested_method_ref, "method_ref")
    events = _append(exam, event_id=event_id, kind=new_status,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(exam, status=new_status, examiner_ref=owner,
                   accepted_method_ref=method, events=events)


def add_finding(exam: Examination, *, finding_id: str, kind: str, text: str,
                limitation: str, actor_ref: str, tick: int,
                event_id: str, raw_result: str | None = None) -> Examination:
    if exam.status != "IN_PROGRESS":
        raise ForensicError("findings can only be recorded during an active examination")
    if kind not in FINDING_KINDS:
        raise ForensicError("unknown finding kind")
    fid = _required(finding_id, "finding_id")
    if any(f.finding_id == fid for f in exam.findings):
        raise ForensicError("finding IDs must be unique")
    actor = _actor(actor_ref)
    if exam.examiner_ref != actor:
        raise PermissionError("finding author must be the assigned examiner")
    finding = Finding(fid, kind, _required(text, "text"),
        _required(exam.accepted_method_ref or "", "accepted_method_ref"),
        actor, tick, _required(limitation, "limitation"),
        _required(raw_result, "raw_result") if raw_result is not None else None)
    events = _append(exam, event_id=event_id, kind="FINDING_RECORDED",
        actor_ref=actor, tick=tick, reason=f"{kind}: {fid}")
    return replace(exam, findings=exam.findings + (finding,), events=events)


def issue_report(exam: Examination, *, report_id: str, actor_ref: str,
                 tick: int, event_id: str) -> Examination:
    if exam.status != "REVIEWED":
        raise ForensicError("a reviewed examination is required before report issue")
    if not exam.findings:
        raise ForensicError("at least one finding or explicit limitation is required")
    if any(r.report_id == report_id for r in exam.reports):
        raise ForensicError("report IDs must be unique")
    actor = _actor(actor_ref)
    report = ForensicReport(_required(report_id, "report_id"), 1,
        tuple(f.finding_id for f in exam.findings), actor, tick, "ISSUED", ())
    events = _append(exam, event_id=event_id, kind="REPORT_ISSUED",
        actor_ref=actor, tick=tick, reason=f"Report issued: {report_id}")
    return replace(exam, status="ISSUED", reports=exam.reports + (report,), events=events)


def add_report_addendum(exam: Examination, *, report_id: str, text: str,
                        actor_ref: str, tick: int, event_id: str) -> Examination:
    report = next((r for r in exam.reports if r.report_id == report_id), None)
    if report is None:
        raise ForensicError("issued report not found")
    actor = _actor(actor_ref)
    updated = replace(report, version=report.version + 1,
        addenda=report.addenda + (_required(text, "addendum"),))
    reports = tuple(updated if r.report_id == report_id else r for r in exam.reports)
    events = _append(exam, event_id=event_id, kind="REPORT_ADDENDUM",
        actor_ref=actor, tick=tick, reason=f"Addendum to {report_id}; original report retained")
    return replace(exam, reports=reports, events=events)



class BP24AccessError(PermissionError):
    """Forensic examination disclosure was denied."""


def prepare_forensic_output(policy, *, actor, examination: Examination,
                            action: str, purpose: str,
                            fields: tuple[str, ...]) -> dict:
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, prepare_authorized_projection,
    )
    if not isinstance(examination, Examination):
        raise BP24AccessError("a canonical forensic examination is required")
    sources = tuple(dict.fromkeys(
        (examination.case_ref, examination.requested_method_ref,
         examination.authority_ref)
        + tuple(examination.exhibit_refs)
        + ((examination.examiner_ref,) if examination.examiner_ref else ())
        + ((examination.accepted_method_ref,) if examination.accepted_method_ref else ())
        + tuple(source for finding in examination.findings
                for source in getattr(finding, "source_refs", ()))
    ))
    try:
        return prepare_authorized_projection(
            policy, actor, action=action,
            resource=f"forensic:{examination.examination_id}",
            purpose=purpose, source_refs=sources, payload=asdict(examination),
            fields=fields, field_action="forensic.read_field",
        )
    except GameAccessError as exc:
        raise BP24AccessError("BP42 denied forensic disclosure") from exc
