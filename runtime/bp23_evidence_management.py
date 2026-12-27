"""BP23 compact exhibit and custody records for fictional Saltwater.

Exhibit identity and custody only. Source records and BP22 scenes remain owned
by their source domains; BP24 owns examinations. Text metadata only, no media
or binary payloads, no hidden truth, no persistence or Neon writes.
"""
from __future__ import annotations
from dataclasses import asdict, dataclass, replace
import hashlib
import json
import re
from typing import Callable

EXHIBIT_STATES = frozenset({"PROVISIONAL", "REGISTERED", "QUARANTINED", "IN_FORENSICS", "STORED", "DISPOSED"})
CUSTODY_KINDS = frozenset({"RECEIVED", "COLLECTED", "STORED", "ACCESSED", "TRANSFER_DISPATCHED",
                           "TRANSFER_ACCEPTED", "TRANSFER_REJECTED", "RETURNED", "QUARANTINED",
                           "CONDITION_CHANGED", "FORENSIC_SUBMITTED", "FORENSIC_RETURNED", "DISPOSED",
                           "CORRECTED", "DIGITAL_ACQUIRED", "ACCESS_RECORDED", "DISCLOSED",
                           "COURT_PRODUCED", "RETENTION_SET", "EXCEPTION_RECORDED",
                           "EXCEPTION_RESOLVED"})


class EvidenceError(ValueError):
    """Invalid exhibit or continuity action."""


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise EvidenceError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


def _tick(value: int, minimum: int = 0) -> int:
    if type(value) is not int or value < minimum:
        raise EvidenceError("tick must be a non-negative monotonic integer")
    return value


@dataclass(frozen=True, slots=True)
class CustodyEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    from_ref: str | None
    to_ref: str | None
    purpose: str
    condition: str
    acknowledgement: str


@dataclass(frozen=True, slots=True)
class ConditionRecord:
    condition_id: str
    description: str
    assessor_ref: str
    tick: int
    limitation: str



@dataclass(frozen=True, slots=True)
class RecoveryContext:
    recovery_id: str
    source_ref: str
    scene_ref: str
    location_ref: str
    method: str
    collector_ref: str
    tick: int
    condition: str
    package_ref: str | None
    limitation: str


@dataclass(frozen=True, slots=True)
class DigitalAcquisition:
    acquisition_id: str
    source_ref: str
    original_sha256: str
    acquired_sha256: str
    algorithm: str
    derivative_of_ref: str | None
    derivative_sha256: str | None
    acquired_by: str
    tick: int
    format_ref: str
    byte_length: int
    limitation: str
    integrity_status: str


@dataclass(frozen=True, slots=True)
class ExhibitAccess:
    access_id: str
    action: str
    actor_ref: str
    tick: int
    authority_ref: str
    purpose: str
    condition_before: str
    condition_after: str
    limitation: str


@dataclass(frozen=True, slots=True)
class PackagingRecord:
    package_event_id: str
    action: str
    package_ref: str
    seal_ref: str | None
    previous_seal_ref: str | None
    actor_ref: str
    tick: int
    reason: str
    condition: str


@dataclass(frozen=True, slots=True)
class ForensicLink:
    submission_ref: str
    lab_ref: str
    authority_ref: str
    report_ref: str | None
    status: str
    submitted_by: str
    submitted_tick: int
    returned_by: str | None
    returned_tick: int | None
    purpose: str
    limitation: str


@dataclass(frozen=True, slots=True)
class DisclosureRecord:
    disclosure_id: str
    recipient_ref: str
    authority_ref: str
    fields: tuple[str, ...]
    tick: int
    actor_ref: str
    purpose: str
    source_version_ref: str
    status: str


@dataclass(frozen=True, slots=True)
class CourtProductionRecord:
    production_id: str
    court_ref: str
    authority_ref: str
    fields: tuple[str, ...]
    tick: int
    actor_ref: str
    purpose: str
    source_version_ref: str
    status: str


@dataclass(frozen=True, slots=True)
class RetentionRecord:
    schedule_ref: str
    review_tick: int
    hold_refs: tuple[str, ...]
    authority_ref: str
    decision_ref: str
    actor_ref: str
    tick: int
    reason: str
    status: str


@dataclass(frozen=True, slots=True)
class EvidenceException:
    exception_id: str
    kind: str
    description: str
    source_ref: str
    actor_ref: str
    tick: int
    limitation: str
    status: str
    resolution_ref: str | None
    resolved_by: str | None
    resolved_tick: int | None
    resolution: str | None


@dataclass(frozen=True, slots=True)
class ExhibitCorrection:
    correction_id: str
    field_name: str
    previous_value: str
    corrected_value: str
    reason: str
    source_ref: str
    actor_ref: str
    tick: int


