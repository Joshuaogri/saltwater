"""BP26 adapters for owner-verified BP28 court release orders.

BP28 remains authoritative for court proceedings and orders. BP26 only
consumes a matching issued release/bail order to end a custody episode.
"""
from __future__ import annotations

from runtime.bp26_custody_detention import CustodyError, CustodyRecord, release_person
from runtime.bp28_courts_outcomes import CourtProceeding


class BP26JusticeBridgeError(ValueError):
    """A justice-owner reference cannot authorise the requested custody action."""


def release_under_court_order(
    record: CustodyRecord,
    proceeding: CourtProceeding,
    *,
    order_ref: str,
    actor_ref: str,
    tick: int,
    event_id: str,
    reason: str,
) -> CustodyRecord:
    """Release a held person only against their own issued BP28 BAIL/RELEASE order."""
    if not isinstance(record, CustodyRecord) or not isinstance(proceeding, CourtProceeding):
        raise BP26JusticeBridgeError("canonical BP26 custody and BP28 court records are required")
    if record.status != "HELD":
        raise BP26JusticeBridgeError("court-order release requires a held custody episode")
    if proceeding.case_ref != record.case_ref or proceeding.person_ref != record.person_ref:
        raise BP26JusticeBridgeError("BP28 court proceeding does not match the BP26 case and person")
    if order_ref not in proceeding.order_refs:
        raise BP26JusticeBridgeError("court order is not recorded by BP28")
    order_events = [
        event for event in proceeding.events
        if event.kind in {"COURT_ORDER_BAIL", "COURT_ORDER_RELEASE"}
        and f"order_ref: {order_ref}" in event.reason
    ]
    if len(order_events) != 1:
        raise BP26JusticeBridgeError("BP28 order is not a unique bail or release order")
    if order_events[0].tick > tick:
        raise BP26JusticeBridgeError("court order cannot authorise a release before it was issued")
    try:
        return release_person(
            record, authority_ref=order_ref, actor_ref=actor_ref,
            tick=tick, event_id=event_id, reason=reason,
        )
    except (CustodyError, PermissionError) as exc:
        raise BP26JusticeBridgeError("BP26 rejected the court-order release") from exc



def validate_detention_authority(
    custody_id: str,
    authority,
    register,
    *,
    tick: int,
):
    """Require an effective BP30 grant for the BP26 detention decision-maker."""
    from runtime.bp26_custody_controls import DetentionAuthority
    from runtime.bp30_governance import (
        GovernanceError, require_governance_authority,
    )
    if not isinstance(authority, DetentionAuthority):
        raise BP26JusticeBridgeError("a structured BP26 detention authority is required")
    if not isinstance(custody_id, str) or not custody_id.strip():
        raise BP26JusticeBridgeError("custody ID is required")
    if type(tick) is not int or tick < 0:
        raise BP26JusticeBridgeError("canonical custody tick is invalid")
    if tick < authority.start_tick:
        raise BP26JusticeBridgeError("detention authority is not yet effective")
    if authority.expiry_tick is not None and tick >= authority.expiry_tick:
        raise BP26JusticeBridgeError("detention authority has expired")
    if authority.status not in {"ACTIVE", "REVIEW_DUE"}:
        raise BP26JusticeBridgeError("detention authority is not active")
    if tick >= authority.review_due_tick and authority.status == "ACTIVE":
        raise BP26JusticeBridgeError("detention authority review is due and must be recorded")
    if tick < authority.review_due_tick and authority.status == "REVIEW_DUE":
        raise BP26JusticeBridgeError("detention authority cannot be marked review due before its deadline")
    try:
        require_governance_authority(
            register, authority_ref=authority.authority_ref,
            holder_ref=authority.decision_maker_ref,
            action="custody_detention",
            scope_ref=f"custody:{custody_id}", tick=tick,
        )
    except (PermissionError, GovernanceError, ValueError) as exc:
        raise BP26JusticeBridgeError(
            "BP30 has no effective grant for this detention decision-maker, action and custody scope"
        ) from exc
    return authority



