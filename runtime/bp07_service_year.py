"""BP07 service-year projection over the canonical BP37 temporal configuration.

No ticks-per-year assumption, service-credit policy, or missing-date anniversary
rule is invented here. Unsupported histories return an explicit unresolved result.
"""
from __future__ import annotations

from dataclasses import dataclass

from runtime.temporal import CalendarDate, TemporalConfiguration, TemporalError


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
