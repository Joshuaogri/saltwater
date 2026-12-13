import unittest

from runtime.bp33_civilian_employment_store import (
    CivilianEmploymentStoreError,
    PostgresCivilianEmploymentWriter,
)


class FakeCursor:
    def __init__(self, row=("EMP-1", "active", False), error=None):
        self.row = row
        self.error = error
        self.sql = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def execute(self, sql, params):
        self.sql = sql
        self.params = params
        if self.error:
            raise self.error

    def fetchone(self):
        return self.row


class FakeConnection:
    def __init__(self, cursor):
        self._cursor = cursor

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def cursor(self):
        return self._cursor


def valid_request():
    return dict(
        employment_id="EMP-1",
        person_id=101,
        employer_business_id="BUS-1",
        employer_organisation_id=None,
        establishment_id=None,
        role_title="Retail assistant",
        employment_status="active",
        effective_from_tick=10,
        recorded_tick=10,
        source_ref="BP33:fixture",
        actor_ref="npc-director:hr",
        evidence_class="generated_fictional_canon",
        idempotency_key="bp33:emp:1",
        occupation_id="OCC-RET-001",
        specialisation="customer service",
        career_level="entry",
        skill_ids=("communication", "customer_service", "teamwork", "food_safety"),
        qualification_refs=(),
        schedule_template_id="standard_day",
        weekly_hours=40,
    )


class BP33CivilianEmploymentStoreTests(unittest.TestCase):
    def test_calls_only_parameterised_canonical_writer(self):
        cursor = FakeCursor()
        writer = PostgresCivilianEmploymentWriter(lambda: FakeConnection(cursor))

        result = writer.start(**valid_request())

        self.assertEqual(result.employment_id, "EMP-1")
        self.assertEqual(result.employment_status, "active")
        self.assertFalse(result.replayed)
        self.assertIn("sw_hr.start_civilian_employment", cursor.sql)
        self.assertIn("%s::integer", cursor.sql)
        self.assertIn("%s::bigint", cursor.sql)
        self.assertIn("%s::text[]", cursor.sql)
        self.assertIn("%s::numeric", cursor.sql)
        self.assertEqual(cursor.sql.count("%s"), 20)
        self.assertEqual(len(cursor.params), 20)
        self.assertEqual(cursor.params[16], [
            "communication", "customer_service", "teamwork", "food_safety"
        ])
        self.assertEqual(cursor.params[17], [])

    def test_returns_idempotent_replay_flag(self):
        cursor = FakeCursor(("EMP-1", "active", True))
        result = PostgresCivilianEmploymentWriter(
            lambda: FakeConnection(cursor)
        ).start(**valid_request())
        self.assertTrue(result.replayed)

    def test_database_errors_are_safely_wrapped(self):
        cursor = FakeCursor(error=RuntimeError("sensitive database detail"))
        writer = PostgresCivilianEmploymentWriter(lambda: FakeConnection(cursor))
        with self.assertRaises(CivilianEmploymentStoreError) as raised:
            writer.start(**valid_request())
        self.assertNotIn("sensitive database detail", str(raised.exception))

    def test_invalid_database_result_is_rejected(self):
        cursor = FakeCursor(("EMP-1", "active", "false"))
        writer = PostgresCivilianEmploymentWriter(lambda: FakeConnection(cursor))
        with self.assertRaises(CivilianEmploymentStoreError):
            writer.start(**valid_request())


if __name__ == "__main__":
    unittest.main()