def create_healthcare_emergency_incident(
    incident_service,
    credential: str,
    custody_id: str,
    healthcare_event,
) -> int:
    """Route an emergency welfare response into BP12 without copying health details."""
    from runtime.bp26_custody_controls import HealthcareEvent
    if not isinstance(healthcare_event, HealthcareEvent):
        raise BP26JusticeBridgeError("a structured BP26 healthcare event is required")
    if not healthcare_event.emergency:
        raise BP26JusticeBridgeError("only an emergency BP26 healthcare event may create a BP12 incident")
    if not isinstance(custody_id, str) or not custody_id.strip():
        raise BP26JusticeBridgeError("custody ID is required")
    create = getattr(incident_service, "create", None)
    if not callable(create):
        raise BP26JusticeBridgeError("a trusted BP12 incident service is required")
    source_ref = f"bp26:{custody_id}:{healthcare_event.event_ref}"
    idempotency_key = f"bp26-healthcare-emergency:{custody_id}:{healthcare_event.event_ref}"
    if len(idempotency_key) > 128:
        raise BP26JusticeBridgeError("BP26 healthcare incident idempotency key is too long")
    try:
        incident_id = create(
            credential, source_type="system", source_record_id=source_ref,
            narrative=(
                "BP26 custody healthcare emergency response required; "
                f"custody_ref={custody_id}; event_ref={healthcare_event.event_ref}; "
                f"referral_ref={healthcare_event.referral_ref or 'not supplied'}."
            ),
            idempotency_key=idempotency_key,
            caller_identity_state="not_applicable",
            category_code="unclassified", priority=1, severity_code="high",
        )
    except Exception as exc:
        raise BP26JusticeBridgeError("BP12 rejected the BP26 healthcare emergency referral") from exc
    if type(incident_id) is not int or incident_id < 1:
        raise BP26JusticeBridgeError("BP12 returned an invalid incident identity")
    return incident_id



def notify_custody_access_arrangement(mailbox, arrangement, *, actor_ref: str) -> str:
    """Send a reference-only BP41 notice for an authorised custody access arrangement."""
    from runtime.bp26_custody_controls import AccessArrangement
    if not isinstance(arrangement, AccessArrangement):
        raise BP26JusticeBridgeError("a structured BP26 access arrangement is required")
    if not arrangement.recipient_ref:
        raise BP26JusticeBridgeError("BP26 access arrangement requires a notification recipient")
    send = getattr(mailbox, "send", None)
    if not callable(send):
        raise BP26JusticeBridgeError("a trusted BP41 mailbox service is required")
    subject = f"Custody access arrangement {arrangement.status.lower()}"
    body = (
        f"Arrangement reference: {arrangement.arrangement_ref}\n"
        f"Type: {arrangement.kind}\n"
        f"Status: {arrangement.status}\n"
        f"Effective from tick: {arrangement.effective_from_tick}\n"
        f"Effective until tick: {arrangement.effective_until_tick if arrangement.effective_until_tick is not None else 'open'}\n"
        f"Authority reference: {arrangement.authority_ref}"
    )
    try:
        message = send(
            arrangement.recipient_ref, subject, body, actor_ref=actor_ref,
        )
    except Exception as exc:
        raise BP26JusticeBridgeError("BP41 could not deliver the custody access notice") from exc
    message_id = getattr(message, "message_id", None)
    if message_id is None:
        raise BP26JusticeBridgeError("BP41 returned no durable message identity")
    return str(message_id)



def create_custody_incident_report(
    incident_service,
    credential: str,
    custody_id: str,
    incident,
) -> int:
    """Send a reference-only complaint, injury or force report to BP12."""
    from runtime.bp26_custody_controls import CustodyIncident
    if not isinstance(incident, CustodyIncident):
        raise BP26JusticeBridgeError("a structured BP26 custody incident is required")
    if not isinstance(custody_id, str) or not custody_id.strip():
        raise BP26JusticeBridgeError("custody ID is required")
    create = getattr(incident_service, "create", None)
    if not callable(create):
        raise BP26JusticeBridgeError("a trusted BP12 incident service is required")
    priority, severity = {
        "COMPLAINT": (3, "moderate"),
        "INJURY": (2, "high"),
        "FORCE": (1, "critical"),
    }[incident.kind]
    source_ref = f"bp26:{custody_id}:{incident.event_ref}"
    idempotency_key = f"bp26-custody-incident:{custody_id}:{incident.event_ref}"
    if len(idempotency_key) > 128:
        raise BP26JusticeBridgeError("BP26 incident idempotency key is too long")
    try:
        incident_id = create(
            credential, source_type="system", source_record_id=source_ref,
            narrative=(
                f"BP26 custody {incident.kind.lower()} report; custody_ref={custody_id}; "
                f"event_ref={incident.event_ref}; source_ref={incident.source_ref}; "
                f"basis_ref={incident.basis_ref}."
            ),
            idempotency_key=idempotency_key,
            caller_identity_state="not_applicable",
            category_code="unclassified", priority=priority,
            severity_code=severity,
        )
    except Exception as exc:
        raise BP26JusticeBridgeError("BP12 rejected the BP26 custody incident report") from exc
    if type(incident_id) is not int or incident_id < 1:
        raise BP26JusticeBridgeError("BP12 returned an invalid incident identity")
    return incident_id