@dataclass(frozen=True, slots=True)
class Exhibit:
    exhibit_id: str
    description: str
    category: str
    state: str
    source_refs: tuple[str, ...]
    scene_refs: tuple[str, ...]
    case_refs: tuple[str, ...]
    current_custodian_ref: str | None
    current_location_ref: str | None
    package_ref: str | None
    seal_ref: str | None
    conditions: tuple[ConditionRecord, ...]
    custody: tuple[CustodyEvent, ...]
    forensic_refs: tuple[str, ...]
    unresolved_gaps: tuple[str, ...]
    recovery_contexts: tuple[RecoveryContext, ...] = ()
    digital_acquisitions: tuple[DigitalAcquisition, ...] = ()
    access_log: tuple[ExhibitAccess, ...] = ()
    packaging_history: tuple[PackagingRecord, ...] = ()
    forensic_links: tuple[ForensicLink, ...] = ()
    disclosures: tuple[DisclosureRecord, ...] = ()
    court_productions: tuple[CourtProductionRecord, ...] = ()
    retention: RetentionRecord | None = None
    retention_history: tuple[RetentionRecord, ...] = ()
    exceptions: tuple[EvidenceException, ...] = ()
    corrections: tuple[ExhibitCorrection, ...] = ()


def register_exhibit(*, exhibit_id: str, description: str, category: str,
                     source_refs: tuple[str, ...], actor_ref: str, tick: int,
                     event_id: str, scene_refs: tuple[str, ...] = (),
                     case_refs: tuple[str, ...] = (), provisional: bool = False,
                     unresolved_gaps: tuple[str, ...] = ()) -> Exhibit:
    actor = _actor(actor_ref)
    tick = _tick(tick)
    eid = _required(exhibit_id, "exhibit_id")
    sources = tuple(_required(x, "source_ref") for x in source_refs)
    if not sources:
        raise EvidenceError("at least one source reference or explicit source-gap reference is required")
    scenes = tuple(_required(x, "scene_ref") for x in scene_refs)
    cases = tuple(_required(x, "case_ref") for x in case_refs)
    gaps = tuple(_required(x, "unresolved_gap") for x in unresolved_gaps)
    if len(set(sources)) != len(sources) or len(set(scenes)) != len(scenes):
        raise EvidenceError("source and scene references must be unique")
    if provisional and not gaps:
        raise EvidenceError("provisional registration must explain its unresolved gap")
    event = CustodyEvent(event_id=_required(event_id, "event_id"),
        kind="RECEIVED", actor_ref=actor, tick=tick, from_ref=None,
        to_ref=None, purpose="Initial exhibit registration",
        condition="Not assessed" if provisional else "As described at registration",
        acknowledgement="RECORDED")
    return Exhibit(eid, _required(description, "description"),
        _required(category, "category"), "PROVISIONAL" if provisional else "REGISTERED",
        sources, scenes, cases, None, None, None, None, (), (event,), (), gaps)



def source_version_for_ref(source_ref: str, *,
                           exhibit_lookup: Callable[[str], Exhibit | None]) -> str | None:
    """Return a deterministic content version for a BP23 exhibit reference.

    BP23 remains the sole owner of exhibit records. The lookup is supplied by
    the owning repository; this adapter neither copies nor persists exhibits.
    """
    ref = _required(source_ref, "source_ref")
    prefix = "BP23:EXHIBIT-"
    if not ref.startswith(prefix):
        return None
    # The suffix after the typed reference prefix is the exact BP23 owner ID.
    exhibit_id = ref[len(prefix):]
    if not exhibit_id.strip():
        return None
    exhibit = exhibit_lookup(exhibit_id)
    if exhibit is None or exhibit.exhibit_id != exhibit_id:
        return None
    payload = json.dumps(asdict(exhibit), sort_keys=True,
                         separators=(",", ":"), ensure_ascii=False)
    digest = hashlib.sha256(payload.encode("utf-8")).hexdigest()
    return f"BP23-SHA256:{digest}"


def make_source_version_reader(
    exhibit_lookup: Callable[[str], Exhibit | None],
) -> Callable[[str], str | None]:
    """Adapt the BP23 exhibit owner lookup to BP16's source-version reader."""
    if not callable(exhibit_lookup):
        raise EvidenceError("exhibit_lookup must be callable")
    return lambda source_ref: source_version_for_ref(
        source_ref, exhibit_lookup=exhibit_lookup)


def _append(exhibit: Exhibit, *, event_id: str, kind: str, actor_ref: str,
            tick: int, from_ref: str | None, to_ref: str | None,
            purpose: str, condition: str = "UNCHANGED",
            acknowledgement: str = "RECORDED") -> tuple[CustodyEvent, ...]:
    if kind not in CUSTODY_KINDS:
        raise EvidenceError("unknown custody event")
    eid = _required(event_id, "event_id")
    tick = _tick(tick, exhibit.custody[-1].tick if exhibit.custody else 0)
    if any(e.event_id == eid for e in exhibit.custody):
        raise EvidenceError("custody event IDs must be unique")
    return exhibit.custody + (CustodyEvent(eid, kind, _actor(actor_ref), tick,
        _required(from_ref, "from_ref") if from_ref is not None else None,
        _required(to_ref, "to_ref") if to_ref is not None else None,
        _required(purpose, "purpose"), _required(condition, "condition"),
        _required(acknowledgement, "acknowledgement")),)


