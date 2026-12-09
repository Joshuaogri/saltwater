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
