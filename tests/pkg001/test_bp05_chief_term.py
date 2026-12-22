"""BP05 Chief-term calendar boundary tests using the approved BP37 calendar."""
import unittest
from pathlib import Path
from types import SimpleNamespace

from runtime.bp05_chief_term import chief_term_end_tick, compulsory_retirement_due
from runtime.temporal import (
    CalendarDefinition,
    CalendarDate,
    CivilDateTime,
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
    def test_appointment_personnel_is_resolved_through_bp07_career_episode(self):
        sql = (Path(__file__).resolve().parents[2] /
               "db/domain-migrations/bp05/source-proposals/0055_bp05_chief_term_ledger.sql").read_text()
        self.assertIn("SELECT a.personnel_id,c.personnel_id,a.post_id", sql)
        self.assertIn("JOIN sw_police.career_episode c ON c.career_episode_id=a.career_episode_id", sql)
        self.assertIn("v_appointment_personnel_id <> NEW.personnel_id", sql)
        self.assertIn("v_episode_personnel_id <> NEW.personnel_id", sql)
        self.assertIn("v_appointment_personnel_id <> v_episode_personnel_id", sql)
        self.assertIn("sw_runtime.anniversary_tick(NEW.starts_at_tick,5)", sql)
        self.assertIn("NEW.ends_at_tick_exclusive<>v_expected_end_tick", sql)
        self.assertNotIn("v_appointment.personnel_id", sql)

    def test_player_renewal_response_is_idempotent_and_rejects_null_decision(self):
        sql = (Path(__file__).resolve().parents[2] /
               "db/domain-migrations/bp05/source-proposals/0056_bp05_chief_term_lifecycle_writer.sql").read_text()
        self.assertIn("p_decision IS NULL OR p_decision NOT IN ('accept','reject')", sql)
        self.assertIn("sw_auth.active_session_person(p_session_id)", sql)
        self.assertNotIn("FROM sw_auth.session", sql)
        self.assertIn("WHERE source_ref=p_source_ref", sql)
        self.assertIn("RETURN v_existing.source_event_id", sql)
        self.assertIn("v_existing_idempotency_key", sql)
        self.assertIn("SW-BP05:CHIEF-TERM:'||p_idempotency_key", sql)
        self.assertLess(sql.index("SELECT * INTO v_existing"), sql.index("Chief renewal response requires running player-present runtime"))
        self.assertIn("Chief renewal source reference is already bound to different content", sql)

    def setUp(self):
        self.configuration = approved_saltwater_calendar()

    def test_compulsory_retirement_requires_resolved_bp07_35_year_projection(self):
        class Reader:
            def __init__(self, status, due):
                self.status = status
                self.due = due
            def read(self, personnel_id, evaluation_tick):
                return SimpleNamespace(
                    status=self.status,
                    projection=SimpleNamespace(retirement_due=self.due) if self.status == "resolved" else None,
                )
        self.assertTrue(compulsory_retirement_due(Reader("resolved", True), "person-1", 100))
        self.assertFalse(compulsory_retirement_due(Reader("resolved", False), "person-1", 100))
        with self.assertRaises(TemporalError):
            compulsory_retirement_due(Reader("unresolved", None), "person-1", 100)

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
            CivilDateTime(CalendarDate(2028, 2, 29), 0)
        )[0]
        with self.assertRaises(TemporalError):
            chief_term_end_tick(self.configuration, feb_29_2028)


if __name__ == "__main__":
    unittest.main()
