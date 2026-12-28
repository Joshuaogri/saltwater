"""BP26 custody control records and transition guards.

This module holds BP26-owned lifecycle facts that must not be inferred from
an arrest, a facility reference, or a generic custody status. Cross-blueprint
lookups are injected ports; this module never creates BP03/BP25/BP37 records.
"""
from __future__ import annotations

from dataclasses import asdict, dataclass, replace
import json
from typing import Callable


class CustodyControlError(ValueError):
    """A custody control transition violates an explicit domain invariant."""


HANDOVER_STATES = frozenset({"OFFERED", "ARRIVED", "ACCEPTED", "REJECTED", "REDIRECTED"})
DETENTION_STATES = frozenset({"ACTIVE", "REVIEW_DUE", "SUSPENDED", "EXPIRED", "ENDED"})
IDENTITY_CONFIDENCE = frozenset({"UNASSESSED", "LOW", "MEDIUM", "HIGH", "DISPUTED"})
ACCESS_KINDS = frozenset({"VISIT", "LEGAL", "INTERPRETER", "SUPPORT"})
PROPERTY_KINDS = frozenset({"PERSONAL", "EXHIBIT_REFERENCE"})


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise CustodyControlError(f"{field} is required")
    return value.strip()


def _tick(value: int, field: str = "tick") -> int:
    if type(value) is not int or value < 0:
        raise CustodyControlError(f"{field} must be a non-negative canonical tick")
    return value


@dataclass(frozen=True, slots=True)
class HandoverDecision:
    offer_ref: str
    arrest_ref: str
    status: str
    offered_tick: int
    arrived_tick: int | None = None
    resolved_tick: int | None = None
    receiving_officer_ref: str | None = None
    reason: str = ""
    redirect_to_ref: str | None = None

    def __post_init__(self):
        _required(self.offer_ref, "offer_ref")
        _required(self.arrest_ref, "arrest_ref")
        _tick(self.offered_tick, "offered_tick")
        if self.status not in HANDOVER_STATES:
            raise CustodyControlError("unsupported handover state")
        if self.status in {"ARRIVED", "ACCEPTED", "REJECTED", "REDIRECTED"} and self.arrived_tick is None:
            raise CustodyControlError("arrival must be recorded before handover resolution")
        if self.status in {"ACCEPTED", "REJECTED", "REDIRECTED"} and self.resolved_tick is None:
            raise CustodyControlError("handover resolution tick is required")
        if self.status == "REDIRECTED" and not self.redirect_to_ref:
            raise CustodyControlError("redirection requires a destination reference")

    def arrive(self, tick: int) -> "HandoverDecision":
        if self.status != "OFFERED":
            raise CustodyControlError("only an offered handover can arrive")
        tick = _tick(tick)
        if tick < self.offered_tick:
            raise CustodyControlError("arrival cannot precede offer")
        return replace(self, status="ARRIVED", arrived_tick=tick)

    def resolve(self, *, outcome: str, tick: int, officer_ref: str,
                reason: str, redirect_to_ref: str | None = None) -> "HandoverDecision":
        if self.status != "ARRIVED":
            raise CustodyControlError("handover must arrive before it can be resolved")
        if outcome not in {"ACCEPTED", "REJECTED", "REDIRECTED"}:
            raise CustodyControlError("handover outcome must be ACCEPTED, REJECTED or REDIRECTED")
        tick = _tick(tick)
        if tick < (self.arrived_tick or 0):
            raise CustodyControlError("resolution cannot precede arrival")
        if outcome == "REDIRECTED":
            _required(redirect_to_ref or "", "redirect_to_ref")
        elif redirect_to_ref is not None:
            raise CustodyControlError("only a redirected handover may carry a redirect destination")
        return replace(self, status=outcome, resolved_tick=tick,
                       receiving_officer_ref=_required(officer_ref, "officer_ref"),
                       reason=_required(reason, "reason"), redirect_to_ref=redirect_to_ref)


