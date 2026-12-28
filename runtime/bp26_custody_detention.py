"""BP26 compact custody and detention records for fictional Saltwater.

BP25 owns arrest decisions/execution; BP26 owns detention after handover.
BP23 alone owns exhibit custody. All people are game NPCs or the player.
No real-world identity checks, media, persistence, or Neon writes.
"""
from __future__ import annotations
from dataclasses import dataclass, field, replace

STATES = frozenset({"AWAITING_HANDOVER", "HELD", "TRANSFER_PENDING", "RELEASED", "TRANSFERRED"})
CHECK_STATES = frozenset({"DUE", "COMPLETED", "DECLINED"})


class CustodyError(ValueError):
    """Invalid fictional custody action."""


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise CustodyError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


@dataclass(frozen=True, slots=True)
class CustodyEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class WelfareCheck:
    check_id: str
    status: str
    tick: int
    note: str
    recorded_by: str


@dataclass(frozen=True, slots=True)
class CustodyRecord:
    custody_id: str
    case_ref: str
    arrest_ref: str
    person_ref: str
    facility_ref: str
    cell_ref: str
    receiving_npc_ref: str
    status: str
    received_tick: int | None
    checks: tuple[WelfareCheck, ...]
    contact_refs: tuple[str, ...]
    events: tuple[CustodyEvent, ...]
    control_records: tuple[dict, ...] = field(default_factory=tuple)
    external_destination_ref: str | None = None


def _append(record: CustodyRecord, *, event_id: str, kind: str,
            actor_ref: str, tick: int, reason: str) -> tuple[CustodyEvent, ...]:
    eid = _req(event_id, "event_id")
    minimum = record.events[-1].tick if record.events else 0
    if type(tick) is not int or tick < minimum:
        raise CustodyError("tick must be a non-negative monotonic integer")
    if any(e.event_id == eid for e in record.events):
        raise CustodyError("event IDs must be unique")
    return record.events + (CustodyEvent(eid, kind, _actor(actor_ref), tick,
                                         _req(reason, "reason")),)


def receive_handover(*, custody_id: str, case_ref: str, arrest_ref: str,
                     person_ref: str, facility_ref: str, cell_ref: str,
                     receiving_npc_ref: str, arrest_status: str,
                     actor_ref: str, tick: int, event_id: str) -> CustodyRecord:
    """Create a detention record only from a completed BP25 arrest handover."""
    if arrest_status != "COMPLETED":
        raise CustodyError("custody intake requires a completed BP25 arrest")
    npc = _req(receiving_npc_ref, "receiving_npc_ref")
    if not npc.startswith("npc-director:") or not npc[13:].strip():
        raise CustodyError("receiving custodian must be an NPC Director-controlled NPC")
    record = CustodyRecord(
        _req(custody_id, "custody_id"), _req(case_ref, "case_ref"),
        _req(arrest_ref, "arrest_ref"), _req(person_ref, "person_ref"),
        _req(facility_ref, "facility_ref"), _req(cell_ref, "cell_ref"),
        npc, "HELD", tick, (), (), (),
    )
    events = _append(record, event_id=event_id, kind="CUSTODY_RECEIVED",
                     actor_ref=actor_ref, tick=tick,
                     reason="Completed arrest formally handed into detention")
    return replace(record, events=events)


def record_welfare_check(record: CustodyRecord, *, check_id: str,
                         status: str, actor_ref: str, tick: int,
                         event_id: str, note: str) -> CustodyRecord:
    if record.status != "HELD":
        raise CustodyError("welfare checks can only be recorded while held")
    if status not in CHECK_STATES - {"DUE"}:
        raise CustodyError("check status must be COMPLETED or DECLINED")
    cid = _req(check_id, "check_id")
    if any(c.check_id == cid for c in record.checks):
        raise CustodyError("check IDs must be unique")
    actor = _actor(actor_ref)
    events = _append(record, event_id=event_id, kind="WELFARE_CHECK_" + status,
                     actor_ref=actor, tick=tick, reason=note)
    check = WelfareCheck(cid, status, tick, _req(note, "note"), actor)
    return replace(record, checks=record.checks + (check,), events=events)


def record_contact(record: CustodyRecord, *, contact_ref: str,
                   actor_ref: str, tick: int, event_id: str,
                   outcome: str) -> CustodyRecord:
    if record.status != "HELD":
        raise CustodyError("contacts can only be logged while held")
    ref = _req(contact_ref, "contact_ref")
    if ref in record.contact_refs:
        raise CustodyError("contact reference already recorded")
    events = _append(record, event_id=event_id, kind="CONTACT_" + _req(outcome, "outcome").upper(),
                     actor_ref=actor_ref, tick=tick, reason=f"Contact ref: {ref}")
    return replace(record, contact_refs=record.contact_refs + (ref,), events=events)


def release_person(record: CustodyRecord, *, authority_ref: str,
                   actor_ref: str, tick: int, event_id: str,
                   reason: str) -> CustodyRecord:
    if record.status != "HELD":
        raise CustodyError("only a held person can be released")
    _req(authority_ref, "authority_ref")
    events = _append(record, event_id=event_id, kind="RELEASE_AUTHORISED",
                     actor_ref=actor_ref, tick=tick,
                     reason=f"{reason}; authority: {authority_ref}")
    return replace(record, status="RELEASED", events=events)


