"""BP24 forensic examination domain.

BP24 owns examination methods, samples, findings, QA and report provenance.
BP23 remains authoritative for exhibit identity, custody and physical condition;
BP38 stores immutable canonical versions; BP39 validates recovery manifests.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
from decimal import Decimal, InvalidOperation

STATES = frozenset({"REQUESTED", "ACCEPTED", "IN_PROGRESS", "PAUSED", "COMPLETED", "REVIEWED", "ISSUED", "REJECTED", "CANCELLED"})
FINDING_KINDS = frozenset({"OBSERVATION", "RESULT", "INTERPRETATION", "LIMITATION", "EXCLUSION", "INCONCLUSIVE"})
INTERPRETATION_SCOPES = frozenset({"OBSERVATION_ONLY", "COMPATIBILITY_ONLY", "EXCLUSION_ONLY", "INCONCLUSIVE", "LIMITED_INTERPRETATION"})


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


def _quantity(value: str | int | float | Decimal, field: str) -> Decimal:
    try:
        number = Decimal(str(value))
    except (InvalidOperation, ValueError) as exc:
        raise ForensicError(f"{field} must be a valid quantity") from exc
    if not number.is_finite() or number < 0:
        raise ForensicError(f"{field} must be a finite non-negative quantity")
    return number


@dataclass(frozen=True, slots=True)
class ForensicEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class MethodRecord:
    method_ref: str
    method_version: str
    equipment_ref: str
    reference_standard_ref: str
    competence_ref: str
    examiner_ref: str
    validation_ref: str
    tick: int
    limitations: str


@dataclass(frozen=True, slots=True)
class SampleRecord:
    sample_id: str
    exhibit_ref: str
    parent_sample_ref: str | None
    action: str
    quantity_before: str
    quantity_transferred: str
    quantity_consumed: str
    quantity_remaining: str
    unit: str
    from_ref: str
    to_ref: str
    authority_ref: str
    condition_before: str
    condition_after: str
    actor_ref: str
    tick: int
    limitation: str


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
    uncertainty: str = "Not quantified; see stated limitations."
    source_refs: tuple[str, ...] = ()
    interpretation_scope: str = "OBSERVATION_ONLY"


@dataclass(frozen=True, slots=True)
class QualityReview:
    review_id: str
    reviewer_ref: str
    checklist_ref: str
    result: str
    validation_refs: tuple[str, ...]
    deviations: str
    corrective_action: str
    tick: int
    event_id: str


@dataclass(frozen=True, slots=True)
class ForensicReport:
    report_id: str
    version: int
    finding_ids: tuple[str, ...]
    author_ref: str
    tick: int
    status: str
    addenda: tuple[str, ...]
    source_exhibit_version_refs: tuple[str, ...] = ()
    method_ref: str = ""
    method_version: str = ""
    examiner_ref: str = ""
    quality_review_ref: str = ""
    interpretation_boundary: str = "Findings do not by themselves establish identity, guilt, causation or a court conclusion."


@dataclass(frozen=True, slots=True)
class ReportCorrection:
    correction_id: str
    report_id: str
    previous_version: int
    superseding_version: int
    corrected_text: str
    reason: str
    source_ref: str
    actor_ref: str
    tick: int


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
    submission_refs: tuple[str, ...] = ()
    exhibit_version_refs: tuple[str, ...] = ()
    condition_refs: tuple[str, ...] = ()
    method_record: MethodRecord | None = None
    samples: tuple[SampleRecord, ...] = ()
    quality_reviews: tuple[QualityReview, ...] = ()
    report_corrections: tuple[ReportCorrection, ...] = ()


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
                        event_id: str, submission_refs: tuple[str, ...] = (),
                        exhibit_version_refs: tuple[str, ...] = (),
                        condition_refs: tuple[str, ...] = ()) -> Examination:
    actor = _actor(actor_ref)
    exhibits = tuple(_required(x, "exhibit_ref") for x in exhibit_refs)
    if not exhibits or len(set(exhibits)) != len(exhibits):
        raise ForensicError("one or more unique BP23 exhibit references are required")
    if type(tick) is not int or tick < 0:
        raise ForensicError("tick must be a non-negative integer")
    submissions = tuple(_required(x, "submission_ref") for x in submission_refs)
    versions = tuple(_required(x, "exhibit_version_ref") for x in exhibit_version_refs)
    conditions = tuple(_required(x, "condition_ref") for x in condition_refs)
    if any(values and len(values) != len(exhibits) for values in (submissions, versions, conditions)):
        raise ForensicError("submission, exact exhibit-version and condition references must map one-to-one to exhibits")
    if any(len(values) != len(set(values)) for values in (submissions, versions, conditions)):
        raise ForensicError("duplicate submission, exhibit-version or condition references are not allowed")
    exam = Examination(_required(examination_id, "examination_id"),
        _required(case_ref, "case_ref"), exhibits, _required(purpose, "purpose"),
        _required(question, "question"), _required(discipline, "discipline"),
        _required(method_ref, "method_ref"), _required(authority_ref, "authority_ref"),
        "REQUESTED", None, None, (), (), (), submissions, versions, conditions)
    return replace(exam, events=_append(exam, event_id=event_id,
        kind="REQUESTED", actor_ref=actor, tick=tick, reason="Examination requested"))


def set_status(exam: Examination, *, new_status: str, actor_ref: str,
               tick: int, event_id: str, reason: str,
               examiner_ref: str | None = None,
               method_ref: str | None = None,
               method_version: str | None = None,
               equipment_ref: str | None = None,
               reference_standard_ref: str | None = None,
               competence_ref: str | None = None,
               validation_ref: str | None = None,
               method_limitations: str | None = None) -> Examination:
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
    method_record = exam.method_record
    if new_status == "ACCEPTED":
        owner = _actor(examiner_ref or "")
        method = _required(method_ref or exam.requested_method_ref, "method_ref")
        method_record = MethodRecord(
            method, _required(method_version or "", "method_version"),
            _required(equipment_ref or "", "equipment_ref"),
            _required(reference_standard_ref or "", "reference_standard_ref"),
            _required(competence_ref or "", "competence_ref"), owner,
            _required(validation_ref or "", "validation_ref"), tick,
            _required(method_limitations or "", "method_limitations"),
        )
    if new_status == "REVIEWED":
        if not exam.quality_reviews or exam.quality_reviews[-1].result not in {"PASS", "CONDITIONAL_PASS"}:
            raise ForensicError("a passing recorded BP24 quality review is required before review completion")
        if exam.quality_reviews[-1].reviewer_ref == exam.examiner_ref:
            raise ForensicError("quality review must be independent of the assigned examiner")
    events = _append(exam, event_id=event_id, kind=new_status,
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(exam, status=new_status, examiner_ref=owner,
                   accepted_method_ref=method, method_record=method_record, events=events)


def record_sample(exam: Examination, *, sample_id: str, exhibit_ref: str,
                  parent_sample_ref: str | None, action: str,
                  quantity_before: str | int | float | Decimal,
                  quantity_transferred: str | int | float | Decimal,
                  quantity_consumed: str | int | float | Decimal, unit: str,
                  from_ref: str, to_ref: str, authority_ref: str,
                  condition_before: str, condition_after: str,
                  actor_ref: str, tick: int, event_id: str,
                  limitation: str) -> Examination:
    if exam.status != "IN_PROGRESS" or actor_ref != exam.examiner_ref:
        raise ForensicError("sample actions require the assigned examiner during active work")
    if action not in {"SUBDIVIDE", "TRANSFER", "CONSUME", "RETURN", "NOT_REQUIRED"}:
        raise ForensicError("unsupported sample action")
    if exhibit_ref not in exam.exhibit_refs:
        raise ForensicError("sample must link to an exhibit submitted for this examination")
    if any(item.sample_id == sample_id for item in exam.samples):
        raise ForensicError("sample IDs must be unique")
    before = _quantity(quantity_before, "quantity_before")
    transferred = _quantity(quantity_transferred, "quantity_transferred")
    consumed = _quantity(quantity_consumed, "quantity_consumed")
    if transferred + consumed > before:
        raise ForensicError("transferred and consumed quantities cannot exceed the quantity before action")
    if parent_sample_ref:
        parent = next((item for item in exam.samples if item.sample_id == parent_sample_ref), None)
        if parent is None or parent.exhibit_ref != exhibit_ref:
            raise ForensicError("parent sample must be an existing sample from the same BP23 exhibit")
        if before != _quantity(parent.quantity_remaining, "parent_sample_remaining"):
            raise ForensicError("child sample starting quantity must match the parent's recorded remaining quantity")
    if action == "NOT_REQUIRED" and (before != 0 or transferred != 0 or consumed != 0):
        raise ForensicError("NOT_REQUIRED sample decision must record zero quantities")
    remaining = before - transferred - consumed
    if action == "CONSUME" and consumed <= 0:
        raise ForensicError("consumption must record a positive quantity")
    if action in {"SUBDIVIDE", "TRANSFER", "RETURN"} and transferred <= 0:
        raise ForensicError("sample transfer or subdivision must record a positive quantity")
    if action == "NOT_REQUIRED" and not _required(limitation, "sample decision reason"):
        raise ForensicError("NOT_REQUIRED requires a reason")
    sample = SampleRecord(
        _required(sample_id, "sample_id"), exhibit_ref,
        _required(parent_sample_ref, "parent_sample_ref") if parent_sample_ref else None,
        action, str(before), str(transferred), str(consumed), str(remaining),
        _required(unit, "unit"), _required(from_ref, "from_ref"),
        _required(to_ref, "to_ref"), _required(authority_ref, "authority_ref"),
        _required(condition_before, "condition_before"),
        _required(condition_after, "condition_after"), _actor(actor_ref), tick,
        _required(limitation, "limitation"),
    )
    events = _append(exam, event_id=event_id, kind="SAMPLE_" + action,
                     actor_ref=actor_ref, tick=tick, reason=f"Sample {sample_id}: {before} {unit} -> {remaining} {unit}")
    return replace(exam, samples=exam.samples + (sample,), events=events)


def link_exhibit_version(exam: Examination, *, exhibit_ref: str,
                         version_ref: str, actor_ref: str,
                         tick: int, event_id: str) -> Examination:
    if exhibit_ref not in exam.exhibit_refs:
        raise ForensicError("exact source version must belong to an exhibit in this examination")
    if len(exam.exhibit_version_refs) != len(exam.exhibit_refs):
        raise ForensicError("examination does not have a complete BP23 source-version map")
    index = exam.exhibit_refs.index(exhibit_ref)
    versions = list(exam.exhibit_version_refs)
    versions[index] = _required(version_ref, "exhibit_version_ref")
    events = _append(
        exam, event_id=event_id, kind="BP23_SOURCE_VERSION_LINKED",
        actor_ref=actor_ref, tick=tick,
        reason=f"Exact BP23 exhibit version refreshed for {exhibit_ref}",
    )
    return replace(exam, exhibit_version_refs=tuple(versions), events=events)


def record_quality_review(exam: Examination, *, review_id: str,
                          reviewer_ref: str, checklist_ref: str, result: str,
                          validation_refs: tuple[str, ...], deviations: str,
                          corrective_action: str, tick: int, event_id: str) -> Examination:
    if exam.status != "COMPLETED":
        raise ForensicError("quality review is only available after examination completion")
    reviewer = _actor(reviewer_ref)
    if reviewer == exam.examiner_ref:
        raise ForensicError("quality reviewer must be independent of the examiner")
    if result not in {"PASS", "CONDITIONAL_PASS", "FAIL"}:
        raise ForensicError("quality review result must be PASS, CONDITIONAL_PASS or FAIL")
    if any(item.review_id == review_id for item in exam.quality_reviews):
        raise ForensicError("quality review IDs must be unique")
    refs = tuple(_required(x, "validation_ref") for x in validation_refs)
    if not refs:
        raise ForensicError("at least one quality validation reference is required")
    review = QualityReview(_required(review_id, "review_id"), reviewer,
        _required(checklist_ref, "checklist_ref"), result, refs,
        _required(deviations, "deviations"), _required(corrective_action, "corrective_action"),
        tick, _required(event_id, "event_id"))
    events = _append(exam, event_id=event_id, kind="QUALITY_REVIEW_" + result,
                     actor_ref=reviewer, tick=tick, reason=f"Quality review {review_id}: {result}")
    return replace(exam, quality_reviews=exam.quality_reviews + (review,), events=events)


def add_finding(exam: Examination, *, finding_id: str, kind: str, text: str,
                limitation: str, actor_ref: str, tick: int,
                event_id: str, raw_result: str | None = None,
                uncertainty: str = "Not quantified; see stated limitations.",
                source_refs: tuple[str, ...] = (),
                interpretation_scope: str = "OBSERVATION_ONLY") -> Examination:
    if exam.status != "IN_PROGRESS":
        raise ForensicError("findings can only be recorded during an active examination")
    if kind not in FINDING_KINDS:
        raise ForensicError("unknown finding kind")
    if kind == "INTERPRETATION" and interpretation_scope not in INTERPRETATION_SCOPES:
        raise ForensicError("interpretation scope cannot establish identity, guilt, causation or a court conclusion")
    fid = _required(finding_id, "finding_id")
    if any(f.finding_id == fid for f in exam.findings):
        raise ForensicError("finding IDs must be unique")
    actor = _actor(actor_ref)
    if exam.examiner_ref != actor:
        raise PermissionError("finding author must be the assigned examiner")
    refs = tuple(_required(x, "source_ref") for x in source_refs)
    finding = Finding(fid, kind, _required(text, "text"),
        _required(exam.accepted_method_ref or "", "accepted_method_ref"),
        actor, tick, _required(limitation, "limitation"),
        _required(raw_result, "raw_result") if raw_result is not None else None,
        _required(uncertainty, "uncertainty"), refs, interpretation_scope)
    events = _append(exam, event_id=event_id, kind="FINDING_RECORDED",
        actor_ref=actor, tick=tick, reason=f"{kind}: {fid}")
    return replace(exam, findings=exam.findings + (finding,), events=events)


def issue_report(exam: Examination, *, report_id: str, actor_ref: str,
                 tick: int, event_id: str) -> Examination:
    if exam.status != "REVIEWED":
        raise ForensicError("a reviewed examination is required before report issue")
    if not exam.findings:
        raise ForensicError("at least one finding or explicit limitation is required")
    if not exam.quality_reviews or exam.quality_reviews[-1].result not in {"PASS", "CONDITIONAL_PASS"}:
        raise ForensicError("a passing independent quality review is required before report issue")
    if not exam.exhibit_version_refs or not exam.method_record:
        raise ForensicError("exact source exhibit versions and a validated method record are required")
    if any(r.report_id == report_id for r in exam.reports):
        raise ForensicError("report IDs must be unique")
    actor = _actor(actor_ref)
    report = ForensicReport(_required(report_id, "report_id"), 1,
        tuple(f.finding_id for f in exam.findings), actor, tick, "ISSUED", (),
        exam.exhibit_version_refs, exam.method_record.method_ref,
        exam.method_record.method_version, exam.examiner_ref or "",
        exam.quality_reviews[-1].review_id)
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
        actor_ref=actor, tick=tick, reason=f"Addendum to {report_id}; prior canonical version retained")
    return replace(exam, reports=reports, events=events)


def correct_report(exam: Examination, *, report_id: str, correction_id: str,
                   corrected_text: str, reason: str, source_ref: str,
                   actor_ref: str, tick: int, event_id: str) -> Examination:
    report = next((r for r in exam.reports if r.report_id == report_id), None)
    if report is None:
        raise ForensicError("issued report not found")
    if any(item.correction_id == correction_id for item in exam.report_corrections):
        raise ForensicError("report correction IDs must be unique")
    actor = _actor(actor_ref)
    correction = ReportCorrection(
        _required(correction_id, "correction_id"), report_id, report.version,
        report.version + 1, _required(corrected_text, "corrected_text"),
        _required(reason, "reason"), _required(source_ref, "source_ref"), actor, tick)
    updated = replace(report, version=report.version + 1,
                      addenda=report.addenda + (f"CORRECTION {correction_id}: {corrected_text}",))
    reports = tuple(updated if item.report_id == report_id else item for item in exam.reports)
    events = _append(exam, event_id=event_id, kind="REPORT_CORRECTED",
                     actor_ref=actor, tick=tick,
                     reason=f"Correction {correction_id} supersedes report version {report.version}")
    return replace(exam, reports=reports,
                   report_corrections=exam.report_corrections + (correction,),
                   events=events)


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
        + tuple(examination.submission_refs)
        + tuple(examination.exhibit_version_refs)
        + ((examination.examiner_ref,) if examination.examiner_ref else ())
        + ((examination.accepted_method_ref,) if examination.accepted_method_ref else ())
        + tuple(source for finding in examination.findings for source in finding.source_refs)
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
