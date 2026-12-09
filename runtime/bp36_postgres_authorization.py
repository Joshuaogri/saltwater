"""BP36 adapter to Saltwater's durable BP42 session, grant and audit services.

The host supplies opaque credential resolvers. Actor labels are never accepted
as proof of identity: player references bind to player principals, while NPC
Director references bind to distinct BP42 service principals. NPCs themselves
do not receive login accounts or authentication sessions.
"""
from __future__ import annotations

from typing import Callable
from uuid import UUID

from runtime.security import AuthorizationService, PrincipalKind
from runtime.postgres_security import (
    PostgresAuditSink,
    PostgresGrantProvider,
    PostgresSessionVerifier,
)


class BP36PostgresAuthorizationError(RuntimeError):
    """The durable BP42 authorization boundary could not be composed or used."""


def create_bp36_postgres_authorizer(
    connect: Callable,
    credential_for_player: Callable[[str], str | None],
    credential_for_npc_director: Callable[[str], str | None] | None = None,
):
    """Build a fail-closed BP36 callback over durable BP42 authorization.

    The player resolver receives `player:<principal-uuid>`; the optional
    Director resolver receives `npc-director:<service-principal-uuid>`. Each
    must return an opaque credential held by the trusted host. BP42 verifies
    the credential against PostgreSQL and checks both expected principal UUID
    and kind. Grants are loaded per decision and every decision is durably
    audited. NPCs never receive these service credentials.
    """
    if not callable(connect):
        raise TypeError("trusted PostgreSQL connection factory required")
    if not callable(credential_for_player):
        raise TypeError("trusted player credential resolver required")

    authorization = AuthorizationService(
        PostgresSessionVerifier(connect),
        PostgresAuditSink(connect),
        PostgresGrantProvider(connect),
        policy_version="bp42-postgres",
    )

    def authorize(actor_kind: str, actor_ref: str, action: str,
                  resource: str, purpose: str) -> bool:
        if not isinstance(actor_ref, str):
            return False
        if actor_kind == "player":
            prefix = "player:"
            resolver = credential_for_player
            principal_kind = PrincipalKind.PLAYER
        elif actor_kind == "npc_director" and callable(credential_for_npc_director):
            prefix = "npc-director:"
            resolver = credential_for_npc_director
            principal_kind = PrincipalKind.SERVICE
        else:
            return False
        if not actor_ref.startswith(prefix):
            return False
        try:
            principal_id = UUID(actor_ref[len(prefix):])
        except (ValueError, TypeError, AttributeError):
            return False
        if str(principal_id) != actor_ref[len(prefix):]:
            return False
        try:
            credential = resolver(actor_ref)
        except Exception as exc:
            raise BP36PostgresAuthorizationError(
                "trusted BP42 credential resolver failed"
            ) from exc
        if not isinstance(credential, str) or not credential:
            return False
        decision = authorization.decide(
            credential,
            action=action,
            resource=resource,
            purpose=purpose,
            expected_principal_id=principal_id,
            expected_principal_kind=principal_kind,
        )
        return decision.allowed

    return authorize
