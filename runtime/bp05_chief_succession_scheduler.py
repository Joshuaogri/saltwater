"""BP05 next-boundary cycle opening after a rejected Chief renewal."""
from __future__ import annotations
from dataclasses import dataclass
from uuid import UUID
from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, TickScheduler

@dataclass(frozen=True, slots=True)
class ChiefSuccessionCycleScheduleReport:
    examined: int
    scheduled: int
    missed: int
    schedule_ids: tuple[int,...]

class PostgresChiefSuccessionCycleRegistrar:
    def __init__(self,connect,scheduler: TickScheduler):
        if not callable(connect): raise TypeError("connect must be a PostgreSQL connection factory")
        if not isinstance(scheduler,TickScheduler): raise TypeError("scheduler must be a TickScheduler")
        self._connect=connect
        self._scheduler=scheduler

    def schedule_due_terms(self) -> ChiefSuccessionCycleScheduleReport:
        tick=self._scheduler.kernel.status().world_tick
        conn=self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT to_regclass('sw_police.chief_term') IS NOT NULL")
                    if not cur.fetchone()[0]:
                        return ChiefSuccessionCycleScheduleReport(0, 0, 0, ())
                    cur.execute("""
                        SELECT t.term_id,t.ends_at_tick_exclusive
                        FROM sw_police.chief_term t
                        JOIN sw_police.chief_term_event e
                          ON e.term_id=t.term_id
                         AND e.event_kind='renewal_rejected'
                         AND e.effective_tick=t.ends_at_tick_exclusive-1
                        WHERE t.ends_at_tick_exclusive>=%s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_selection_cycle c
                            WHERE c.outgoing_term_id=t.term_id
                          )
                        ORDER BY t.ends_at_tick_exclusive,t.term_id
                    """,(tick,))
                    due=list(cur.fetchall())
                    cur.execute("""
                        SELECT count(*)
                        FROM sw_police.chief_term t
                        JOIN sw_police.chief_term_event e
                          ON e.term_id=t.term_id
                         AND e.event_kind='renewal_rejected'
                         AND e.effective_tick=t.ends_at_tick_exclusive-1
                        WHERE t.ends_at_tick_exclusive<%s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_selection_cycle c
                            WHERE c.outgoing_term_id=t.term_id
                          )
                    """,(tick,))
                    missed=int(cur.fetchone()[0])
        finally:
            conn.close()
        ids=[]
        for term_id,due_tick in due:
            key=f"saltwater:bp05:chief-succession-cycle:{term_id}:{due_tick}"
            ids.append(self._scheduler.register(ScheduleDefinition(
                owner_domain="police_chief_succession",
                subject_ref=str(term_id),
                due_tick=int(due_tick),
                idempotency_key=key,
                priority=850,
                expires_at_tick=int(due_tick),
            )))
        return ChiefSuccessionCycleScheduleReport(
            examined=len(due)+missed,scheduled=len(ids),missed=missed,schedule_ids=tuple(ids)
        )

class ChiefSuccessionCycleScheduleHandler:
    OWNER_DOMAIN="police_chief_succession"
    def __init__(self,selection_cycle_service):
        if not callable(getattr(selection_cycle_service,"open_for_current_outgoing_term",None)):
            raise TypeError("selection_cycle_service must open a current outgoing Chief term")
        self._service=selection_cycle_service
        self.last_cycle_id: UUID|None=None

    def __call__(self,schedule,*,world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain!=self.OWNER_DOMAIN:
            return ScheduleExecutionResult(False,"chief_succession_owner_mismatch",world_tick)
        try: UUID(schedule.subject_ref)
        except (TypeError,ValueError):
            return ScheduleExecutionResult(False,"chief_succession_subject_invalid",world_tick)
        if schedule.due_tick!=world_tick:
            return ScheduleExecutionResult(False,"chief_succession_tick_mismatch",world_tick)
        try:
            self.last_cycle_id=self._service.open_for_current_outgoing_term()
        except Exception:
            return ScheduleExecutionResult(False,"chief_succession_cycle_open_failed",world_tick)
        return ScheduleExecutionResult(True)