def accept_initial_custody(exhibit: Exhibit, *, custodian_ref: str,
                           location_ref: str, actor_ref: str, tick: int,
                           event_id: str, purpose: str = "Initial custody accepted") -> Exhibit:
    if exhibit.current_custodian_ref is not None:
        raise EvidenceError("initial custody already assigned")
    custodian, location = _required(custodian_ref, "custodian_ref"), _required(location_ref, "location_ref")
    events = _append(exhibit, event_id=event_id, kind="COLLECTED",
        actor_ref=actor_ref, tick=tick, from_ref=None, to_ref=custodian,
        purpose=purpose, acknowledgement="ACCEPTED")
    return replace(exhibit, current_custodian_ref=custodian,
                   current_location_ref=location, state="STORED", custody=events)


def dispatch_transfer(exhibit: Exhibit, *, transfer_id: str, from_ref: str,
                      to_ref: str, actor_ref: str, tick: int,
                      event_id: str, purpose: str) -> Exhibit:
    if exhibit.state in {"DISPOSED", "QUARANTINED"}:
        raise EvidenceError("exhibit cannot be transferred in its current state")
    if exhibit.current_custodian_ref != _required(from_ref, "from_ref"):
        raise EvidenceError("dispatching custodian is not the recorded custodian")
    dispatched = {e.purpose.split(":", 1)[0] for e in exhibit.custody
                  if e.kind == "TRANSFER_DISPATCHED" and e.acknowledgement == "PENDING"}
    resolved = {e.purpose.split(":", 1)[0] for e in exhibit.custody
                if e.kind in {"TRANSFER_ACCEPTED", "TRANSFER_REJECTED"}}
    if dispatched - resolved:
        raise EvidenceError("a transfer is already awaiting acknowledgement")
    events = _append(exhibit, event_id=event_id, kind="TRANSFER_DISPATCHED",
        actor_ref=actor_ref, tick=tick, from_ref=from_ref, to_ref=to_ref,
        purpose=f"{_required(transfer_id, 'transfer_id')}: {purpose}",
        acknowledgement="PENDING")
    return replace(exhibit, custody=events)


def resolve_transfer(exhibit: Exhibit, *, transfer_id: str, accepted: bool,
                     actor_ref: str, tick: int, event_id: str,
                     receiving_location_ref: str | None = None,
                     reason: str) -> Exhibit:
    pending = next((e for e in reversed(exhibit.custody)
                    if e.kind == "TRANSFER_DISPATCHED" and e.acknowledgement == "PENDING"), None)
    if pending is None or not pending.purpose.startswith(_required(transfer_id, "transfer_id") + ":"):
        raise EvidenceError("matching pending transfer not found")
    if accepted and not receiving_location_ref:
        raise EvidenceError("accepted transfer requires receiving location")
    kind = "TRANSFER_ACCEPTED" if accepted else "TRANSFER_REJECTED"
    events = _append(exhibit, event_id=event_id, kind=kind, actor_ref=actor_ref,
        tick=tick, from_ref=pending.from_ref, to_ref=pending.to_ref,
        purpose=f"{transfer_id}: {reason}",
        acknowledgement="ACCEPTED" if accepted else "REJECTED")
    if accepted:
        return replace(exhibit, current_custodian_ref=pending.to_ref,
                       current_location_ref=_required(receiving_location_ref, "receiving_location_ref"),
                       custody=events)
    return replace(exhibit, custody=events)


def record_condition(exhibit: Exhibit, *, condition_id: str, description: str,
                     assessor_ref: str, tick: int, event_id: str,
                     limitation: str, actor_ref: str) -> Exhibit:
    cid = _required(condition_id, "condition_id")
    if any(c.condition_id == cid for c in exhibit.conditions):
        raise EvidenceError("condition IDs must be unique")
    assessor = _required(assessor_ref, "assessor_ref")
    condition = ConditionRecord(cid, _required(description, "description"),
        assessor, _tick(tick), _required(limitation, "limitation"))
    events = _append(exhibit, event_id=event_id, kind="CONDITION_CHANGED",
        actor_ref=actor_ref, tick=tick, from_ref=None, to_ref=None,
        purpose="Condition assessment", condition=description)
    return replace(exhibit, conditions=exhibit.conditions + (condition,), custody=events)


def set_package_and_seal(exhibit: Exhibit, *, package_ref: str,
                         seal_ref: str, actor_ref: str, tick: int,
                         event_id: str, purpose: str) -> Exhibit:
    if exhibit.state == "DISPOSED":
        raise EvidenceError("disposed exhibit cannot be repackaged")
    package, seal = _required(package_ref, "package_ref"), _required(seal_ref, "seal_ref")
    if exhibit.seal_ref == seal or any(item.seal_ref == seal for item in exhibit.packaging_history):
        raise EvidenceError("seal identifiers cannot be reused")
    events = _append(exhibit, event_id=event_id, kind="ACCESSED",
        actor_ref=actor_ref, tick=tick, from_ref=None, to_ref=None,
        purpose=purpose, condition=f"Packaged:{package}; sealed:{seal}")
    packaging = PackagingRecord(
        event_id, "RESEALED" if exhibit.packaging_history else "APPLIED",
        package, seal, exhibit.seal_ref, _actor(actor_ref), _tick(tick),
        _required(purpose, "purpose"), "PACKAGED_AND_SEALED",
    )
    return replace(exhibit, package_ref=package, seal_ref=seal, custody=events,
                   packaging_history=exhibit.packaging_history + (packaging,))


