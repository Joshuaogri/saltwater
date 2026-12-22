"""Player-controlled BP05 Chief renewal response service."""
from __future__ import annotations

from dataclasses import dataclass
from uuid import UUID


class ChiefRenewalDecisionError(RuntimeError):
    """A player cannot view or decide the current Chief renewal offer."""


@dataclass(frozen=True, slots=True)
class PendingChiefRenewal:
    term_id: UUID
    due_tick: int
    offer_reason: str


class PostgresPlayerChiefRenewalService:
    """Use BP42-scoped database functions for player-bound Chief renewal."""

    def __init__(self, connect, player_id: str):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        try:
            self._player_id = UUID(str(player_id))
        except (TypeError, ValueError) as exc:
            raise ValueError("player_id must be a canonical UUID") from exc
        self._connect = connect

    def pending_offer(self) -> PendingChiefRenewal | None:
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT term_id,due_tick,offer_reason
                        FROM sw_police.player_chief_renewal_offer(%s)
                        """,
                        (self._player_id,),
                    )
                    rows = cur.fetchall()
        except Exception as exc:
            raise ChiefRenewalDecisionError("Chief renewal offer could not be read") from exc
        finally:
            conn.close()
        if len(rows) > 1:
            raise ChiefRenewalDecisionError(
                "More than one active Chief renewal offer is bound to this player"
            )
        if not rows:
            return None
        term_id, due_tick, reason = rows[0]
        return PendingChiefRenewal(UUID(str(term_id)), int(due_tick), str(reason))

    def respond(self, decision: str) -> int:
        if decision not in {"accept", "reject"}:
            raise ValueError("decision must be accept or reject")
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_police.respond_to_player_chief_renewal(%s,%s)",
                        (self._player_id, decision),
                    )
                    event_id = cur.fetchone()[0]
        except Exception as exc:
            message = str(exc)
            if "no current Chief renewal offer" in message:
                raise ChiefRenewalDecisionError(
                    "There is no Chief renewal offer pending for your character."
                ) from exc
            if "no active authenticated personnel binding" in message:
                raise ChiefRenewalDecisionError(
                    "Your character is not the incumbent Chief."
                ) from exc
            raise ChiefRenewalDecisionError(
                "The renewal decision was not recorded; the offer remains available for retry."
            ) from exc
        finally:
            conn.close()
        return int(event_id)
