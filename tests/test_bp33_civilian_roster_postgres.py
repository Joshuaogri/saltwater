"""Tests for the read-only PostgreSQL BP33 roster adapter."""
from __future__ import annotations

import unittest
from datetime import time
from decimal import Decimal

from runtime.bp33_civilian_roster_postgres import (
    BP33CivilianRosterReadError,
    PostgresBP33CivilianRosterReadPort,
    create_postgres_bp33_civilian_roster_plan_provider,
)


EMPLOYMENT_ROW = (
    "EMP-100", 100, "BUS-100", "active", 1, "OCC-RET-001",
    "customer service", "experienced",
    ("communication", "customer_service", "teamwork", "food_safety"),
    (), "standard_day", Decimal("40.00"), None, "EST-100", "business",
)
SCHEDULE_ROWS = [
    (0, True, time(8, 0), time(18, 0)),
    (1, True, time(8, 0), time(18, 0)),
    (2, True, time(8, 0), time(18, 0)),
    (3, True, time(8, 0), time(18, 0)),
    (4, True, time(8, 0), time(18, 0)),
    (5, False, None, None),
    (6, False, None, None),
]


class FakeCursor:
    def __init__(self, responses):
        self.responses = list(responses)
        self.executed = []
        self.current = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, sql, params):
        self.executed.append((sql, params))
        self.current = self.responses.pop(0)

    def fetchone(self):
        return self.current

    def fetchall(self):
        return self.current


class FakeConnection:
    def __init__(self, cursor):
        self._cursor = cursor

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self._cursor


class FakeBP04Lookup:
    def __init__(self, *, status="active", hours=None, patterns=("single_or_split_day", "weekday")):
        self.business = {"business_id": "BUS-100", "status": status}
        self.establishment = {"establishment_id": "EST-100", "business_id": "BUS-100"}
        self.hours = list(SCHEDULE_ROWS if hours is None else hours)
        self.patterns = tuple(patterns)

    def get(self, kind, identity):
        if kind == "business" and identity == "BUS-100":
            return self.business
        if kind == "establishment" and identity == "EST-100":
            return self.establishment
        return None

    def business_staff_shift_patterns(self, business_id, establishment_id, world_tick):
        if business_id != "BUS-100" or establishment_id != "EST-100" or world_tick < 0:
            raise ValueError("unexpected archive identity")
        if self.business["status"] != "active":
            return ()
        return self.patterns

    def business_operating_hours(self, business_id, establishment_id, world_tick):
        if business_id != "BUS-100" or establishment_id != "EST-100" or world_tick < 0:
            raise ValueError("unexpected archive identity")
        return self.hours