def submit_for_forensics(exhibit: Exhibit, *, submission_ref: str,
                         lab_ref: str, authority_ref: str, actor_ref: str,
                         tick: int, event_id: str, purpose: str) -> Exhibit:
    if exhibit.state in {"DISPOSED", "QUARANTINED"}:
        raise EvidenceError("exhibit cannot be submitted in its current state")
    ref = _required(submission_ref, "submission_ref")
    if ref in exhibit.forensic_refs:
        raise EvidenceError("forensic submission reference already linked")
    events = _append(exhibit, event_id=event_id, kind="FORENSIC_SUBMITTED",
        actor_ref=actor_ref, tick=tick, from_ref=exhibit.current_custodian_ref,
        to_ref=_required(lab_ref, "lab_ref"), purpose=purpose,
        acknowledgement="PENDING")
    link = ForensicLink(
        ref, _required(lab_ref, "lab_ref"), _required(authority_ref, "authority_ref"),
        None, "PENDING", _actor(actor_ref), _tick(tick), None, None,
        _required(purpose, "purpose"), "Report and interpretation remain BP24-owned.",
    )
    return replace(exhibit, state="IN_FORENSICS",
                   forensic_refs=exhibit.forensic_refs + (ref,), custody=events,
                   forensic_links=exhibit.forensic_links + (link,))


def return_from_forensics(exhibit: Exhibit, *, lab_ref: str,
                          custodian_ref: str, location_ref: str,
                          report_ref: str, actor_ref: str, tick: int,
                          event_id: str, reason: str) -> Exhibit:
    submitted = next((e for e in reversed(exhibit.custody)
                      if e.kind == "FORENSIC_SUBMITTED" and e.acknowledgement == "PENDING"), None)
    if submitted is None or submitted.to_ref != lab_ref:
        raise EvidenceError("matching pending forensic submission not found")
    report = _required(report_ref, "BP24 report reference")
    events = _append(exhibit, event_id=event_id, kind="FORENSIC_RETURNED",
        actor_ref=actor_ref, tick=tick, from_ref=lab_ref,
        to_ref=_required(custodian_ref, "custodian_ref"), purpose=reason,
        acknowledgement="ACCEPTED")
    links = list(exhibit.forensic_links)
    pending = next((i for i in range(len(links)-1, -1, -1)
                    if links[i].lab_ref == lab_ref and links[i].status == "PENDING"), None)
    if pending is None:
        raise EvidenceError("matching BP24 submission link not found")
    links[pending] = replace(
        links[pending], report_ref=report, status="RETURNED",
        returned_by=_actor(actor_ref), returned_tick=_tick(tick),
    )
    return replace(exhibit, state="STORED",
        current_custodian_ref=_required(custodian_ref, "custodian_ref"),
        current_location_ref=_required(location_ref, "location_ref"),
        custody=events, forensic_links=tuple(links),
        forensic_refs=exhibit.forensic_refs + (report,))


def add_source_reference(exhibit: Exhibit, *, source_ref: str,
                         actor_ref: str, tick: int, event_id: str,
                         reason: str) -> Exhibit:
    ref = _required(source_ref, "source_ref")
    if ref in exhibit.source_refs:
        raise EvidenceError("source reference already linked")
    events = _append(exhibit, event_id=event_id, kind="ACCESSED",
        actor_ref=actor_ref, tick=tick, from_ref=None, to_ref=None, purpose=reason)
    return replace(exhibit, source_refs=exhibit.source_refs + (ref,), custody=events)


def record_recovery_context(
    exhibit: Exhibit, *, recovery_id: str, source_ref: str, scene_ref: str,
    location_ref: str, method: str, collector_ref: str, tick: int,
    condition: str, limitation: str, actor_ref: str,
    package_ref: str | None = None,
) -> Exhibit:
    if source_ref not in exhibit.source_refs or scene_ref not in exhibit.scene_refs:
        raise EvidenceError("recovery context must link an existing BP22 source and scene")
    if any(x.recovery_id == recovery_id for x in exhibit.recovery_contexts):
        raise EvidenceError("recovery context IDs must be unique")
    item = RecoveryContext(
        _required(recovery_id, "recovery_id"), _required(source_ref, "source_ref"),
        _required(scene_ref, "scene_ref"), _required(location_ref, "location_ref"),
        _required(method, "method"), _required(collector_ref, "collector_ref"),
        _tick(tick), _required(condition, "condition"),
        _required(package_ref, "package_ref") if package_ref else None,
        _required(limitation, "limitation"),
    )
    events = _append(exhibit, event_id=f"{recovery_id}:context", kind="COLLECTED",
        actor_ref=actor_ref, tick=tick, from_ref=scene_ref, to_ref=location_ref,
        purpose=f"Recovery method: {method}; collector: {collector_ref}",
        condition=condition, acknowledgement="RECORDED")
    return replace(exhibit, recovery_contexts=exhibit.recovery_contexts + (item,),
                   custody=events)


