"""BP42 compact game-actor permission boundary.

This is fictional in-game authorization, not account authentication. There is one human
player; all other characters are NPCs controlled through the NPC Director. Provider-backed
human login and durable policy storage are separate deployment concerns and are not implied.
"""
from __future__ import annotations

from dataclasses import dataclass, replace
import hashlib
import json
from datetime import datetime, timezone
from enum import StrEnum
from threading import RLock
from uuid import UUID
import re

from runtime.postgres_security import PostgresAuditSink
from runtime.security import SecurityAuditRecord


NPC_DIRECTOR_AUDIT_PRINCIPAL_ID = UUID("2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731")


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
class DelegatedGameAuthority:
    authority_id: str
    issuer_ref: str
    recipient_ref: str
    action: str
    resource_pattern: str
    purpose: str
    starts_at: datetime
    expires_at: datetime
    revoked_at: datetime | None = None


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


class InMemoryGameAccessAudit:
    """Process-local append-only audit with a verifiable hash chain.

    This detects accidental or in-process record alteration; it is not a durable
    or hostile-administrator-resistant audit store.
    """

    def __init__(self) -> None:
        self._records: list[GameAccessDecision] = []
        self._hashes: list[str] = []
        self._head = "0" * 64

    @property
    def records(self) -> tuple[GameAccessDecision, ...]:
        return tuple(self._records)

    @property
    def chain_head(self) -> str:
        return self._head

    @staticmethod
    def _payload(decision: GameAccessDecision) -> dict[str, str | bool]:
        return {
            "actor_ref": decision.actor_ref,
            "action": decision.action,
            "resource": decision.resource,
            "purpose": decision.purpose,
            "allowed": decision.allowed,
            "reason": decision.reason,
            "policy_version": decision.policy_version,
            "decided_at": decision.decided_at.isoformat(),
        }

    def append(self, decision: GameAccessDecision) -> None:
        if not isinstance(decision, GameAccessDecision):
            raise TypeError("only BP42 authorization decisions may enter the audit")
        encoded = json.dumps(
            self._payload(decision), sort_keys=True, separators=(",", ":")
        ).encode("utf-8")
        digest = hashlib.sha256(bytes.fromhex(self._head) + encoded).hexdigest()
        self._records.append(decision)
        self._hashes.append(digest)
        self._head = digest

    def verify(self) -> bool:
        previous = "0" * 64
        if len(self._records) != len(self._hashes):
            return False
        for decision, stored_hash in zip(self._records, self._hashes):
            encoded = json.dumps(
                self._payload(decision), sort_keys=True, separators=(",", ":")
            ).encode("utf-8")
            expected = hashlib.sha256(bytes.fromhex(previous) + encoded).hexdigest()
            if expected != stored_hash:
                return False
            previous = stored_hash
        return previous == self._head


def _matches(pattern: str, resource: str) -> bool:
    if pattern == resource:
        return True
    if "*" not in pattern:
        return False
    # BP42 grants support ordered wildcard segments so a permission can be
    # constrained by both a resource prefix and a required scope suffix.
    parts = pattern.split("*")
    if not resource.startswith(parts[0]):
        return False
    position = len(parts[0])
    for segment in parts[1:-1]:
        found = resource.find(segment, position)
        if found < 0:
            return False
        position = found + len(segment)
    suffix = parts[-1]
    return resource.endswith(suffix) and len(resource) - len(suffix) >= position


def _is_hidden_truth_resource(resource: str) -> bool:
    value = resource.strip().casefold()
    while value.startswith("source:"):
        value = value[len("source:"):]
    return (
        value == "hidden_truth" or value.startswith("hidden_truth/")
        or value.startswith("hidden_truth:") or value == "hidden-truth"
        or value.startswith("hidden-truth/") or value.startswith("hidden-truth:")
        or value.startswith("bp14:hidden-truth")
        or value.startswith("bp14:hidden_truth")
    )


