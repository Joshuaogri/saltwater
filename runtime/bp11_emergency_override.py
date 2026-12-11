"""BP11 emergency override gate joining BP30 authority and BP42 permissions.

The gate authorises a narrowly scoped BP11 override; it does not itself change CAD state.
The BP11 command that consumes the returned record remains responsible for its domain mutation.
"""
from __future__ import annotations

from dataclasses import dataclass, replace

from runtime.bp30_governance import GovernanceDecision, decision_is_active
from runtime.bp42_game_access import GameAccessPolicy, GameActor


class EmergencyOverrideError(ValueError):
    pass


@dataclass(frozen=True, slots=True)
class EmergencyOverrideReview:
    reviewer_ref: str
    reviewed_tick: int
    outcome: str
    reason: str


@dataclass(frozen=True, slots=True)
class EmergencyOverrideRecord:
    override_id: str
    actor_ref: str
    scope_ref: str
    purpose: str
    reason: str
    authority_decision_ref: str
    authority_ref: str
    effective_tick: int
    expires_tick: int
    access_policy_version: str
    review: EmergencyOverrideReview | None = None


def authorise_emergency_override(
    *,
    override_id: str,
    actor: GameActor,
    authority: GovernanceDecision,
    scope_ref: str,
    purpose: str,
    reason: str,
    tick: int,
    access_policy: GameAccessPolicy,
) -> EmergencyOverrideRecord:
    """Require a live BP30 approval and an explicit BP42 allow for this exact scope."""
    required = {
        "override_id": override_id,
        "scope_ref": scope_ref,
        "purpose": purpose,
        "reason": reason,
    }
    for field, value in required.items():
        if not isinstance(value, str) or not value.strip():
            raise EmergencyOverrideError(f"{field} is required")
    if not isinstance(actor, GameActor):
        raise EmergencyOverrideError("a typed BP42 game actor is required")
    if actor.ref not in {"player:primary", "npc-director:main"}:
        raise EmergencyOverrideError("only the canonical player or NPC Director may invoke an override")
    if type(tick) is not int or tick < 0:
        raise EmergencyOverrideError("tick must be a non-negative integer")
    if authority.decision_type != "BP11_EMERGENCY_OVERRIDE":
        raise EmergencyOverrideError("BP30 decision is not an emergency-override approval")
    if authority.scope_ref != scope_ref.strip():
        raise EmergencyOverrideError("BP30 approval does not cover this exact override scope")
    if authority.expires_tick is None:
        raise EmergencyOverrideError("BP30 emergency-override approval must have a bounded expiry")
    if not decision_is_active(authority, tick=tick):
        raise EmergencyOverrideError("BP30 emergency-override approval is not active")
    access = access_policy.require(
        actor,
        action="bp11.emergency_override.invoke",
        resource=f"bp11/emergency_override/{scope_ref.strip()}",
        purpose=purpose.strip(),
    )
    return EmergencyOverrideRecord(
        override_id=override_id.strip(),
        actor_ref=actor.ref,
        scope_ref=scope_ref.strip(),
        purpose=purpose.strip(),
        reason=reason.strip(),
        authority_decision_ref=authority.decision_id,
        authority_ref=authority.authority_ref,
        effective_tick=tick,
        expires_tick=authority.expires_tick,
        access_policy_version=access.policy_version,
    )


def review_emergency_override(
    record: EmergencyOverrideRecord,
    *,
    reviewer_ref: str,
    reviewed_tick: int,
    outcome: str,
    reason: str,
) -> EmergencyOverrideRecord:
    """Append the mandatory post-event review once, after the override was invoked."""
    if record.review is not None:
        raise EmergencyOverrideError("emergency override already has a post-event review")
    if not isinstance(reviewer_ref, str) or not reviewer_ref.strip():
        raise EmergencyOverrideError("independent reviewer reference is required")
    if reviewer_ref.strip() == record.actor_ref:
        raise EmergencyOverrideError("post-event reviewer must be independent of the invoking actor")
    if type(reviewed_tick) is not int or reviewed_tick <= record.effective_tick:
        raise EmergencyOverrideError("post-event review must occur after the override")
    if outcome not in {"CONFIRMED", "REVERSED", "NO_FURTHER_ACTION"}:
        raise EmergencyOverrideError("unsupported post-event review outcome")
    if not isinstance(reason, str) or not reason.strip():
        raise EmergencyOverrideError("review reason is required")
    return replace(record, review=EmergencyOverrideReview(
        reviewer_ref.strip(), reviewed_tick, outcome, reason.strip()
    ))
