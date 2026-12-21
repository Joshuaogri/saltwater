"""BP05 Chief-term calendar boundary tests using the approved BP37 calendar."""
import unittest

from runtime.bp05_chief_term import chief_term_end_tick
from runtime.temporal import (
    CalendarDefinition,
    CalendarDate,
    TemporalConfiguration,
    TemporalError,
    TimeZoneDefinition,
)


def approved_saltwater_calendar():
    month_cycle = tuple(
        (31, 29 if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0) else 28,
         31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
        for year in range(2026, 2426)
    )
    calendar = CalendarDefinition(
        calendar_id="saltwater-gregorian",
        version=1,
        epoch_year=2026,
        month_cycle=month_cycle,
        weekday_names=("Monday", "Tuesday", "Wednesday", "Thursday",
                       "Friday", "Saturday", "Sunday"),
        weekday_epoch_index=3,
    )
    return TemporalConfiguration(
        configuration_id="saltwater-gregorian",
        version=1,
        epoch_tick=0,
        ticks_per_day=1440,
        calendar=calendar,
        timezone=TimeZoneDefinition("UTC", 1, 0),
    )


class ChiefTermCalendarTests(unittest.TestCase):
    def setUp(self):
        self.configuration = approved_saltwater_calendar()

    def test_five_calendar_year_term_includes_gregorian_leap_day(self):
        # 2026-01-01 to 2031-01-01 contains 1,826 days, not 1,825.
        self.assertEqual(chief_term_end_tick(self.configuration, 0), 1826 * 1440)
        self.assertEqual(
            self.configuration.to_local(chief_term_end_tick(self.configuration, 0)).date,
            CalendarDate(2031, 1, 1),
        )

    def test_single_renewal_is_the_only_second_term(self):
        start = 0
        first_end = chief_term_end_tick(self.configuration, start, term_number=1)
        second_end = chief_term_end_tick(self.configuration, first_end, term_number=2)
        self.assertEqual(
            self.configuration.to_local(second_end).date,
            CalendarDate(2036, 1, 1),
        )

    def test_third_term_is_rejected(self):
        with self.assertRaises(TemporalError):
            chief_term_end_tick(self.configuration, 0, term_number=3)

    def test_nonexistent_leap_day_anniversary_fails_closed(self):
        feb_29_2028 = self.configuration.resolve_local(
            __import__("runtime.temporal", fromlist=["CivilDateTime"]).CivilDateTime(
                CalendarDate(2028, 2, 29), 0
            )
        )[0]
        with self.assertRaises(TemporalError):
            chief_term_end_tick(self.configuration, feb_29_2028)


if __name__ == "__main__":
    unittest.main()
