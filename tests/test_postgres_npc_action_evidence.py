import unittest
from types import SimpleNamespace

from runtime.npc_action_supervisor import NPCActionSubject
from runtime.postgres_npc_action_evidence import PostgresNPCActionEvidenceReader


class FakeCursor:
    def __init__(self, rows):
        self.rows = rows
        self.statement = None
        self.params = None

    def execute(self, statement, params):
        self.statement, self.params = statement, params

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeConnection:
    def __init__(self, rows):
        self.cursor_instance = FakeCursor(rows)

    def cursor(self):
        return self.cursor_instance

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeTemporalProvider:
    def __init__(
        self, weekday="Monday", tick_of_day=600, ticks_per_day=1440,
        weekday_names=("Monday", "Tuesday", "Wednesday", "Thursday",
                       "Friday", "Saturday", "Sunday"),
    ):
        self.configuration = SimpleNamespace(
            ticks_per_day=ticks_per_day,
            to_local=lambda tick: SimpleNamespace(
                date="configured-date", tick_of_day=tick_of_day
            ),
            calendar=SimpleNamespace(
                weekday_names=weekday_names,
                date_to_day_index=lambda date: 0,
                weekday_for_day_index=lambda index: weekday,
            ),
        )

    def load_active(self):
        return SimpleNamespace(configuration=self.configuration)


