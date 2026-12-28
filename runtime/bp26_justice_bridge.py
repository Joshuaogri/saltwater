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