class BP33CivilianRosterPostgresReadTests(unittest.TestCase):
    def test_reads_one_employment_and_explicit_bp04_hours(self):
        cursor = FakeCursor([EMPLOYMENT_ROW, []])
        port = PostgresBP33CivilianRosterReadPort(
            lambda: FakeConnection(cursor), bp04_lookup=FakeBP04Lookup()
        )
        snapshot = port(world_tick=10)
        self.assertEqual(snapshot["assignment"].assignment_id, "EMP-100")
        self.assertEqual(snapshot["assignment"].person_ref, "100")
        self.assertEqual(snapshot["employer_status"], "active")
        self.assertEqual(snapshot["assignment"].employer_ref, "BUS-100")
        self.assertEqual(snapshot["employer_operating_hours"][1], (480, 1080))
        self.assertEqual(snapshot["employer_operating_hours"][5], (480, 1080))
        self.assertEqual(snapshot["existing_shifts"], ())
        self.assertEqual(len(cursor.executed), 2)
        self.assertTrue(all(sql.lstrip().upper().startswith(("SELECT", "WITH")) for sql, _ in cursor.executed))
        self.assertEqual(cursor.executed[0][1], (10, 10, 10, 10))
        self.assertIn("OFFSET", cursor.executed[0][0])
        self.assertIn("SELECT COUNT(*) FROM eligible", cursor.executed[0][0])
        self.assertNotIn("sw_property.business", cursor.executed[0][0])
        self.assertNotIn("business_daily_schedule", cursor.executed[0][0])


    def test_business_employment_requires_archive_backed_bp04_lookup(self):
        cursor = FakeCursor([EMPLOYMENT_ROW])
        with self.assertRaises(BP33CivilianRosterReadError):
            PostgresBP33CivilianRosterReadPort(lambda: FakeConnection(cursor))(world_tick=10)
        self.assertEqual(len(cursor.executed), 1)
        self.assertNotIn("sw_property.business", cursor.executed[0][0])
    def test_business_employment_rejects_unsupported_archive_shift_pattern(self):
        cursor = FakeCursor([EMPLOYMENT_ROW])
        with self.assertRaises(BP33CivilianRosterReadError):
            PostgresBP33CivilianRosterReadPort(
                lambda: FakeConnection(cursor),
                bp04_lookup=FakeBP04Lookup(patterns=("rotating_24_hour",)),
            )(world_tick=10)
    def test_reads_organisation_employment_and_bp04_organisation_hours(self):
        organisation_row = (
            "EMP-ORG-1", 101, "ORG-100", "active", 2, "OCC-ADM-001",
            "administration", "experienced", ("communication",), (),
            "standard_day", Decimal("40.00"), "active", None, "organisation",
        )
        organisation_hours = [
            (0, True, time(9, 0), time(17, 0)),
            (1, True, time(9, 0), time(17, 0)),
            (2, True, time(9, 0), time(17, 0)),
            (3, True, time(9, 0), time(17, 0)),
            (4, True, time(9, 0), time(17, 0)),
            (5, False, None, None),
            (6, False, None, None),
        ]
        cursor = FakeCursor([organisation_row, organisation_hours, []])
        snapshot = PostgresBP33CivilianRosterReadPort(
            lambda: FakeConnection(cursor)
        )(world_tick=10)
        self.assertEqual(snapshot["assignment"].employer_ref, "ORG-100")
        self.assertEqual(snapshot["employer_status"], "active")
        self.assertEqual(snapshot["employer_operating_hours"][1], (540, 1020))
        self.assertIn("organisation_daily_schedule", cursor.executed[1][0])
        self.assertEqual(cursor.executed[1][1], ("ORG-100", 10, 10))

    def test_organisation_schedule_rejects_duplicate_effective_weekday(self):
        organisation_row = (
            "EMP-ORG-1", 101, "ORG-100", "active", 2, "OCC-ADM-001",
            "administration", "experienced", ("communication",), (),
            "standard_day", Decimal("40.00"), "active", None, "organisation",
        )
        duplicate_day = [
            (0, True, time(9, 0), time(17, 0)),
            (0, True, time(10, 0), time(16, 0)),
        ]
        cursor = FakeCursor([organisation_row, duplicate_day, []])
        with self.assertRaises(BP33CivilianRosterReadError):
            PostgresBP33CivilianRosterReadPort(
                lambda: FakeConnection(cursor)
            )(world_tick=10)

    def test_factory_composes_postgres_reader_with_explicit_planner(self):
        cursor = FakeCursor([EMPLOYMENT_ROW, []])
        provider = create_postgres_bp33_civilian_roster_plan_provider(
            lambda: FakeConnection(cursor), bp04_lookup=FakeBP04Lookup()
        )
        plan = provider(world_tick=10)
        self.assertEqual(plan["assignment"].assignment_id, "EMP-100")
        self.assertEqual(len(plan["shifts"]), 5)
        self.assertEqual(plan["shifts"][0].start_minute, 540)

    def test_no_eligible_employment_returns_idle_without_more_queries(self):
        cursor = FakeCursor([None])
        port = PostgresBP33CivilianRosterReadPort(lambda: FakeConnection(cursor))
        self.assertIsNone(port(world_tick=10))
        self.assertEqual(len(cursor.executed), 1)

    def test_reads_employee_wide_existing_shift_conflicts(self):
        other_shift = (
            "OTHER-SHIFT", "OTHER-EMP", 100, "BUS-OTHER",
            1, 600, 660, 2, None,
        )
        cursor = FakeCursor([EMPLOYMENT_ROW, [other_shift]])
        snapshot = PostgresBP33CivilianRosterReadPort(
            lambda: FakeConnection(cursor), bp04_lookup=FakeBP04Lookup()
        )(world_tick=10)
        self.assertEqual(len(snapshot["existing_shifts"]), 1)
        self.assertEqual(snapshot["existing_shifts"][0].person_ref, "100")
        self.assertEqual(snapshot["existing_shifts"][0].employer_ref, "BUS-OTHER")

    def test_inactive_business_status_is_preserved_for_planner_to_skip(self):
        cursor = FakeCursor([EMPLOYMENT_ROW, []])
        snapshot = PostgresBP33CivilianRosterReadPort(
            lambda: FakeConnection(cursor), bp04_lookup=FakeBP04Lookup(status="inactive")
        )(world_tick=10)
        self.assertEqual(snapshot["employer_status"], "inactive")

    def test_open_day_without_explicit_hours_fails_closed(self):
        cursor = FakeCursor([EMPLOYMENT_ROW, []])
        with self.assertRaises(BP33CivilianRosterReadError):
            PostgresBP33CivilianRosterReadPort(
                lambda: FakeConnection(cursor),
                bp04_lookup=FakeBP04Lookup(hours=[(0, True, None, None)]),
            )(world_tick=10)

    def test_invalid_employment_row_fails_closed(self):
        cursor = FakeCursor([("EMP-100",)])
        with self.assertRaises(BP33CivilianRosterReadError):
            PostgresBP33CivilianRosterReadPort(
                lambda: FakeConnection(cursor)
            )(world_tick=10)

    def test_database_error_is_sanitised(self):
        def unavailable():
            raise OSError("private connection details")
        with self.assertRaises(BP33CivilianRosterReadError) as raised:
            PostgresBP33CivilianRosterReadPort(unavailable)(world_tick=10)
        self.assertNotIn("private connection details", str(raised.exception))

    def test_invalid_tick_rejected(self):
        with self.assertRaises(BP33CivilianRosterReadError):
            PostgresBP33CivilianRosterReadPort(lambda: None)(world_tick=True)


if __name__ == "__main__":
    unittest.main()