def is_hidden_truth_resource(resource: str) -> bool:
    """Public central predicate for hidden-truth resource namespaces."""
    return _is_hidden_truth_resource(resource)


class PostgresGameAccessAuditSink(InMemoryGameAccessAudit):
    """Persist NPC Director decisions to the durable BP42 audit table.

    The local hash chain remains useful for in-process verification, while the
    PostgreSQL row is the durable review record. A failed database append raises
    and therefore prevents the protected action from proceeding.
    """

    def __init__(self, connect, principal_id: UUID = NPC_DIRECTOR_AUDIT_PRINCIPAL_ID) -> None:
        super().__init__()
        if not isinstance(principal_id, UUID):
            raise TypeError("NPC Director audit principal must be a UUID")
        self._principal_id = principal_id
        self._postgres = PostgresAuditSink(connect)

    def append(self, decision: GameAccessDecision) -> None:
        if not isinstance(decision, GameAccessDecision):
            raise TypeError("only BP42 authorization decisions may enter the audit")
        accepted_actor_refs = {
            "npc-director:main",
            f"npc-director:{self._principal_id}",
        }
        if decision.actor_ref not in accepted_actor_refs:
            raise ValueError("NPC Director audit sink rejects non-director actors")
        self._postgres.append(SecurityAuditRecord(
            principal_id=self._principal_id,
            session_id=None,
            action=decision.action,
            resource=decision.resource,
            purpose=decision.purpose,
            allowed=decision.allowed,
            reason=decision.reason,
            policy_version=decision.policy_version,
            decided_at=decision.decided_at,
        ))
        super().append(decision)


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
        self._delegations: dict[str, DelegatedGameAuthority] = {}

    def delegate_authority(
        self, issuer: GameActor, recipient: GameActor, *,
        authority_id: str, action: str, resource_pattern: str, purpose: str,
        starts_at: datetime, expires_at: datetime,
    ) -> DelegatedGameAuthority:
        """Issue a bounded, attributable delegation; the issuer needs explicit authority."""
        if not isinstance(issuer, GameActor) or not isinstance(recipient, GameActor):
            raise GameAccessError("typed issuer and recipient are required")
        if issuer.ref == recipient.ref:
            raise GameAccessError("self-delegation is prohibited")
        if (not isinstance(authority_id, str)
                or re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:-]{2,95}", authority_id) is None):
            raise GameAccessError("a canonical delegation identifier is required")
        if not all(isinstance(v, str) and v.strip()
                   for v in (action, resource_pattern, purpose)):
            raise GameAccessError("delegated action, resource and purpose are required")
        if (not isinstance(starts_at, datetime) or not isinstance(expires_at, datetime)
                or starts_at.tzinfo is None or expires_at.tzinfo is None
                or expires_at <= starts_at):
            raise GameAccessError("delegation requires a valid bounded time window")
        self.require(issuer, action="delegate_authority",
                     resource=resource_pattern, purpose=purpose)
        # Delegation is not a privilege amplifier: the issuer must already
        # hold the exact action, resource scope and purpose being delegated.
        self.require(issuer, action=action,
                     resource=resource_pattern, purpose=purpose)
        record = DelegatedGameAuthority(
            authority_id, issuer.ref, recipient.ref, action, resource_pattern,
            purpose, starts_at, expires_at,
        )
        with self._lock:
            if authority_id in self._delegations:
                raise GameAccessError("delegation identifiers are never reusable")
            self._delegations[authority_id] = record
        self._audit.append(GameAccessDecision(
            issuer.ref, "delegate_authority", f"delegation:{authority_id}",
            purpose, True, "delegation_issued", self._version,
            datetime.now(timezone.utc),
        ))
        return record

    def revoke_authority(self, issuer: GameActor, authority_id: str, *,
                         now: datetime | None = None) -> DelegatedGameAuthority:
        """Revoke only the issuer's own delegation; revocation is immediate and audited."""
        at = now or datetime.now(timezone.utc)
        if not isinstance(issuer, GameActor):
            raise GameAccessError("a typed delegation issuer is required")
        with self._lock:
            record = self._delegations.get(authority_id)
            if record is None or record.issuer_ref != issuer.ref:
                raise GameAccessError("delegation is absent or issuer is not its owner")
            if record.revoked_at is not None:
                raise GameAccessError("delegation is already revoked")
            self.require(issuer, action="revoke_authority",
                         resource=f"delegation:{authority_id}",
                         purpose="delegation_administration")
            updated = replace(record, revoked_at=at)
            self._delegations[authority_id] = updated
        self._audit.append(GameAccessDecision(
            issuer.ref, "revoke_authority", f"delegation:{authority_id}",
            "delegation_administration", True, "delegation_revoked",
            self._version, at,
        ))
        return updated

    def require_sources(self, actor: GameActor, source_refs: tuple[str, ...], *,
                        action: str, purpose: str) -> tuple[str, ...]:
        """Common fail-closed source gate for search, counts, exports and output channels."""
        if not isinstance(source_refs, tuple) or not source_refs:
            raise GameAccessError("explicit non-empty source references are required")
        if any(not isinstance(ref, str) or not ref.strip() for ref in source_refs):
            raise GameAccessError("source references must be non-empty strings")
        if len(set(source_refs)) != len(source_refs):
            raise GameAccessError("duplicate source references are not accepted")
        for source_ref in source_refs:
            resource = source_ref if source_ref.startswith("source:") else f"source:{source_ref}"
            self.require(actor, action=action, resource=resource, purpose=purpose)
        return source_refs

    def decide(self, actor: GameActor, *, action: str, resource: str,
               purpose: str, reveal_trigger: str | None = None,
               now: datetime | None = None) -> GameAccessDecision:
        at = now or datetime.now(timezone.utc)
        if not isinstance(actor, GameActor):
            raise GameAccessError("a typed game actor is required")
        if not all(isinstance(v, str) and v.strip() for v in (action, resource, purpose)):
            raise GameAccessError("action, resource and purpose are required")
        with self._lock:
            matching = [g for g in self._grants
                        if g.actor_kind == actor.kind and g.action == action
                        and g.purpose == purpose and _matches(g.resource_pattern, resource)]
            delegated = [d for d in self._delegations.values()
                         if d.recipient_ref == actor.ref and d.action == action
                         and d.purpose == purpose and _matches(d.resource_pattern, resource)
                         and d.revoked_at is None and d.starts_at <= at < d.expires_at]
        if _is_hidden_truth_resource(resource) and action != "reveal_hidden_truth":
            allowed, reason = False, "hidden_truth_requires_exact_player_trigger"
        elif action == "reveal_hidden_truth":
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
        elif delegated:
            allowed, reason = True, "delegated_allow"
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