def begin_transfer(record: CustodyRecord, *, destination_ref: str,
                   authority_ref: str, actor_ref: str, tick: int,
                   event_id: str, reason: str) -> CustodyRecord:
    if record.status != "HELD":
        raise CustodyError("only a held person can enter transfer")
    destination = _req(destination_ref, "destination_ref")
    authority = _req(authority_ref, "authority_ref")
    events = _append(record, event_id=event_id, kind="TRANSFER_DISPATCHED",
                     actor_ref=actor_ref, tick=tick,
                     reason=f"{reason}; destination: {destination}; authority: {authority}")
    return replace(record, status="TRANSFER_PENDING", events=events)


def resolve_transfer(record: CustodyRecord, *, accepted: bool,
                     receiving_facility_ref: str | None, receiving_cell_ref: str | None,
                     authority_ref: str, actor_ref: str, tick: int,
                     event_id: str, reason: str) -> CustodyRecord:
    if record.status != "TRANSFER_PENDING":
        raise CustodyError("no transfer is awaiting acknowledgement")
    authority = _req(authority_ref, "authority_ref")
    if accepted:
        facility = _req(receiving_facility_ref, "receiving_facility_ref")
        cell = _req(receiving_cell_ref, "receiving_cell_ref")
        status, kind = "TRANSFERRED", "TRANSFER_ACCEPTED"
    else:
        facility, cell = record.facility_ref, record.cell_ref
        status, kind = "HELD", "TRANSFER_REJECTED"
    events = _append(record, event_id=event_id, kind=kind, actor_ref=actor_ref,
                     tick=tick, reason=f"{reason}; authority: {authority}")
    return replace(record, status=status, facility_ref=facility,
                   cell_ref=cell, events=events)



class BP26AccessError(PermissionError):
    """Custody and detention information disclosure was denied."""


def prepare_custody_output(policy, *, actor, record: CustodyRecord,
                           action: str, purpose: str,
                           fields: tuple[str, ...]) -> dict:
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, prepare_authorized_projection,
    )
    if not isinstance(record, CustodyRecord):
        raise BP26AccessError("a canonical BP26 custody record is required")
    sources = tuple(dict.fromkeys(
        (record.case_ref, record.arrest_ref, record.person_ref,
         record.facility_ref, record.cell_ref, record.receiving_npc_ref)
        + tuple(record.contact_refs)
    ))
    try:
        return prepare_authorized_projection(
            policy, actor, action=action, resource=f"custody:{record.custody_id}",
            purpose=purpose, source_refs=sources, payload=asdict(record),
            fields=fields, field_action="custody.read_field",
        )
    except GameAccessError as exc:
        raise BP26AccessError("BP42 denied custody disclosure") from exc


