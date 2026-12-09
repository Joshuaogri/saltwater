"""BP16 access gateway backed by BP42's default-deny game access policy."""
from __future__ import annotations

from runtime.bp42_game_access import (
    GameAccessPolicy, GameActor, GameActorKind, GameAccessDecision,
    GameAccessError,
)

class BP16AccessError(PermissionError):
    """BP16 access was denied or could not be represented safely."""

def _game_actor(actor_ref: str) -> GameActor:
    if actor_ref == "player":
        return GameActor("player:primary", GameActorKind.PLAYER)
    if isinstance(actor_ref, str) and actor_ref.startswith("npc-director:") and actor_ref[13:].strip():
        return GameActor(actor_ref, GameActorKind.NPC_DIRECTOR)
    raise BP16AccessError("BP16 actor must be the player or an NPC Director actor")

def require_investigation_access(policy: GameAccessPolicy, *, actor_ref: str,
                                 action: str, investigation_id: str,
                                 purpose: str) -> GameAccessDecision:
    """Authorize a single scoped BP16 action; BP42 records allow and deny decisions."""
    if not isinstance(policy, GameAccessPolicy):
        raise BP16AccessError("an authoritative BP42 game access policy is required")
    if not isinstance(investigation_id, str) or not investigation_id.strip():
        raise BP16AccessError("investigation ID is required")
    if action not in {"read", "write", "dispatch_specialist", "review", "export", "share_source"}:
        raise BP16AccessError("unsupported BP16 access action")
    actor = _game_actor(actor_ref)
    try:
        return policy.require(actor, action=action,
            resource=f"investigation:{investigation_id.strip()}", purpose=purpose)
    except GameAccessError as exc:
        raise BP16AccessError(str(exc)) from exc


def require_source_owner_share(policy: GameAccessPolicy, *, actor_ref: str,
                               source_ref: str) -> GameAccessDecision:
    """Require an explicit BP42 source-owner grant before cross-case sharing."""
    if not isinstance(policy, GameAccessPolicy):
        raise BP16AccessError("an authoritative BP42 game access policy is required")
    if not isinstance(source_ref, str) or not source_ref.strip():
        raise BP16AccessError("source reference is required")
    actor = _game_actor(actor_ref)
    try:
        return policy.require(actor, action="share_source",
            resource=f"source:{source_ref.strip()}", purpose="source_owner_permission")
    except GameAccessError as exc:
        raise BP16AccessError(str(exc)) from exc
