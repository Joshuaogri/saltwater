"""BP07 exact-tick automatic retirement scheduling on the BP37 game clock."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any
from uuid import UUID

from runtime.bp07_retirement import (
    PostgresMandatoryRetirementService,
    RetirementBoundaryMissedError,
    RetirementNotDueError,
)
from runtime.scheduling import (
    ScheduleDefinition,
    ScheduleExecutionResult,
    TickScheduler,
)
from runtime.simulation_director import SimulationDirector

_SERVING_STATES = frozenset({"active", "probationary", "leave", "notice"})


@dataclass(frozen=True, slots=True)
class RetirementScheduleReport:
    examined: int
    scheduled: int
    unresolved: int
    already_due_or_missed: int
    schedule_ids: tuple[int, ...]


class PostgresRetirementScheduleRegistrar:
    """Register exact BP37 anniversary ticks for the currently serving workforce."""

    def __init__(self, connect, service_year_reader, scheduler: TickScheduler):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not callable(getattr(service_year_reader, "read", None)):
            raise TypeError("service_year_reader must provide verified BP07 readings")
        if not isinstance(scheduler, TickScheduler):
            raise TypeError("scheduler must be a TickScheduler")
        self._connect = connect
        self._reader = service_year_reader
        self._scheduler = scheduler

    def schedule_personnel(self, personnel_id: UUID) -> int | None:
        if not isinstance(personnel_id, UUID):
            raise TypeError("personnel_id must be a UUID")
        current_tick = self._scheduler.kernel.status().world_tick
        reading = self._reader.read(personnel_id, current_tick)
        return self._schedule_reading(reading, current_tick)

    def _schedule_reading(self, reading, current_tick: int) -> int | None:
        if (
            reading.status != "resolved"
            or reading.projection is None
            or reading.service_state not in _SERVING_STATES
            or not reading.configuration_id
            or reading.configuration_version < 1
        ):
            return None
        due_tick = reading.projection.thirty_fifth_anniversary_tick
        if not isinstance(due_tick, int) or due_tick < current_tick:
            return None
        key = (
            f"saltwater:bp07:retirement:{reading.personnel_id}:"
            f"{due_tick}:{reading.configuration_version}"
        )
        return self._scheduler.register(ScheduleDefinition(
            owner_domain="police",
            subject_ref=str(reading.personnel_id),
            due_tick=due_tick,
            idempotency_key=key,
            priority=1000,
            expires_at_tick=due_tick,
        ))

    def schedule_active_workforce(self) -> RetirementScheduleReport:
        current_tick = self._scheduler.kernel.status().world_tick
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT to_regclass('sw_police.personnel_service_engagement') IS NOT NULL")
                    if not cur.fetchone()[0]:
                        # A recruit-only runtime has no sworn-service retirement
                        # cohort yet. If an active non-recruit career exists,
                        # fail closed because its service history is required.
                        cur.execute(
                            """
                            SELECT count(*)
                            FROM sw_police.personnel p
                            JOIN sw_police.career_episode ce USING(personnel_id)
                            WHERE p.service_status IN ('active','probationary','leave','notice')
                              AND ce.career_status='active'
                              AND ce.career_stage<>'recruit'
                            """
                        )
                        if int(cur.fetchone()[0]):
                            raise RuntimeError(
                                "BP06 service engagement schema is missing while active "
                                "non-recruit careers exist; retirement cannot be evaluated safely."
                            )
                        personnel_ids = []
                    else:
                        cur.execute(
                            """
                            SELECT DISTINCT personnel_id
                            FROM sw_police.personnel_service_engagement
                            WHERE personnel_category='sworn_officer'
                              AND is_primary
                              AND service_state IN ('active','probationary','leave','notice')
                              AND effective_from_tick<=%s
                              AND (effective_to_tick IS NULL OR effective_to_tick>=%s)
                              AND NOT EXISTS (
                                SELECT 1 FROM sw_runtime.schedule scheduled
                                WHERE scheduled.owner_domain='police'
                                  AND scheduled.subject_ref=personnel_service_engagement.personnel_id::text
                                  AND scheduled.status IN ('pending','claimed','failed')
                              )
                            ORDER BY personnel_id
                            """,
                            (current_tick, current_tick),
                        )
                        personnel_ids = [row[0] for row in cur.fetchall()]
        finally:
            conn.close()

        schedule_ids = []
        unresolved = 0
        already_due_or_missed = 0
        for personnel_id in personnel_ids:
            reading = self._reader.read(personnel_id, current_tick)
            if reading.status != "resolved" or reading.projection is None:
                unresolved += 1
                continue
            due_tick = reading.projection.thirty_fifth_anniversary_tick
            if not isinstance(due_tick, int) or due_tick < current_tick:
                already_due_or_missed += 1
                continue
            if reading.service_state not in _SERVING_STATES:
                unresolved += 1
                continue
            schedule_id = self._schedule_reading(reading, current_tick)
            if schedule_id is not None:
                schedule_ids.append(schedule_id)
        return RetirementScheduleReport(
            examined=len(personnel_ids),
            scheduled=len(schedule_ids),
            unresolved=unresolved,
            already_due_or_missed=already_due_or_missed,
            schedule_ids=tuple(schedule_ids),
        )


class MandatoryRetirementScheduleHandler:
    """Executes only at the schedule's exact BP37 retirement tick."""

    def __init__(self, service, service_year_reader, registrar, *, connect=None, chief_selection_cycle_service=None):
        if not isinstance(service, PostgresMandatoryRetirementService):
            raise TypeError("service must be PostgresMandatoryRetirementService")
        self._service = service
        self._reader = service_year_reader
        if chief_selection_cycle_service is not None:
            if not callable(connect):
                raise TypeError("connect is required for Chief retirement handover")
            if not callable(getattr(chief_selection_cycle_service, "open_for_current_outgoing_term", None)):
                raise TypeError("chief_selection_cycle_service must open a current outgoing Chief term")
        self._registrar = registrar
        self._connect = connect
        self._chief_selection_cycle_service = chief_selection_cycle_service
        self.last_retired_personnel_id: UUID | None = None
        self.last_event_id: int | None = None

    def __call__(self, schedule, *, world_tick: int) -> ScheduleExecutionResult:
        if schedule.owner_domain != "police":
            return ScheduleExecutionResult(False, "retirement_owner_mismatch", world_tick)
        try:
            personnel_id = UUID(schedule.subject_ref)
        except (TypeError, ValueError):
            return ScheduleExecutionResult(False, "retirement_subject_invalid", world_tick)
        if schedule.due_tick != world_tick:
            return ScheduleExecutionResult(False, "retirement_tick_mismatch", world_tick)

        try:
            reading = self._reader.read(personnel_id, world_tick)
            if reading.status != "resolved" or reading.projection is None:
                # Unsupported service-credit histories are not silently retired
                # and must not freeze the entire fictional city clock.
                return ScheduleExecutionResult(True)
            current_anniversary = reading.projection.thirty_fifth_anniversary_tick
            if current_anniversary is None or current_anniversary < world_tick:
                return ScheduleExecutionResult(True)
            if current_anniversary > world_tick:
                # The BP37 calendar configuration changed after the original
                # schedule was made. Complete the stale schedule and replace it
                # with the new exact tick; never retire against an old calendar.
                self._registrar._schedule_reading(reading, world_tick)
                return ScheduleExecutionResult(True)
            result = self._service.retire(personnel_id)
        except RetirementNotDueError:
            return ScheduleExecutionResult(False, "retirement_not_due", world_tick)
        except RetirementBoundaryMissedError:
            return ScheduleExecutionResult(True)
        except Exception:
            # Keep the game on this tick; the coordinator will surface the
            # failed outcome and allow a retry without advancing past retirement.
            return ScheduleExecutionResult(False, "retirement_execution_failed", world_tick)

        self.last_retired_personnel_id = personnel_id
        self.last_event_id = result.event_id
        if self._chief_selection_cycle_service is not None:
            try:
                conn = self._connect()
                try:
                    with conn:
                        with conn.cursor() as cur:
                            cur.execute(
                                """
                                SELECT term_id
                                FROM sw_police.chief_term
                                WHERE personnel_id=%s AND ends_at_tick_exclusive=%s
                                ORDER BY term_number DESC
                                """,
                                (personnel_id, world_tick),
                            )
                            chief_terms = cur.fetchall()
                            if len(chief_terms) > 1:
                                raise RuntimeError("multiple Chief terms match one retirement boundary")
                            if chief_terms:
                                term_id = UUID(str(chief_terms[0][0]))
                                source_ref = f"bp05:chief-term-retirement:{term_id}:{world_tick}"
                                reason = "The incumbent Chief reached the exact 35-year mandatory retirement boundary."
                                cur.execute(
                                    """
                                    SELECT sw_police.record_chief_term_event(
                                      %s,'term_ended_retirement',%s,%s,%s,%s
                                    )
                                    """,
                                    (
                                        term_id,"system:bp07-retirement",source_ref,
                                        reason,source_ref,
                                    ),
                                )
                                cur.fetchone()
                finally:
                    conn.close()
                if chief_terms:
                    self._chief_selection_cycle_service.open_for_current_outgoing_term()
            except Exception:
                # Retirement is already committed; its idempotent event and the
                # term-event writer make same-tick retries safe.
                return ScheduleExecutionResult(False, "chief_retirement_handover_failed", world_tick)
        return ScheduleExecutionResult(True)


