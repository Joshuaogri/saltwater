"""BP05 exact-boundary appointment scheduling for accepted Chief renewals."""
from __future__ import annotations
from dataclasses import dataclass
from uuid import UUID
from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler


@dataclass(frozen=True, slots=True)
class ChiefRenewalAppointmentScheduleReport:
    examined: int
    scheduled: int
    missed: int
    schedule_ids: tuple[int, ...]


class PostgresChiefRenewalAppointmentRegistrar:
    """Schedule accepted incumbent renewals at the prior term's exclusive boundary."""
    def __init__(self, connect, scheduler: TickScheduler):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not isinstance(scheduler, TickScheduler):
            raise TypeError("scheduler must be a TickScheduler")
        self._connect=connect
        self._scheduler=scheduler

    def schedule_due_terms(self) -> ChiefRenewalAppointmentScheduleReport:
        tick=self._scheduler.kernel.status().world_tick
        conn=self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT to_regclass('sw_police.chief_term') IS NOT NULL")
                    if not cur.fetchone()[0]:
                        return ChiefRenewalAppointmentScheduleReport(0, 0, 0, ())
                    cur.execute("""
                        SELECT t.term_id,t.ends_at_tick_exclusive
                        FROM sw_police.chief_term t
                        JOIN sw_police.chief_term_event e
                          ON e.term_id=t.term_id
                         AND e.event_kind='renewal_accepted'
                         AND e.effective_tick=t.ends_at_tick_exclusive-1
                        WHERE t.ends_at_tick_exclusive>=%s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_term successor
                            WHERE successor.renewal_of_term_id=t.term_id
                          )
                        ORDER BY t.ends_at_tick_exclusive,t.term_id
                    """,(tick,))
                    due=list(cur.fetchall())
                    cur.execute("""
                        SELECT count(*)
                        FROM sw_police.chief_term t
                        JOIN sw_police.chief_term_event e
                          ON e.term_id=t.term_id
                         AND e.event_kind='renewal_accepted'
                         AND e.effective_tick=t.ends_at_tick_exclusive-1
                        WHERE t.ends_at_tick_exclusive<%s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_term successor
                            WHERE successor.renewal_of_term_id=t.term_id
                          )
                    """,(tick,))
                    missed=int(cur.fetchone()[0])
        finally:
            conn.close()
        ids=[]
        for term_id,due_tick in due:
            key=f"saltwater:bp05:chief-renewal-appointment:{term_id}:{due_tick}"
            ids.append(self._scheduler.register(ScheduleDefinition(
                owner_domain="police_chief_renewal",
                subject_ref=str(term_id),
                due_tick=int(due_tick),
                idempotency_key=key,
                priority=900,
                expires_at_tick=int(due_tick),
            )))
        return ChiefRenewalAppointmentScheduleReport(
            examined=len(due)+missed,scheduled=len(ids),missed=missed,schedule_ids=tuple(ids)
        )


class ChiefRenewalAppointmentScheduleHandler:
    """Create the next immutable Chief term for an incumbent who accepted renewal."""
    OWNER_DOMAIN="police_chief_renewal"
    def __init__(self, appointment_service):
        if not callable(getattr(appointment_service,"renew",None)):
            raise TypeError("appointment_service must provide renew(term_id)")
        self._appointment_service=appointment_service
        self.last_term_id: UUID | None=None
        self.last_event_id: int | None=None

    def __call__(self,schedule,*,world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain!=self.OWNER_DOMAIN:
            return ScheduleExecutionResult(False,"chief_renewal_owner_mismatch",world_tick)
        try:
            term_id=UUID(schedule.subject_ref)
        except (TypeError,ValueError):
            return ScheduleExecutionResult(False,"chief_renewal_subject_invalid",world_tick)
        if schedule.due_tick!=world_tick:
            return ScheduleExecutionResult(False,"chief_renewal_tick_mismatch",world_tick)
        try:
            result=self._appointment_service.renew(term_id)
        except Exception:
            return ScheduleExecutionResult(False,"chief_renewal_appointment_failed",world_tick)
        self.last_term_id=term_id
        self.last_event_id=result.event_id
        return ScheduleExecutionResult(True)
