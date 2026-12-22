"""BP07 service-year projection tests using synthetic BP37 calendars."""
import unittest

from runtime.temporal import (
    CalendarDate,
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
        start = temporal.calendar.date_to_day_index(CalendarDate(2000, 2, 10)) * 24 + 7
        anniversary = temporal.calendar.date_to_day_index(CalendarDate(2001, 2, 10)) * 24 + 7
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


class _FakeCursor:
    def __init__(self, rows, ledger_available=False, decisions=(), conflicts=()):
        self.rows = rows
        self.ledger_available = ledger_available
        self.decisions = decisions
        self.conflicts = conflicts
        self.result = rows
    def __enter__(self):
        return self
    def __exit__(self, *_):
        return False
    def execute(self, query, *_):
        if "to_regclass" in query:
            self.result = [(self.ledger_available,)]
        elif "service_credit_decision_current" in query:
            self.result = list(self.decisions)
        elif "service_credit_decision_conflict" in query:
            self.result = list(self.conflicts)
        else:
            self.result = self.rows
    def fetchall(self):
        return self.result
    def fetchone(self):
        return self.result[0]


class _FakeConnection:
    def __init__(self, rows, ledger_available=False, decisions=(), conflicts=()):
        self.rows = rows
        self.ledger_available = ledger_available
        self.decisions = decisions
        self.conflicts = conflicts
    def __enter__(self):
        return self
    def __exit__(self, *_):
        return False
    def cursor(self):
        return _FakeCursor(self.rows,self.ledger_available,self.decisions,self.conflicts)
    def close(self):
        pass


class _FakeRuntime:
    def __init__(self, tick):
        self.tick = tick
    def status(self):
        from types import SimpleNamespace
        return SimpleNamespace(world_tick=self.tick)


class ServiceYearHistoryReaderTests(unittest.TestCase):
    def setUp(self):
        from uuid import uuid4
        from runtime.temporal import ActiveTemporalConfiguration
        self.personnel_id = uuid4()
        self.appointment_id = uuid4()
        self.temporal = config()
        self.start = self.temporal.calendar.date_to_day_index(CalendarDate(2000, 2, 10)) * 24 + 7
        self.evaluation = self.temporal.calendar.date_to_day_index(CalendarDate(2001, 2, 10)) * 24 + 7
        self.source_ref = "BP06:personnel-appointment:test"
        self.active = ActiveTemporalConfiguration(
            configuration=self.temporal,
            content_sha256="fixture-fingerprint",
            activated_tick=0,
            activation_event_id=1,
        )

    def _reader(self, rows, tick=None, ledger_available=False, decisions=(), conflicts=()):
        from runtime.bp07_service_year import PostgresServiceYearReader
        class Store:
            def load_active(inner):
                return self.active
        return PostgresServiceYearReader(
            lambda: _FakeConnection(rows,ledger_available,decisions,conflicts), Store(),
            _FakeRuntime(self.evaluation if tick is None else tick),
        )

    def _row(self, event_kind="appointed", new_state="active", event_source=None,
             appointment_id=None, start=None, event_id=101, service_event_id=1,
             appointment_type="recruit_entry", is_primary=True):
        return (
            appointment_id or self.appointment_id, "sworn_officer", appointment_type, is_primary,
            self.start if start is None else start, 101, self.source_ref,
            service_event_id, event_id, event_kind, new_state,
            self.start if start is None else start,
            self.source_ref if event_source is None else event_source,
        )

    def test_reads_commencement_from_matching_bp06_event_and_runtime_tick(self):
        result = self._reader([self._row()]).read(self.personnel_id)
        self.assertEqual(result.status, "resolved")
        self.assertEqual(result.projection.completed_service_years, 1)
        self.assertEqual(result.appointment_source_ref, self.source_ref)
        self.assertEqual(result.projection.evaluation_tick, self.evaluation)

    def test_mismatched_appointment_event_provenance_is_unresolved(self):
        result = self._reader([self._row(event_source="different-source")]).read(self.personnel_id)
        self.assertEqual(result.status, "unresolved")
        self.assertIn("matching append-only BP06 appointed event", result.reason)

    def test_multiple_prior_engagements_are_unresolved(self):
        from uuid import uuid4
        rows = [
            self._row(),
            self._row(appointment_id=uuid4(), event_id=102, service_event_id=2),
        ]
        result = self._reader(rows).read(self.personnel_id)
        self.assertEqual(result.status, "unresolved")
        self.assertIn("multiple prior service engagements", result.reason)

    def test_non_primary_secondment_cannot_establish_service_commencement(self):
        result = self._reader([self._row(appointment_type="secondment_in", is_primary=False)]).read(self.personnel_id)
        self.assertEqual(result.status, "unresolved")
        self.assertIn("non-primary or secondment", result.reason)

    def test_service_credit_decision_without_policy_application_is_unresolved(self):
        result = self._reader(
            [self._row()],
            ledger_available=True,
            decisions=[("decision-1","credit")],
        ).read(self.personnel_id)
        self.assertEqual(result.status, "unresolved")
        self.assertIn("no approved BP07 calculation policy", result.reason)

    def test_conflicting_service_credit_decisions_are_unresolved(self):
        result = self._reader(
            [self._row()],
            ledger_available=True,
            decisions=[("decision-1","credit"),("decision-2","exclude")],
            conflicts=[("decision-1","decision-2")],
        ).read(self.personnel_id)
        self.assertEqual(result.status, "unresolved")
        self.assertIn("decisions conflict", result.reason)

    def test_suspension_history_is_not_silently_credited(self):
        suspended = (
            self.appointment_id, "sworn_officer", "recruit_entry", True, self.start, 101, self.source_ref,
            2, 102, "service_state_changed", "suspended",
            self.start + 1, "BP06:suspension:test",
        )
        result = self._reader([self._row(), suspended]).read(self.personnel_id)
        self.assertEqual(result.status, "unresolved")
        self.assertIn("suspended", result.reason)