def record_control(record: CustodyRecord, *, control_kind: str, payload: dict,
                   actor_ref: str, tick: int, event_id: str) -> CustodyRecord:
    """Append a validated BP26 control snapshot to the canonical custody episode."""
    kind = control_kind.upper() if isinstance(control_kind, str) else ""
    if kind == "ATTENDANCE_RETURN":
        if record.status != "IN_ATTENDANCE":
            raise CustodyError("attendance return requires an active hospital or court attendance")
    elif record.status not in {"HELD", "TRANSFER_PENDING"}:
        raise CustodyError("custody controls can only be updated for an active episode")
    from runtime.bp26_custody_controls import CustodyControlError, validate_control_record
    values = dict(payload) if isinstance(payload, dict) else payload
    if isinstance(control_kind, str) and control_kind.upper() == "SAFEGUARDING_REVIEW":
        if not isinstance(values, dict):
            raise CustodyError("safeguarding review payload must be a JSON object")
        supplied_tick = values.get("reviewed_tick", tick)
        if supplied_tick != tick:
            raise CustodyError("safeguarding review tick must come from the canonical runtime")
        values["reviewed_tick"] = tick
        if values.get("actor_ref") != actor_ref:
            raise CustodyError("safeguarding review actor must match the attributed control actor")
        safeguarding = next(
            (item for item in reversed(record.control_records)
             if item.get("kind") == "SAFEGUARDING"
             and item.get("reference") == values.get("event_ref")),
            None,
        )
        if safeguarding is None:
            raise CustodyError("safeguarding review must reference an existing safeguarding event")
        if tick < safeguarding["value"]["tick"]:
            raise CustodyError("safeguarding review cannot precede the safeguarding event")
        prior_reviews = [
            item for item in record.control_records
            if item.get("kind") == "SAFEGUARDING_REVIEW"
            and item.get("value", {}).get("event_ref") == values.get("event_ref")
        ]
        if prior_reviews:
            latest = prior_reviews[-1]["value"]
            if latest.get("decision") == "CLOSE":
                raise CustodyError("a closed safeguarding event cannot receive further reviews")
            if tick <= latest.get("reviewed_tick", -1):
                raise CustodyError("safeguarding review ticks must advance monotonically")
    if isinstance(control_kind, str) and control_kind.upper() in {"CUSTODY_INCIDENT", "HEALTHCARE", "SAFEGUARDING", "BOOKING_CORRECTION", "SHIFT_HANDOVER", "SHIFT_HANDOVER_ACK", "PROPERTY", "MOVEMENT", "VISIT", "BP12_INCIDENT_LINK", "BP12_INCIDENT_ACK", "BP12_INCIDENT_OUTCOME", "ATTENDANCE", "ATTENDANCE_RETURN"}:
        if not isinstance(values, dict):
            raise CustodyError("custody control payload must be a JSON object")
        kind = control_kind.upper()
        if kind == "PROPERTY":
            supplied_tick = values.get("received_tick", tick)
            if supplied_tick != tick:
                raise CustodyError("custody property receipt tick must be runtime-attributed")
            values["received_tick"] = tick
        else:
            supplied_tick = values.get("tick", tick)
            actor_field = "outgoing_actor_ref" if kind == "SHIFT_HANDOVER" else (
                "incoming_actor_ref" if kind == "SHIFT_HANDOVER_ACK" else "actor_ref"
            )
            if supplied_tick != tick or values.get(actor_field) != actor_ref:
                raise CustodyError("custody event tick and actor must be runtime-attributed")
            values["tick"] = tick
    if isinstance(control_kind, str) and control_kind.upper() == "SAFEGUARDING_ESCALATION":
        if not isinstance(values, dict):
            raise CustodyError("safeguarding escalation payload must be a JSON object")
        if values.get("escalated_tick") != tick or values.get("actor_ref") != actor_ref:
            raise CustodyError("safeguarding escalation tick and actor must be runtime-attributed")
        safeguarding = next(
            (item for item in reversed(record.control_records)
             if item.get("kind") == "SAFEGUARDING"
             and item.get("reference") == values.get("event_ref")),
            None,
        )
        if safeguarding is None:
            raise CustodyError("safeguarding escalation must reference an existing event")
        reviews = [
            item for item in record.control_records
            if item.get("kind") == "SAFEGUARDING_REVIEW"
            and item.get("value", {}).get("event_ref") == values.get("event_ref")
        ]
        if reviews and reviews[-1]["value"].get("decision") == "CLOSE":
            raise CustodyError("a closed safeguarding event cannot be escalated")
        due_tick = (
            reviews[-1]["value"].get("next_review_due_tick")
            if reviews else safeguarding["value"].get("review_due_tick")
        )
        if due_tick is None or values.get("due_tick") != due_tick or tick < due_tick:
            raise CustodyError("safeguarding escalation requires the current overdue review deadline")
    if isinstance(control_kind, str) and control_kind.upper() == "ACCESS":
        status = values.get("status")
        if status not in {"REQUESTED", "APPROVED", "ACTIVE", "RESTRICTED", "DENIED", "REVOKED", "EXPIRED"}:
            raise CustodyError("unsupported custody access arrangement status")
        if status == "RESTRICTED" and not values.get("restriction_ref"):
            raise CustodyError("a restricted access arrangement requires a restriction reference")
        if status != "RESTRICTED" and values.get("restriction_ref") is not None:
            raise CustodyError("only a restricted access arrangement may carry a restriction reference")
    if isinstance(control_kind, str) and control_kind.upper() == "VISIT":
        arrangement = next((
            item for item in reversed(record.control_records)
            if item.get("kind") == "ACCESS"
            and item.get("reference") == values.get("arrangement_ref")
        ), None)
        if arrangement is None:
            raise CustodyError("visit requires an existing BP26 access arrangement")
        terms = arrangement["value"]
        if terms.get("status") not in {"APPROVED", "ACTIVE"} or terms.get("restriction_ref") is not None:
            raise CustodyError("visit is blocked by the current access arrangement status or restriction")
        if tick < terms["effective_from_tick"] or (
            terms.get("effective_until_tick") is not None
            and tick >= terms["effective_until_tick"]
        ):
            raise CustodyError("visit is outside the approved access arrangement period")
        if terms.get("recipient_ref") is not None and terms["recipient_ref"] != values.get("visitor_ref"):
            raise CustodyError("visitor does not match the approved access recipient")
    if isinstance(control_kind, str) and control_kind.upper() == "ATTENDANCE_RETURN":
        attendance = next((
            item for item in reversed(record.control_records)
            if item.get("kind") == "ATTENDANCE"
            and item.get("reference") == values.get("attendance_ref")
        ), None)
        if attendance is None:
            raise CustodyError("attendance return requires a matching acknowledged attendance record")
        if values.get("authority_ref") != attendance["value"].get("authority_ref"):
            raise CustodyError("attendance return must use the original custody authority")
    if isinstance(control_kind, str) and control_kind.upper() in {"BP12_INCIDENT_LINK", "BP12_INCIDENT_ACK", "BP12_INCIDENT_OUTCOME"}:
        event_ref = values.get("event_ref")
        source_control = next((
            item for item in reversed(record.control_records)
            if item.get("kind") in {"CUSTODY_INCIDENT", "HEALTHCARE"}
            and item.get("reference") == event_ref
        ), None)
        if source_control is None:
            raise CustodyError("BP12 link requires an existing BP26 incident or healthcare control")
        if control_kind.upper() == "BP12_INCIDENT_LINK":
            if values.get("source_kind") != source_control.get("kind"):
                raise CustodyError("BP12 incident link source kind does not match BP26 control")
        else:
            link = next((
                item for item in reversed(record.control_records)
                if item.get("kind") == "BP12_INCIDENT_LINK"
                and item.get("reference") == event_ref
            ), None)
            if link is None or link["value"].get("incident_id") != values.get("incident_id"):
                raise CustodyError("BP12 acknowledgement/outcome requires the matching durable incident link")
            if control_kind.upper() == "BP12_INCIDENT_OUTCOME":
                ack = next((
                    item for item in reversed(record.control_records)
                    if item.get("kind") == "BP12_INCIDENT_ACK"
                    and item.get("reference") == event_ref
                ), None)
                if ack is None or ack["value"].get("incident_id") != values.get("incident_id"):
                    raise CustodyError("BP12 outcome requires a matching dispatch acknowledgement")
    try:
        control = validate_control_record(control_kind, values)
    except CustodyControlError as exc:
        raise CustodyError(str(exc)) from exc
    if len(record.control_records) >= 128:
        raise CustodyError("custody control history has reached its safe record limit")
    previous = next((item for item in reversed(record.control_records)
                     if item.get("kind") == control["kind"]
                     and item.get("reference") == control["reference"]), None)
    if previous is not None:
        old, new = previous["value"], control["value"]
        kind = control["kind"]
        if kind == "HANDOVER":
            allowed = {"OFFERED": {"ARRIVED"}, "ARRIVED": {"ACCEPTED", "REJECTED", "REDIRECTED"}}
            if new["status"] not in allowed.get(old["status"], set()):
                raise CustodyError("handover control must progress OFFERED -> ARRIVED -> a final decision")
            for name in ("offer_ref", "arrest_ref", "offered_tick"):
                if old[name] != new[name]:
                    raise CustodyError("handover identity and offer chronology are immutable")
        elif kind == "BOOKING":
            if any(old[name] != new[name] for name in
                   ("booking_ref", "booking_officer_ref", "booked_tick", "source_ref", "original_belief")):
                raise CustodyError("booking identity correction must preserve its original source and belief")
            if len(new["corrections"]) <= len(old["corrections"]):
                raise CustodyError("booking update must append a correction record")
        elif kind == "AUTHORITY":
            if any(old[name] != new[name] for name in
                   ("authority_ref", "decision_maker_ref", "scope", "start_tick", "expiry_tick")):
                raise CustodyError("detention authority identity, scope and term are immutable")
            if new["status"] == "REVIEW_DUE":
                if (old["status"] != "ACTIVE" or tick < old["review_due_tick"]
                        or new["review_due_tick"] != old["review_due_tick"]):
                    raise CustodyError("detention review-due transition must occur at its canonical deadline")
            elif new["status"] == "EXPIRED":
                if (old["status"] not in {"ACTIVE", "REVIEW_DUE"}
                        or old["expiry_tick"] is None or tick < old["expiry_tick"]
                        or new["review_due_tick"] != old["review_due_tick"]):
                    raise CustodyError("detention expiry transition must occur at its canonical expiry tick")
            elif new["status"] == "ENDED":
                if new["review_due_tick"] < old["review_due_tick"]:
                    raise CustodyError("ended detention authority cannot move its review deadline backwards")
            elif new["review_due_tick"] <= old["review_due_tick"]:
                raise CustodyError("detention authority review must advance its review deadline")
        elif kind == "PLACEMENT":
            if old["facility_ref"] != new["facility_ref"] or old["cell_ref"] != new["cell_ref"]:
                raise CustodyError("placement snapshots cannot silently change facility or cell")
        elif kind == "ACCESS":
            immutable = (
                "arrangement_ref", "kind", "authority_ref",
                "effective_from_tick", "effective_until_tick", "recipient_ref",
            )
            if any(old[name] != new[name] for name in immutable):
                raise CustodyError("access arrangement identity, authority, recipient and period are immutable")
            allowed = {
                "REQUESTED": {"APPROVED", "DENIED", "REVOKED"},
                "APPROVED": {"ACTIVE", "RESTRICTED", "REVOKED", "EXPIRED"},
                "ACTIVE": {"RESTRICTED", "REVOKED", "EXPIRED"},
                "RESTRICTED": {"APPROVED", "ACTIVE", "REVOKED", "EXPIRED"},
            }
            if new["status"] not in allowed.get(old["status"], set()):
                raise CustodyError("access arrangement status transition is not permitted")
        elif kind == "VISIT":
            for name in ("visit_ref", "arrangement_ref", "visitor_ref", "outcome_ref"):
                if old[name] != new[name]:
                    raise CustodyError("visit identity, recipient and outcome reference are immutable")
            allowed = {
                "ARRIVED": {"COMPLETED", "DECLINED", "NO_SHOW"},
                "COMPLETED": set(), "DECLINED": set(), "NO_SHOW": set(),
            }
            if new["status"] not in allowed.get(old["status"], set()):
                raise CustodyError("visit outcome must progress ARRIVED to a final outcome")
        elif kind in {"ATTENDANCE", "ATTENDANCE_RETURN"}:
            immutable = (
                "attendance_ref", "attendance_kind", "source_ref", "destination_ref",
                "acknowledgement_ref", "receiving_actor_ref", "authority_ref",
            ) if kind == "ATTENDANCE" else (
                "attendance_ref", "return_cell_ref", "authority_ref", "outcome_ref",
            )
            if any(old[name] != new[name] for name in immutable):
                raise CustodyError("attendance transfer identity and receiving evidence are immutable")
        else:
            raise CustodyError(f"duplicate {kind.lower()} control reference")
    events = _append(record, event_id=event_id, kind=f"CONTROL_{control['kind']}",
                     actor_ref=actor_ref, tick=tick,
                     reason=f"{control['kind']} control {control['reference']} recorded")
    return replace(record, control_records=record.control_records + (control,), events=events)