def record_digital_acquisition(
    exhibit: Exhibit, *, acquisition_id: str, source_ref: str,
    original_sha256: str, acquired_sha256: str, acquired_by: str,
    tick: int, format_ref: str, byte_length: int, limitation: str,
    actor_ref: str, derivative_of_ref: str | None = None,
    derivative_sha256: str | None = None,
) -> Exhibit:
    if source_ref not in exhibit.source_refs:
        raise EvidenceError("digital acquisition must link an exact existing source")
    if any(x.acquisition_id == acquisition_id for x in exhibit.digital_acquisitions):
        raise EvidenceError("digital acquisition IDs must be unique")
    for label, digest in (("original_sha256", original_sha256),
                          ("acquired_sha256", acquired_sha256)):
        if not isinstance(digest, str) or re.fullmatch(r"[0-9a-fA-F]{64}", digest) is None:
            raise EvidenceError(f"{label} must be a 64-character SHA-256 digest")
    if derivative_sha256 is not None and re.fullmatch(r"[0-9a-fA-F]{64}", derivative_sha256) is None:
        raise EvidenceError("derivative_sha256 must be a 64-character SHA-256 digest")
    if derivative_of_ref and not derivative_sha256:
        raise EvidenceError("a derivative reference requires its own hash")
    if not derivative_of_ref and derivative_sha256:
        raise EvidenceError("a derivative hash requires derivative_of_ref")
    if derivative_of_ref and derivative_of_ref not in exhibit.source_refs and not any(
        item.acquisition_id == derivative_of_ref for item in exhibit.digital_acquisitions
    ):
        raise EvidenceError("derivative must point to a recorded original source or acquisition")
    if type(byte_length) is not int or byte_length < 0:
        raise EvidenceError("byte_length must be a non-negative integer")
    item = DigitalAcquisition(
        _required(acquisition_id, "acquisition_id"), _required(source_ref, "source_ref"),
        original_sha256.lower(), acquired_sha256.lower(), "SHA-256",
        _required(derivative_of_ref, "derivative_of_ref") if derivative_of_ref else None,
        derivative_sha256.lower() if derivative_sha256 else None,
        _required(acquired_by, "acquired_by"), _tick(tick),
        _required(format_ref, "format_ref"), byte_length,
        _required(limitation, "limitation"),
        (
            "DERIVATIVE_HASH_RECORDED_CONTENT_NOT_STORED_OR_VERIFIED"
            if derivative_of_ref else
            "HASHES_MATCH_RECORDED_CONTENT_NOT_STORED_OR_VERIFIED"
            if original_sha256.lower() == acquired_sha256.lower() else
            "HASH_MISMATCH_REQUIRES_REVIEW"
        ),
    )
    events = _append(exhibit, event_id=f"{acquisition_id}:digital", kind="DIGITAL_ACQUIRED",
        actor_ref=actor_ref, tick=tick, from_ref=source_ref, to_ref=acquisition_id,
        purpose="Digital acquisition metadata recorded",
        condition="SHA-256 values recorded; no binary content retained or independently verified.")
    return replace(exhibit,
        digital_acquisitions=exhibit.digital_acquisitions + (item,), custody=events)


def record_exhibit_access(
    exhibit: Exhibit, *, access_id: str, action: str, authority_ref: str,
    purpose: str, condition_before: str, condition_after: str,
    limitation: str, actor_ref: str, tick: int,
) -> Exhibit:
    if action not in {"OPEN", "SAMPLE", "TEST", "VIEW", "RETURN"}:
        raise EvidenceError("unsupported exhibit access action")
    if exhibit.state in {"DISPOSED", "QUARANTINED"} and action != "VIEW":
        raise EvidenceError("exhibit access is blocked by its current state")
    if any(x.access_id == access_id for x in exhibit.access_log):
        raise EvidenceError("exhibit access IDs must be unique")
    item = ExhibitAccess(
        _required(access_id, "access_id"), action, _actor(actor_ref), _tick(tick),
        _required(authority_ref, "authority_ref"), _required(purpose, "purpose"),
        _required(condition_before, "condition_before"),
        _required(condition_after, "condition_after"),
        _required(limitation, "limitation"),
    )
    events = _append(exhibit, event_id=f"{access_id}:access", kind="ACCESS_RECORDED",
        actor_ref=actor_ref, tick=tick, from_ref=exhibit.current_custodian_ref,
        to_ref=exhibit.current_custodian_ref, purpose=f"{action}: {purpose}",
        condition=f"{condition_before} -> {condition_after}")
    packaging = exhibit.packaging_history
    seal_ref = exhibit.seal_ref
    if action == "OPEN" and seal_ref:
        packaging = packaging + (PackagingRecord(
            f"{access_id}:seal-opened", "OPENED", exhibit.package_ref or "package:unknown",
            None, seal_ref, _actor(actor_ref), _tick(tick), purpose,
            "Seal opened; original seal retained in packaging history.",
        ),)
        seal_ref = None
    return replace(exhibit, access_log=exhibit.access_log + (item,),
                   packaging_history=packaging, seal_ref=seal_ref, custody=events)


