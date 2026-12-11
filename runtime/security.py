"""Fail-closed actor authorization and central hidden-truth reveal gate.

The verifier and audit sink are deployment adapters. No identity provider,
credential format, secret store or player account is assumed by this module.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timezone
from enum import StrEnum
from typing import Protocol
from uuid import UUID

from runtime.bp01_foundations import is_exact_hidden_truth_reveal_trigger


class PrincipalKind(StrEnum):
    PLAYER = "player"
    OFFICER = "officer"
    ADMINISTRATOR = "administrator"
    OPERATOR = "operator"
    DEVELOPER = "developer"
    SERVICE = "service"
    SYSTEM = "system"
    TEST = "test"


class PrincipalStatus(StrEnum):
    ACTIVE = "active"
    SUSPENDED = "suspended"
    LOCKED = "locked"
    DISABLED = "disabled"


class SessionStatus(StrEnum):
    ACTIVE = "active"
    RESTRICTED = "restricted"
    EXPIRED = "expired"
    REVOKED = "revoked"
    TERMINATED = "terminated"


class Effect(StrEnum):
    ALLOW = "allow"
    DENY = "deny"


@dataclass(frozen=True, slots=True)
class VerifiedSession:
    session_id: UUID
    principal_id: UUID
    principal_kind: PrincipalKind
    principal_status: PrincipalStatus
    session_status: SessionStatus
    issued_at: datetime
    expires_at: datetime
    roles: frozenset[str] = frozenset()
    active_person_id: int | None = None
    authentication_strength: str = "standard"
    policy_version: str = "1"
    correlation_id: UUID | None = None


class SessionVerifier(Protocol):
    """Trusted adapter verifies opaque credentials and revocation state."""

    def verify(self, credential: str) -> VerifiedSession | None: ...


@dataclass(frozen=True, slots=True)
class Grant:
    action: str
    resource_pattern: str
    purpose: str
    effect: Effect
    principal_id: UUID | None = None
    principal_kind: PrincipalKind | None = None
    role: str | None = None
    expires_at: datetime | None = None

    def __post_init__(self):
        if not self.action or not self.resource_pattern or not self.purpose:
            raise ValueError("grant action, resource and purpose are required")
        if self.principal_id is None and self.principal_kind is None and self.role is None:
            raise ValueError("grant must identify a principal, principal kind or role")


@dataclass(frozen=True, slots=True)
class AuthorizationDecision:
    allowed: bool
    reason: str
    principal_id: UUID | None
    session_id: UUID | None
    action: str
    resource: str
    purpose: str
    policy_version: str
    decided_at: datetime
    active_person_id: int | None = None


@dataclass(frozen=True, slots=True)
class SecurityAuditRecord:
    principal_id: UUID | None
    session_id: UUID | None
    action: str
    resource: str
    purpose: str
    allowed: bool
    reason: str
    policy_version: str
    decided_at: datetime


class AuditSink(Protocol):
    def append(self, record: SecurityAuditRecord) -> None: ...


class GrantProvider(Protocol):
    """Load grants for a decision using the verified session and request scope."""

    def matching(
        self,
        *,
        session: VerifiedSession,
        action: str,
        resource: str,
        purpose: str,
        at: datetime,
    ) -> tuple[Grant, ...]: ...


class LegacyGrantProvider(Protocol):
    """Compatibility protocol for in-memory or test grant collections."""

    def load(self, at: datetime) -> tuple[Grant, ...]: ...


@dataclass
class InMemoryAuditSink:
    """Test-only sink. Production requires a durable append-only implementation."""

    records: list[SecurityAuditRecord] = field(default_factory=list)

    def append(self, record: SecurityAuditRecord) -> None:
        self.records.append(record)


def _resource_matches(pattern: str, resource: str) -> bool:
    if pattern == resource:
        return True
    if pattern.endswith("*"):
        return resource.startswith(pattern[:-1])
    return False


def _is_hidden_truth_resource(resource: str) -> bool:
    value = resource.strip().casefold()
    return (
        value == "hidden_truth" or value.startswith("hidden_truth/")
        or value.startswith("hidden_truth:") or value == "hidden-truth"
        or value.startswith("hidden-truth/") or value.startswith("hidden-truth:")
    )


class AuthorizationService:
    """Default-deny authorization with explicit-deny precedence and audit."""

    def __init__(
        self,
        verifier: SessionVerifier,
        audit_sink: AuditSink,
        grants: tuple[Grant, ...] | GrantProvider | LegacyGrantProvider = (),
        *,
        policy_version: str = "1",
        step_up_actions: frozenset[str] | set[str] = frozenset(),
    ):
        self._verifier = verifier
        self._audit = audit_sink
        self._grants = grants
        self._policy_version = policy_version
        if not isinstance(step_up_actions, (set, frozenset)) or any(
            not isinstance(item, str) or not item.strip() for item in step_up_actions
        ):
            raise ValueError("step-up actions must be a set of non-empty action identifiers")
        self._step_up_actions = frozenset(item.strip() for item in step_up_actions)

    def filter_fields(self, credential: str, values: dict[str, object], *,
                     action: str, resource: str, purpose: str,
                     now: datetime | None = None) -> dict[str, object]:
        """Independently authorize each output field; omitted fields never leak."""
        import re
        if not isinstance(values, dict) or not isinstance(resource, str) or not resource.strip():
            raise ValueError("field projection requires a mapping and resource scope")
        visible: dict[str, object] = {}
        for name, value in values.items():
            if not isinstance(name, str) or re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", name) is None:
                raise ValueError("field names must be canonical identifiers")
            decision = self.decide(credential, action=action,
                resource=f"{resource}/field/{name}", purpose=purpose, now=now)
            if decision.allowed:
                visible[name] = value
        return visible

    def require_fields(self, credential: str, field_names: tuple[str, ...], *,
                       action: str, resource: str, purpose: str,
                       now: datetime | None = None) -> tuple[str, ...]:
        """Require all requested fields; fail closed on the first denied field."""
        import re
        if not isinstance(field_names, tuple) or not field_names:
            raise ValueError("an explicit non-empty field tuple is required")
        allowed: list[str] = []
        for name in field_names:
            if not isinstance(name, str) or re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", name) is None:
                raise ValueError("field names must be canonical identifiers")
            decision = self.decide(credential, action=action,
                resource=f"{resource}/field/{name}", purpose=purpose, now=now)
            if not decision.allowed:
                raise PermissionError(f"BP42 denied field access: {name}")
            allowed.append(name)
        return tuple(allowed)
    def decide(
        self,
        credential: str,
        *,
        action: str,
        resource: str,
        purpose: str,
        now: datetime | None = None,
        reveal_trigger: str | None = None,
        expected_principal_id: UUID | None = None,
        expected_principal_kind: PrincipalKind | None = None,
    ) -> AuthorizationDecision:
        at = now or datetime.now(timezone.utc)
        verifier_unavailable = False
        try:
            session = self._verifier.verify(credential) if credential else None
        except Exception:
            session = None
            verifier_unavailable = True
        reason = "session_verifier_unavailable" if verifier_unavailable else "default_deny"
        allowed = False

        if not action or not resource or not purpose:
            reason = "incomplete_request"
        elif session is None:
            reason = "session_verifier_unavailable" if verifier_unavailable else "invalid_or_unverifiable_session"
        elif expected_principal_id is not None and session.principal_id != expected_principal_id:
            reason = "principal_mismatch"
        elif expected_principal_kind is not None and session.principal_kind != expected_principal_kind:
            reason = "principal_kind_mismatch"
        elif session.principal_status != PrincipalStatus.ACTIVE:
            reason = "principal_not_active"
        elif session.session_status != SessionStatus.ACTIVE:
            reason = "session_not_active"
        elif at.tzinfo is None or session.expires_at.tzinfo is None or session.issued_at.tzinfo is None:
            reason = "invalid_security_time"
        elif at < session.issued_at or at >= session.expires_at:
            reason = "session_outside_validity_window"
        elif action in self._step_up_actions and session.authentication_strength != "strong":
            reason = "step_up_authentication_required"
        elif _is_hidden_truth_resource(resource) and action != "reveal_hidden_truth":
            # A broad read/search/list grant can never override the central
            # hidden-truth firewall, even if it matches this resource.
            reason = "hidden_truth_requires_exact_player_trigger"
        elif action == "reveal_hidden_truth" and (
            session.principal_kind != PrincipalKind.PLAYER or not is_exact_hidden_truth_reveal_trigger(reveal_trigger)
        ):
            reason = "hidden_truth_requires_exact_player_trigger"
        else:
            try:
                if hasattr(self._grants, "matching"):
                    effective_grants = self._grants.matching(
                        session=session,
                        action=action,
                        resource=resource,
                        purpose=purpose,
                        at=at,
                    )
                elif hasattr(self._grants, "load"):
                    effective_grants = self._grants.load(at)
                else:
                    effective_grants = self._grants
                matching = [
                    grant for grant in effective_grants
                    if grant.action == action
                    and _resource_matches(grant.resource_pattern, resource)
                    and grant.purpose == purpose
                    and (grant.expires_at is None or (grant.expires_at.tzinfo is not None and at < grant.expires_at))
                    and (grant.principal_id is None or grant.principal_id == session.principal_id)
                    and (grant.principal_kind is None or grant.principal_kind == session.principal_kind)
                    and (grant.role is None or grant.role in session.roles)
                ]
            except Exception:
                matching = None
                reason = "policy_provider_unavailable"
            if matching is not None:
                if any(grant.effect == Effect.DENY for grant in matching):
                    reason = "explicit_deny"
                elif any(grant.effect == Effect.ALLOW for grant in matching):
                    allowed = True
                    reason = "explicit_allow"
                else:
                    reason = "no_matching_grant"

        decision = AuthorizationDecision(
            allowed=allowed,
            reason=reason,
            principal_id=session.principal_id if session else None,
            session_id=session.session_id if session else None,
            action=action,
            resource=resource,
            purpose=purpose,
            policy_version=session.policy_version if session else self._policy_version,
            decided_at=at,
            active_person_id=session.active_person_id if session else None,
        )
        audit = SecurityAuditRecord(
            principal_id=decision.principal_id,
            session_id=decision.session_id,
            action=action,
            resource=resource,
            purpose=purpose,
            allowed=allowed,
            reason=reason,
            policy_version=decision.policy_version,
            decided_at=at,
        )
        try:
            self._audit.append(audit)
        except Exception:
            # A protected action must fail closed if its audit cannot be recorded.
            return AuthorizationDecision(
                allowed=False,
                reason="audit_unavailable",
                principal_id=decision.principal_id,
                session_id=decision.session_id,
                action=action,
                resource=resource,
                purpose=purpose,
                policy_version=decision.policy_version,
                decided_at=at,
                active_person_id=decision.active_person_id,
            )
        return decision
