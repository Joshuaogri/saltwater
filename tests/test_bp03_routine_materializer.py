import unittest

from runtime.bp03_routine_materializer import (
    PostgresBP03RoutineMaterializer,
    ROUTINE_WRITER_SQL,
)


class FakeCursor:
    def __init__(self, *, state=(2, True, False, 17), residents=None):
        self.state = state
        self.residents = residents if residents is not None else [
            (1, "BP02:ADDRESS:1", 101, "ACTIVE_IN_GAME"),
            (2, "BP02:ADDRESS:2", 102, "ACTIVE_IN_GAME"),
        ]
        self.row = None
        self.rows = []
        self.statements = []
        self.write_count = 0

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, statement, params=None):
        self.statements.append((statement, params))
        if statement.startswith("SELECT state,player_present"):
            self.row = self.state
        elif "FROM sw_people.population_state p" in statement:
            self.rows = self.residents
        elif statement == ROUTINE_WRITER_SQL:
            self.write_count += 1
            self.row = (1000 + self.write_count,)
        else:
            raise AssertionError(f"unexpected SQL: {statement}")

    def fetchone(self):
        return self.row

    def fetchall(self):
        return self.rows


class FakeConnection:
    def __init__(self, cursor):
        self.cursor_instance = cursor

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self.cursor_instance


class BP03RoutineMaterializerTests(unittest.TestCase):
    def build(self, cursor, *, authorized=True):
        connection = FakeConnection(cursor)
        authorize = (lambda _person_id, _approval: authorized) if authorized is not None else None
        return PostgresBP03RoutineMaterializer(lambda: connection, authorize), cursor

    def test_default_dry_run_is_read_only_and_excludes_player(self):
        materializer, cursor = self.build(FakeCursor())
        result = materializer.materialize(player_person_id=2)
        self.assertFalse(result.applied)
        self.assertEqual(result.world_tick, 17)
        self.assertEqual(result.planned_count, 1)
        self.assertEqual(result.routine_ids, ())
        self.assertEqual(cursor.write_count, 0)
        self.assertFalse(any(sql == ROUTINE_WRITER_SQL for sql, _ in cursor.statements))

    def test_apply_requires_separate_approval_and_exact_record_count(self):
        materializer, cursor = self.build(FakeCursor())
        with self.assertRaises(PermissionError):
            materializer.materialize(player_person_id=99, apply=True, max_records=2)
        with self.assertRaises(ValueError):
            materializer.materialize(
                player_person_id=99, apply=True,
                approval_reference="APPROVED-ROUTINE-MATERIALISATION",
                max_records=1,
            )
        self.assertEqual(cursor.write_count, 0)

    def test_apply_uses_only_bp03_owner_writer_after_runtime_guard(self):
        materializer, cursor = self.build(FakeCursor())
        result = materializer.materialize(
            player_person_id=99,
            apply=True,
            approval_reference="APPROVED-ROUTINE-MATERIALISATION",
            max_records=2,
        )
        self.assertTrue(result.applied)
        self.assertEqual(result.planned_count, 2)
        self.assertEqual(result.routine_ids, (1001, 1002))
        self.assertEqual(cursor.write_count, 2)
        self.assertTrue(all(
            sql == ROUTINE_WRITER_SQL
            for sql, _ in cursor.statements
            if "record_person_routine" in sql
        ))
        self.assertTrue(all(
            "APPROVED-ROUTINE-MATERIALISATION" in params[-1]
            for sql, params in cursor.statements
            if sql == ROUTINE_WRITER_SQL
        ))

    def test_apply_requires_verified_npc_director_authority(self):
        for authorized in (None, False):
            materializer, cursor = self.build(FakeCursor(), authorized=authorized)
            with self.assertRaises(PermissionError):
                materializer.materialize(
                    player_person_id=99,
                    apply=True,
                    approval_reference="APPROVED-ROUTINE-MATERIALISATION",
                    max_records=2,
                )
            self.assertEqual(cursor.write_count, 0)

    def test_apply_fails_closed_when_runtime_is_not_running_or_player_absent(self):
        for state in ((1, True, False, 17), (2, False, False, 17), (2, True, True, 17)):
            materializer, cursor = self.build(FakeCursor(state=state))
            with self.assertRaises(RuntimeError):
                materializer.materialize(
                    player_person_id=99,
                    apply=True,
                    approval_reference="APPROVED-ROUTINE-MATERIALISATION",
                    max_records=2,
                )
            self.assertEqual(cursor.write_count, 0)

    def test_unresolved_bp02_residence_fails_before_any_write(self):
        materializer, cursor = self.build(FakeCursor(
            residents=[(1, "BP02:UNKNOWN", None, None)]
        ))
        with self.assertRaises(RuntimeError):
            materializer.materialize(
                player_person_id=99,
                apply=True,
                approval_reference="APPROVED-ROUTINE-MATERIALISATION",
                max_records=1,
            )
        self.assertEqual(cursor.write_count, 0)


if __name__ == "__main__":
    unittest.main()
