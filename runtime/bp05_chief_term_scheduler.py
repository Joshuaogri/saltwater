"""BP05 exact-final-tick scheduling for Chief five-year renewal offers."""
from __future__ import annotations

from dataclasses import dataclass
from uuid import UUID

from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler


_EVENT_KINDS_THAT_CLOSE_OFFER = (
    "renewal_offered",
    "renewal_accepted",
    "renewal_rejected",
    "term_ended_retirement",
    "term_ended_terminal",
)


@dataclass(frozen=True, slots=True)
class ChiefTermScheduleReport:
    examined: int
    scheduled: int
    missed: int
    schedule_ids: tuple[int, ...]


class PostgresChiefTermScheduleRegistrar:
    """Register each Chief renewal offer at the final tick of its immutable term."""

    def __init__(self, connect, scheduler: TickScheduler):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not isinstance(scheduler, TickScheduler):
            raise TypeError("scheduler must be a TickScheduler")
        self._connect = connect
        self._scheduler = scheduler

    def schedule_due_terms(self) -> ChiefTermScheduleReport:
        current_tick = self._scheduler.kernel.status().world_tick
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT t.term_id,t.ends_at_tick_exclusive-1 AS due_tick
                        FROM sw_police.chief_term t
                        WHERE t.ends_at_tick_exclusive-1 >= %s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_term_event e
                            WHERE e.term_id=t.term_id
                              AND e.event_kind IN (
                                'renewal_offered','renewal_accepted','renewal_rejected',
                                'term_ended_retirement','term_ended_terminal'
                              )
                          )
                        ORDER BY due_tick,t.term_id
                        """,
                        (current_tick,),
                    )
                    due_terms = list(cur.fetchall())
                    cur.execute(
                        """
                        SELECT count(*)
                        FROM sw_police.chief_term t
                        WHERE t.ends_at_tick_exclusive-1 < %s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_term_event e
                            WHERE e.term_id=t.term_id
                              AND e.event_kind IN (
                                'renewal_offered','renewal_accepted','renewal_rejected',
                                'term_ended_retirement','term_ended_terminal'
                              )
                          )
                        """,
                        (current_tick,),
                    )
                    missed = int(cur.fetchone()[0])
        finally:
            conn.close()

        schedule_ids = []
        for term_id, due_tick in due_terms:
            key = f"saltwater:bp05:chief-renewal-offer:{term_id}:{due_tick}"
            schedule_ids.append(self._scheduler.register(ScheduleDefinition(
                owner_domain="police_chief",
                subject_ref=str(term_id),
                due_tick=int(due_tick),
                idempotency_key=key,
                priority=950,
                expires_at_tick=int(due_tick),
            )))
        return ChiefTermScheduleReport(
            examined=len(due_terms) + missed,
            scheduled=len(schedule_ids),
            missed=missed,
            schedule_ids=tuple(schedule_ids),
        )


class ChiefTermRenewalOfferScheduleHandler:
    """Record the renewal offer only; never choose or fabricate the incumbent's answer."""

    OWNER_DOMAIN = "police_chief"
    ACTOR_REF = "SWPS:BP05:CHIEF-TERM-SCHEDULER"

    def __init__(self, connect):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        self._connect = connect
        self.last_offered_term_id: UUID | None = None
        self.last_event_id: int | None = None
        self.last_npc_decision: str | None = None

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain != self.OWNER_DOMAIN:
            return ScheduleExecutionResult(False, "chief_term_owner_mismatch", world_tick)
        try:
            term_id = UUID(schedule.subject_ref)
        except (TypeError, ValueError):
            return ScheduleExecutionResult(False, "chief_term_subject_invalid", world_tick)
        if schedule.due_tick != world_tick:
            return ScheduleExecutionResult(False, "chief_term_tick_mismatch", world_tick)

        source_ref = f"bp05:chief-term-renewal-offer:{term_id}:{world_tick}"
        idempotency_key = f"bp05:chief-term-renewal-offer:{term_id}:{world_tick}"
        reason = "The five-year Chief term reached its final tick; a renewal decision is now due."
        try:
            conn = self._connect()
            try:
                with conn:
                    with conn.cursor() as cur:
                        cur.execute(
                            """
                            SELECT t.ends_at_tick_exclusive,
                                   EXISTS (
                                     SELECT 1 FROM sw_police.chief_term_event e
                                     WHERE e.term_id=t.term_id
                                       AND e.event_kind IN (
                                         'renewal_offered','renewal_accepted','renewal_rejected',
                                         'term_ended_retirement','term_ended_terminal'
                                       )
                                   )
                            FROM sw_police.chief_term t
                            WHERE t.term_id=%s
                            """,
                            (term_id,),
                        )
                        row = cur.fetchone()
                        if row is None:
                            return ScheduleExecutionResult(True)
                        if int(row[0]) - 1 != world_tick:
                            return ScheduleExecutionResult(
                                False, "chief_term_boundary_mismatch", world_tick
                            )
                        if bool(row[1]):
                            return ScheduleExecutionResult(True)
                        cur.execute(
                            """
                            SELECT sw_police.record_chief_term_event(
                              %s,'renewal_offered',%s,%s,%s,%s
                            )
                            """,
                            (term_id,self.ACTOR_REF,source_ref,reason,idempotency_key),
                        )
                        event_id = cur.fetchone()[0]
                        cur.execute(
                            """
                            SELECT EXISTS (
                              SELECT 1
                              FROM sw_police.personnel incumbent
                              JOIN sw_police.chief_term term
                                ON term.personnel_id=incumbent.personnel_id
                              JOIN sw_player.identity_binding binding
                                ON binding.person_id=incumbent.person_id
                              WHERE term.term_id=%s
                            )
                            """,
                            (term_id,),
                        )
                        incumbent_is_player = bool(cur.fetchone()[0])
                        if not incumbent_is_player:
                            cur.execute(
                                "SELECT sw_police.evaluate_npc_chief_renewal(%s)",
                                (term_id,),
                            )
                            self.last_npc_decision = str(cur.fetchone()[0])
                        else:
                            self.last_npc_decision = None
            finally:
                conn.close()
        except Exception:
            # Retry on the same final tick; the coordinator will hold the clock.
            return ScheduleExecutionResult(False, "chief_term_offer_failed", world_tick)

        self.last_offered_term_id = term_id
        self.last_event_id = int(event_id)
        return ScheduleExecutionResult(True)
