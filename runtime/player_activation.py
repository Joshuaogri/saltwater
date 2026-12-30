"""Atomic accepted-recruit player identity and session activation (PKG-004)."""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta
from typing import Callable
from uuid import UUID

from runtime.postgres_sessions import IssuedGameSession, PostgresSessionLifecycle


class PlayerActivationError(RuntimeError):
    """Accepted-player identity activation failed closed."""


@dataclass(frozen=True, slots=True)
class ActivatedPlayer:
    player_id: UUID
    principal_id: UUID
    person_id: int
    session: IssuedGameSession


class PostgresPlayerActivationService:
    """Bind a resolved player principal to an accepted recruit and issue a session.

    The identity-binding SQL function and session insert execute on one shared
    connection/transaction. Any error rolls back both changes.
    """

    def __init__(self, connect: Callable, sessions: PostgresSessionLifecycle | None = None):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect
        self._sessions = sessions or PostgresSessionLifecycle(connect)

    def activate(
        self,
        principal_id: UUID,
        player_id: UUID,
        *,
        lifetime: timedelta = timedelta(hours=12),
        authentication_strength: str = "standard",
        now: datetime | None = None,
    ) -> ActivatedPlayer:
        if not isinstance(principal_id, UUID) or not isinstance(player_id, UUID):
            raise TypeError("principal_id and player_id must be UUID values")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_player.bind_accepted_identity(%s,%s)",
                        (principal_id, player_id),
                    )
                    row = cur.fetchone()
                    if row is None or row[0] is None:
                        raise PlayerActivationError("identity binding returned no canonical person")
                    person_id = int(row[0])
                    session = self._sessions.issue_in_transaction(
                        cur,
                        principal_id,
                        lifetime=lifetime,
                        active_person_id=person_id,
                        authentication_strength=authentication_strength,
                        now=now,
                    )
            return ActivatedPlayer(player_id, principal_id, person_id, session)
        except PlayerActivationError:
            raise
        except Exception as exc:
            raise PlayerActivationError(f"player activation failed: {exc}") from exc


@dataclass(frozen=True, slots=True)
class BootstrappedStandalonePlayer:
    player_id: UUID
    principal_id: UUID
    player_record_id: int
    session: IssuedGameSession


class PostgresStandalonePlayerBootstrapService:
    """Create a player principal/profile without creating a canonical person."""

    def __init__(self, connect: Callable, sessions: PostgresSessionLifecycle | None = None):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect
        self._sessions = sessions or PostgresSessionLifecycle(connect)

    def bootstrap(
        self, principal_id: UUID, player_id: UUID, *,
        display_name: str = "Winnersroadmap",
        lifetime: timedelta = timedelta(hours=12),
        now: datetime | None = None,
    ) -> BootstrappedStandalonePlayer:
        if not isinstance(principal_id, UUID) or not isinstance(player_id, UUID):
            raise TypeError("principal_id and player_id must be UUID values")
        if not isinstance(display_name, str) or not display_name.strip() or len(display_name.strip()) > 80:
            raise ValueError("display_name must contain 1-80 nonblank characters")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_auth.register_standalone_player(%s,%s,%s)",
                        (player_id, principal_id, display_name.strip()),
                    )
                    profile_row = cur.fetchone()
                    if profile_row is None or type(profile_row[0]) is not int:
                        raise RuntimeError("standalone player registration returned no profile ID")
                    player_record_id = profile_row[0]
                    # The registration SECURITY DEFINER function already locks and
                    # validates the principal in this transaction. The API role is
                    # intentionally SELECT-only on sw_auth.principal; FOR SHARE would
                    # additionally require UPDATE privilege and break bootstrap.
                    cur.execute(
                        """SELECT person_id FROM sw_auth.principal
                           WHERE principal_id=%s AND principal_kind='player'
                             AND status='active'""",
                        (principal_id,),
                    )
                    principal = cur.fetchone()
                    if principal is None or principal[0] is not None:
                        raise PermissionError("standalone player principal is not eligible")
                    session = self._sessions.issue_in_transaction(
                        cur, principal_id, lifetime=lifetime,
                        active_person_id=None, now=now,
                    )
            return BootstrappedStandalonePlayer(player_id, principal_id, player_record_id, session)
        except Exception as exc:
            raise PlayerActivationError("standalone player bootstrap failed") from exc