def record_disclosure(
    exhibit: Exhibit, *, disclosure_id: str, recipient_ref: str,
    authority_ref: str, fields: tuple[str, ...], tick: int,
    actor_ref: str, purpose: str, source_version_ref: str,
) -> Exhibit:
    if any(x.disclosure_id == disclosure_id for x in exhibit.disclosures):
        raise EvidenceError("disclosure IDs must be unique")
    selected = tuple(_required(x, "disclosure field") for x in fields)
    if not selected or len(set(selected)) != len(selected):
        raise EvidenceError("disclosure requires unique explicit fields")
    if any(field not in Exhibit.__dataclass_fields__ for field in selected):
        raise EvidenceError("disclosure requested an unknown exhibit field")
    item = DisclosureRecord(
        _required(disclosure_id, "disclosure_id"), _required(recipient_ref, "recipient_ref"),
        _required(authority_ref, "authority_ref"), selected, _tick(tick),
        _actor(actor_ref), _required(purpose, "purpose"),
        _required(source_version_ref, "source_version_ref"), "RECORDED",
    )
    events = _append(exhibit, event_id=f"{disclosure_id}:disclosed", kind="DISCLOSED",
        actor_ref=actor_ref, tick=tick, from_ref=None, to_ref=recipient_ref,
        purpose=purpose, condition="Field-limited disclosure receipt")
    return replace(exhibit, disclosures=exhibit.disclosures + (item,), custody=events)


def record_court_production(
    exhibit: Exhibit, *, production_id: str, court_ref: str,
    authority_ref: str, fields: tuple[str, ...], tick: int,
    actor_ref: str, purpose: str, source_version_ref: str,
) -> Exhibit:
    if any(x.production_id == production_id for x in exhibit.court_productions):
        raise EvidenceError("court production IDs must be unique")
    selected = tuple(_required(x, "production field") for x in fields)
    if not selected or len(set(selected)) != len(selected):
        raise EvidenceError("court production requires unique explicit fields")
    if any(field not in Exhibit.__dataclass_fields__ for field in selected):
        raise EvidenceError("court production requested an unknown exhibit field")
    item = CourtProductionRecord(
        _required(production_id, "production_id"), _required(court_ref, "court_ref"),
        _required(authority_ref, "authority_ref"), selected, _tick(tick),
        _actor(actor_ref), _required(purpose, "purpose"),
        _required(source_version_ref, "source_version_ref"), "RECORDED",
    )
    events = _append(exhibit, event_id=f"{production_id}:court-produced",
        kind="COURT_PRODUCED", actor_ref=actor_ref, tick=tick,
        from_ref=None, to_ref=court_ref, purpose=purpose,
        condition="Field-limited court production receipt")
    return replace(exhibit, court_productions=exhibit.court_productions + (item,),
                   custody=events)


def set_retention(
    exhibit: Exhibit, *, schedule_ref: str, review_tick: int,
    hold_refs: tuple[str, ...], authority_ref: str, decision_ref: str,
    actor_ref: str, tick: int, reason: str,
) -> Exhibit:
    if type(review_tick) is not int or review_tick < _tick(tick):
        raise EvidenceError("retention review tick cannot precede the decision")
    holds = tuple(_required(x, "hold_ref") for x in hold_refs)
    if len(holds) != len(set(holds)):
        raise EvidenceError("duplicate retention holds are not allowed")
    record = RetentionRecord(
        _required(schedule_ref, "schedule_ref"), review_tick, holds,
        _required(authority_ref, "authority_ref"), _required(decision_ref, "decision_ref"),
        _actor(actor_ref), _tick(tick), _required(reason, "reason"),
        "ON_HOLD" if holds else "REVIEW_PENDING",
    )
    events = _append(exhibit, event_id=f"{decision_ref}:retention", kind="RETENTION_SET",
        actor_ref=actor_ref, tick=tick, from_ref=None, to_ref=None,
        purpose=reason, condition=record.status)
    return replace(exhibit, retention=record,
                   retention_history=exhibit.retention_history + (record,),
                   custody=events)