@dataclass(frozen=True, slots=True)
class BookingIdentity:
    booking_ref: str
    booking_officer_ref: str
    booked_tick: int
    source_ref: str
    confidence: str
    original_belief: str
    current_belief: str
    discrepancy_refs: tuple[str, ...] = ()
    corrections: tuple[tuple[str, str, int], ...] = ()

    def __post_init__(self):
        for field in ("booking_ref", "booking_officer_ref", "source_ref",
                      "original_belief", "current_belief"):
            _required(getattr(self, field), field)
        _tick(self.booked_tick, "booked_tick")
        if self.confidence not in IDENTITY_CONFIDENCE:
            raise CustodyControlError("invalid identity confidence")
        if len(set(self.discrepancy_refs)) != len(self.discrepancy_refs):
            raise CustodyControlError("duplicate identity discrepancy references")

    def correct(self, *, correction_ref: str, corrected_belief: str,
                tick: int, reason: str) -> "BookingIdentity":
        correction_ref = _required(correction_ref, "correction_ref")
        corrected_belief = _required(corrected_belief, "corrected_belief")
        reason = _required(reason, "reason")
        tick = _tick(tick)
        if tick < self.booked_tick or any(x[0] == correction_ref for x in self.corrections):
            raise CustodyControlError("correction tick or identity is invalid")
        return replace(self, current_belief=corrected_belief,
                       corrections=self.corrections + ((correction_ref, reason, tick),))


@dataclass(frozen=True, slots=True)
class BookingIdentityCorrection:
    correction_ref: str
    booking_ref: str
    corrected_person_ref: str
    corrected_belief: str
    authority_ref: str
    actor_ref: str
    reason_ref: str
    tick: int

    def __post_init__(self):
        for field in ("correction_ref", "booking_ref", "corrected_person_ref",
                      "corrected_belief", "authority_ref", "actor_ref", "reason_ref"):
            _required(getattr(self, field), field)
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class DetentionAuthority:
    authority_ref: str
    decision_maker_ref: str
    scope: str
    conditions: tuple[str, ...]
    start_tick: int
    review_due_tick: int
    expiry_tick: int | None = None
    status: str = "ACTIVE"

    def __post_init__(self):
        for field in ("authority_ref", "decision_maker_ref", "scope"):
            _required(getattr(self, field), field)
        start, review = _tick(self.start_tick, "start_tick"), _tick(self.review_due_tick, "review_due_tick")
        if review <= start:
            raise CustodyControlError("review must be after detention start")
        if self.expiry_tick is not None and _tick(self.expiry_tick, "expiry_tick") <= start:
            raise CustodyControlError("expiry must be after detention start")
        if self.status not in DETENTION_STATES:
            raise CustodyControlError("invalid detention authority status")

    def review(self, *, tick: int, next_review_tick: int, decision_ref: str,
               continued: bool) -> "DetentionAuthority":
        tick, next_review_tick = _tick(tick), _tick(next_review_tick)
        _required(decision_ref, "decision_ref")
        if self.status not in {"ACTIVE", "REVIEW_DUE"} or tick < self.review_due_tick:
            raise CustodyControlError("detention review is not due or authority is inactive")
        if not continued:
            return replace(self, status="ENDED")
        if next_review_tick <= tick or (self.expiry_tick is not None and next_review_tick > self.expiry_tick):
            raise CustodyControlError("next review must be after decision and no later than expiry")
        return replace(self, review_due_tick=next_review_tick, status="ACTIVE")


