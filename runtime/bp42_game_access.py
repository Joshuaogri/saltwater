"""BP42 compact game-actor permission boundary.

This is fictional in-game authorization, not account authentication. There is one human
player; all other characters are NPCs controlled through the NPC Director. Provider-backed
human login and durable policy storage are separate deployment concerns and are not implied.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
from enum import StrEnum
from threading import RLock
import re


class GameAccessError(ValueError):
    pass


class GameActorKind(StrEnum):
    PLAYER = "player"
    NPC_DIRECTOR = "npc_director"


@dataclass(frozen=True, slots=True)
class GameActor:
    ref: str
    kind: GameActorKind

    def __post_init__(self) -> None:
        if not isinstance(self.kind, GameActorKind):
            raise GameAccessError("game actor kind must be registered")
        prefix = "player:" if self.kind == GameActorKind.PLAYER else "npc-director:"
        if (not isinstance(self.ref, str)
                or re.fullmatch(re.escape(prefix) + r"[A-Za-z0-9][A-Za-z0-9:._-]{0,114}", self.ref) is None):
            raise GameAccessError("actor reference does not match its game actor kind")


@dataclass(frozen=True, slots=True)
class GameGrant:
    actor_kind: GameActorKind
    action: str
    resource_pattern: str
    purpose: str
    allowed: bool = True


@dataclass(frozen=True, slots=True)
class GameAccessDecision:
    actor_ref: str
    action: str
    resource: str
    purpose: str
    allowed: bool
    reason: str
    policy_version: str
    decided_at: datetime


@dataclass
class InMemoryGameAccessAudit:
    records: list[GameAccessDecision]

    def __init__(self) -> None:
        self.records = []

    def append(self, decision: GameAccessDecision) -> None:
        self.records.append(decision)


def _matches(pattern: str, resource: str) -> bool:
    return pattern == resource or (pattern.endswith("*") and resource.startswith(pattern[:-1]))


class GameAccessPolicy:
    """Explicit allow-list, deny precedence and immutable decision history."""

    def __init__(self, grants: tuple[GameGrant, ...], audit: InMemoryGameAccessAudit,
                 policy_version: str = "game-1") -> None:
        if not policy_version:
            raise GameAccessError("policy version is required")
        self._grants = tuple(grants)
        self._audit = audit
        self._version = policy_version
        self._lock = RLock()

    def decide(self, actor: GameActor, *, action: str, resource: str,
               purpose: str, reveal_trigger: str | None = None,
               now: datetime | None = None) -> GameAccessDecision:
        at = now or datetime.now(timezone.utc)
        if not isinstance(actor, GameActor):
            raise GameAccessError("a typed game actor is required")
        if not all(isinstance(v, str) and v.strip() for v in (action, resource, purpose)):
            raise GameAccessError("action, resource and purpose are required")
        matching = [g for g in self._grants
                    if g.actor_kind == actor.kind and g.action == action
                    and g.purpose == purpose and _matches(g.resource_pattern, resource)]
        if action == "reveal_hidden_truth":
            from runtime.bp01_foundations import is_exact_hidden_truth_reveal_trigger
            if actor.kind != GameActorKind.PLAYER or not is_exact_hidden_truth_reveal_trigger(reveal_trigger):
                allowed, reason = False, "hidden_truth_requires_exact_player_trigger"
            elif any(not g.allowed for g in matching):
                allowed, reason = False, "explicit_deny"
            elif any(g.allowed for g in matching):
                allowed, reason = True, "explicit_allow"
            else:
                allowed, reason = False, "default_deny"
        elif any(not g.allowed for g in matching):
            allowed, reason = False, "explicit_deny"
        elif any(g.allowed for g in matching):
            allowed, reason = True, "explicit_allow"
        else:
            allowed, reason = False, "default_deny"
        decision = GameAccessDecision(actor.ref, action, resource, purpose, allowed,
                                      reason, self._version, at)
        with self._lock:
            self._audit.append(decision)
        return decision

    def require(self, actor: GameActor, *, action: str, resource: str,
                purpose: str, reveal_trigger: str | None = None) -> GameAccessDecision:
        decision = self.decide(actor, action=action, resource=resource, purpose=purpose,
                               reveal_trigger=reveal_trigger)
        if not decision.allowed:
            raise GameAccessError(f"game action denied: {decision.reason}")
        return decision

    def filter_fields(self, actor: GameActor, values: dict[str, object], *,
                     action: str, resource: str, purpose: str) -> dict[str, object]:
        """Return only independently authorised fields; row permission is insufficient."""
        if not isinstance(values, dict):
            raise GameAccessError("field projection must be a mapping")
        if not isinstance(resource, str) or not resource.strip():
            raise GameAccessError("field projection resource is required")
        permitted: dict[str, object] = {}
        for name, value in values.items():
            if (not isinstance(name, str) or
                    re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", name) is None):
                raise GameAccessError("field names must be canonical identifiers")
            decision = self.decide(actor, action=action,
                resource=f"{resource}/field/{name}", purpose=purpose)
            if decision.allowed:
                permitted[name] = value
        return permitted

    def require_fields(self, actor: GameActor, fields_to_read: tuple[str, ...], *,
                       action: str, resource: str, purpose: str) -> tuple[str, ...]:
        """Require every named field; one denial rejects the entire operation."""
        if not isinstance(fields_to_read, tuple) or not fields_to_read:
            raise GameAccessError("an explicit non-empty field tuple is required")
        allowed: list[str] = []
        for name in fields_to_read:
            if (not isinstance(name, str) or
                    re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", name) is None):
                raise GameAccessError("field names must be canonical identifiers")
            self.require(actor, action=action,
                resource=f"{resource}/field/{name}", purpose=purpose)
            allowed.append(name)
        return tuple(allowed)
    def authorizer(self):
        """Return the fail-closed BP41-compatible authorization callback.

        The callback accepts only the canonical player and NPC Director actor
        references. It does not create accounts for NPC characters.
        """
        def authorize(actor_ref: str, action: str, resource: str, purpose: str) -> bool:
            if not isinstance(actor_ref, str):
                return False
            if actor_ref.startswith("player:"):
                kind = GameActorKind.PLAYER
            elif actor_ref.startswith("npc-director:"):
                kind = GameActorKind.NPC_DIRECTOR
            else:
                return False
            try:
                actor = GameActor(actor_ref, kind)
                return self.decide(actor, action=action, resource=resource,
                                   purpose=purpose).allowed
            except (GameAccessError, TypeError, ValueError):
                return False
        return authorize