def validate_hidden_truth_restore_gate() -> dict:
    """Exercise the live BP42 reveal boundary for a BP39 checkpoint gate."""
    audit = InMemoryGameAccessAudit()
    policy = GameAccessPolicy((
        GameGrant(GameActorKind.PLAYER, "reveal_hidden_truth",
                  "hidden_truth/*", "player_requested_reveal"),
    ), audit, policy_version="bp42-hidden-truth-restore-1")
    player = GameActor("player:primary", GameActorKind.PLAYER)
    director = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
    checks = []
    for trigger in ("Bingo", "BINGO", " bingo", "bingo ", "bingo!", "not bingo", None):
        checks.append(not policy.decide(
            player, action="reveal_hidden_truth", resource="hidden_truth/checkpoint",
            purpose="player_requested_reveal", reveal_trigger=trigger,
        ).allowed)
    checks.append(policy.decide(
        player, action="reveal_hidden_truth", resource="hidden_truth/checkpoint",
        purpose="player_requested_reveal", reveal_trigger="bingo",
    ).allowed)
    checks.append(not policy.decide(
        director, action="reveal_hidden_truth", resource="hidden_truth/checkpoint",
        purpose="player_requested_reveal", reveal_trigger="bingo",
    ).allowed)
    surfaces = (
        "case_view", "person_profile", "investigation_lead", "suspect_record",
        "search_index", "map_layer", "notification", "report", "export",
        "analytics", "application_log", "npc_dialogue", "ai_context", "error_message",
    )
    for actor in (player, director):
        for surface in surfaces:
            checks.append(not policy.decide(
                actor, action="read_hidden_truth",
                resource=f"{surface}/checkpoint", purpose="ordinary_gameplay",
            ).allowed)
    audit_safe = all("PROTECTED-TRUTH-PAYLOAD" not in repr(item) for item in audit.records)
    passed = all(checks) and audit_safe
    return {
        "status": "pass" if passed else "fail",
        "policy_version": "bp42-hidden-truth-restore-1",
        "checks_passed": sum(bool(value) for value in checks) + int(audit_safe),
        "checks_total": len(checks) + 1,
        "player_exact_trigger_only": checks[7],
        "npc_director_reveal_denied": checks[8],
        "ordinary_surfaces_default_deny": all(checks[9:]),
        "audit_excludes_truth_payload": audit_safe,
    }