@dataclass(frozen=True, slots=True)
class CustodyCellProfile:
    facility_ref: str
    cell_ref: str
    capacity: int
    occupied: int
    staffing_count: int
    accessible: bool
    separation_groups: tuple[str, ...]
    unavailable: bool
    source_ref: str
    verified_tick: int

    def __post_init__(self):
        for field in ("facility_ref", "cell_ref", "source_ref"):
            _required(getattr(self, field), field)
        for field in ("capacity", "occupied", "staffing_count"):
            value = getattr(self, field)
            if type(value) is not int or value < 0:
                raise CustodyControlError(f"{field} must be a non-negative integer")
        if self.capacity < 1 or self.occupied > self.capacity:
            raise CustodyControlError("cell capacity or occupancy is invalid")
        if type(self.accessible) is not bool or type(self.unavailable) is not bool:
            raise CustodyControlError("cell accessibility and availability must be explicit booleans")
        if len(set(self.separation_groups)) != len(self.separation_groups):
            raise CustodyControlError("duplicate cell separation groups")
        for group in self.separation_groups:
            _required(group, "separation_group")
        _tick(self.verified_tick, "verified_tick")

    def validate_for_admission(
        self, *, facility_ref: str, cell_ref: str, tick: int,
        required_accessibility: bool = False,
        prohibited_separation_groups: tuple[str, ...] = (),
    ) -> None:
        if self.facility_ref != facility_ref or self.cell_ref != cell_ref:
            raise CustodyControlError("authoritative cell profile does not match the requested facility/cell")
        if self.verified_tick > tick:
            raise CustodyControlError("cell profile cannot be from a future simulation tick")
        if self.unavailable or self.staffing_count < 1:
            raise CustodyControlError("cell is unavailable or has no assigned detention staffing")
        if self.occupied >= self.capacity:
            raise CustodyControlError("cell has no remaining capacity")
        if required_accessibility and not self.accessible:
            raise CustodyControlError("cell does not meet required accessibility")
        if set(self.separation_groups).intersection(prohibited_separation_groups):
            raise CustodyControlError("cell violates a configured separation restriction")


@dataclass(frozen=True, slots=True)
class Placement:
    facility_ref: str
    cell_ref: str
    capacity: int
    occupied: int
    staffed: bool
    accessible: bool
    separation_group: str
    unavailable: bool = False

    def validate(self, *, required_accessibility: bool = False,
                 prohibited_separation_groups: tuple[str, ...] = ()) -> None:
        _required(self.facility_ref, "facility_ref")
        _required(self.cell_ref, "cell_ref")
        if type(self.capacity) is not int or self.capacity < 1 or type(self.occupied) is not int or self.occupied < 0:
            raise CustodyControlError("placement capacity and occupancy must be valid integers")
        if self.unavailable or not self.staffed:
            raise CustodyControlError("placement is unavailable or not staffed")
        if self.occupied >= self.capacity:
            raise CustodyControlError("placement has no remaining capacity")
        if required_accessibility and not self.accessible:
            raise CustodyControlError("placement does not meet required accessibility")
        if self.separation_group in prohibited_separation_groups:
            raise CustodyControlError("placement violates a configured separation restriction")


@dataclass(frozen=True, slots=True)
class CustodyShiftHandover:
    handover_ref: str
    outgoing_actor_ref: str
    incoming_actor_ref: str
    tick: int
    pending_safeguarding_refs: tuple[str, ...] = ()
    pending_review_refs: tuple[str, ...] = ()
    pending_transfer_refs: tuple[str, ...] = ()
    pending_access_refs: tuple[str, ...] = ()

    def __post_init__(self):
        for field in ("handover_ref", "outgoing_actor_ref", "incoming_actor_ref"):
            _required(getattr(self, field), field)
        if self.outgoing_actor_ref == self.incoming_actor_ref:
            raise CustodyControlError("shift handover requires a different incoming custodian")
        _tick(self.tick)
        for field in ("pending_safeguarding_refs", "pending_review_refs",
                      "pending_transfer_refs", "pending_access_refs"):
            values = getattr(self, field)
            if not isinstance(values, tuple) or any(not isinstance(v, str) or not v.strip() for v in values):
                raise CustodyControlError(f"{field} must be a tuple of non-empty references")


