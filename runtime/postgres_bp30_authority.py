"""PostgreSQL-backed BP30 authority resolver for governed gameplay operations.

The resolver reads only the SECURITY DEFINER decision_authorises contract.
It never grants, mutates, or caches authority; each action is checked against
the current durable governance state on a fresh database connection.
"""
from __future__ import annotations

from typing import Any, Callable


class PostgresBP30AuthorityError(PermissionError):
    """Durable BP30 authority could not be established."""


class PostgresBP30AuthorityResolver:
    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect


    def require_independent_execution(self, *, authority_ref: str, executor_ref: str,
                                       action: str, scope_ref: str, tick: int,
                                       scope_kind: str = "investigation") -> None:
        """Require an approved decision and a separately authorised executor.

        The durable BP30 decision must have distinct proposer, approver and
        executor identities; the authority grant must name the executor and
        match the exact action, scope and effective tick.
        """
        values = (authority_ref, executor_ref, action, scope_kind, scope_ref)
        if any(not isinstance(value, str) or not value.strip() for value in values):
            raise ValueError("BP30 execution identity, action and scope are required")
        if type(tick) is not int or tick < 0:
            raise ValueError("BP30 execution tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT sw_governance.decision_execution_authorises(
                             %s,%s,%s,%s,%s,%s
                           )""",
                        (authority_ref, executor_ref, action, scope_kind, scope_ref, tick),
                    )
                    row = cur.fetchone()
            if row is None or row[0] is not True:
                raise PostgresBP30AuthorityError(
                    "durable BP30 decision does not authorise an independent executor"
                )
        except PostgresBP30AuthorityError:
            raise
        except Exception as exc:
            raise PostgresBP30AuthorityError(
                "durable BP30 independent execution authority could not be verified"
            ) from exc


    def delegate_authority(self, *, session_id: str, parent_grant_id: str,
                           child_grant_id: str, recipient_ref: str,
                           effective_to_tick: int, source_ref: str,
                           idempotency_key: str,
                           subdelegation_allowed: bool = False) -> str:
        """Create a finite child grant under an explicitly delegable BP30 grant."""
        values = (session_id, parent_grant_id, child_grant_id, recipient_ref,
                  source_ref, idempotency_key)
        if any(not isinstance(value, str) or not value.strip() for value in values):
            raise ValueError("delegation session, grant IDs, recipient and provenance are required")
        if type(effective_to_tick) is not int or effective_to_tick < 0:
            raise ValueError("delegation expiry tick must be a non-negative integer")
        if type(subdelegation_allowed) is not bool:
            raise ValueError("subdelegation permission must be an explicit boolean")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT sw_governance.delegate_authority(
                             %s::uuid,%s,%s,%s,%s,%s,%s,%s
                           )""",
                        (session_id, parent_grant_id, child_grant_id, recipient_ref,
                         effective_to_tick, subdelegation_allowed, source_ref,
                         idempotency_key),
                    )
                    row = cur.fetchone()
            if row is None or not row[0]:
                raise PostgresBP30AuthorityError("durable BP30 delegation was not created")
            return str(row[0])
        except PostgresBP30AuthorityError:
            raise
        except Exception as exc:
            raise PostgresBP30AuthorityError(
                "durable BP30 delegation could not be verified or created"
            ) from exc

    def require_authority(self, *, authority_ref: str, actor_ref: str,
                          action: str, scope_ref: str, tick: int,
                          scope_kind: str = "investigation") -> None:
        values = (authority_ref, actor_ref, action, scope_kind, scope_ref)
        if any(not isinstance(value, str) or not value.strip() for value in values):
            raise ValueError("BP30 authority identity, action and scope are required")
        if type(tick) is not int or tick < 0:
            raise ValueError("BP30 authority tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT sw_governance.decision_authorises(
                             %s,%s,%s,%s,%s,%s
                           )""",
                        (authority_ref, actor_ref, action, scope_kind, scope_ref, tick),
                    )
                    row = cur.fetchone()
            if row is None or row[0] is not True:
                raise PostgresBP30AuthorityError(
                    "durable BP30 governance decision does not authorise this action"
                )
        except PostgresBP30AuthorityError:
            raise
        except Exception as exc:
            raise PostgresBP30AuthorityError(
                "durable BP30 authority could not be verified"
            ) from exc
