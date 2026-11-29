"""BP37-02 configurable calendar and timezone foundation tests."""
import unittest
import hashlib
import json

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel

from runtime.temporal import (
    CalendarDate,
    CalendarDefinition,
    CivilDateTime,
    TemporalConfiguration,
    TemporalError,
    TimeZoneDefinition,
    ZoneTransition,
    RuntimeTemporalClock,
    PostgresTemporalConfigurationStore,
    PostgresRuntimeTemporalClock,
    temporal_configuration_from_payload,
)


class TemporalFoundationTests(unittest.TestCase):
    def setUp(self):
        self.calendar = CalendarDefinition(
            calendar_id="fixture-calendar",
            version=1,
            epoch_year=100,
            month_cycle=((30, 30, 30), (30, 30, 31)),
            weekday_names=("A", "B", "C", "D", "E"),
            weekday_epoch_index=2,
        )

    def configuration(self, zone):
        return TemporalConfiguration(
            configuration_id="fixture-temporal",
            version=1,
            epoch_tick=0,
            ticks_per_day=100,
            calendar=self.calendar,
            timezone=zone,
        )

    def test_calendar_round_trips_cycle_and_negative_years(self):
        for value in (
            CalendarDate(100, 1, 1),
            CalendarDate(100, 3, 30),
            CalendarDate(101, 3, 31),
            CalendarDate(102, 1, 1),
            CalendarDate(99, 2, 12),
            CalendarDate(97, 3, 31),
        ):
            index = self.calendar.date_to_day_index(value)
            self.assertEqual(self.calendar.day_index_to_date(index), value)

    def test_calendar_rejects_invalid_month_and_day(self):
        with self.assertRaises(TemporalError):
            self.calendar.date_to_day_index(CalendarDate(100, 4, 1))
        with self.assertRaises(TemporalError):
            self.calendar.date_to_day_index(CalendarDate(101, 3, 32))

    def test_weekday_is_configured_and_deterministic(self):
        self.assertEqual(self.calendar.weekday_for_day_index(0), "C")
        self.assertEqual(self.calendar.weekday_for_day_index(-1), "B")

    def test_weekday_lookup_uses_local_timezone_date(self):
        config = self.configuration(TimeZoneDefinition("fixture/weekday", 1, 10))
        self.assertEqual(config.weekday_at_utc_tick(-10), "C")
        self.assertEqual(config.weekday_at_utc_tick(90), "D")

    def test_fixed_offset_maps_to_local_and_back(self):
        config = self.configuration(TimeZoneDefinition("fixture/positive", 1, 10))
        local = config.to_local(-5)
        self.assertEqual(local, CivilDateTime(CalendarDate(100, 1, 1), 5))
        self.assertEqual(config.resolve_local(local), (-5,))

    def test_negative_offset_crosses_calendar_day_boundary(self):
        config = self.configuration(TimeZoneDefinition("fixture/negative", 1, -10))
        local = config.to_local(5)
        self.assertEqual(local, CivilDateTime(self.calendar.day_index_to_date(-1), 95))
        self.assertEqual(config.resolve_local(local), (5,))

    def test_forward_transition_exposes_nonexistent_local_times(self):
        zone = TimeZoneDefinition(
            "fixture/forward", 1, 0, (ZoneTransition(200, 20),)
        )
        config = self.configuration(zone)
        skipped = CivilDateTime(self.calendar.day_index_to_date(2), 10)
        self.assertEqual(config.resolve_local(skipped), ())

    def test_backward_transition_exposes_ambiguous_local_times(self):
        zone = TimeZoneDefinition(
            "fixture/backward", 1, 20, (ZoneTransition(200, 0),)
        )
        config = self.configuration(zone)
        repeated = CivilDateTime(self.calendar.day_index_to_date(2), 10)
        self.assertEqual(config.resolve_local(repeated), (190, 210))

    def test_timezone_transition_is_applied_at_its_exact_tick(self):
        zone = TimeZoneDefinition(
            "fixture/boundary", 1, 0, (ZoneTransition(200, 20),)
        )
        config = self.configuration(zone)
        self.assertEqual(config.to_local(199).tick_of_day, 99)
        self.assertEqual(config.to_local(200).tick_of_day, 20)

    def test_five_year_anniversary_uses_configured_calendar_not_fixed_ticks_per_year(self):
        config = self.configuration(TimeZoneDefinition("fixture/term", 1, 7))
        source = 123
        target = config.anniversary_tick(source, 5)
        source_local, target_local = config.to_local(source), config.to_local(target)
        self.assertEqual(target_local.date.year, source_local.date.year + 5)
        self.assertEqual(target_local.date.month, source_local.date.month)
        self.assertEqual(target_local.date.day, source_local.date.day)
        self.assertEqual(target_local.tick_of_day, source_local.tick_of_day)
        self.assertGreater(target, source)

    def test_anniversary_rejects_invalid_calendar_date(self):
        calendar = CalendarDefinition("fixture-short", 1, 100, ((30, 30), (30, 29)))
        config = TemporalConfiguration("fixture-invalid", 1, 0, 10, calendar,
                                       TimeZoneDefinition("fixture/invalid", 1, 0))
        source = config.resolve_local(CivilDateTime(CalendarDate(100, 2, 29), 4))[0]
        with self.assertRaises(TemporalError):
            config.anniversary_tick(source, 1)

    def test_anniversary_rejects_ambiguous_or_nonexistent_local_time(self):
        calendar = CalendarDefinition("fixture", 1, 100, ((30,),))
        # Target year 101 starts at tick 3000; offset jumps at the anniversary.
        forward = TemporalConfiguration("forward", 1, 0, 100, calendar,
            TimeZoneDefinition("forward", 1, 0, (ZoneTransition(3010, 20),)))
        backward = TemporalConfiguration("backward", 1, 0, 100, calendar,
            TimeZoneDefinition("backward", 1, 20, (ZoneTransition(2990, 0),)))
        with self.assertRaises(TemporalError):
            forward.anniversary_tick(10, 1)
        with self.assertRaises(TemporalError):
            backward.anniversary_tick(10, 1)

    def test_configuration_requires_explicit_valid_scale(self):
        with self.assertRaises(TemporalError):
            TemporalConfiguration(
                "invalid", 1, 0, 0, self.calendar,
                TimeZoneDefinition("fixture", 1, 0),
            )

    def test_runtime_clock_projects_authoritative_tick_without_advancing(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        kernel.advance_tick()
        kernel.advance_tick()
        config = self.configuration(TimeZoneDefinition("fixture/runtime", 1, 10))
        clock = RuntimeTemporalClock(kernel, config)
        before = kernel.status().world_tick
        view = clock.snapshot()
        self.assertEqual(view.world_tick, 2)
        self.assertEqual(view.civil_time, CivilDateTime(self.calendar.day_index_to_date(0), 12))
        self.assertEqual(view.weekday_name, "C")
        self.assertEqual(view.timezone_offset_ticks, 10)
        self.assertTrue(view.active)
        self.assertEqual(kernel.status().world_tick, before)

    def test_runtime_clock_freezes_displayed_time_while_paused(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        kernel.advance_tick()
        config = self.configuration(TimeZoneDefinition("fixture/runtime", 1, 0))
        clock = RuntimeTemporalClock(kernel, config)
        active = clock.snapshot()
        kernel.transition(Lifecycle.PAUSED)
        paused = clock.snapshot()
        self.assertTrue(active.active)
        self.assertFalse(paused.active)
        self.assertEqual(paused.lifecycle, "paused")
        self.assertEqual(paused.world_tick, active.world_tick)
        self.assertEqual(paused.civil_time, active.civil_time)

    def test_temporal_configuration_fingerprint_is_stable_and_content_bound(self):
        first = self.configuration(TimeZoneDefinition(
            "fixture/fingerprint", 1, 10, (ZoneTransition(500, 20),)
        ))
        equivalent = self.configuration(TimeZoneDefinition(
            "fixture/fingerprint", 1, 10, (ZoneTransition(500, 20),)
        ))
        changed = self.configuration(TimeZoneDefinition(
            "fixture/fingerprint", 2, 10, (ZoneTransition(500, 20),)
        ))
        self.assertEqual(first.canonical_payload(), equivalent.canonical_payload())
        self.assertEqual(first.sha256, equivalent.sha256)
        self.assertNotEqual(first.sha256, changed.sha256)
        self.assertEqual(len(first.sha256), 64)
        self.assertIn('"format_version":1', first.canonical_payload())

    def test_runtime_clock_reports_configuration_versions(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        config = self.configuration(TimeZoneDefinition("fixture/versioned", 7, 0))
        view = RuntimeTemporalClock(kernel, config).snapshot()
        self.assertEqual(view.calendar_version, 1)
        self.assertEqual(view.timezone_version, 7)
        self.assertEqual(view.configuration_version, 1)
        self.assertEqual(view.configuration_sha256, config.sha256)
        self.assertFalse(view.active)

    def payload(self):
        return {
            "format": "saltwater.temporal-configuration",
            "format_version": 1,
            "configuration_id": "fixture-temporal",
            "configuration_version": 1,
            "epoch_tick": 0,
            "ticks_per_day": 100,
            "calendar": {
                "calendar_id": "fixture-calendar",
                "version": 1,
                "epoch_year": 100,
                "month_cycle": [[30, 30, 30]],
            },
            "timezone": {
                "timezone_id": "fixture-zone",
                "version": 1,
                "initial_offset_ticks": 0,
                "transitions": [],
            },
        }

    def test_persisted_payload_builds_the_calendar_engine_configuration(self):
        config = temporal_configuration_from_payload(self.payload())
        self.assertEqual(config.configuration_id, "fixture-temporal")
        self.assertEqual(config.calendar.day_index_to_date(0), CalendarDate(100, 1, 1))
        self.assertEqual(config.to_local(125), CivilDateTime(CalendarDate(100, 1, 2), 25))

    def test_persisted_payload_rejects_invalid_calendar_shapes(self):
        payload = self.payload()
        payload["calendar"]["month_cycle"] = "not-a-cycle"
        with self.assertRaises(TemporalError):
            temporal_configuration_from_payload(payload)

    def test_postgres_store_loads_verified_active_configuration(self):
        payload = self.payload()
        canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        fingerprint = hashlib.sha256(canonical.encode("utf-8")).hexdigest()

        class Cursor:
            def __init__(self):
                self.query = None
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def execute(self, query):
                self.query = query
            def fetchone(self):
                return ("fixture-temporal", 1, payload, fingerprint, 0, 42, canonical)
        class Connection:
            def __init__(self):
                self.cursor_value = Cursor()
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def cursor(self):
                return self.cursor_value
            def close(self):
                pass

        connection = Connection()
        active = PostgresTemporalConfigurationStore(lambda: connection).load_active()
        self.assertEqual(active.configuration.configuration_id, "fixture-temporal")
        self.assertEqual(active.content_sha256, fingerprint)
        self.assertEqual(active.activated_tick, 0)
        self.assertEqual(active.activation_event_id, 42)
        self.assertIn("get_active_temporal_configuration()", connection.cursor_value.query)

    def test_postgres_store_rejects_fingerprint_mismatch(self):
        payload = self.payload()
        canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
        class Cursor:
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def execute(self, query):
                pass
            def fetchone(self):
                return ("fixture-temporal", 1, payload, "0" * 64, 0, 42, canonical)
        class Connection:
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def cursor(self):
                return Cursor()
            def close(self):
                pass
        with self.assertRaises(TemporalError):
            PostgresTemporalConfigurationStore(Connection).load_active()

    def test_postgres_runtime_clock_reloads_the_current_active_version(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        payloads = []
        for version in (1, 2):
            payload = self.payload()
            payload["configuration_version"] = version
            payload["calendar"]["version"] = version
            canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
            payloads.append((payload, canonical, hashlib.sha256(canonical.encode("utf-8")).hexdigest()))

        class Cursor:
            def __init__(self, row):
                self.row = row
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def execute(self, query):
                self.query = query
            def fetchone(self):
                return self.row
        class Connection:
            def __init__(self, row):
                self.cursor_value = Cursor(row)
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def cursor(self):
                return self.cursor_value
            def close(self):
                pass

        calls = []
        def connect():
            payload, canonical, fingerprint = payloads[len(calls)]
            calls.append(payload)
            return Connection((
                "fixture-temporal", payload["configuration_version"], payload,
                fingerprint, 0, 42 + len(calls), canonical,
            ))

        clock = PostgresRuntimeTemporalClock(
            kernel, PostgresTemporalConfigurationStore(connect)
        )
        self.assertEqual(clock.snapshot().configuration_version, 1)
        self.assertEqual(clock.snapshot().configuration_version, 2)
        self.assertEqual(len(calls), 2)

    def test_timezone_transitions_must_be_ordered(self):
        with self.assertRaises(TemporalError):
            TimeZoneDefinition(
                "invalid", 1, 0,
                (ZoneTransition(20, 1), ZoneTransition(20, 2)),
            )


if __name__ == "__main__":
    unittest.main()