def record_custody_movement(
    record: CustodyRecord,
    movement,
    *,
    authority,
    authority_register,
    cell_profile,
    placement_requirements: dict,
    actor_ref: str,
    tick: int,
    event_id: str,
) -> CustodyRecord:
    """Move a held person between cells only under active detention authority."""
    from dataclasses import asdict
    from runtime.bp26_custody_controls import (
        CustodyCellProfile, CustodyControlError, CustodyMovement,
        DetentionAuthority,
    )
    from runtime.bp26_justice_bridge import (
        BP26JusticeBridgeError, validate_detention_authority,
    )
    if not isinstance(record, CustodyRecord) or record.status != "HELD":
        raise CustodyError("only a held custody episode can be moved between cells")
    if not isinstance(movement, CustodyMovement):
        raise CustodyError("a structured BP26 custody movement is required")
    if not isinstance(authority, DetentionAuthority):
        raise CustodyError("an active BP30-backed detention authority is required")
    if not isinstance(cell_profile, CustodyCellProfile):
        raise CustodyError("an authoritative destination cell profile is required")
    if not isinstance(placement_requirements, dict):
        raise CustodyError("source-backed placement requirements are required")
    source_refs = placement_requirements.get("source_refs")
    verified_tick = placement_requirements.get("verified_tick")
    if (not isinstance(source_refs, (tuple, list)) or not source_refs
            or any(not isinstance(ref, str) or not ref.strip() for ref in source_refs)
            or verified_tick != tick):
        raise CustodyError("movement requires source-attributed BP03 placement requirements verified on the canonical tick")
    if movement.authority_ref != authority.authority_ref:
        raise CustodyError("movement authority does not match the active detention authority")
    if (movement.from_facility_ref, movement.from_cell_ref) != (
        record.facility_ref, record.cell_ref,
    ):
        raise CustodyError("movement source does not match the current custody placement")
    if movement.to_facility_ref != record.facility_ref:
        raise CustodyError("inter-facility movement must use the acknowledged transfer workflow")
    if movement.to_cell_ref == record.cell_ref:
        raise CustodyError("movement destination must be a different cell")
    if movement.tick != tick or movement.actor_ref != actor_ref:
        raise CustodyError("movement actor and tick must be attributed by the runtime")
    try:
        validate_detention_authority(
            record.custody_id, authority, authority_register, tick=tick,
        )
        required_accessibility = placement_requirements.get("required_accessibility", False)
        prohibited_groups = placement_requirements.get("prohibited_separation_groups", ())
        if (type(required_accessibility) is not bool
                or not isinstance(prohibited_groups, (tuple, list))
                or any(not isinstance(x, str) or not x.strip() for x in prohibited_groups)):
            raise CustodyError("BP03 placement requirements are invalid")
        cell_profile.validate_for_admission(
            facility_ref=movement.to_facility_ref,
            cell_ref=movement.to_cell_ref,
            tick=tick,
            required_accessibility=required_accessibility,
            prohibited_separation_groups=tuple(prohibited_groups),
        )
    except BP26JusticeBridgeError as exc:
        raise CustodyError("BP30 rejected the custody movement authority") from exc
    except CustodyControlError as exc:
        raise CustodyError(str(exc)) from exc
    payload = asdict(movement)
    updated = record_control(
        record, control_kind="MOVEMENT", payload=payload,
        actor_ref=actor_ref, tick=tick, event_id=event_id,
    )
    return replace(updated, facility_ref=movement.to_facility_ref,
                   cell_ref=movement.to_cell_ref)


