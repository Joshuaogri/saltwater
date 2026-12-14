"""Deterministic BP10 access-point review policy.

This module triages canonical BP02/BP04 candidates. It never infers physical or
legal access from coordinates, proximity, names, or generated geometry. A
candidate is auto-approvable only when a trusted evidence adapter supplies all
required verified facts and current BP30 standing authority.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Iterable, Mapping


POLICY_VERSION = "BP10-ACCESS-REVIEW-1.0"

REVIEW_REQUIRED = "NPC_REVIEW_REQUIRED"
AUTO_APPROVAL_READY = "AUTO_APPROVAL_READY"


@dataclass(frozen=True, slots=True)
class AccessPointReview:
    access_point_source_id: str
    outcome: str
    reason_codes: tuple[str, ...]
    policy_version: str = POLICY_VERSION


def _present(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def review_access_point(
    access_point: Mapping[str, Any],
    *,
    evidence: Mapping[str, Any] | None = None,
    bp30_delegation: Mapping[str, Any] | None = None,
    effective_tick: int,
) -> AccessPointReview:
    """Return an auditable triage result; does not write or approve a connector."""
    source_id = access_point.get("source_id")
    if not _present(source_id):
        raise ValueError("canonical access-point source_id is required")
    if type(effective_tick) is not int or effective_tick < 0:
        raise ValueError("effective_tick must be a non-negative integer")

    record = access_point.get("record")
    record = record if isinstance(record, Mapping) else {}
    evidence = evidence if isinstance(evidence, Mapping) else {}
    delegation = bp30_delegation if isinstance(bp30_delegation, Mapping) else {}
    reasons: list[str] = []

    if access_point.get("operational_status") != "ACTIVE_IN_GAME":
        reasons.append("ACCESS_POINT_NOT_CURRENTLY_ACTIVE")
    if record.get("canonical") is not True:
        reasons.append("CANONICAL_BP04_IDENTITY_NOT_CONFIRMED")
    if not _present(record.get("building_id")):
        reasons.append("PARENT_BUILDING_LINK_MISSING")
    if record.get("point_status") not in {"VERIFIED_ACCESS_POINT", "CONFIRMED_ACCESS_POINT"}:
        reasons.append("PHYSICAL_ACCESS_POINT_NOT_VERIFIED")
    if record.get("road_link_status") not in {"VERIFIED_TRAVERSABLE_CONNECTION", "CONFIRMED_TRAVERSABLE_CONNECTION"}:
        reasons.append("ROAD_CONNECTION_NOT_VERIFIED")
    if record.get("access_type") in {None, "", "unknown"}:
        reasons.append("ACCESS_TYPE_UNKNOWN")
    if not isinstance(record.get("access_modes"), list) or not record.get("access_modes"):
        reasons.append("ACCESS_MODES_NOT_ESTABLISHED")
    if record.get("control_type") in {None, "", "unknown"}:
        reasons.append("ACCESS_CONTROL_NOT_ASSESSED")
    if record.get("availability_state") in {None, "", "not_assessed"}:
        reasons.append("AVAILABILITY_NOT_ASSESSED")
    if record.get("accessibility_state") in {None, "", "not_assessed"}:
        reasons.append("ACCESSIBILITY_NOT_ASSESSED")
    if record.get("emergency_egress_state") in {None, "", "not_assessed"}:
        reasons.append("EMERGENCY_EGRESS_NOT_ASSESSED")

    required_evidence = {
        "physical_inspection_ref": "PHYSICAL_INSPECTION_EVIDENCE_MISSING",
        "legal_access_instrument_ref": "LEGAL_ACCESS_EVIDENCE_MISSING",
        "traversable_route_ref": "TRAVERSABLE_ROUTE_EVIDENCE_MISSING",
        "source_record_ref": "AUTHORITATIVE_SOURCE_RECORD_MISSING",
    }
    for field, reason in required_evidence.items():
        if not _present(evidence.get(field)):
            reasons.append(reason)

    if evidence.get("physical_access_state") != "verified_pass":
        reasons.append("PHYSICAL_ACCESS_NOT_VERIFIED_PASS")
    if evidence.get("legal_access_state") != "authorised":
        reasons.append("LEGAL_ACCESS_NOT_AUTHORISED")
    if evidence.get("route_state") != "verified_traversable":
        reasons.append("ROUTE_NOT_VERIFIED_TRAVERSABLE")
    if evidence.get("effective_from_tick") is None or evidence.get("effective_from_tick") > effective_tick:
        reasons.append("EVIDENCE_NOT_YET_EFFECTIVE")
    if evidence.get("effective_to_tick") is not None and evidence.get("effective_to_tick") <= effective_tick:
        reasons.append("EVIDENCE_EXPIRED")
    if evidence.get("conflict_detected") is True:
        reasons.append("CONFLICTING_SOURCE_EVIDENCE")
    if evidence.get("restricted_or_emergency_only") is True:
        reasons.append("RESTRICTED_OR_EMERGENCY_ONLY_ACCESS")
    if evidence.get("blocked") is True:
        reasons.append("ACCESS_CURRENTLY_BLOCKED")

    if delegation.get("active") is not True:
        reasons.append("BP30_STANDING_DELEGATION_MISSING_OR_INACTIVE")
    if delegation.get("permitted_action") != "approve_patrol_access_node_connector":
        reasons.append("BP30_DELEGATION_ACTION_MISMATCH")
    if delegation.get("scope_kind") not in {"geography_release", "access_point"}:
        reasons.append("BP30_DELEGATION_SCOPE_MISMATCH")
    expected_scope = (
        "SW-BP02-OPERATIONAL-GEOGRAPHY-V1"
        if delegation.get("scope_kind") == "geography_release"
        else source_id
    )
    if delegation.get("scope_ref") != expected_scope:
        reasons.append("BP30_DELEGATION_SCOPE_REFERENCE_MISMATCH")
    if delegation.get("effective_from_tick") is None or delegation.get("effective_from_tick") > effective_tick:
        reasons.append("BP30_DELEGATION_NOT_YET_EFFECTIVE")
    if delegation.get("effective_to_tick") is not None and delegation.get("effective_to_tick") <= effective_tick:
        reasons.append("BP30_DELEGATION_EXPIRED")
    if delegation.get("suspended") is True or delegation.get("revoked") is True:
        reasons.append("BP30_DELEGATION_SUSPENDED_OR_REVOKED")

    # Stable order and no duplicate reasons make reports deterministic.
    reason_codes = tuple(dict.fromkeys(reasons))
    return AccessPointReview(
        access_point_source_id=source_id,
        outcome=AUTO_APPROVAL_READY if not reason_codes else REVIEW_REQUIRED,
        reason_codes=reason_codes,
    )


def review_batch(
    access_points: Iterable[Mapping[str, Any]],
    *,
    evidence_by_access_point: Mapping[str, Mapping[str, Any]] | None = None,
    bp30_delegation: Mapping[str, Any] | None = None,
    effective_tick: int,
) -> tuple[AccessPointReview, ...]:
    """Review every candidate deterministically; no record is silently skipped."""
    evidence_by_access_point = evidence_by_access_point or {}
    results = [
        review_access_point(
            item,
            evidence=evidence_by_access_point.get(item.get("source_id")),
            bp30_delegation=bp30_delegation,
            effective_tick=effective_tick,
        )
        for item in access_points
    ]
    ids = [item.access_point_source_id for item in results]
    if len(ids) != len(set(ids)):
        raise ValueError("duplicate access-point source IDs in review batch")
    return tuple(sorted(results, key=lambda item: item.access_point_source_id))


def review_summary(results: Iterable[AccessPointReview]) -> dict[str, Any]:
    """Produce reproducible counts and reason-code totals for audit/reporting."""
    items = tuple(results)
    reason_counts: dict[str, int] = {}
    for item in items:
        for reason in item.reason_codes:
            reason_counts[reason] = reason_counts.get(reason, 0) + 1
    return {
        "policy_version": POLICY_VERSION,
        "reviewed": len(items),
        "auto_approval_ready": sum(item.outcome == AUTO_APPROVAL_READY for item in items),
        "npc_review_required": sum(item.outcome == REVIEW_REQUIRED for item in items),
        "reason_counts": dict(sorted(reason_counts.items())),
    }