def dispose_exhibit(
    exhibit: Exhibit, *, authority_ref: str, decision_ref: str,
    actor_ref: str, tick: int, event_id: str, reason: str,
) -> Exhibit:
    record = exhibit.retention
    if record is None:
        raise EvidenceError("a BP27/BP28 retention decision is required before disposal")
    if record.hold_refs:
        raise EvidenceError("active legal or disclosure holds block disposal")
    if _tick(tick) < record.review_tick:
        raise EvidenceError("retention review date has not been reached")
    if record.status not in {"REVIEW_PENDING", "DISPOSAL_APPROVED"}:
        raise EvidenceError("retention state does not permit disposal")
    if any(item.status == "OPEN" for item in exhibit.exceptions):
        raise EvidenceError("unresolved evidence exceptions block disposal")
    if any(item.status == "PENDING" for item in exhibit.forensic_links):
        raise EvidenceError("pending BP24 forensic submissions block disposal")
    if exhibit.state == "IN_FORENSICS":
        raise EvidenceError("an exhibit in forensic custody cannot be disposed")
    if _required(authority_ref, "authority_ref") != record.authority_ref:
        raise EvidenceError("disposal authority does not match the retention decision")
    if _required(decision_ref, "decision_ref") != record.decision_ref:
        raise EvidenceError("disposal decision does not match the retention decision")
    events = _append(exhibit, event_id=event_id, kind="DISPOSED",
        actor_ref=actor_ref, tick=tick, from_ref=exhibit.current_custodian_ref,
        to_ref=None, purpose=reason, condition="Disposition recorded; history retained.")
    disposed_record = replace(
        record, status="DISPOSED", actor_ref=_actor(actor_ref),
        tick=_tick(tick), reason=_required(reason, "reason"),
    )
    history = exhibit.retention_history + (disposed_record,)
    return replace(exhibit, state="DISPOSED", retention=disposed_record,
                   retention_history=history, custody=events)


def record_exception(
    exhibit: Exhibit, *, exception_id: str, kind: str, description: str,
    source_ref: str, actor_ref: str, tick: int, limitation: str,
) -> Exhibit:
    allowed = {"MISLABEL", "CONTAMINATION", "LOSS", "DAMAGE", "TAMPERING",
               "DUPLICATE", "DISPUTED_OWNERSHIP", "OTHER"}
    if kind not in allowed:
        raise EvidenceError("unsupported evidence exception kind")
    if any(x.exception_id == exception_id for x in exhibit.exceptions):
        raise EvidenceError("exception IDs must be unique")
    if source_ref not in exhibit.source_refs:
        raise EvidenceError("exception must link an existing source")
    item = EvidenceException(
        _required(exception_id, "exception_id"), kind,
        _required(description, "description"), _required(source_ref, "source_ref"),
        _actor(actor_ref), _tick(tick), _required(limitation, "limitation"),
        "OPEN", None, None, None, None,
    )
    events = _append(exhibit, event_id=f"{exception_id}:exception",
        kind="EXCEPTION_RECORDED", actor_ref=actor_ref, tick=tick,
        from_ref=exhibit.current_custodian_ref, to_ref=exhibit.current_custodian_ref,
        purpose=f"{kind}: {description}", condition=limitation)
    return replace(exhibit, exceptions=exhibit.exceptions + (item,), custody=events)


def resolve_exception(
    exhibit: Exhibit, *, exception_id: str, resolution_ref: str,
    actor_ref: str, tick: int, reason: str, event_id: str,
) -> Exhibit:
    items = list(exhibit.exceptions)
    index = next((i for i in range(len(items)-1, -1, -1)
                  if items[i].exception_id == exception_id and items[i].status == "OPEN"), None)
    if index is None:
        raise EvidenceError("open evidence exception not found")
    items[index] = replace(
        items[index], status="RESOLVED",
        resolution_ref=_required(resolution_ref, "resolution_ref"),
        resolved_by=_actor(actor_ref), resolved_tick=_tick(tick),
        resolution=_required(reason, "resolution"),
    )
    events = _append(exhibit, event_id=event_id, kind="EXCEPTION_RESOLVED",
        actor_ref=actor_ref, tick=tick, from_ref=None, to_ref=None,
        purpose=reason, condition=f"Resolved:{exception_id}")
    return replace(exhibit, exceptions=tuple(items), custody=events)


def correct_exhibit(
    exhibit: Exhibit, *, correction_id: str, field_name: str,
    corrected_value: str, source_ref: str, actor_ref: str,
    tick: int, reason: str,
) -> Exhibit:
    if field_name not in {"description", "category"}:
        raise EvidenceError("only description and category use this correction action")
    if exhibit.state == "DISPOSED":
        raise EvidenceError("disposed exhibits are immutable")
    if any(x.correction_id == correction_id for x in exhibit.corrections):
        raise EvidenceError("correction IDs must be unique")
    if source_ref not in exhibit.source_refs:
        raise EvidenceError("correction must link an existing source")
    previous = getattr(exhibit, field_name)
    value = _required(corrected_value, "corrected_value")
    if previous == value:
        raise EvidenceError("correction must change the recorded value")
    correction = ExhibitCorrection(
        _required(correction_id, "correction_id"), field_name, previous, value,
        _required(reason, "reason"), _required(source_ref, "source_ref"),
        _actor(actor_ref), _tick(tick),
    )
    events = _append(exhibit, event_id=f"{correction_id}:corrected",
        kind="CORRECTED", actor_ref=actor_ref, tick=tick,
        from_ref=None, to_ref=None, purpose=reason,
        condition=f"{field_name} corrected; prior value retained in correction history.")
    return replace(exhibit, **{field_name: value},
                   corrections=exhibit.corrections + (correction,), custody=events)


