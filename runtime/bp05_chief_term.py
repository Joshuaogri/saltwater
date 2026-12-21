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