def record_custody_attendance(
    record: CustodyRecord,
    attendance,
    *,
    authority,
    authority_register,
    actor_ref: str,
    tick: int,
    event_id: str,
) -> CustodyRecord:
    """Move a held person into a source-acknowledged hospital or court attendance."""
    from dataclasses import asdict
    from runtime.bp26_custody_controls import CustodyAttendance, DetentionAuthority
    from runtime.bp26_justice_bridge import BP26JusticeBridgeError, validate_detention_authority
    if not isinstance(record, CustodyRecord) or record.status != "HELD":
        raise CustodyError("only a held custody episode can enter attendance")
    if not isinstance(attendance, CustodyAttendance) or not isinstance(authority, DetentionAuthority):
        raise CustodyError("structured attendance and active detention authority are required")
    if attendance.authority_ref != authority.authority_ref:
        raise CustodyError("attendance does not reference the active detention authority")
    if attendance.actor_ref != actor_ref or attendance.tick != tick:
        raise CustodyError("attendance actor and tick must be attributed by the runtime")
    try:
        validate_detention_authority(record.custody_id, authority, authority_register, tick=tick)
    except BP26JusticeBridgeError as exc:
        raise CustodyError("BP30 rejected the attendance transfer authority") from exc
    updated = record_control(
        record, control_kind="ATTENDANCE", payload=asdict(attendance),
        actor_ref=actor_ref, tick=tick, event_id=event_id,
    )
    return replace(updated, status="IN_ATTENDANCE",
                   external_destination_ref=attendance.destination_ref)


