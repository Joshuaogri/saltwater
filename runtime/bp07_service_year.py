"""BP07 service-year projection over the canonical BP37 temporal configuration.

No ticks-per-year assumption, service-credit policy, or missing-date anniversary
rule is invented here. Unsupported histories return an explicit unresolved result.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable
from uuid import UUID

from runtime.temporal import ActiveTemporalConfiguration, CalendarDate, TemporalConfiguration, TemporalError


@dataclass(frozen=True, slots=True)
class ServiceYearProjection:
    status: str
    service_start_tick: int
    evaluation_tick: int
    service_start_date: CalendarDate | None
    evaluation_date: CalendarDate | None
    completed_service_years: int | None
    thirty_fifth_anniversary_tick: int | None
    retirement_due: bool | None
    reason: str | None = None


def _anniversary_tick(
    configuration: TemporalConfiguration,
    commencement_tick: int,
    anniversary_year: int,
) -> int:
    commencement = configuration.to_local(commencement_tick)
    anniversary_date = CalendarDate(
        anniversary_year,
        commencement.date.month,
        commencement.date.day,
    )
    # date_to_day_index deliberately raises if this calendar year has no
    # matching month/day. BP07 has not selected a substitute-date convention.
    day_index = configuration.calendar.date_to_day_index(anniversary_date)
    local_tick = (
        configuration.epoch_tick
        + day_index * configuration.ticks_per_day
        + commencement.tick_of_day
    )
    candidates = configuration.timezone.local_to_utc_candidates(local_tick)
    if len(candidates) != 1:
        raise TemporalError(
            "service anniversary resolves to a nonexistent or ambiguous local instant"
        )
    return candidates[0]


def project_service_years(
    configuration: TemporalConfiguration,
    service_start_tick: int,
    evaluation_tick: int,
) -> ServiceYearProjection:
    """Project completed service years and the 35-year threshold.

    This base projection is valid only for a single uninterrupted engagement.
    Any unsupported service-credit or engagement history must be resolved by
    the caller before this function is used for a retirement decision.
    """
    if service_start_tick < 0 or evaluation_tick < 0:
        raise TemporalError("service ticks must be non-negative")
    if evaluation_tick < service_start_tick:
        raise TemporalError("evaluation tick precedes service commencement")

    start = configuration.to_local(service_start_tick)
    current = configuration.to_local(evaluation_tick)
    year_delta = current.date.year - start.date.year

    try:
        candidate_tick = _anniversary_tick(
            configuration, service_start_tick, start.date.year + year_delta
        )
        completed = year_delta if evaluation_tick >= candidate_tick else year_delta - 1
        if completed < 0:
            raise TemporalError("evaluation precedes the first service anniversary")
        retirement_tick = _anniversary_tick(
            configuration, service_start_tick, start.date.year + 35
        )
    except TemporalError as exc:
        return ServiceYearProjection(
            status="unresolved",
            service_start_tick=service_start_tick,
            evaluation_tick=evaluation_tick,
            service_start_date=start.date,
            evaluation_date=current.date,
            completed_service_years=None,
            thirty_fifth_anniversary_tick=None,
            retirement_due=None,
            reason=str(exc),
        )

    return ServiceYearProjection(
        status="resolved",
        service_start_tick=service_start_tick,
        evaluation_tick=evaluation_tick,
        service_start_date=start.date,
        evaluation_date=current.date,
        completed_service_years=completed,
        thirty_fifth_anniversary_tick=retirement_tick,
        retirement_due=evaluation_tick >= retirement_tick,
    )


@dataclass(frozen=True, slots=True)
class ServiceYearReading:
    """History-verified projection for one canonical BP06 personnel identity."""
    status: str
    personnel_id: UUID
    appointment_id: UUID | None
    service_state: str | None
    projection: ServiceYearProjection | None
    configuration_id: str
    configuration_version: int
    appointment_source_ref: str | None
    reason: str | None = None


class PostgresServiceYearReader:
    """Resolve BP06 appointment evidence and project it with active BP37 time."""

    _UNSUPPORTED_STATES = {
        "pending_start", "suspended", "secondment_out", "secondment_in",
        "separated", "retired", "deceased", "rescinded",
    }

    def __init__(self, connect: Callable[[], Any], temporal_store, runtime):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not callable(getattr(temporal_store, "load_active", None)):
            raise TypeError("temporal_store must load the active BP37 configuration")
        if not callable(getattr(runtime, "status", None)):
            raise TypeError("runtime must provide the committed game tick")
        self._connect = connect
        self._temporal_store = temporal_store
        self._runtime = runtime

    def read(self, personnel_id: UUID, evaluation_tick: int | None = None) -> ServiceYearReading:
        if not isinstance(personnel_id, UUID):
            raise TypeError("personnel_id must be a UUID")
        active: ActiveTemporalConfiguration = self._temporal_store.load_active()
        committed_tick = self._runtime.status().world_tick
        if evaluation_tick is None:
            evaluation_tick = committed_tick
        if not isinstance(evaluation_tick, int) or evaluation_tick < 0:
            raise TemporalError("evaluation tick must be a non-negative integer")
        if evaluation_tick > committed_tick:
            raise TemporalError("service cannot be projected beyond the committed world tick")

        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT e.appointment_id, e.personnel_category, e.appointment_type,
                               e.is_primary, e.effective_from_tick, e.appointment_event_id,
                               e.source_ref, s.service_event_id, s.event_id,
                               s.event_kind, s.new_state, s.effective_tick,
                               s.source_ref
                        FROM sw_police.personnel_service_engagement e
                        LEFT JOIN sw_police.personnel_service_event s
                          ON s.appointment_id=e.appointment_id
                        WHERE e.personnel_id=%s
                        ORDER BY e.effective_from_tick, s.effective_tick,
                                 s.service_event_id
                        """,
                        (personnel_id,),
                    )
                    rows = cur.fetchall()
                    cur.execute(
                        "SELECT to_regclass('sw_police.service_credit_decision_current') IS NOT NULL"
                    )
                    ledger_available = bool(cur.fetchone()[0])
                    credit_decisions = []
                    credit_conflicts = []
                    if ledger_available:
                        cur.execute(
                            """
                            SELECT decision_id,decision_kind
                            FROM sw_police.service_credit_decision_current
                            WHERE personnel_id=%s
                              AND effective_from_tick<=%s
                              AND (effective_to_tick IS NULL OR effective_to_tick>%s)
                            ORDER BY effective_from_tick,decision_id
                            """,
                            (personnel_id,evaluation_tick,0),
                        )
                        credit_decisions = cur.fetchall()
                        cur.execute(
                            """
                            SELECT decision_a,decision_b
                            FROM sw_police.service_credit_decision_conflict
                            WHERE personnel_id=%s
                            """,
                            (personnel_id,),
                        )
                        credit_conflicts = cur.fetchall()
        finally:
            conn.close()

        engagements = {}
        for row in rows:
            (appointment_id, category, appointment_type, is_primary, start_tick,
             appointment_event_id, source_ref, service_event_id, event_id,
             event_kind, new_state, effective_tick, event_source_ref) = row
            item = engagements.setdefault(appointment_id, {
                "category": category, "appointment_type": appointment_type,
                "is_primary": is_primary, "start_tick": start_tick,
                "appointment_event_id": appointment_event_id,
                "source_ref": source_ref, "events": [],
            })
            if service_event_id is not None and effective_tick <= evaluation_tick:
                if effective_tick < start_tick:
                    item["events"].append((event_id, "invalid_pre_commencement_event", new_state, effective_tick, event_source_ref))
                else:
                    item["events"].append(
                        (event_id, event_kind, new_state, effective_tick, event_source_ref)
                    )

        def unresolved(reason, appointment_id=None, state=None):
            return ServiceYearReading(
                "unresolved", personnel_id, appointment_id, state, None,
                active.configuration.configuration_id, active.configuration.version,
                None, reason,
            )

        eligible = [(key, value) for key, value in engagements.items()
                    if value["start_tick"] <= evaluation_tick]
        if not eligible:
            return unresolved("no sworn service engagement exists at the evaluation tick")
        if len(eligible) != 1:
            return unresolved(
                "multiple prior service engagements require an explicit prior-service and career-break rule"
            )

        appointment_id, engagement = eligible[0]
        if engagement["category"] != "sworn_officer":
            return unresolved("the canonical engagement is not a sworn police service engagement", appointment_id)
        if not engagement["is_primary"] or engagement["appointment_type"] == "secondment_in":
            return unresolved("non-primary or secondment engagement cannot establish canonical sworn-service commencement", appointment_id)

        events = engagement["events"]
        appointed = [
            event for event in events
            if event[0] == engagement["appointment_event_id"]
            and event[1] == "appointed"
            and event[3] == engagement["start_tick"]
            and event[4] == engagement["source_ref"]
        ]
        if len(appointed) != 1:
            return unresolved(
                "canonical commencement lacks one matching append-only BP06 appointed event",
                appointment_id,
            )

        state = appointed[0][2]
        for event_id, kind, new_state, effective_tick, _ in events:
            if kind == "invalid_pre_commencement_event":
                return unresolved("service event predates canonical commencement", appointment_id, state)
            if kind == "service_state_changed":
                if new_state in self._UNSUPPORTED_STATES:
                    return unresolved(
                        f"service history contains unsupported state '{new_state}'",
                        appointment_id, new_state,
                    )
                if new_state in {"active", "probationary", "leave", "notice"}:
                    state = new_state
            elif kind == "appointment_rescinded":
                return unresolved("appointment was rescinded before the evaluation tick", appointment_id, "rescinded")
            elif kind == "category_changed":
                return unresolved(
                    "service category changed; sworn-service continuity is unresolved",
                    appointment_id, state,
                )

        if credit_conflicts:
            return unresolved(
                "overlapping service-credit decisions conflict; BP07 adjudication must be reconciled",
                appointment_id,state,
            )
        if credit_decisions:
            return unresolved(
                "explicit service-credit decisions exist but no approved BP07 calculation policy applies them yet",
                appointment_id,state,
            )

        projection = project_service_years(active.configuration, engagement["start_tick"], evaluation_tick)
        return ServiceYearReading(
            projection.status, personnel_id, appointment_id, state, projection,
            active.configuration.configuration_id, active.configuration.version,
            engagement["source_ref"], projection.reason,
        )