@dataclass(frozen=True, slots=True)
class CustodyShiftHandoverAck:
    handover_ref: str
    incoming_actor_ref: str
    tick: int
    accepted: bool
    exception_ref: str | None = None

    def __post_init__(self):
        _required(self.handover_ref, "handover_ref")
        _required(self.incoming_actor_ref, "incoming_actor_ref")
        _tick(self.tick)
        if type(self.accepted) is not bool:
            raise CustodyControlError("handover acceptance must be boolean")
        if not self.accepted:
            _required(self.exception_ref or "", "exception_ref")
        elif self.exception_ref is not None:
            raise CustodyControlError("accepted handover cannot carry a rejection exception")


@dataclass(frozen=True, slots=True)
class SafeguardingEvent:
    event_ref: str
    kind: str
    actor_ref: str
    tick: int
    basis_ref: str
    action_ref: str
    review_due_tick: int | None = None

    def __post_init__(self):
        for field in ("event_ref", "kind", "actor_ref", "basis_ref", "action_ref"):
            _required(getattr(self, field), field)
        _tick(self.tick)
        if self.review_due_tick is not None and _tick(self.review_due_tick) <= self.tick:
            raise CustodyControlError("safeguarding review must be in the future")


@dataclass(frozen=True, slots=True)
class SafeguardingReview:
    review_ref: str
    event_ref: str
    decision: str
    actor_ref: str
    reviewed_tick: int
    basis_ref: str
    action_ref: str
    next_review_due_tick: int | None = None

    def __post_init__(self):
        for field in ("review_ref", "event_ref", "actor_ref", "basis_ref", "action_ref"):
            _required(getattr(self, field), field)
        _tick(self.reviewed_tick, "reviewed_tick")
        if self.decision not in {"CONTINUE", "MITIGATE", "ESCALATE", "CLOSE"}:
            raise CustodyControlError("unsupported safeguarding review decision")
        if self.decision == "CLOSE":
            if self.next_review_due_tick is not None:
                raise CustodyControlError("a closed safeguarding item cannot schedule another review")
        elif (self.next_review_due_tick is None
              or _tick(self.next_review_due_tick, "next_review_due_tick") <= self.reviewed_tick):
            raise CustodyControlError("an open safeguarding item requires a future review tick")


@dataclass(frozen=True, slots=True)
class SafeguardingEscalation:
    escalation_ref: str
    event_ref: str
    actor_ref: str
    escalated_tick: int
    due_tick: int
    reason_ref: str

    def __post_init__(self):
        for field in ("escalation_ref", "event_ref", "actor_ref", "reason_ref"):
            _required(getattr(self, field), field)
        _tick(self.escalated_tick, "escalated_tick")
        _tick(self.due_tick, "due_tick")
        if self.escalated_tick < self.due_tick:
            raise CustodyControlError("safeguarding escalation cannot precede its review deadline")


@dataclass(frozen=True, slots=True)
class CustodyIncident:
    event_ref: str
    kind: str
    actor_ref: str
    tick: int
    source_ref: str
    basis_ref: str

    def __post_init__(self):
        for field in ("event_ref", "actor_ref", "source_ref", "basis_ref"):
            _required(getattr(self, field), field)
        if self.kind not in {"COMPLAINT", "INJURY", "FORCE"}:
            raise CustodyControlError("unsupported custody incident kind")
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class HealthcareEvent:
    event_ref: str
    concern_ref: str
    actor_ref: str
    tick: int
    response: str
    referral_ref: str | None = None
    outcome_ref: str | None = None
    emergency: bool = False

    def __post_init__(self):
        for field in ("event_ref", "concern_ref", "actor_ref", "response"):
            _required(getattr(self, field), field)
        _tick(self.tick)
        if self.emergency and not self.response.strip():
            raise CustodyControlError("emergency response must be recorded")


