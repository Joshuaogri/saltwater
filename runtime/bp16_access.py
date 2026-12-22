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


def require_source_read(policy: GameAccessPolicy, *, actor_ref: str,
                        source_ref: str, purpose: str) -> GameAccessDecision:
    """Require BP42 read permission for one source before it is cited or disclosed."""
    if not isinstance(policy, GameAccessPolicy):
        raise BP16AccessError("an authoritative BP42 game access policy is required")
    if not isinstance(source_ref, str) or not source_ref.strip():
        raise BP16AccessError("source reference is required")
    actor = _game_actor(actor_ref)
    try:
        return policy.require(actor, action="read",
            resource=f"source:{source_ref.strip()}", purpose=purpose)
    except GameAccessError as exc:
        raise BP16AccessError(str(exc)) from exc



def require_resource_asset_read(policy: GameAccessPolicy, *, actor_ref: str,
                                asset_ref: str, purpose: str) -> GameAccessDecision:
    """Require BP42 read permission for one serialized resource asset."""
    if not isinstance(policy, GameAccessPolicy):
        raise BP16AccessError("an authoritative BP42 game access policy is required")
    if not isinstance(asset_ref, str) or not asset_ref.strip():
        raise BP16AccessError("resource asset reference is required")
    actor = _game_actor(actor_ref)
    try:
        return policy.require(actor, action="read",
            resource=f"resource-asset:{asset_ref.strip()}", purpose=purpose)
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


_PROTECTED_OUTPUT_KEYS = frozenset({
    "hidden_truth", "perpetrator", "culprit", "accomplice",
    "generator_truth", "secret_solution", "bp14_truth",
})
_PROTECTED_IDENTITY_TERMS = (
    "hidden truth", "secret solution", "culprit", "perpetrator",
    "accomplice", "bp14",
)

# BP16 NPC dialogue is intentionally finite and neutral. Owner source records
# may contain allegations, but NPC-generated dialogue cannot improvise hints.
_NPC_DIALOGUE_TEMPLATES = {
    "task_assigned": "I have accepted the assigned investigative task.",
    "awaiting_authority": "I cannot proceed until the required authority is confirmed.",
    "source_unavailable": "The referenced source is unavailable.",
    "task_blocked": "The task is blocked because a required capability, access permission or resource is unavailable.",
    "progress_update": "The investigative work remains in progress; no conclusion is recorded.",
    "handover_received": "The handover has been received; outstanding tasks and handling restrictions remain in force.",
    "no_verified_result": "No verified result is available from this task.",
}


def _contains_protected_output(value):
    from collections.abc import Mapping
    if isinstance(value, str):
        lowered = value.casefold()
        return any(term in lowered for term in _PROTECTED_IDENTITY_TERMS)
    if isinstance(value, Mapping):
        return any(str(key).strip().lower() in _PROTECTED_OUTPUT_KEYS
                   or _contains_protected_output(child)
                   for key, child in value.items())
    if isinstance(value, (list, tuple)):
        return any(_contains_protected_output(child) for child in value)
    return False


def prepare_investigation_output(policy: GameAccessPolicy, *, actor_ref: str,
                                 investigation_id: str, channel: str,
                                 purpose: str, payload,
                                 source_refs: tuple[str, ...] = ()):
    """Single BP42-gated output boundary for dialogue, search and derived outputs.

    Reports, notifications, exports and visualisations use BP42's export action;
    direct dialogue and search use read. The gateway rejects protected-truth
    fields recursively and returns a detached JSON-safe value.
    """
    import json

    actions = {
        "dialogue": "read",
        "search": "read",
        "count": "read",
        "cache": "read",
        "media": "export",
        "report": "export",
        "notification": "export",
        "export": "export",
        "visualization": "export",
    }
    if channel not in actions:
        raise BP16AccessError("unsupported BP16 output channel")
    require_investigation_access(policy, actor_ref=actor_ref,
        action=actions[channel], investigation_id=investigation_id,
        purpose=purpose)
    if not isinstance(source_refs, tuple) or any(
        not isinstance(ref, str) or not ref.strip() for ref in source_refs
    ) or len(source_refs) != len(set(source_refs)):
        raise BP16AccessError("output source references must be unique non-empty strings")
    source_required_channels = {"dialogue", "search", "count", "cache", "media", "report",
                                "notification", "export", "visualization"}
    if channel in source_required_channels and not source_refs:
        raise BP16AccessError("this output channel requires explicit source references")
    actor = _game_actor(actor_ref)
    if source_refs:
        try:
            policy.require_sources(
                actor, tuple(source_refs), action="read",
                purpose=f"investigation_output_source:{channel}",
            )
        except GameAccessError as exc:
            raise BP16AccessError("BP42 denied an investigative output source") from exc
    if channel == "dialogue" and (
        actor_ref == "npc-director" or actor_ref.startswith("npc-director:")
    ):
        if not isinstance(payload, dict) or set(payload) != {"dialogue_code"}:
            raise BP16AccessError(
                "NPC dialogue must use an approved neutral dialogue code; free text is not permitted"
            )
        dialogue_code = payload.get("dialogue_code")
        if not isinstance(dialogue_code, str) or dialogue_code not in _NPC_DIALOGUE_TEMPLATES:
            raise BP16AccessError("NPC dialogue code is not approved")
        payload = {
            "dialogue_code": dialogue_code,
            "message": _NPC_DIALOGUE_TEMPLATES[dialogue_code],
        }
    if _contains_protected_output(payload):
        raise BP16AccessError("protected occurrence truth cannot enter an investigative output")
    try:
        encoded = json.dumps(payload, sort_keys=True, separators=(",", ":"),
                             allow_nan=False)
        if len(encoded.encode("utf-8")) > 32768:
            raise BP16AccessError("investigative output exceeds 32 KiB")
        return json.loads(encoded)
    except (TypeError, ValueError) as exc:
        if isinstance(exc, BP16AccessError):
            raise
        raise BP16AccessError("investigative output must be finite JSON data") from exc
