"""BP15 case administration, supervision and lifecycle for fictional Saltwater.

BP15 owns case administration and case-level chronology. Source records and
investigative work remain with their owning blueprints. This module is pure,
immutable and deterministic; persistence is provided separately.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
from typing import Iterable, Sequence

CASE_STATES = frozenset({
    "REGISTERED", "TRIAGE", "ALLOCATED", "ACTIVE", "SUSPENDED",
    "DORMANT", "COLD", "REVIEW", "REFERRED", "CLOSED",
})
PRIORITIES = frozenset({"CRITICAL", "HIGH", "MEDIUM", "LOW"})
URGENCIES = frozenset({"IMMEDIATE", "URGENT", "ROUTINE", "DEFERRED"})
COMPLEXITIES = frozenset({"STRAIGHTFORWARD", "STANDARD", "COMPLEX", "EXCEPTIONAL"})
SENSITIVITIES = frozenset({"ORDINARY", "RESTRICTED", "HIGHLY_SENSITIVE"})
PARTY_ROLES = frozenset({"REPORTING_PARTY", "AFFECTED_PARTY", "WITNESS", "SUBJECT", "OTHER"})
DOCUMENT_CATEGORIES = frozenset({
    "REPORT_REFERENCE", "STATEMENT_REFERENCE", "IMAGE_REFERENCE",
    "RECORD_REFERENCE", "CORRESPONDENCE_REFERENCE", "COURT_REFERENCE", "OTHER",
})
REVIEW_OUTCOMES = frozenset({
    "CONTINUE", "REASSIGN", "ESCALATE", "SUSPEND", "DORMANT",
    "COLD_REVIEW", "REFER", "CLOSE_RECOMMENDED",
})
REFERRAL_STATES = frozenset({"PREPARED", "SENT", "ACKNOWLEDGED", "DECLINED", "COMPLETED", "WITHDRAWN"})
_ALLOWED = {
    "REGISTERED": {"TRIAGE", "ALLOCATED", "ACTIVE", "CLOSED"},
    "TRIAGE": {"ALLOCATED", "ACTIVE", "SUSPENDED", "CLOSED"},
    "ALLOCATED": {"ACTIVE", "SUSPENDED", "CLOSED"},
    "ACTIVE": {"SUSPENDED", "DORMANT", "COLD", "REVIEW", "REFERRED", "CLOSED"},
    "SUSPENDED": {"ACTIVE", "DORMANT", "COLD", "REVIEW", "CLOSED"},
    "DORMANT": {"ACTIVE", "COLD", "REVIEW", "CLOSED"},
    "COLD": {"ACTIVE", "REVIEW", "CLOSED"},
    "REVIEW": {"ACTIVE", "SUSPENDED", "DORMANT", "COLD", "REFERRED", "CLOSED"},
    "REFERRED": {"ACTIVE", "CLOSED"},
    "CLOSED": {"ACTIVE"},
}


class CaseManagementError(ValueError):
    """A case request or lifecycle transition is invalid."""


@dataclass(frozen=True, slots=True)
class CaseEvent:
    event_id: str
    event_type: str
    actor_ref: str
    tick: int
    reason: str
    previous_state: str | None = None
    new_state: str | None = None
    details: tuple[tuple[str, str], ...] = ()


@dataclass(frozen=True, slots=True)
class CaseParty:
    party_ref: str
    role: str


@dataclass(frozen=True, slots=True)
class CaseDocument:
    document_ref: str
    category: str
    version_ref: str


@dataclass(frozen=True, slots=True)
class CaseReferral:
    referral_id: str
    institution_ref: str
    purpose: str
    state: str
    created_tick: int


@dataclass(frozen=True, slots=True)
class CaseReview:
    review_id: str
    reviewer_ref: str
    outcome: str
    reviewed_tick: int
    next_review_tick: int | None


@dataclass(frozen=True, slots=True)
class CaseHandover:
    handover_id: str
    from_owner_ref: str | None
    to_owner_ref: str
    initiated_tick: int
    acknowledged_tick: int | None


@dataclass(frozen=True, slots=True)
class PoliceCase:
    case_id: str
    title: str
    creation_basis: str
    created_by: str
    created_tick: int
    state: str
    owner_ref: str | None
    incident_refs: tuple[str, ...]
    classification_decision_id: str | None
    events: tuple[CaseEvent, ...]
    summary: str = ""
    priority: str = "MEDIUM"
    urgency: str = "ROUTINE"
    complexity: str = "STANDARD"
    sensitivity: str = "ORDINARY"
    supervisor_ref: str | None = None
    unit_ref: str | None = None
    assisting_officer_refs: tuple[str, ...] = ()
    related_case_refs: tuple[str, ...] = ()
    party_refs: tuple[CaseParty, ...] = ()
    document_refs: tuple[CaseDocument, ...] = ()
    referrals: tuple[CaseReferral, ...] = ()
    reviews: tuple[CaseReview, ...] = ()
    handovers: tuple[CaseHandover, ...] = ()
    next_review_tick: int | None = None
    closure_outcome: str | None = None

    @property
    def last_event_tick(self) -> int:
        return self.events[-1].tick if self.events else self.created_tick


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise CaseManagementError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (
        value.startswith("npc-director:") and value.removeprefix("npc-director:").strip()
    ):
        return value
    raise PermissionError("case actions must be performed by the player or NPC Director")


def _choice(value: str, allowed: frozenset[str], field: str) -> str:
    value = _required(value, field).upper()
    if value not in allowed:
        raise CaseManagementError(f"invalid {field}: {value}")
    return value


def _append(
    case: PoliceCase, *, event_id: str, event_type: str, actor_ref: str,
    tick: int, reason: str, details: tuple[tuple[str, str], ...] = (),
    **changes,
) -> PoliceCase:
    if not isinstance(case, PoliceCase):
        raise TypeError("case must be a PoliceCase")
    event_id = _required(event_id, "event_id")
    actor = _actor(actor_ref)
    reason = _required(reason, "reason")
    if type(tick) is not int or tick < case.last_event_tick or tick < 0:
        raise CaseManagementError("case event tick must be a non-negative monotonic simulation tick")
    if any(event.event_id == event_id for event in case.events):
        raise CaseManagementError("case event IDs must be unique")
    event = CaseEvent(event_id, event_type, actor, tick, reason, details=details)
    return replace(case, events=case.events + (event,), **changes)


def record_investigation_activity(
    case: PoliceCase, *, investigation_id: str, activity_ref: str,
    actor_ref: str, tick: int, event_id: str, reason: str,
    source_refs: Iterable[str] = (),
) -> PoliceCase:
    """Append a linked BP16 activity to BP15 chronology without changing case state."""
    investigation_id = _required(investigation_id, "investigation_id")
    activity_ref = _required(activity_ref, "activity_ref")
    refs = tuple(dict.fromkeys(_required(ref, "source_ref") for ref in source_refs))
    return _append(case, event_id=event_id, event_type="INVESTIGATION_ACTIVITY_RECORDED",
        actor_ref=actor_ref, tick=tick, reason=reason,
        details=(("investigation_id", investigation_id), ("activity_ref", activity_ref),
                 ("source_refs", ",".join(refs))))


def create_case(
    *, case_id: str, title: str, creation_basis: str, actor_ref: str, tick: int,
    owner_ref: str | None = None, incident_refs: Iterable[str] = (),
    classification_decision_id: str | None = None,
) -> PoliceCase:
    """Create a case record; source incidents/classification remain BP12/BP13-owned."""
    case_id = _required(case_id, "case_id")
    title = _required(title, "title")
    basis = _required(creation_basis, "creation_basis")
    actor = _actor(actor_ref)
    if type(tick) is not int or tick < 0:
        raise CaseManagementError("tick must be a non-negative integer")
    owner = _required(owner_ref, "owner_ref") if owner_ref is not None else None
    incidents = tuple(dict.fromkeys(_required(ref, "incident_ref") for ref in incident_refs))
    classification = _required(classification_decision_id, "classification_decision_id") if classification_decision_id is not None else None
    event = CaseEvent(f"{case_id}:E001", "CASE_REGISTERED", actor, tick, basis, None, "REGISTERED")
    return PoliceCase(case_id, title, basis, actor, tick, "REGISTERED", owner,
                      incidents, classification, (event,))


def transition_case(case: PoliceCase, *, event_id: str, new_state: str,
                    actor_ref: str, tick: int, reason: str) -> PoliceCase:
    """Append one valid state event; CLOSED -> ACTIVE is explicit reopening."""
    if not isinstance(case, PoliceCase):
        raise TypeError("case must be a PoliceCase")
    new_state = _choice(new_state, CASE_STATES, "case state")
    if new_state not in _ALLOWED.get(case.state, set()):
        raise CaseManagementError(f"invalid case transition: {case.state} -> {new_state}")
    event_type = "CASE_REOPENED" if case.state == "CLOSED" and new_state == "ACTIVE" else "CASE_STATE_CHANGED"
    event_id = _required(event_id, "event_id")
    actor = _actor(actor_ref)
    reason = _required(reason, "reason")
    if type(tick) is not int or tick < case.last_event_tick:
        raise CaseManagementError("transition tick cannot precede the last case event")
    if any(event.event_id == event_id for event in case.events):
        raise CaseManagementError("case event IDs must be unique")
    event = CaseEvent(event_id, event_type, actor, tick, reason, case.state, new_state)
    return replace(case, state=new_state, events=case.events + (event,))


def assign_case(case: PoliceCase, *, owner_ref: str, actor_ref: str,
                tick: int, reason: str, event_id: str) -> PoliceCase:
    """Transfer case ownership with an attributable history event."""
    owner = _required(owner_ref, "owner_ref")
    return _append(case, event_id=event_id, event_type="CASE_OWNER_ASSIGNED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("prior_owner_ref", case.owner_ref or ""), ("owner_ref", owner)),
                   owner_ref=owner)


def update_case_management(
    case: PoliceCase, *, actor_ref: str, tick: int, event_id: str, reason: str,
    summary: str | None = None, priority: str | None = None,
    urgency: str | None = None, complexity: str | None = None,
    sensitivity: str | None = None, supervisor_ref: str | None = None,
    unit_ref: str | None = None,
) -> PoliceCase:
    """Update administrative assessment; priority, urgency and complexity are distinct."""
    changes = {}
    for name, value, allowed in (
        ("priority", priority, PRIORITIES), ("urgency", urgency, URGENCIES),
        ("complexity", complexity, COMPLEXITIES), ("sensitivity", sensitivity, SENSITIVITIES),
    ):
        if value is not None:
            changes[name] = _choice(value, allowed, name)
    if summary is not None:
        if not isinstance(summary, str) or len(summary) > 2000:
            raise CaseManagementError("summary must be text of at most 2000 characters")
        changes["summary"] = summary.strip()
    for name, value in (("supervisor_ref", supervisor_ref), ("unit_ref", unit_ref)):
        if value is not None:
            changes[name] = _required(value, name)
    if not changes:
        raise CaseManagementError("at least one case-management field must change")
    details = tuple((key, str(value)) for key, value in sorted(changes.items()))
    return _append(case, event_id=event_id, event_type="CASE_ADMINISTRATION_UPDATED",
                   actor_ref=actor_ref, tick=tick, reason=reason, details=details, **changes)


def assign_case_team(case: PoliceCase, *, actor_ref: str, tick: int,
                     event_id: str, reason: str, assisting_officer_refs: Iterable[str]) -> PoliceCase:
    refs = tuple(dict.fromkeys(_required(ref, "assisting_officer_ref") for ref in assisting_officer_refs))
    if case.owner_ref and case.owner_ref in refs:
        raise CaseManagementError("lead owner cannot also be listed as an assisting officer")
    return _append(case, event_id=event_id, event_type="CASE_TEAM_UPDATED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("assisting_officer_refs", ",".join(refs)),),
                   assisting_officer_refs=refs)


def link_related_case(case: PoliceCase, *, related_case_ref: str, actor_ref: str,
                      tick: int, event_id: str, reason: str) -> PoliceCase:
    ref = _required(related_case_ref, "related_case_ref")
    if ref == case.case_id:
        raise CaseManagementError("a case cannot be related to itself")
    if ref in case.related_case_refs:
        raise CaseManagementError("related case is already linked")
    return _append(case, event_id=event_id, event_type="CASE_RELATIONSHIP_LINKED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("related_case_ref", ref),),
                   related_case_refs=case.related_case_refs + (ref,))


def register_case_party(case: PoliceCase, *, party_ref: str, role: str,
                        actor_ref: str, tick: int, event_id: str, reason: str) -> PoliceCase:
    """Store BP17 party references and case roles, never duplicate person records."""
    ref = _required(party_ref, "party_ref")
    role = _choice(role, PARTY_ROLES, "party role")
    if any(p.party_ref == ref for p in case.party_refs):
        raise CaseManagementError("party is already linked to this case")
    party = CaseParty(ref, role)
    return _append(case, event_id=event_id, event_type="CASE_PARTY_LINKED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("party_ref", ref), ("role", role)),
                   party_refs=case.party_refs + (party,))


def register_case_document(case: PoliceCase, *, document_ref: str, category: str,
                           version_ref: str, actor_ref: str, tick: int,
                           event_id: str, reason: str) -> PoliceCase:
    """Link a document/version; document contents and custody remain elsewhere."""
    ref = _required(document_ref, "document_ref")
    category = _choice(category, DOCUMENT_CATEGORIES, "document category")
    version = _required(version_ref, "version_ref")
    if any(d.document_ref == ref and d.version_ref == version for d in case.document_refs):
        raise CaseManagementError("document version is already linked")
    document = CaseDocument(ref, category, version)
    return _append(case, event_id=event_id, event_type="CASE_DOCUMENT_LINKED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("document_ref", ref), ("category", category), ("version_ref", version)),
                   document_refs=case.document_refs + (document,))


def schedule_case_review(case: PoliceCase, *, next_review_tick: int,
                         actor_ref: str, tick: int, event_id: str, reason: str) -> PoliceCase:
    if type(next_review_tick) is not int or next_review_tick < tick:
        raise CaseManagementError("next review tick cannot precede scheduling tick")
    return _append(case, event_id=event_id, event_type="CASE_REVIEW_SCHEDULED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("next_review_tick", str(next_review_tick)),),
                   next_review_tick=next_review_tick)


def record_case_review(case: PoliceCase, *, review_id: str, reviewer_ref: str,
                       outcome: str, actor_ref: str, tick: int, event_id: str,
                       reason: str, next_review_tick: int | None = None) -> PoliceCase:
    review_id = _required(review_id, "review_id")
    reviewer = _required(reviewer_ref, "reviewer_ref")
    outcome = _choice(outcome, REVIEW_OUTCOMES, "review outcome")
    if any(r.review_id == review_id for r in case.reviews):
        raise CaseManagementError("review IDs must be unique")
    if next_review_tick is not None and (type(next_review_tick) is not int or next_review_tick < tick):
        raise CaseManagementError("next review tick cannot precede review tick")
    review = CaseReview(review_id, reviewer, outcome, tick, next_review_tick)
    return _append(case, event_id=event_id, event_type="CASE_SUPERVISORY_REVIEWED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("review_id", review_id), ("reviewer_ref", reviewer), ("outcome", outcome)),
                   reviews=case.reviews + (review,), next_review_tick=next_review_tick)


def create_case_referral(case: PoliceCase, *, referral_id: str, institution_ref: str,
                         purpose: str, actor_ref: str, tick: int,
                         event_id: str, reason: str) -> PoliceCase:
    referral_id = _required(referral_id, "referral_id")
    institution = _required(institution_ref, "institution_ref")
    purpose = _required(purpose, "purpose")
    if any(r.referral_id == referral_id for r in case.referrals):
        raise CaseManagementError("referral IDs must be unique")
    referral = CaseReferral(referral_id, institution, purpose, "PREPARED", tick)
    return _append(case, event_id=event_id, event_type="CASE_REFERRAL_PREPARED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("referral_id", referral_id), ("institution_ref", institution)),
                   referrals=case.referrals + (referral,))


def update_case_referral(case: PoliceCase, *, referral_id: str, new_state: str,
                         actor_ref: str, tick: int, event_id: str, reason: str) -> PoliceCase:
    state = _choice(new_state, REFERRAL_STATES, "referral state")
    found = False
    updated = []
    for referral in case.referrals:
        if referral.referral_id == referral_id:
            found = True
            allowed = {
                "PREPARED": {"SENT", "WITHDRAWN"},
                "SENT": {"ACKNOWLEDGED", "DECLINED", "WITHDRAWN"},
                "ACKNOWLEDGED": {"COMPLETED", "DECLINED", "WITHDRAWN"},
                "DECLINED": {"SENT", "WITHDRAWN"},
                "COMPLETED": set(), "WITHDRAWN": set(),
            }
            if state not in allowed[referral.state]:
                raise CaseManagementError(f"invalid referral transition: {referral.state} -> {state}")
            updated.append(replace(referral, state=state))
        else:
            updated.append(referral)
    if not found:
        raise CaseManagementError("case referral not found")
    return _append(case, event_id=event_id, event_type="CASE_REFERRAL_STATE_CHANGED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("referral_id", referral_id), ("state", state)),
                   referrals=tuple(updated))


def initiate_case_handover(case: PoliceCase, *, handover_id: str, to_owner_ref: str,
                           actor_ref: str, tick: int, event_id: str, reason: str) -> PoliceCase:
    handover_id = _required(handover_id, "handover_id")
    to_owner = _required(to_owner_ref, "to_owner_ref")
    if to_owner == case.owner_ref:
        raise CaseManagementError("handover destination is already the case owner")
    if any(h.handover_id == handover_id for h in case.handovers):
        raise CaseManagementError("handover IDs must be unique")
    handover = CaseHandover(handover_id, case.owner_ref, to_owner, tick, None)
    return _append(case, event_id=event_id, event_type="CASE_HANDOVER_INITIATED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("handover_id", handover_id), ("to_owner_ref", to_owner)),
                   handovers=case.handovers + (handover,))


def acknowledge_case_handover(case: PoliceCase, *, handover_id: str,
                              actor_ref: str, tick: int, event_id: str, reason: str) -> PoliceCase:
    found = False
    updated = []
    new_owner = None
    for handover in case.handovers:
        if handover.handover_id == handover_id:
            found = True
            if handover.acknowledged_tick is not None:
                raise CaseManagementError("handover is already acknowledged")
            if actor_ref != handover.to_owner_ref and actor_ref != "player":
                raise PermissionError("handover must be acknowledged by its recipient or player")
            new_owner = handover.to_owner_ref
            updated.append(replace(handover, acknowledged_tick=tick))
        else:
            updated.append(handover)
    if not found:
        raise CaseManagementError("case handover not found")
    return _append(case, event_id=event_id, event_type="CASE_HANDOVER_ACKNOWLEDGED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("handover_id", handover_id), ("new_owner_ref", new_owner or "")),
                   handovers=tuple(updated), owner_ref=new_owner)


def record_case_closure_outcome(case: PoliceCase, *, outcome: str, actor_ref: str,
                                tick: int, event_id: str, reason: str,
                                outstanding_management_actions: int = 0) -> PoliceCase:
    outcome = _required(outcome, "closure outcome").upper()
    if outcome not in {"ADMINISTRATIVE", "REFERRED", "NO_FURTHER_ACTION", "DUPLICATE_LINKED", "OTHER"}:
        raise CaseManagementError("invalid case closure outcome")
    if type(outstanding_management_actions) is not int or outstanding_management_actions < 0:
        raise CaseManagementError("outstanding management actions must be a non-negative integer")
    if case.state != "CLOSED":
        raise CaseManagementError("case must enter CLOSED through the lifecycle before closure outcome is recorded")
    if any(h.acknowledged_tick is None for h in case.handovers):
        raise CaseManagementError("case cannot be closure-cleared while a handover is pending")
    if outstanding_management_actions:
        raise CaseManagementError("case cannot be closure-cleared with outstanding management actions")
    if any(r.state in {"PREPARED", "SENT", "ACKNOWLEDGED"} for r in case.referrals):
        raise CaseManagementError("case cannot be closure-cleared while a referral is unresolved")
    return _append(case, event_id=event_id, event_type="CASE_CLOSURE_CHECKLIST_PASSED",
                   actor_ref=actor_ref, tick=tick, reason=reason,
                   details=(("outcome", outcome), ("outstanding_actions", "0")),
                   closure_outcome=outcome)


def case_management_metrics(cases: Sequence[PoliceCase], *, current_tick: int) -> dict[str, int]:
    """Deterministic management counts; no wall-clock or inferred staffing data."""
    if type(current_tick) is not int or current_tick < 0:
        raise CaseManagementError("current_tick must be a non-negative integer")
    rows = tuple(cases)
    return {
        "total": len(rows),
        "unallocated": sum(case.owner_ref is None for case in rows),
        "open": sum(case.state != "CLOSED" for case in rows),
        "closed": sum(case.state == "CLOSED" for case in rows),
        "critical": sum(case.priority == "CRITICAL" for case in rows),
        "overdue_reviews": sum(
            case.next_review_tick is not None and case.next_review_tick < current_tick
            for case in rows if case.state != "CLOSED"
        ),
        "high_complexity": sum(case.complexity in {"COMPLEX", "EXCEPTIONAL"} for case in rows),
        "highly_sensitive": sum(case.sensitivity == "HIGHLY_SENSITIVE" for case in rows),
        "pending_handovers": sum(
            handover.acknowledged_tick is None
            for case in rows for handover in case.handovers
        ),
    }



def case_administration_payload(case: PoliceCase) -> dict:
    """Return the complete JSON-safe administrative snapshot for durable BP15 storage."""
    if not isinstance(case, PoliceCase):
        raise TypeError("case must be a PoliceCase")
    return {
        "summary": case.summary,
        "priority": case.priority,
        "urgency": case.urgency,
        "complexity": case.complexity,
        "sensitivity": case.sensitivity,
        "supervisor_ref": case.supervisor_ref,
        "unit_ref": case.unit_ref,
        "assisting_officer_refs": list(case.assisting_officer_refs),
        "related_case_refs": list(case.related_case_refs),
        "party_refs": [
            {"party_ref": item.party_ref, "role": item.role}
            for item in case.party_refs
        ],
        "document_refs": [
            {"document_ref": item.document_ref, "category": item.category,
             "version_ref": item.version_ref}
            for item in case.document_refs
        ],
        "referrals": [
            {"referral_id": item.referral_id, "institution_ref": item.institution_ref,
             "purpose": item.purpose, "state": item.state, "created_tick": item.created_tick}
            for item in case.referrals
        ],
        "reviews": [
            {"review_id": item.review_id, "reviewer_ref": item.reviewer_ref,
             "outcome": item.outcome, "reviewed_tick": item.reviewed_tick,
             "next_review_tick": item.next_review_tick}
            for item in case.reviews
        ],
        "handovers": [
            {"handover_id": item.handover_id, "from_owner_ref": item.from_owner_ref,
             "to_owner_ref": item.to_owner_ref, "initiated_tick": item.initiated_tick,
             "acknowledged_tick": item.acknowledged_tick}
            for item in case.handovers
        ],
        "next_review_tick": case.next_review_tick,
        "closure_outcome": case.closure_outcome,
    }



class BP15AccessError(PermissionError):
    """Case disclosure was denied or could not be safely represented."""


def prepare_case_output(policy, *, actor_ref: str, case: PoliceCase,
                        action: str, purpose: str,
                        fields: tuple[str, ...]) -> dict:
    """Project case data only after BP42 record, source and field checks."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor, GameActorKind,
    )
    if not isinstance(policy, GameAccessPolicy):
        raise BP15AccessError("an authoritative BP42 policy is required")
    if not isinstance(case, PoliceCase):
        raise BP15AccessError("a canonical case record is required")
    if action not in {"read", "export"}:
        raise BP15AccessError("unsupported case output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP15AccessError("a declared case access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP15AccessError("an explicit unique field projection is required")
    if actor_ref == "player":
        actor = GameActor("player:primary", GameActorKind.PLAYER)
    elif isinstance(actor_ref, str) and actor_ref.startswith("npc-director:"):
        actor = GameActor(actor_ref, GameActorKind.NPC_DIRECTOR)
    else:
        raise BP15AccessError("actor must be the player or NPC Director")
    record = asdict(case)
    if any(name not in record for name in fields):
        raise BP15AccessError("requested case field is not part of the case")
    sources = tuple(dict.fromkeys(
        tuple(case.incident_refs)
        + tuple(item.version_ref for item in case.document_refs)
        + tuple(item.party_ref for item in case.party_refs)
        + tuple(case.related_case_refs)
        + ((case.classification_decision_id,) if case.classification_decision_id else ())
    ))
    try:
        policy.require(actor, action=action,
                       resource=f"case:{case.case_id}", purpose=purpose)
        if sources:
            policy.require_sources(
                actor, sources, action="read", purpose=f"{purpose}:source",
            )
        return policy.filter_fields(
            actor, {name: record[name] for name in fields},
            action="read_field", resource=f"case:{case.case_id}",
            purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP15AccessError("BP42 denied case disclosure") from exc