@dataclass(frozen=True, slots=True)
class AccessArrangement:
    arrangement_ref: str
    kind: str
    authority_ref: str
    status: str
    effective_from_tick: int
    effective_until_tick: int | None = None
    restriction_ref: str | None = None
    recipient_ref: str | None = None

    def __post_init__(self):
        for field in ("arrangement_ref", "authority_ref", "status"):
            _required(getattr(self, field), field)
        if self.kind not in ACCESS_KINDS:
            raise CustodyControlError("unsupported access arrangement kind")
        start = _tick(self.effective_from_tick)
        if self.effective_until_tick is not None and _tick(self.effective_until_tick) <= start:
            raise CustodyControlError("access arrangement end must follow its start")
        if self.recipient_ref is not None:
            _required(self.recipient_ref, "recipient_ref")


@dataclass(frozen=True, slots=True)
class CustodyAttendance:
    attendance_ref: str
    attendance_kind: str
    source_ref: str
    destination_ref: str
    acknowledgement_ref: str
    receiving_actor_ref: str
    authority_ref: str
    tick: int
    actor_ref: str

    def __post_init__(self):
        for field in (
            "attendance_ref", "source_ref", "destination_ref",
            "acknowledgement_ref", "receiving_actor_ref", "authority_ref", "actor_ref",
        ):
            _required(getattr(self, field), field)
        if self.attendance_kind not in {"HOSPITAL", "COURT"}:
            raise CustodyControlError("attendance kind must be HOSPITAL or COURT")
        if not self.receiving_actor_ref.startswith("npc-director:"):
            raise CustodyControlError("attendance acknowledgement must be NPC Director attributed")
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class CustodyAttendanceReturn:
    attendance_ref: str
    return_cell_ref: str
    authority_ref: str
    outcome_ref: str
    placement_source_refs: tuple[str, ...]
    tick: int
    actor_ref: str

    def __post_init__(self):
        for field in ("attendance_ref", "return_cell_ref", "authority_ref", "outcome_ref", "actor_ref"):
            _required(getattr(self, field), field)
        if not isinstance(self.placement_source_refs, (tuple, list)) or not self.placement_source_refs:
            raise CustodyControlError("attendance return requires BP03 placement source references")
        if any(not isinstance(ref, str) or not ref.strip() for ref in self.placement_source_refs):
            raise CustodyControlError("attendance return placement source references are invalid")
        object.__setattr__(self, "placement_source_refs", tuple(self.placement_source_refs))
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class BP12IncidentLink:
    event_ref: str
    incident_id: int
    source_kind: str
    tick: int
    actor_ref: str

    def __post_init__(self):
        for field in ("event_ref", "source_kind", "actor_ref"):
            _required(getattr(self, field), field)
        if type(self.incident_id) is not int or self.incident_id < 1:
            raise CustodyControlError("BP12 incident identity must be a positive integer")
        if self.source_kind not in {"CUSTODY_INCIDENT", "HEALTHCARE"}:
            raise CustodyControlError("unsupported BP12 incident source kind")
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class BP12IncidentAcknowledgement:
    event_ref: str
    incident_id: int
    acknowledged_status: str
    tick: int
    actor_ref: str

    def __post_init__(self):
        for field in ("event_ref", "acknowledged_status", "actor_ref"):
            _required(getattr(self, field), field)
        if type(self.incident_id) is not int or self.incident_id < 1:
            raise CustodyControlError("BP12 incident identity must be a positive integer")
        if self.acknowledged_status not in {
            "DISPATCHED", "RESPONDING", "ATTENDED", "ACTIVE_MANAGEMENT",
            "MONITORING", "RESOLVED", "CLOSED",
        }:
            raise CustodyControlError("BP12 incident has not reached a dispatch acknowledgement state")
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class BP12IncidentOutcome:
    event_ref: str
    incident_id: int
    final_status: str
    resolution_code: str
    closure_reason: str
    tick: int
    actor_ref: str

    def __post_init__(self):
        for field in ("event_ref", "resolution_code", "closure_reason", "actor_ref"):
            _required(getattr(self, field), field)
        if type(self.incident_id) is not int or self.incident_id < 1:
            raise CustodyControlError("BP12 incident identity must be a positive integer")
        if self.final_status not in {"RESOLVED", "CLOSED"}:
            raise CustodyControlError("BP12 healthcare outcome must be resolved or closed")
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class AccessVisit:
    visit_ref: str
    arrangement_ref: str
    visitor_ref: str
    status: str
    tick: int
    actor_ref: str
    outcome_ref: str

    def __post_init__(self):
        for field in ("visit_ref", "arrangement_ref", "visitor_ref", "actor_ref", "outcome_ref"):
            _required(getattr(self, field), field)
        if self.status not in {"ARRIVED", "COMPLETED", "DECLINED", "NO_SHOW"}:
            raise CustodyControlError("unsupported access visit outcome")
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class PropertyEntry:
    property_ref: str
    kind: str
    description_ref: str
    received_tick: int
    sealed_or_exhibit_ref: str | None = None

    def __post_init__(self):
        for field in ("property_ref", "description_ref"):
            _required(getattr(self, field), field)
        _tick(self.received_tick)
        if self.kind not in PROPERTY_KINDS:
            raise CustodyControlError("property must be PERSONAL or EXHIBIT_REFERENCE")
        if self.kind == "EXHIBIT_REFERENCE" and not self.sealed_or_exhibit_ref:
            raise CustodyControlError("exhibits remain BP23-owned and require an exact BP23 reference")


