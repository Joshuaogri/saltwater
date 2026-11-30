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
    """Expose only the active offer belonging to this authenticated player."""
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
                    cur.execute("""
                        SELECT t.term_id,e.effective_tick,e.reason
                        FROM sw_police.chief_term t
                        JOIN sw_police.personnel incumbent ON incumbent.personnel_id=t.personnel_id
                        JOIN sw_player.identity_binding binding
                          ON binding.person_id=incumbent.person_id AND binding.player_id=%s
                        JOIN sw_auth.principal principal
                          ON principal.principal_id=binding.principal_id
                         AND principal.person_id=binding.person_id
                         AND principal.principal_kind='player' AND principal.status='active'
                        JOIN sw_police.chief_term_event e
                          ON e.term_id=t.term_id AND e.event_kind='renewal_offered'
                        JOIN sw_runtime.state runtime ON runtime.singleton=1
                        WHERE runtime.state=2 AND runtime.player_present
                          AND runtime.world_tick=e.effective_tick
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_term_event decision
                            WHERE decision.term_id=t.term_id
                              AND decision.event_kind IN (
                                'renewal_accepted','renewal_rejected',
                                'term_ended_retirement','term_ended_terminal'
                              )
                          )
                        ORDER BY e.effective_tick DESC,e.chief_term_event_id DESC
                    """, (self._player_id,))
                    rows = cur.fetchall()
        except Exception as exc:
            raise ChiefRenewalDecisionError("Chief renewal offer could not be read") from exc
        finally:
            conn.close()
        if len(rows) > 1:
            raise ChiefRenewalDecisionError("More than one active Chief renewal offer is bound to this player")
        if not rows:
            return None
        term_id, due_tick, reason = rows[0]
        return PendingChiefRenewal(UUID(str(term_id)), int(due_tick), str(reason))

    def respond(self, decision: str) -> int:
        if decision not in {"accept", "reject"}:
            raise ValueError("decision must be accept or reject")
        offer = self.pending_offer()
        if offer is None:
            raise ChiefRenewalDecisionError("There is no Chief renewal offer pending for your character.")
        event_kind = "renewal_accepted" if decision == "accept" else "renewal_rejected"
        source_ref = f"bp05:chief-term-player-decision:{offer.term_id}:{decision}"
        reason = (
            "The player incumbent accepted the five-year Chief renewal offer."
            if decision == "accept"
            else "The player incumbent rejected the five-year Chief renewal offer."
        )
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute("""
                        SELECT binding.principal_id::text
                        FROM sw_police.chief_term t
                        JOIN sw_police.personnel incumbent ON incumbent.personnel_id=t.personnel_id
                        JOIN sw_player.identity_binding binding
                          ON binding.person_id=incumbent.person_id AND binding.player_id=%s
                        JOIN sw_auth.principal principal
                          ON principal.principal_id=binding.principal_id
                         AND principal.person_id=binding.person_id
                         AND principal.principal_kind='player' AND principal.status='active'
                        WHERE t.term_id=%s
                    """, (self._player_id, offer.term_id))
                    actor = cur.fetchone()
                    if actor is None:
                        raise ChiefRenewalDecisionError("Your character is not the incumbent Chief.")
                    cur.execute("""
                        SELECT sw_police.record_chief_term_event(%s,%s,%s,%s,%s,%s)
                    """, (
                        offer.term_id,event_kind,str(actor[0]),source_ref,reason,source_ref
                    ))
                    event_id = cur.fetchone()[0]
        except ChiefRenewalDecisionError:
            raise
        except Exception as exc:
            raise ChiefRenewalDecisionError(
                "The renewal decision was not recorded; the offer remains available for retry."
            ) from exc
        finally:
            conn.close()
        return int(event_id)