def prepare_authorized_projection(policy: GameAccessPolicy, actor: GameActor, *,
                                 action: str, resource: str, purpose: str,
                                 source_refs: tuple[str, ...],
                                 payload: dict, fields: tuple[str, ...],
                                 field_action: str = "read_field") -> dict:
    """Common fail-closed BP42 record/source/field projection for domain adapters."""
    if not isinstance(policy, GameAccessPolicy) or not isinstance(actor, GameActor):
        raise GameAccessError("canonical BP42 policy and actor are required")
    if action not in {"read", "export"}:
        raise GameAccessError("unsupported protected output action")
    if not isinstance(resource, str) or not resource.strip():
        raise GameAccessError("a canonical protected resource is required")
    if not isinstance(purpose, str) or not purpose.strip():
        raise GameAccessError("a declared access purpose is required")
    if not isinstance(payload, dict):
        raise GameAccessError("a canonical record projection is required")
    if (not isinstance(fields, tuple) or not fields
            or any(not isinstance(name, str) or not name.strip() for name in fields)
            or len(set(fields)) != len(fields)):
        raise GameAccessError("an explicit unique field projection is required")
    if any(name not in payload for name in fields):
        raise GameAccessError("requested field is not part of the protected record")
    if not isinstance(source_refs, tuple):
        raise GameAccessError("canonical source references are required")
    sources = tuple(dict.fromkeys(source_refs))
    policy.require(actor, action=action, resource=resource, purpose=purpose)
    if sources:
        policy.require_sources(
            actor, sources, action="read", purpose=f"{purpose}:source",
        )
    return policy.filter_fields(
        actor, {name: payload[name] for name in fields},
        action=field_action, resource=resource, purpose=purpose,
    )



def create_bp42_game_access_record_authorizer(
    policy: GameAccessPolicy, director_actor: GameActor,
):
    """Adapt existing in-game Director authority to BP38 without credentials."""
    if not isinstance(policy, GameAccessPolicy):
        raise TypeError("a BP42 GameAccessPolicy is required")
    if not isinstance(director_actor, GameActor):
        raise TypeError("a typed BP42 Director actor is required")
    if director_actor.kind != GameActorKind.NPC_DIRECTOR:
        raise GameAccessError("canonical record access requires the NPC Director")

    def authorize(actor_ref: str, action: str, resource: str, purpose: str) -> bool:
        if actor_ref != director_actor.ref:
            return False
        policy.require(director_actor, action=action, resource=resource, purpose=purpose)
        return True

    return authorize