@dataclass(frozen=True, slots=True)
class CorrectionsAdmission:
    execution_ref: str
    institution_ref: str
    admission_ref: str
    court_sentence_ref: str
    accepted_tick: int
    actor_ref: str

    def __post_init__(self):
        for field in ("execution_ref", "institution_ref", "admission_ref",
                      "court_sentence_ref", "actor_ref"):
            _required(getattr(self, field), field)
        _tick(self.accepted_tick, "accepted_tick")


@dataclass(frozen=True, slots=True)
class CustodyMovement:
    movement_ref: str
    from_facility_ref: str
    from_cell_ref: str
    to_facility_ref: str
    to_cell_ref: str
    authority_ref: str
    actor_ref: str
    tick: int
    receiving_ack_ref: str | None = None

    def __post_init__(self):
        for field in ("movement_ref", "from_facility_ref", "from_cell_ref",
                      "to_facility_ref", "to_cell_ref", "authority_ref", "actor_ref"):
            _required(getattr(self, field), field)
        _tick(self.tick)


@dataclass(frozen=True, slots=True)
class CustodyClock:
    """Elapsed custody time from BP37 canonical ticks; pause intervals are excluded."""
    start_tick: int
    paused_at_tick: int | None = None
    accumulated_paused_ticks: int = 0

    def elapsed(self, canonical_tick: int, *, is_paused: bool) -> int:
        now = _tick(canonical_tick)
        if now < self.start_tick or self.accumulated_paused_ticks < 0:
            raise CustodyControlError("invalid custody clock boundary")
        if is_paused:
            if self.paused_at_tick is None:
                raise CustodyControlError("a paused clock requires its BP37 pause boundary")
            if self.paused_at_tick < self.start_tick or self.paused_at_tick > now:
                raise CustodyControlError("invalid pause interval")
            excluded = self.accumulated_paused_ticks + (now - self.paused_at_tick)
        else:
            if self.paused_at_tick is not None:
                raise CustodyControlError("a resumed clock must close its active pause interval")
            excluded = self.accumulated_paused_ticks
        return max(0, now - self.start_tick - excluded)


def validate_owner_links(*, person_ref: str, arrest_ref: str, case_ref: str,
                         person_exists: Callable[[str], bool],
                         arrest_lookup: Callable[[str], object | None]) -> None:
    """Require canonical BP03 and completed BP25 source ownership at the boundary."""
    for name, value in (("person_ref", person_ref), ("arrest_ref", arrest_ref), ("case_ref", case_ref)):
        _required(value, name)
    if not person_exists(person_ref):
        raise CustodyControlError("BP03 canonical person reference does not resolve")
    arrest = arrest_lookup(arrest_ref)
    if arrest is None or getattr(arrest, "status", None) != "COMPLETED":
        raise CustodyControlError("originating BP25 arrest is missing or incomplete")
    if (getattr(arrest, "person_ref", None) != person_ref
            or getattr(arrest, "case_ref", None) != case_ref):
        raise CustodyControlError("BP25 arrest person/case relationship does not match custody episode")


