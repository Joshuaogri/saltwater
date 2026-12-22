"""BP05 Chief-term duration rules evaluated with the canonical BP37 calendar."""
from __future__ import annotations

from runtime.temporal import TemporalConfiguration, TemporalError


CHIEF_TERM_YEARS = 5
MAX_CHIEF_RENEWALS = 1
MAX_CHIEF_TERMS = 1 + MAX_CHIEF_RENEWALS


def chief_term_end_tick(
    configuration: TemporalConfiguration,
    starts_at_tick: int,
    *,
    term_number: int = 1,
) -> int:
    """Return the exact five-calendar-year boundary for a Chief term.

    Term 1 is the initial appointment; term 2 is the one permitted renewal.
    A third term is prohibited. BP37 resolves leap days and timezone rules;
    this function never approximates a year as a fixed number of ticks.
    """
    if not isinstance(configuration, TemporalConfiguration):
        raise TypeError("configuration must be the active BP37 TemporalConfiguration")
    if type(starts_at_tick) is not int or starts_at_tick < 0:
        raise TemporalError("Chief term start tick must be a non-negative integer")
    if type(term_number) is not int or term_number not in (1, 2):
        raise TemporalError("Chief tenure permits only an initial term and one renewal")
    return configuration.anniversary_tick(starts_at_tick, CHIEF_TERM_YEARS)


def compulsory_retirement_due(service_year_reader, personnel_id, evaluation_tick: int) -> bool:
    """Fail closed unless BP07 resolves the authoritative 35-year service threshold.

    The trusted BP05 scheduler must call this before recording a retirement
    event through the runtime-owner-only SQL writer. Unsupported service
    histories, conflicting credits, missing calendar configuration, or
    unresolved service projections never trigger compulsory retirement.
    """
    read = getattr(service_year_reader, "read", None)
    if not callable(read):
        raise TypeError("service_year_reader must expose the BP07 read interface")
    if type(evaluation_tick) is not int or evaluation_tick < 0:
        raise TemporalError("retirement evaluation tick must be a non-negative integer")
    reading = read(personnel_id, evaluation_tick)
    if getattr(reading, "status", None) != "resolved":
        raise TemporalError("BP07 service-year history is unresolved; compulsory retirement is blocked")
    projection = getattr(reading, "projection", None)
    if projection is None or getattr(projection, "retirement_due", None) not in (True, False):
        raise TemporalError("BP07 35-year retirement projection is incomplete")
    return projection.retirement_due
