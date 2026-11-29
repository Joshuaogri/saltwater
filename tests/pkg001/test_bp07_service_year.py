"""BP07 service-year projection tests using synthetic BP37 calendars."""
import unittest

from runtime.temporal import (
    CalendarDefinition,
    TemporalConfiguration,
    TimeZoneDefinition,
)
from runtime.bp07_service_year import project_service_years


def config():
    calendar = CalendarDefinition(
        calendar_id="fixture-calendar",
        version=1,
        epoch_year=2000,
        month_cycle=((30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30),),
    )
    return TemporalConfiguration(
        configuration_id="fixture-temporal",
        version=1,
        epoch_tick=0,
        ticks_per_day=24,
        calendar=calendar,
        timezone=TimeZoneDefinition(
            timezone_id="fixture-zone", version=1, initial_offset_ticks=0
        ),
    )


class ServiceYearProjectionTests(unittest.TestCase):
    def test_exact_anniversary_counts_completed_year(self):
        temporal = config()
        start = temporal.calendar.date_to_day_index(
            __import__("runtime.temporal", fromlist=["CalendarDate"]).CalendarDate(2000, 2, 10)
        ) * 24 + 7
        anniversary = temporal.calendar.date_to_day_index(
            __import__("runtime.temporal", fromlist=["CalendarDate"]).CalendarDate(2001, 2, 10)
        ) * 24 + 7
        result = project_service_years(temporal, start, anniversary)
        self.assertEqual(result.status, "resolved")
        self.assertEqual(result.completed_service_years, 1)
        self.assertFalse(result.retirement_due)

    def test_one_tick_before_anniversary_is_not_completed(self):
        from runtime.temporal import CalendarDate
        temporal = config()
        start = temporal.calendar.date_to_day_index(CalendarDate(2000, 2, 10)) * 24 + 7
        anniversary = temporal.calendar.date_to_day_index(CalendarDate(2001, 2, 10)) * 24 + 7
        result = project_service_years(temporal, start, anniversary - 1)
        self.assertEqual(result.completed_service_years, 0)

    def test_retirement_is_due_on_exact_35th_anniversary(self):
        from runtime.temporal import CalendarDate
        temporal = config()
        start = temporal.calendar.date_to_day_index(CalendarDate(2000, 2, 10)) * 24 + 7
        retirement = temporal.calendar.date_to_day_index(CalendarDate(2035, 2, 10)) * 24 + 7
        before = project_service_years(temporal, start, retirement - 1)
        exact = project_service_years(temporal, start, retirement)
        self.assertFalse(before.retirement_due)
        self.assertTrue(exact.retirement_due)
        self.assertEqual(exact.completed_service_years, 35)

    def test_calendar_missing_anniversary_returns_unresolved(self):
        from runtime.temporal import CalendarDate
        calendar = CalendarDefinition(
            calendar_id="cycle-calendar",
            version=1,
            epoch_year=2000,
            month_cycle=((30, 30), (30,)),
        )
        temporal = TemporalConfiguration(
            configuration_id="cycle-temporal",
            version=1,
            epoch_tick=0,
            ticks_per_day=10,
            calendar=calendar,
            timezone=TimeZoneDefinition(timezone_id="utc", version=1, initial_offset_ticks=0),
        )
        start = calendar.date_to_day_index(CalendarDate(2000, 2, 30)) * 10
        evaluation = calendar.date_to_day_index(CalendarDate(2001, 1, 1)) * 10
        result = project_service_years(temporal, start, evaluation)
        self.assertEqual(result.status, "unresolved")
        self.assertIsNone(result.retirement_due)

    def test_evaluation_before_start_is_rejected(self):
        with self.assertRaises(ValueError):
            project_service_years(config(), 24, 23)


if __name__ == "__main__":
    unittest.main()