class PostgresNPCActionEvidenceReaderTests(unittest.TestCase):
    def setUp(self):
        self.subject = NPCActionSubject("person:42", "resident", ("employed",))

    def test_bp03_explicit_sleep_routine_is_authoritative_evidence(self):
        connection = FakeConnection([])
        activity = SimpleNamespace(routines=(
            (7, "sleep", "SWN-1", {"timezone": "simulation", "days": ["mon"], "start": "00:00", "end": "08:00"}, 80, None),
        ), latest_movement=None,
            activities=((9, "sleep_start", 7, 90, 0, "mon", 0),),
            activity_store_available=True,
        )
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection, FakeTemporalProvider(),
            activity_evidence_reader=lambda npc_ref, tick, local_day_index=None: activity,
        )
        facts = tuple(reader(self.subject, 100, "has_sleep_period"))
        self.assertEqual(len(facts), 1)
        self.assertTrue(facts[0].value)
        self.assertEqual(facts[0].observed_tick, 100)
        self.assertIn("bp03:activity:sleep_start:9:person:42", facts[0].source_ref)
        self.assertIsNone(connection.cursor_instance.statement)

    def test_bp03_sleep_routine_alone_is_not_sleep_period_evidence(self):
        activity = SimpleNamespace(
            routines=(
                (7, "sleep", "SWN-1", {
                    "timezone": "simulation", "days": ["mon"],
                    "start": "00:00", "end": "08:00",
                }, 80, None),
            ),
            latest_movement=None,
            activities=(),
            activity_store_available=True,
        )
        reader = PostgresNPCActionEvidenceReader(
            lambda: self.fail("BP03 evidence must use the injected read-only adapter"),
            FakeTemporalProvider(),
            activity_evidence_reader=lambda npc_ref, tick, local_day_index=None: activity,
        )
        self.assertEqual(tuple(reader(self.subject, 100, "has_sleep_period")), ())

    def test_bp03_sleep_schedule_scales_non_minute_tick_rates(self):
        activity = SimpleNamespace(routines=(
            (7, "sleep", "SWN-1", {
                "timezone": "simulation", "days": ["mon"],
                "start": "00:00", "end": "08:00",
            }, 80, None),
        ), latest_movement=None,
            activities=((9, "sleep_start", 7, 90, 0, "mon", 0),),
            activity_store_available=True,
        )
        reader = PostgresNPCActionEvidenceReader(
            lambda: self.fail("BP03 evidence must use the injected read-only adapter"),
            FakeTemporalProvider(tick_of_day=240, ticks_per_day=720),
            activity_evidence_reader=lambda npc_ref, tick, local_day_index=None: activity,
        )
        self.assertEqual(len(tuple(reader(self.subject, 100, "has_sleep_period"))), 1)

    def test_bp03_sleep_routine_does_not_enable_wake_before_scheduled_end(self):
        activity = SimpleNamespace(routines=(
            (7, "sleep", "SWN-1", {
                "timezone": "simulation", "days": ["mon"],
                "start": "00:00", "end": "08:00",
            }, 80, None),
        ), latest_movement=None,
            activities=((9, "sleep_start", 7, 90, 0, "mon", 0),),
            activity_store_available=True,
        )
        reader = PostgresNPCActionEvidenceReader(
            lambda: self.fail("BP03 evidence must use the injected read-only adapter"),
            FakeTemporalProvider(tick_of_day=420),
            activity_evidence_reader=lambda npc_ref, tick, local_day_index=None: activity,
        )
        self.assertEqual(tuple(reader(self.subject, 100, "has_sleep_period")), ())

    def test_bp03_sleep_routine_is_not_wake_evidence_on_an_unscheduled_weekday(self):
        activity = SimpleNamespace(routines=(
            (7, "sleep_period", "SWN-1", {
                "timezone": "simulation", "days": ["mon"],
                "start": "00:00", "end": "08:00",
            }, 80, None),
        ), latest_movement=None,
            activities=((9, "sleep_start", 7, 90, 0, "mon", 0),),
            activity_store_available=True,
        )
        reader = PostgresNPCActionEvidenceReader(
            lambda: self.fail("BP03 evidence must use the injected read-only adapter"),
            FakeTemporalProvider(weekday="Tuesday", tick_of_day=600),
            activity_evidence_reader=lambda npc_ref, tick, local_day_index=None: activity,
        )
        self.assertEqual(tuple(reader(self.subject, 100, "has_sleep_period")), ())

    def test_bp03_unknown_or_absent_routine_does_not_invent_sleep_evidence(self):
        for routines in ((), ((8, "rest", "SWN-1", {}, 80, None),)):
            reader = PostgresNPCActionEvidenceReader(
                lambda: self.fail("BP03 evidence must use the injected read-only adapter"),
                FakeTemporalProvider(),
                activity_evidence_reader=lambda npc_ref, tick, local_day_index=None, routines=routines:
                    SimpleNamespace(routines=routines, latest_movement=None, activity_store_available=True),
            )
            self.assertEqual(tuple(reader(self.subject, 100, "has_sleep_period")), ())

    def test_reads_active_employment_contract_as_authoritative_evidence(self):
        connection = FakeConnection([("EMP-42",)])
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection, FakeTemporalProvider()
        )
        facts = tuple(reader(self.subject, 100, "employment_active"))
        self.assertEqual(len(facts), 1)
        self.assertTrue(facts[0].value)
        self.assertEqual(facts[0].source_ref, "bp33:employment:EMP-42")
        self.assertEqual(facts[0].observed_tick, 100)
        self.assertIn("sw_hr.employment", connection.cursor_instance.statement)
        self.assertIn("employment_status='active'", connection.cursor_instance.statement)
        self.assertEqual(connection.cursor_instance.params, (42, 100, 100))

    def test_inactive_employment_returns_authoritative_false(self):
        connection = FakeConnection([])
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection, FakeTemporalProvider()
        )
        facts = tuple(reader(self.subject, 100, "employment_active"))
        self.assertEqual(len(facts), 1)
        self.assertFalse(facts[0].value)
        self.assertIn("bp33:employment-status:person:42", facts[0].source_ref)

    def test_multiple_active_employment_records_are_ambiguous(self):
        connection = FakeConnection([("EMP-1",), ("EMP-2",)])
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection, FakeTemporalProvider()
        )
        facts = tuple(reader(self.subject, 100, "employment_active"))
        self.assertEqual(len(facts), 2)

    def test_reads_current_bp33_roster_and_confirms_active_scheduled_shift(self):
        connection = FakeConnection([("SHIFT-42", 1, 540, 1020)])
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection, FakeTemporalProvider()
        )
        facts = tuple(reader(self.subject, 100, "shift_active"))
        self.assertEqual(len(facts), 1)
        self.assertTrue(facts[0].value)
        self.assertEqual(facts[0].source_ref, "bp33:weekly-shift:SHIFT-42")
        self.assertEqual(facts[0].observed_tick, 100)
        self.assertIn("sw_hr.employment_weekly_shift", connection.cursor_instance.statement)
        self.assertIn("e.employment_status='active'", connection.cursor_instance.statement)
        self.assertEqual(connection.cursor_instance.params, (42, 100, 100, 100, 100))

    def test_returns_authoritative_false_when_no_shift_is_active(self):
        connection = FakeConnection([("SHIFT-42", 1, 700, 900)])
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection, FakeTemporalProvider(tick_of_day=600)
        )
        facts = tuple(reader(self.subject, 100, "shift_active"))
        self.assertEqual(len(facts), 1)
        self.assertFalse(facts[0].value)
        self.assertIn("bp33:weekly-roster:person:42", facts[0].source_ref)

    def test_overlapping_active_shifts_remain_ambiguous(self):
        connection = FakeConnection([
            ("SHIFT-1", 1, 540, 1020),
            ("SHIFT-2", 1, 600, 900),
        ])
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection, FakeTemporalProvider()
        )
        facts = tuple(reader(self.subject, 100, "shift_active"))
        self.assertEqual(len(facts), 2)

    def test_unsupported_requirement_and_noncanonical_person_return_no_facts(self):
        reader = PostgresNPCActionEvidenceReader(
            lambda: self.fail("unsupported request must not query"), FakeTemporalProvider()
        )
        self.assertEqual(tuple(reader(self.subject, 100, "food_available")), ())
        invalid = NPCActionSubject("npc:42", "resident")
        self.assertEqual(tuple(reader(invalid, 100, "shift_active")), ())

    def test_configured_weekday_order_supports_localised_names(self):
        connection = FakeConnection([("SHIFT-LOCAL", 1, 540, 1020)])
        reader = PostgresNPCActionEvidenceReader(
            lambda: connection,
            FakeTemporalProvider(
                weekday="Lundi",
                weekday_names=("Lundi", "Mardi", "Mercredi", "Jeudi",
                               "Vendredi", "Samedi", "Dimanche"),
            ),
        )
        facts = tuple(reader(self.subject, 100, "shift_active"))
        self.assertEqual(len(facts), 1)
        self.assertTrue(facts[0].value)

    def test_unconfigured_or_non_weekly_calendar_fails_closed_without_database_query(self):
        for temporal in (
            FakeTemporalProvider(weekday="Unknown"),
            FakeTemporalProvider(weekday_names=("Day 1", "Day 2")),
        ):
            reader = PostgresNPCActionEvidenceReader(
                lambda: self.fail("unsupported weekday configuration must not query"),
                temporal,
            )
            self.assertEqual(tuple(reader(self.subject, 100, "shift_active")), ())


if __name__ == "__main__":
    unittest.main()