CONTROL_RECORD_TYPES = {
    "HANDOVER": HandoverDecision, "SHIFT_HANDOVER": CustodyShiftHandover,
    "SHIFT_HANDOVER_ACK": CustodyShiftHandoverAck, "BOOKING": BookingIdentity,
    "BOOKING_CORRECTION": BookingIdentityCorrection,
    "AUTHORITY": DetentionAuthority, "PLACEMENT": Placement,
    "SAFEGUARDING": SafeguardingEvent, "SAFEGUARDING_REVIEW": SafeguardingReview,
    "SAFEGUARDING_ESCALATION": SafeguardingEscalation, "CUSTODY_INCIDENT": CustodyIncident,
    "HEALTHCARE": HealthcareEvent,
    "ACCESS": AccessArrangement, "VISIT": AccessVisit, "PROPERTY": PropertyEntry,
    "BP12_INCIDENT_LINK": BP12IncidentLink,
    "BP12_INCIDENT_ACK": BP12IncidentAcknowledgement,
    "BP12_INCIDENT_OUTCOME": BP12IncidentOutcome,
    "ATTENDANCE": CustodyAttendance,
    "ATTENDANCE_RETURN": CustodyAttendanceReturn,
    "MOVEMENT": CustodyMovement, "CORRECTIONS_ADMISSION": CorrectionsAdmission, "CLOCK": CustodyClock,
}


def validate_control_record(kind: str, payload: dict) -> dict:
    """Validate and normalize one BP26-owned structured lifecycle snapshot."""
    if not isinstance(kind, str) or kind.upper() not in CONTROL_RECORD_TYPES:
        raise CustodyControlError("unsupported custody control kind")
    if not isinstance(payload, dict):
        raise CustodyControlError("custody control payload must be a JSON object")
    kind = kind.upper()
    values = dict(payload)
    for field in ("conditions", "discrepancy_refs"):
        if field in values:
            values[field] = tuple(values[field])
    if "corrections" in values:
        values["corrections"] = tuple(tuple(item) for item in values["corrections"])
    try:
        record = CONTROL_RECORD_TYPES[kind](**values)
    except (TypeError, ValueError) as exc:
        raise CustodyControlError(f"invalid {kind.lower()} control record: {exc}") from exc
    reference_fields = {
        "HANDOVER": "offer_ref", "SHIFT_HANDOVER": "handover_ref",
        "SHIFT_HANDOVER_ACK": "handover_ref", "BOOKING": "booking_ref",
        "BOOKING_CORRECTION": "correction_ref",
        "AUTHORITY": "authority_ref", "SAFEGUARDING": "event_ref", "SAFEGUARDING_REVIEW": "review_ref",
        "SAFEGUARDING_ESCALATION": "escalation_ref", "CUSTODY_INCIDENT": "event_ref",
        "HEALTHCARE": "event_ref", "ACCESS": "arrangement_ref", "VISIT": "visit_ref",
        "BP12_INCIDENT_LINK": "event_ref", "BP12_INCIDENT_ACK": "event_ref",
        "BP12_INCIDENT_OUTCOME": "event_ref",
        "ATTENDANCE": "attendance_ref", "ATTENDANCE_RETURN": "attendance_ref",
        "PROPERTY": "property_ref", "MOVEMENT": "movement_ref",
        "CORRECTIONS_ADMISSION": "execution_ref",
    }
    if kind == "PLACEMENT":
        reference = f"{record.facility_ref}/{record.cell_ref}"
    elif kind == "CLOCK":
        reference = "custody-clock"
    else:
        reference = getattr(record, reference_fields[kind])
    return json.loads(json.dumps({
        "kind": kind, "reference": reference, "value": asdict(record),
    }, ensure_ascii=False))
