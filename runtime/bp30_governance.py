"""BP30 compact institutional governance for fictional Saltwater.

Governance records authority and policy decisions; operational divisions execute them.
No I/O, hidden-truth access or persistence.
"""
from __future__ import annotations
from dataclasses import dataclass, replace


class GovernanceError(ValueError):
    pass


def _req(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise GovernanceError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or NPC Director")


@dataclass(frozen=True, slots=True)
class GovernanceEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class GovernanceDecision:
    decision_id: str
    decision_type: str
    scope_ref: str
    status: str
    authority_ref: str
    effective_tick: int
    events: tuple[GovernanceEvent, ...]
    expires_tick: int | None = None


def _append(d: GovernanceDecision, *, event_id: str, kind: str,
            actor_ref: str, tick: int, reason: str) -> tuple[GovernanceEvent, ...]:
    eid, actor, why = _req(event_id, "event_id"), _actor(actor_ref), _req(reason, "reason")
    last = d.events[-1].tick if d.events else d.effective_tick
    if type(tick) is not int or tick < last:
        raise GovernanceError("tick must be monotonic and non-negative")
    if any(e.event_id == eid for e in d.events):
        raise GovernanceError("event IDs must be unique")
    return d.events + (GovernanceEvent(eid, kind, actor, tick, why),)


def record_decision(*, decision_id: str, decision_type: str, scope_ref: str,
                    status: str, authority_ref: str, effective_tick: int,
                    actor_ref: str, event_id: str, reason: str,
                    expires_tick: int | None = None) -> GovernanceDecision:
    if status not in {"APPROVED", "APPROVED_WITH_CONDITIONS", "REFUSED", "DEFERRED"}:
        raise GovernanceError("unsupported governance decision status")
    if type(effective_tick) is not int or effective_tick < 0:
        raise GovernanceError("effective_tick must be a non-negative integer")
    if expires_tick is not None and (type(expires_tick) is not int or expires_tick <= effective_tick):
        raise GovernanceError("expires_tick must be later than effective_tick")
    d = GovernanceDecision(_req(decision_id, "decision_id"),
        _req(decision_type, "decision_type"), _req(scope_ref, "scope_ref"),
        status, _req(authority_ref, "authority_ref"), effective_tick, (), expires_tick)
    events = _append(d, event_id=event_id, kind="DECISION_RECORDED",
        actor_ref=actor_ref, tick=effective_tick, reason=reason)
    return replace(d, events=events)


def change_decision_status(d: GovernanceDecision, *, status: str,
                           authority_ref: str, actor_ref: str, tick: int,
                           event_id: str, reason: str) -> GovernanceDecision:
    allowed = {
        "APPROVED": {"SUSPENDED", "REVOKED"},
        "APPROVED_WITH_CONDITIONS": {"SUSPENDED", "REVOKED"},
        "SUSPENDED": {"APPROVED", "REVOKED"},
        "DEFERRED": {"APPROVED", "APPROVED_WITH_CONDITIONS", "REFUSED"},
    }
    if status not in allowed.get(d.status, set()):
        raise GovernanceError(f"invalid decision transition: {d.status} -> {status}")
    _req(authority_ref, "authority_ref")
    events = _append(d, event_id=event_id, kind=f"DECISION_{status}",
        actor_ref=actor_ref, tick=tick, reason=reason)
    return replace(d, status=status, events=events)


def decision_is_active(d: GovernanceDecision, *, tick: int) -> bool:
    if type(tick) is not int or tick < 0:
        raise GovernanceError("tick must be non-negative")
    if (d.status not in {"APPROVED", "APPROVED_WITH_CONDITIONS"}
            or tick < d.effective_tick
            or (d.expires_tick is not None and tick >= d.expires_tick)):
        return False
    state = d.status
    for event in d.events[1:]:
        if event.tick > tick:
            break
        state = event.kind.removeprefix("DECISION_")
    return state in {"APPROVED", "APPROVED_WITH_CONDITIONS"}


# BP07 promotion review is a BP30 governance service. All reviewers and officeholders
# are NPCs; the NPC Director records their actions. The player remains the only
# human-controlled actor. This compact runtime is deliberately in-memory.
from typing import Iterable

PROMOTION_REVIEW_GROUNDS = frozenset({
    "material_procedural_error",
    "misapplication_of_policy",
    "material_factual_or_evidential_error",
    "bias_or_conflict",
    "unreasoned_or_irrational_outcome",
    "new_material_evidence",
})
PROMOTION_REVIEW_OUTCOMES = frozenset({
    "upheld", "corrected", "remitted", "substituted", "rejected",
})
PROMOTION_HANDOVER_OWNERS = frozenset({"BP05", "BP06", "BP08", "BP32", "BP42", "BP44"})


@dataclass(frozen=True, slots=True)
class PromotionReviewEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str
    target_ref: str | None = None


@dataclass(frozen=True, slots=True)
class PromotionReviewCase:
    review_id: str
    promotion_decision_ref: str
    candidate_ref: str
    notice_ref: str
    reviewer_ref: str
    notice_tick: int
    filed_tick: int
    filing_deadline_tick: int
    determination_deadline_tick: int
    grounds: tuple[str, ...]
    evidence_refs: tuple[str, ...]
    required_handover_owners: tuple[str, ...]
    status: str
    outcome: str | None
    remedy_ref: str | None
    stay_until_tick: int | None
    handover_acks: tuple[tuple[str, str], ...]
    events: tuple[PromotionReviewEvent, ...]


def _review_event(case: PromotionReviewCase, *, event_id: str, kind: str,
                  actor_ref: str, tick: int, reason: str,
                  target_ref: str | None = None) -> tuple[PromotionReviewEvent, ...]:
    eid, actor, why = _req(event_id, "event_id"), _actor(actor_ref), _req(reason, "reason")
    last = case.events[-1].tick if case.events else case.filed_tick
    if type(tick) is not int or tick < last:
        raise GovernanceError("review event tick must be monotonic and non-negative")
    if any(event.event_id == eid for event in case.events):
        raise GovernanceError("review event IDs must be unique")
    return case.events + (PromotionReviewEvent(eid, kind, actor, tick, why, target_ref),)


def file_promotion_review(*, review_id: str, promotion_decision_ref: str,
                          candidate_ref: str, notice_ref: str,
                          original_panel_refs: Iterable[str],
                          excluded_refs: Iterable[str] = (), reviewer_ref: str,
                          notice_tick: int, filed_tick: int, filing_deadline_tick: int,
                          determination_deadline_tick: int,
                          grounds: Iterable[str], evidence_refs: Iterable[str],
                          required_handover_owners: Iterable[str],
                          actor_ref: str, event_id: str, reason: str) -> PromotionReviewCase:
    """File a time-bounded NPC/player review without changing the promotion outcome."""
    rid = _req(review_id, "review_id")
    decision = _req(promotion_decision_ref, "promotion_decision_ref")
    candidate = _req(candidate_ref, "candidate_ref")
    notice = _req(notice_ref, "notice_ref")
    reviewer = _req(reviewer_ref, "reviewer_ref")
    actor = _actor(actor_ref)
    if candidate == "player":
        if actor != "player":
            raise PermissionError("only the player may request review of their own promotion decision")
    elif not actor.startswith("npc-director:"):
        raise PermissionError("NPC promotion review requests are administered by the NPC Director")
    if not reviewer.startswith("npc:"):
        raise GovernanceError("independent reviewer must be an NPC")
    panel = tuple(_req(item, "original panel member") for item in original_panel_refs)
    excluded = tuple(_req(item, "excluded participant") for item in excluded_refs)
    if reviewer in set(panel) | set(excluded) | {candidate}:
        raise GovernanceError("reviewer must be independent of the candidate, original panel and excluded participants")
    if any(type(value) is not int for value in (notice_tick, filed_tick, filing_deadline_tick, determination_deadline_tick)):
        raise GovernanceError("notice, filing and review deadline ticks must be integers")
    if (notice_tick < 0 or filed_tick < notice_tick
            or filing_deadline_tick < notice_tick
            or determination_deadline_tick < filing_deadline_tick):
        raise GovernanceError("review filing and determination ticks are inconsistent")
    if filed_tick > filing_deadline_tick:
        raise GovernanceError("promotion review filing deadline has passed")
    ground_values = tuple(dict.fromkeys(_req(item, "review ground") for item in grounds))
    if not ground_values or not set(ground_values).issubset(PROMOTION_REVIEW_GROUNDS):
        raise GovernanceError("review must cite at least one permitted, specific ground")
    evidence = tuple(dict.fromkeys(_req(item, "review evidence reference") for item in evidence_refs))
    if not evidence:
        raise GovernanceError("review requires evidence references")
    owners = tuple(dict.fromkeys(_req(item, "handover owner") for item in required_handover_owners))
    if not set(owners).issubset(PROMOTION_HANDOVER_OWNERS):
        raise GovernanceError("review handover contains an unsupported owner")
    case = PromotionReviewCase(
        rid, decision, candidate, notice, reviewer, notice_tick, filed_tick,
        filing_deadline_tick, determination_deadline_tick, ground_values, evidence, owners,
        "filed", None, None, None, (), (),
    )
    events = _review_event(case, event_id=event_id, kind="review_filed",
        actor_ref=actor, tick=filed_tick, reason=reason, target_ref=decision)
    return replace(case, events=events)


def order_promotion_review_stay(case: PromotionReviewCase, *, actor_ref: str,
                                tick: int, until_tick: int, authority_ref: str,
                                event_id: str, reason: str) -> PromotionReviewCase:
    """A stay is explicit and time-limited; filing alone never stays a decision."""
    if case.status != "filed":
        raise GovernanceError("a stay can only be ordered on a filed, undetermined review")
    _req(authority_ref, "stay authority reference")
    if type(until_tick) is not int or until_tick <= tick or until_tick > case.determination_deadline_tick:
        raise GovernanceError("review stay must expire after the order and no later than the determination deadline")
    events = _review_event(case, event_id=event_id, kind="stay_ordered",
        actor_ref=actor_ref, tick=tick, reason=reason, target_ref=authority_ref)
    return replace(case, status="stayed", stay_until_tick=until_tick, events=events)


def determine_promotion_review(case: PromotionReviewCase, *, reviewer_ref: str,
                               outcome: str, actor_ref: str, tick: int,
                               authority_ref: str, event_id: str, reason: str,
                               remedy_ref: str | None = None,
                               substitution_delegated: bool = False) -> PromotionReviewCase:
    """Record an independent review outcome; never edits rank/post history directly."""
    if case.status not in {"filed", "stayed"}:
        raise GovernanceError("promotion review is not open for determination")
    if _req(reviewer_ref, "reviewer_ref") != case.reviewer_ref:
        raise GovernanceError("only the appointed independent NPC reviewer may determine the review")
    _req(authority_ref, "review determination authority")
    if outcome not in PROMOTION_REVIEW_OUTCOMES:
        raise GovernanceError("unsupported promotion review outcome")
    if type(tick) is not int or tick < case.filed_tick or tick > case.determination_deadline_tick:
        raise GovernanceError("review determination is outside the permitted review window")
    if case.status == "stayed" and case.stay_until_tick is not None and tick > case.stay_until_tick:
        raise GovernanceError("review stay expired before determination")
    if outcome in {"corrected", "remitted", "substituted"}:
        _req(remedy_ref or "", "review remedy reference")
    if outcome == "substituted" and not substitution_delegated:
        raise GovernanceError("substituted promotion outcome requires explicit BP30 delegated authority")
    events = _review_event(case, event_id=event_id, kind="review_determined",
        actor_ref=actor_ref, tick=tick, reason=reason, target_ref=authority_ref)
    status = "handover_pending" if case.required_handover_owners else "complete"
    return replace(case, status=status, outcome=outcome,
                   remedy_ref=remedy_ref, events=events)


def acknowledge_promotion_review_handover(case: PromotionReviewCase, *,
                                           owner: str, handover_ref: str,
                                           actor_ref: str, tick: int,
                                           event_id: str, reason: str) -> PromotionReviewCase:
    """Close only after each affected blueprint acknowledges its linked handover."""
    if case.status not in {"handover_pending", "complete"}:
        raise GovernanceError("review handover cannot be acknowledged before determination")
    target = _req(owner, "handover owner")
    ref = _req(handover_ref, "handover reference")
    if target not in case.required_handover_owners:
        raise GovernanceError("blueprint is not a required recipient for this review")
    prior = dict(case.handover_acks)
    if target in prior:
        if prior[target] == ref:
            return case
        raise GovernanceError("handover owner already acknowledged a different reference")
    events = _review_event(case, event_id=event_id, kind="handover_acknowledged",
        actor_ref=actor_ref, tick=tick, reason=reason, target_ref=f"{target}:{ref}")
    acks = case.handover_acks + ((target, ref),)
    status = "complete" if set(dict(acks)) == set(case.required_handover_owners) else "handover_pending"
    return replace(case, handover_acks=acks, status=status, events=events)


def issue_promotion_review_notice(notification_service, *, review_id: str,
                                  promotion_decision_ref: str, candidate_ref: str,
                                  filing_deadline_tick: int, notice_tick: int,
                                  actor_ref: str):
    """Deliver the confidential in-game BP41 notice before a review is filed."""
    from runtime.bp41_notifications_reporting import DeliveryState, Priority

    actor = _actor(actor_ref)
    if type(notice_tick) is not int or notice_tick < 0:
        raise GovernanceError("notice tick must be non-negative")
    if type(filing_deadline_tick) is not int or filing_deadline_tick < notice_tick:
        raise GovernanceError("review filing deadline must follow notice delivery")
    recipient = _req(candidate_ref, "candidate_ref")
    actor_for_bp41 = "player:primary" if actor == "player" else actor
    notification = notification_service.create_notification(
        source_ref=_req(promotion_decision_ref, "promotion decision reference"),
        rule_id="bp07-promotion-review-notice",
        recipient_ref=recipient,
        priority=Priority.ADVISORY,
        title="Promotion decision — review route",
        body=(
            f"Decision {promotion_decision_ref} is available for review. "
            f"An independent NPC reviewer may consider the permitted BP07 grounds. "
            f"File by simulation tick {filing_deadline_tick}; this notice does not stay the decision."
        ),
        channel="in_game",
        actor_ref=actor_for_bp41,
        created_tick=notice_tick,
        idempotency_key=f"bp07-review-notice:{review_id}",
    )
    return notification_service.record_delivery(
        notification.notification_id, DeliveryState.DELIVERED,
        receipt_ref=f"in_game:bp07-review:{review_id}:{notification.notification_id}",
        actor_ref="service:bp41-delivery",
    )


def issue_promotion_review_handover_notifications(notification_service, *,
                                                   review_id: str,
                                                   outcome: str,
                                                   owners: Iterable[str],
                                                   notice_tick: int,
                                                   actor_ref: str):
    """Queue and confirm in-game owner notices; BP30 still records each owner acknowledgement."""
    from runtime.bp41_notifications_reporting import DeliveryState, Priority

    actor = _actor(actor_ref)
    if type(notice_tick) is not int or notice_tick < 0:
        raise GovernanceError("handover notification tick must be non-negative")
    owner_values = tuple(dict.fromkeys(_req(owner, "handover owner") for owner in owners))
    if not owner_values or not set(owner_values).issubset(PROMOTION_HANDOVER_OWNERS):
        raise GovernanceError("handover notifications require supported BP owners")
    actor_for_bp41 = "player:primary" if actor == "player" else actor
    delivered = []
    for owner in owner_values:
        notification = notification_service.create_notification(
            source_ref=f"BP07:promotion-review:{review_id}",
            rule_id="bp07-promotion-review-handover",
            recipient_ref=f"npc:owner:{owner}",
            priority=Priority.ADVISORY,
            title=f"BP07 promotion review handover — {owner}",
            body=f"Review {review_id} was determined as {outcome}. Please acknowledge the linked handover.",
            channel="in_game",
            actor_ref=actor_for_bp41,
            created_tick=notice_tick,
            idempotency_key=f"bp07-review-handover:{review_id}:{owner}",
        )
        delivered.append(notification_service.record_delivery(
            notification.notification_id, DeliveryState.DELIVERED,
            receipt_ref=f"in_game:bp07-review-handover:{review_id}:{owner}:{notification.notification_id}",
            actor_ref="service:bp41-delivery",
        ))
    return tuple(delivered)


def file_promotion_review_with_notice(notification_service, *, review_id: str,
                                      promotion_decision_ref: str, candidate_ref: str,
                                      original_panel_refs: Iterable[str],
                                      excluded_refs: Iterable[str] = (),
                                      reviewer_ref: str, notice_tick: int,
                                      filed_tick: int, filing_deadline_tick: int,
                                      determination_deadline_tick: int,
                                      grounds: Iterable[str], evidence_refs: Iterable[str],
                                      required_handover_owners: Iterable[str],
                                      actor_ref: str, event_id: str,
                                      reason: str) -> tuple[PromotionReviewCase, object]:
    """End-to-end BP41 notice delivery followed by BP30 review filing."""
    from runtime.bp41_notifications_reporting import DeliveryState

    notice = issue_promotion_review_notice(
        notification_service, review_id=review_id,
        promotion_decision_ref=promotion_decision_ref,
        candidate_ref=candidate_ref,
        filing_deadline_tick=filing_deadline_tick,
        notice_tick=notice_tick, actor_ref=actor_ref,
    )
    if notice.delivery_state != DeliveryState.DELIVERED:
        raise GovernanceError("review cannot be filed before confirmed in-game notice delivery")
    case = file_promotion_review(
        review_id=review_id,
        promotion_decision_ref=promotion_decision_ref,
        candidate_ref=candidate_ref,
        notice_ref=str(notice.notification_id),
        original_panel_refs=original_panel_refs,
        excluded_refs=excluded_refs,
        reviewer_ref=reviewer_ref,
        notice_tick=notice_tick,
        filed_tick=filed_tick,
        filing_deadline_tick=filing_deadline_tick,
        determination_deadline_tick=determination_deadline_tick,
        grounds=grounds,
        evidence_refs=evidence_refs,
        required_handover_owners=required_handover_owners,
        actor_ref=actor_ref, event_id=event_id, reason=reason,
    )
    return case, notice


def acknowledge_review_handover_with_notice(notification_service,
                                             case: PromotionReviewCase, *,
                                             notification_id, owner: str,
                                             recipient_ref: str, actor_ref: str,
                                             tick: int, event_id: str,
                                             reason: str) -> tuple[PromotionReviewCase, object]:
    """Record the NPC owner's BP41 acknowledgement and the linked BP30 handover ref."""
    from runtime.bp41_notifications_reporting import InteractionState

    notice = notification_service.interact(
        notification_id, recipient_ref, InteractionState.ACKNOWLEDGED,
        actor_ref=actor_ref,
    )
    updated = acknowledge_promotion_review_handover(
        case, owner=owner, handover_ref=str(notification_id),
        actor_ref=actor_ref, tick=tick, event_id=event_id, reason=reason,
    )
    return updated, notice


@dataclass(frozen=True, slots=True)
class AuthorityGrant:
    authority_ref: str
    holder_ref: str
    action: str
    scope_ref: str
    effective_from_tick: int
    expires_at_tick: int | None
    status: str
    events: tuple[GovernanceEvent, ...] = ()


@dataclass(frozen=True, slots=True)
class AuthorityRegister:
    grants: tuple[AuthorityGrant, ...] = ()


def grant_authority(register: AuthorityRegister, *, authority_ref: str,
                    holder_ref: str, action: str, scope_ref: str,
                    effective_from_tick: int, expires_at_tick: int | None,
                    actor_ref: str, tick: int, event_id: str,
                    reason: str) -> AuthorityRegister:
    if not isinstance(register, AuthorityRegister):
        raise GovernanceError("BP30 authority register is required")
    ref, holder = _req(authority_ref, "authority_ref"), _req(holder_ref, "holder_ref")
    action_value, scope = _req(action, "action"), _req(scope_ref, "scope_ref")
    if type(effective_from_tick) is not int or effective_from_tick < 0:
        raise GovernanceError("authority effective tick must be non-negative")
    if expires_at_tick is not None and (type(expires_at_tick) is not int or expires_at_tick <= effective_from_tick):
        raise GovernanceError("authority expiry must follow its effective tick")
    if type(tick) is not int or tick < effective_from_tick:
        raise GovernanceError("grant record tick cannot precede its effective tick")
    if any(x.authority_ref == ref for x in register.grants):
        raise GovernanceError("an active authority grant with this reference already exists")
    event = GovernanceEvent(_req(event_id, "event_id"), "AUTHORITY_GRANTED",
        _actor(actor_ref), tick, _req(reason, "reason"))
    if any(event.event_id == e.event_id for x in register.grants for e in x.events):
        raise GovernanceError("authority event IDs must be unique")
    grant = AuthorityGrant(ref, holder, action_value, scope, effective_from_tick,
        expires_at_tick, "ACTIVE", (event,))
    return AuthorityRegister(register.grants + (grant,))


def revoke_authority(register: AuthorityRegister, *, authority_ref: str,
                    actor_ref: str, tick: int, event_id: str,
                    reason: str) -> AuthorityRegister:
    grants = list(register.grants)
    index = next((i for i, x in enumerate(grants)
                  if x.authority_ref == authority_ref and x.status == "ACTIVE"), None)
    if index is None:
        raise GovernanceError("active authority grant not found")
    grant = grants[index]
    last = grant.events[-1].tick if grant.events else grant.effective_from_tick
    if type(tick) is not int or tick < last:
        raise GovernanceError("authority revocation tick must be monotonic")
    if any(event.event_id == event_id for x in grants for event in x.events):
        raise GovernanceError("authority event IDs must be unique")
    event = GovernanceEvent(_req(event_id, "event_id"), "AUTHORITY_REVOKED",
        _actor(actor_ref), tick, _req(reason, "reason"))
    grants[index] = replace(grant, status="REVOKED", events=grant.events + (event,))
    return AuthorityRegister(tuple(grants))


def require_governance_authority(register: AuthorityRegister, *,
                                 authority_ref: str, holder_ref: str,
                                 action: str, scope_ref: str, tick: int) -> AuthorityGrant:
    if type(tick) is not int or tick < 0:
        raise GovernanceError("authority check tick must be non-negative")
    durable_check = getattr(register, "require_authority", None)
    if callable(durable_check):
        scope_kind = scope_ref.split(":", 1)[0] if ":" in scope_ref else "generic"
        durable_check(
            authority_ref=authority_ref, actor_ref=holder_ref,
            action=action, scope_ref=scope_ref, tick=tick,
            scope_kind=scope_kind,
        )
        # The durable resolver has already checked decision, holder, action,
        # scope, effective dates and revocation against BP30's source tables.
        return AuthorityGrant(
            authority_ref, holder_ref, action, scope_ref, 0, None, "ACTIVE", (),
        )
    if not isinstance(register, AuthorityRegister):
        raise PermissionError("a BP30 authority register or trusted durable resolver is required")
    grant = next((x for x in register.grants
        if x.authority_ref == authority_ref and x.holder_ref == holder_ref
        and x.action == action and x.scope_ref in {scope_ref, "*"}), None)
    if grant is None or grant.status not in {"ACTIVE", "REVOKED"}:
        raise PermissionError("BP30 authority does not cover this holder, action and scope")
    if tick < grant.effective_from_tick or (grant.expires_at_tick is not None and tick >= grant.expires_at_tick):
        raise PermissionError("BP30 authority is not effective at this tick")
    if any(e.kind == "AUTHORITY_REVOKED" and e.tick <= tick for e in grant.events):
        raise PermissionError("BP30 authority has been revoked")
    return grant