def record_custody_attendance_return(
    record: CustodyRecord,
    attendance_return,
    *,
    authority,
    authority_register,
    cell_profile,
    placement_requirements: dict,
    actor_ref: str,
    tick: int,
    event_id: str,
) -> CustodyRecord:
    """Return a person from acknowledged attendance to an authoritative custody cell."""
    from dataclasses import asdict
    from runtime.bp26_custody_controls import (
        CustodyAttendanceReturn, CustodyCellProfile, DetentionAuthority,
        CustodyControlError,
    )
    from runtime.bp26_justice_bridge import BP26JusticeBridgeError, validate_detention_authority
    if not isinstance(record, CustodyRecord) or record.status != "IN_ATTENDANCE":
        raise CustodyError("only an active attendance can be returned to custody")
    if not isinstance(attendance_return, CustodyAttendanceReturn):
        raise CustodyError("a structured attendance return is required")
    if not isinstance(authority, DetentionAuthority) or not isinstance(cell_profile, CustodyCellProfile):
        raise CustodyError("active BP30 authority and authoritative return cell profile are required")
    if attendance_return.authority_ref != authority.authority_ref:
        raise CustodyError("attendance return authority does not match the active detention authority")
    if attendance_return.actor_ref != actor_ref or attendance_return.tick != tick:
        raise CustodyError("attendance return actor and tick must be attributed by the runtime")
    if not isinstance(placement_requirements, dict):
        raise CustodyError("source-backed return placement requirements are required")
    source_refs = placement_requirements.get("source_refs")
    verified_tick = placement_requirements.get("verified_tick")
    if (not isinstance(source_refs, (tuple, list)) or not source_refs
            or any(not isinstance(ref, str) or not ref.strip() for ref in source_refs)
            or verified_tick != tick):
        raise CustodyError("return placement requires BP03 source references verified on the canonical tick")
    if tuple(attendance_return.placement_source_refs) != tuple(source_refs):
        raise CustodyError("attendance return source references do not match BP03 placement evidence")
    try:
        validate_detention_authority(record.custody_id, authority, authority_register, tick=tick)
        cell_profile.validate_for_admission(
            facility_ref=record.facility_ref,
            cell_ref=attendance_return.return_cell_ref,
            tick=tick,
            required_accessibility=placement_requirements.get("required_accessibility", False),
            prohibited_separation_groups=tuple(placement_requirements.get("prohibited_separation_groups", ())),
        )
    except BP26JusticeBridgeError as exc:
        raise CustodyError("BP30 rejected the attendance return authority") from exc
    except CustodyControlError as exc:
        raise CustodyError(str(exc)) from exc
    updated = record_control(
        record, control_kind="ATTENDANCE_RETURN",
        payload=asdict(attendance_return),
        actor_ref=actor_ref, tick=tick, event_id=event_id,
    )
    return replace(
        updated, status="HELD", cell_ref=attendance_return.return_cell_ref,
        external_destination_ref=None,
    )


def record_access_visit(
    record: CustodyRecord,
    visit,
    *,
    actor_ref: str,
    tick: int,
    event_id: str,
) -> CustodyRecord:
    """Record an approved visit outcome without copying visitor or case data."""
    from dataclasses import asdict
    from runtime.bp26_custody_controls import AccessVisit
    if not isinstance(visit, AccessVisit):
        raise CustodyError("a structured BP26 access visit is required")
    if visit.tick != tick or visit.actor_ref != actor_ref:
        raise CustodyError("visit actor and tick must be attributed by the runtime")
    return record_control(
        record, control_kind="VISIT", payload=asdict(visit),
        actor_ref=actor_ref, tick=tick, event_id=event_id,
    )