class RetirementTickCoordinator:
    """Advances one game tick only after all due mandatory retirements succeed."""

    def __init__(
        self, kernel, scheduler: TickScheduler,
        registrar: PostgresRetirementScheduleRegistrar,
        *, additional_registrars=(), director: SimulationDirector | None = None,
    ):
        self.kernel = kernel
        self.scheduler = scheduler
        self.registrar = registrar
        self.additional_registrars = tuple(additional_registrars)
        self.director = director or SimulationDirector(
            kernel, scheduler, max_schedules_per_cycle=100
        )
        if self.director.kernel is not kernel or self.director.scheduler is not scheduler:
            raise TypeError("Director must coordinate this exact kernel and scheduler")
        if any(not callable(getattr(item, "schedule_due_terms", None))
               for item in self.additional_registrars):
            raise TypeError("additional registrars must provide schedule_due_terms()")

    def advance_one_tick(self, *, idempotency_key: str | None = None,
                         event_metadata: dict[str, Any] | None = None):
        if event_metadata is not None:
            if not isinstance(event_metadata, dict):
                raise TypeError("tick event metadata must be an object")
            allowed = {"correlation_id", "subject_kind", "subject_id", "source_ref", "attributes"}
            if set(event_metadata) - allowed:
                raise ValueError("tick event metadata contains unsupported fields")
        state = self.kernel.status()
        if state.lifecycle.value != "running" or not state.player_present:
            raise RuntimeError("the game must be running with the player present")
        # Discover newly appointed NPC officers as well as the opening cohort.
        # The registrar excludes officers that already have pending schedules.
        self.registrar.schedule_active_workforce()
        for registrar in self.additional_registrars:
            registrar.schedule_due_terms()

        # NPC decisions made by due handlers may create new next-boundary work
        # (for example, an accepted Chief renewal). Re-run the idempotent
        # registrars before advancing so that work is scheduled in time.
        self._dispatch_due()
        for registrar in self.additional_registrars:
            registrar.schedule_due_terms()
        self._dispatch_due()
        next_state = self.kernel.advance_tick(idempotency_key=idempotency_key, **(event_metadata or {}))
        # A retirement due at the newly committed tick runs before this method
        # returns, so no player/NPC action can observe a post-retirement state.
        self._dispatch_due()
        return next_state

    def _dispatch_due(self):
        attempts = 0
        while True:
            cycle = self.director.run_cycle()
            attempts += cycle.schedules_dispatched
            if any(not success for success in cycle.schedule_results):
                failed = self.scheduler.last_failed_dispatch_schedule
                result = self.scheduler.last_failed_dispatch_result
                # Only the exact-boundary BP07 retirement queue is allowed to
                # hold the shared clock. Ordinary police/NPC work is isolated:
                # its failed row is durably marked failed with a retry tick,
                # while unrelated player activity continues.
                if failed is not None and failed.priority >= 1000:
                    detail = (
                        f"schedule={failed.schedule_id},owner={failed.owner_domain},"
                        f"subject={failed.subject_ref},due_tick={failed.due_tick},"
                        f"error={result.error_code if result else 'unknown'}"
                    )
                    raise RuntimeError(
                        "mandatory retirement failed at its exact boundary; "
                        f"{detail}; world time is held at this tick for safe retry"
                    )
                # Failed non-critical work is already recorded by BP37. Continue
                # dispatching other due tasks rather than coupling their outcome.
                continue
            if cycle.schedules_dispatched == 0:
                return
            if attempts >= 1000:
                # Leave excess due work queued for a later Director cycle. A
                # busy NPC queue must never freeze the player's world clock.
                return
