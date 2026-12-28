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