def record_corrections_admission(
    record: CustodyRecord,
    execution,
    *,
    actor_ref: str,
    tick: int,
    event_id: str,
) -> CustodyRecord:
    """End BP26 detention only after the matching BP29 custodial admission is active."""
    from runtime.bp26_custody_controls import CorrectionsAdmission
    from runtime.bp29_corrections import SentenceExecution
    if not isinstance(record, CustodyRecord) or not isinstance(execution, SentenceExecution):
        raise CustodyError("canonical BP26 custody and BP29 sentence execution records are required")
    if record.status != "HELD":
        raise CustodyError("only a held BP26 custody episode can transfer to corrections")
    if execution.person_ref != record.person_ref:
        raise CustodyError("BP29 sentence execution belongs to a different person")
    if execution.sentence_type != "CUSTODIAL" or execution.status != "ACTIVE":
        raise CustodyError("BP29 custodial sentence must be active before BP26 transfer")
    if not execution.institution_ref or not execution.admission_ref or not execution.court_sentence_ref:
        raise CustodyError("BP29 admission, institution and court sentence references are required")
    if not any(event.kind == "CUSTODY_ADMISSION_ACCEPTED" for event in execution.events):
        raise CustodyError("BP29 receiving institution has not acknowledged admission")
    admission = CorrectionsAdmission(
        execution_ref=execution.execution_id,
        institution_ref=execution.institution_ref,
        admission_ref=execution.admission_ref,
        court_sentence_ref=execution.court_sentence_ref,
        accepted_tick=tick,
        actor_ref=actor_ref,
    )
    updated = record_control(
        record, control_kind="CORRECTIONS_ADMISSION",
        payload={
            "execution_ref": admission.execution_ref,
            "institution_ref": admission.institution_ref,
            "admission_ref": admission.admission_ref,
            "court_sentence_ref": admission.court_sentence_ref,
            "accepted_tick": admission.accepted_tick,
            "actor_ref": admission.actor_ref,
        },
        actor_ref=actor_ref, tick=tick, event_id=f"{event_id}:control",
    )
    events = _append(
        updated, event_id=f"{event_id}:transfer",
        kind="CORRECTIONS_ADMISSION_ACCEPTED", actor_ref=actor_ref,
        tick=tick,
        reason=(
            f"BP29 execution {execution.execution_id} admitted to "
            f"{execution.institution_ref}; admission {execution.admission_ref}; "
            f"court sentence {execution.court_sentence_ref}"
        ),
    )
    return replace(
        updated, status="TRANSFERRED",
        external_destination_ref=execution.institution_ref,
        events=events,
    )



def record_booking_identity_correction(
    record: CustodyRecord,
    *,
    booking_ref: str,
    correction_ref: str,
    corrected_person_ref: str,
    corrected_belief: str,
    authority_ref: str,
    reason_ref: str,
    actor_ref: str,
    tick: int,
    bp03_person_exists,
    bp30_authority_register,
    event_id: str,
) -> CustodyRecord:
    """Correct the current booking belief while preserving its original snapshot and correction history."""
    from dataclasses import asdict
    from runtime.bp26_custody_controls import BookingIdentity, CustodyControlError
    from runtime.bp30_governance import GovernanceError, require_governance_authority
    if not isinstance(record, CustodyRecord) or record.status not in {"HELD", "TRANSFER_PENDING"}:
        raise CustodyError("an active custody episode is required for booking correction")
    if not callable(bp03_person_exists) or not bp03_person_exists(record.person_ref):
        raise CustodyError("canonical BP03 person could not be verified")
    if corrected_person_ref != record.person_ref:
        raise CustodyError("booking correction cannot change the canonical BP25/BP03 person")
    if reason_ref != f"BP03:PERSON:{record.person_ref}":
        raise CustodyError("booking correction requires the exact BP03 canonical-person source reference")
    booking_entry = next((
        item for item in reversed(record.control_records)
        if item.get("kind") == "BOOKING" and item.get("reference") == booking_ref
    ), None)
    if booking_entry is None:
        raise CustodyError("booking identity correction must reference an existing booking snapshot")
    try:
        require_governance_authority(
            bp30_authority_register, authority_ref=authority_ref,
            holder_ref=actor_ref, action="custody_booking_identity_correction",
            scope_ref=f"custody:{record.custody_id}", tick=tick,
        )
        booking_values = dict(booking_entry["value"])
        booking_values["discrepancy_refs"] = tuple(booking_values.get("discrepancy_refs", ()))
        booking_values["corrections"] = tuple(
            tuple(item) for item in booking_values.get("corrections", ())
        )
        booking = BookingIdentity(**booking_values)
        corrected = booking.correct(
            correction_ref=correction_ref,
            corrected_belief=corrected_belief,
            tick=tick,
            reason=reason_ref,
        )
    except (PermissionError, GovernanceError, ValueError, CustodyControlError) as exc:
        raise CustodyError("BP30 authority or booking correction validation failed") from exc
    updated = record_control(
        record, control_kind="BOOKING", payload=asdict(corrected),
        actor_ref=actor_ref, tick=tick, event_id=f"{event_id}:booking",
    )
    return record_control(
        updated, control_kind="BOOKING_CORRECTION",
        payload={
            "correction_ref": correction_ref, "booking_ref": booking_ref,
            "corrected_person_ref": corrected_person_ref,
            "corrected_belief": corrected_belief,
            "authority_ref": authority_ref, "actor_ref": actor_ref,
            "reason_ref": reason_ref, "tick": tick,
        },
        actor_ref=actor_ref, tick=tick, event_id=f"{event_id}:correction",
    )



