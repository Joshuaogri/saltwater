from __future__ import annotations

import unittest

from runtime.bp33_civilian_roster import WeeklyShift
from runtime.bp33_civilian_roster_store import (
    CivilianRosterStoreError,
    PostgresCivilianRosterStore,
)


class FakeCursor:
    def __init__(self, row=None, rows=(), error=None):
        self.row = row
        self.rows = list(rows)
        self.error = error
        self.executed = None

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def execute(self, sql, params):
        self.executed = (sql, params)
        if self.error:
            raise self.error

    def fetchone(self):
        return self.row

    def fetchall(self):
        return self.rows


class FakeConnection:
    def __init__(self, cursor):
        self._cursor = cursor

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def cursor(self):
        return self._cursor


class CivilianRosterStoreTests(unittest.TestCase):
    def setUp(self):
        self.shift = WeeklyShift(
            shift_id="SHIFT-001", assignment_id="EMP-001",
            person_ref="42", employer_ref="BIZ-001",
            day_of_week=1, start_minute=540, end_minute=1020,
            effective_from_tick=10,
        )

    def test_record_uses_controlled_writer_and_bound_parameters(self):
        cursor = FakeCursor(row=("SHIFT-001", False))
        store = PostgresCivilianRosterStore(lambda: FakeConnection(cursor))
        result = store.record_shift(
            self.shift, recorded_tick=12, actor_ref="npc-director:main",
            source_ref="game:roster:1", evidence_class="generated_fictional_canon",
            idempotency_key="roster:shift:1",
        )
        self.assertEqual(result.shift_id, "SHIFT-001")
        self.assertFalse(result.replayed)
        sql, params = cursor.executed
        self.assertIn("sw_hr.record_civilian_weekly_shift", sql)
        self.assertEqual(params, (
            "SHIFT-001", "EMP-001", 1, 540, 1020, 10, None, 12,
            "npc-director:main", "game:roster:1",
            "generated_fictional_canon", "roster:shift:1",
        ))

    def test_record_returns_idempotent_replay(self):
        cursor = FakeCursor(row=("SHIFT-001", True))
        store = PostgresCivilianRosterStore(lambda: FakeConnection(cursor))
        result = store.record_shift(
            self.shift, recorded_tick=12, actor_ref="npc-director:main",
            source_ref="game:roster:1", evidence_class="generated_fictional_canon",
            idempotency_key="roster:shift:1",
        )
        self.assertTrue(result.replayed)

    def test_record_rejects_invalid_result_and_hides_database_error(self):
        invalid = PostgresCivilianRosterStore(
            lambda: FakeConnection(FakeCursor(row=("SHIFT-001", 1)))
        )
        with self.assertRaises(CivilianRosterStoreError):
            invalid.record_shift(
                self.shift, recorded_tick=12, actor_ref="director",
                source_ref="source", evidence_class="gameplay_action",
                idempotency_key="key",
            )
        failed = PostgresCivilianRosterStore(
            lambda: FakeConnection(FakeCursor(error=RuntimeError("sensitive db detail")))
        )
        with self.assertRaisesRegex(CivilianRosterStoreError, "writer unavailable"):
            failed.record_shift(
                self.shift, recorded_tick=12, actor_ref="director",
                source_ref="source", evidence_class="gameplay_action",
                idempotency_key="key",
            )

    def test_record_roster_uses_one_transaction_for_all_explicit_shifts(self):
        class RosterCursor(FakeCursor):
            def fetchone(self):
                return (self.executed[1][0], False)
        cursor = RosterCursor()
        connections = []
        def connect():
            connection = FakeConnection(cursor)
            connections.append(connection)
            return connection
        second = WeeklyShift(
            shift_id="SHIFT-002", assignment_id="EMP-001",
            person_ref="42", employer_ref="BIZ-001",
            day_of_week=2, start_minute=540, end_minute=1020,
            effective_from_tick=10,
        )
        store = PostgresCivilianRosterStore(connect)
        results = store.record_roster(
            (self.shift, second), recorded_tick=12,
            actor_ref="npc-director:main", source_ref="game:roster:1",
            evidence_class="generated_fictional_canon",
            idempotency_key_prefix="bp33:roster:EMP-001",
        )
        self.assertEqual([item.shift_id for item in results], ["SHIFT-001", "SHIFT-002"])
        self.assertEqual(len(connections), 1)
        self.assertEqual(cursor.executed[1][-1], "bp33:roster:EMP-001:SHIFT-002")

    def test_record_roster_rejects_invalid_prefix_before_database_access(self):
        store = PostgresCivilianRosterStore(lambda: self.fail("database should not be called"))
        with self.assertRaises(ValueError):
            store.record_roster(
                (self.shift,), recorded_tick=12, actor_ref="npc-director:main",
                source_ref="game:roster:1", evidence_class="generated_fictional_canon",
                idempotency_key_prefix="x" * 160,
            )

    def test_list_reads_only_current_effective_shifts_and_maps_refs(self):
        row = ("SHIFT-001", "EMP-001", 42, "BIZ-001", 1, 540, 1020, 10, None)
        cursor = FakeCursor(rows=[row])
        store = PostgresCivilianRosterStore(lambda: FakeConnection(cursor))
        result = store.list_for_employment("EMP-001", at_tick=20)
        self.assertEqual(result, (self.shift,))
        sql, params = cursor.executed
        self.assertIn("JOIN sw_hr.employment", sql)
        self.assertEqual(params, ("EMP-001", 20, 20))

    def test_list_rejects_invalid_rows_and_wraps_read_errors(self):
        store = PostgresCivilianRosterStore(
            lambda: FakeConnection(FakeCursor(rows=[("too", "short")]))
        )
        with self.assertRaises(CivilianRosterStoreError):
            store.list_for_employment("EMP-001", at_tick=20)
        failed = PostgresCivilianRosterStore(
            lambda: FakeConnection(FakeCursor(error=RuntimeError("sensitive db detail")))
        )
        with self.assertRaisesRegex(CivilianRosterStoreError, "reader unavailable"):
            failed.list_for_employment("EMP-001", at_tick=20)

    def test_input_validation_precedes_database_access(self):
        store = PostgresCivilianRosterStore(lambda: self.fail("database should not be called"))
        with self.assertRaises(ValueError):
            store.list_for_employment("", at_tick=1)
        with self.assertRaises(ValueError):
            store.list_for_employment("EMP-001", at_tick=-1)


if __name__ == "__main__":
    unittest.main()