def quarantine_exhibit(exhibit: Exhibit, *, actor_ref: str, tick: int,
                       event_id: str, reason: str) -> Exhibit:
    if exhibit.state == "DISPOSED":
        raise EvidenceError("disposed exhibit cannot be quarantined")
    events = _append(exhibit, event_id=event_id, kind="QUARANTINED",
        actor_ref=actor_ref, tick=tick, from_ref=exhibit.current_custodian_ref,
        to_ref=exhibit.current_custodian_ref, purpose=reason)
    return replace(exhibit, state="QUARANTINED", custody=events)


class BP23AccessError(PermissionError):
    """Evidence disclosure was denied or could not be safely represented."""


def prepare_exhibit_output(policy, *, actor_ref: str, exhibit: Exhibit,
                           action: str, purpose: str,
                           fields: tuple[str, ...]) -> dict:
    """BP42-gated evidence projection for authorised read/export adapters.

    The domain record remains unchanged. Record and source permissions are
    checked before field projection; every returned field needs its own grant.
    Export is a separate action from ordinary read.
    """
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor, GameActorKind,
    )

    if not isinstance(policy, GameAccessPolicy):
        raise BP23AccessError("an authoritative BP42 policy is required")
    if not isinstance(exhibit, Exhibit):
        raise BP23AccessError("a canonical exhibit record is required")
    if action not in {"read", "export"}:
        raise BP23AccessError("unsupported evidence output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP23AccessError("a declared evidence access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP23AccessError("an explicit unique field projection is required")
    if actor_ref == "player":
        actor = GameActor("player:primary", GameActorKind.PLAYER)
    elif isinstance(actor_ref, str) and actor_ref.startswith("npc-director:"):
        actor = GameActor(actor_ref, GameActorKind.NPC_DIRECTOR)
    else:
        raise BP23AccessError("actor must be the player or NPC Director")
    try:
        policy.require(actor, action=action,
                       resource=f"exhibit:{exhibit.exhibit_id}", purpose=purpose)
        linked_refs = tuple(dict.fromkeys(
            tuple(exhibit.source_refs) + tuple(exhibit.scene_refs)
            + tuple(exhibit.case_refs) + tuple(exhibit.forensic_refs)
            + tuple(item.report_ref for item in exhibit.forensic_links if item.report_ref)
            + tuple(item.source_ref for item in exhibit.recovery_contexts)
            + tuple(item.source_ref for item in exhibit.digital_acquisitions)
            + tuple(item.source_ref for item in exhibit.exceptions)
            + tuple(item.source_ref for item in exhibit.corrections)
            + tuple(item.schedule_ref for item in exhibit.retention_history)
        ))
        if linked_refs:
            policy.require_sources(
                actor, linked_refs, action="read", purpose=f"{purpose}:source",
            )
        linked_records = []
        for kind, reference in (
            ("custodian", exhibit.current_custodian_ref),
            ("location", exhibit.current_location_ref),
            ("package", exhibit.package_ref),
            ("seal", exhibit.seal_ref),
        ):
            if reference:
                linked_records.append((kind, reference))
        linked_records.extend(("authority", item.authority_ref) for item in exhibit.access_log)
        linked_records.extend(("location", item.location_ref) for item in exhibit.recovery_contexts)
        linked_records.extend(("person", item.collector_ref) for item in exhibit.recovery_contexts)
        linked_records.extend(("lab", item.lab_ref) for item in exhibit.forensic_links)
        linked_records.extend(("forensic", item.report_ref) for item in exhibit.forensic_links if item.report_ref)
        linked_records.extend(("package", item.package_ref) for item in exhibit.packaging_history)
        linked_records.extend(("seal", item.seal_ref) for item in exhibit.packaging_history if item.seal_ref)
        linked_records.extend(("recipient", item.recipient_ref) for item in exhibit.disclosures)
        linked_records.extend(("authority", item.authority_ref) for item in exhibit.disclosures)
        linked_records.extend(("court", item.court_ref) for item in exhibit.court_productions)
        linked_records.extend(("authority", item.authority_ref) for item in exhibit.court_productions)
        linked_records.extend(
            ("hold", hold_ref) for item in exhibit.retention_history for hold_ref in item.hold_refs
        )
        linked_records.extend(("authority", item.authority_ref) for item in exhibit.retention_history)
        for kind, reference in linked_records:
            policy.require(
                actor, action="read", resource=f"{kind}:{reference}",
                purpose="bp23_evidence:linked_record",
            )
        record = asdict(exhibit)
        if any(name not in record for name in fields):
            raise BP23AccessError("requested evidence field is not part of the exhibit")
        return policy.filter_fields(
            actor, {name: record[name] for name in fields},
            action="read_field", resource=f"exhibit:{exhibit.exhibit_id}",
            purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP23AccessError("BP42 denied evidence disclosure") from exc