def record_custody_shift_handover(
    record: CustodyRecord,
    *,
    handover_ref: str,
    incoming_actor_ref: str,
    tick: int,
    event_id: str,
) -> CustodyRecord:
    from runtime.bp42_game_access import GameActor, GameActorKind
    from runtime.bp26_custody_controls import CustodyShiftHandover
    if not isinstance(record, CustodyRecord) or record.status not in {"HELD", "TRANSFER_PENDING"}:
        raise CustodyError("an active custody episode is required for shift handover")
    try:
        GameActor(record.receiving_npc_ref, GameActorKind.NPC_DIRECTOR)
        GameActor(incoming_actor_ref, GameActorKind.NPC_DIRECTOR)
    except Exception as exc:
        raise CustodyError("outgoing and incoming custody officers must be registered NPC Director actors") from exc
    if record.receiving_npc_ref == incoming_actor_ref:
        raise CustodyError("shift handover must appoint a different incoming custody officer")
    if any(
        item.get("kind") == "SHIFT_HANDOVER"
        and item.get("reference") == handover_ref
        for item in record.control_records
    ):
        raise CustodyError("custody shift handover references cannot be reused")
    safeguarding = [
        item["value"] for item in record.control_records
        if item.get("kind") == "SAFEGUARDING"
    ]
    reviews = [
        item["value"] for item in record.control_records
        if item.get("kind") == "SAFEGUARDING_REVIEW"
    ]
    latest_reviews = {}
    for review in reviews:
        latest_reviews[review["event_ref"]] = review
    pending_safeguarding = tuple(
        item["event_ref"] for item in safeguarding
        if latest_reviews.get(item["event_ref"], {}).get("decision") != "CLOSE"
    )
    pending_reviews = tuple(
        event_ref for event_ref, review in latest_reviews.items()
        if review.get("next_review_due_tick") is not None
        and review["next_review_due_tick"] <= tick
    )
    pending_transfers = (record.custody_id,) if record.status == "TRANSFER_PENDING" else ()
    pending_access = tuple(
        item["value"]["arrangement_ref"] for item in record.control_records
        if item.get("kind") == "ACCESS"
        and item.get("value", {}).get("status") in {"PENDING", "ACTIVE"}
    )
    handover = CustodyShiftHandover(
        handover_ref=handover_ref,
        outgoing_actor_ref=record.receiving_npc_ref,
        incoming_actor_ref=incoming_actor_ref,
        tick=tick,
        pending_safeguarding_refs=pending_safeguarding,
        pending_review_refs=pending_reviews,
        pending_transfer_refs=pending_transfers,
        pending_access_refs=pending_access,
    )
    return record_control(
        record, control_kind="SHIFT_HANDOVER",
        payload={
            "handover_ref": handover.handover_ref,
            "outgoing_actor_ref": handover.outgoing_actor_ref,
            "incoming_actor_ref": handover.incoming_actor_ref,
            "tick": handover.tick,
            "pending_safeguarding_refs": handover.pending_safeguarding_refs,
            "pending_review_refs": handover.pending_review_refs,
            "pending_transfer_refs": handover.pending_transfer_refs,
            "pending_access_refs": handover.pending_access_refs,
        },
        actor_ref=handover.outgoing_actor_ref, tick=tick, event_id=event_id,
    )


def acknowledge_custody_shift_handover(
    record: CustodyRecord,
    *,
    handover_ref: str,
    accepted: bool,
    exception_ref: str | None,
    tick: int,
    event_id: str,
) -> CustodyRecord:
    from runtime.bp26_custody_controls import CustodyShiftHandoverAck
    handover = next((
        item["value"] for item in record.control_records
        if item.get("kind") == "SHIFT_HANDOVER"
        and item.get("reference") == handover_ref
    ), None)
    if handover is None:
        raise CustodyError("custody shift handover offer was not found")
    if any(
        item.get("kind") == "SHIFT_HANDOVER_ACK"
        and item.get("reference") == handover_ref
        for item in record.control_records
    ):
        raise CustodyError("custody shift handover has already been acknowledged")
    if tick <= handover["tick"]:
        raise CustodyError("incoming custody officer must acknowledge after the handover offer")
    ack = CustodyShiftHandoverAck(
        handover_ref=handover_ref,
        incoming_actor_ref=handover["incoming_actor_ref"],
        tick=tick, accepted=accepted, exception_ref=exception_ref,
    )
    updated = record_control(
        record, control_kind="SHIFT_HANDOVER_ACK",
        payload={
            "handover_ref": ack.handover_ref,
            "incoming_actor_ref": ack.incoming_actor_ref,
            "tick": ack.tick, "accepted": ack.accepted,
            "exception_ref": ack.exception_ref,
        },
        actor_ref=ack.incoming_actor_ref, tick=tick, event_id=event_id,
    )
    if accepted:
        return replace(updated, receiving_npc_ref=ack.incoming_actor_ref)
    return updated
