import unittest
from datetime import datetime, timezone
from uuid import uuid4

from runtime.postgres_sessions import PostgresSessionLifecycle


class Cursor:
    def __init__(self, row):
        self.row = row
        self.calls = []

    def execute(self, sql, params):
        self.calls.append((sql, params))

    def fetchone(self):
        return self.row


class IssuanceCursor:
    def __init__(self):
        self.responses = [("active",), ("BP42-PLAYER-BASELINE-V1",)]
        self.calls = []

    def execute(self, sql, params=None):
        self.calls.append((sql, params))

    def fetchone(self):
        return self.responses.pop(0)


class PostgresSessionLifecycleTests(unittest.TestCase):
    def setUp(self):
        self.session_id = uuid4()
        self.principal_id = uuid4()
        self.now = datetime.now(timezone.utc)

    def test_session_issuance_uses_select_only_principal_and_policy_reads(self):
        cursor = IssuanceCursor()
        issued = PostgresSessionLifecycle(lambda: None).issue_in_transaction(
            cursor, self.principal_id, now=self.now,
        )

        self.assertTrue(issued.credential)
        self.assertEqual(issued.principal_id, self.principal_id)
        self.assertEqual(issued.policy_version, "BP42-PLAYER-BASELINE-V1")
        self.assertEqual(len(cursor.calls), 3)
        principal_sql = cursor.calls[0][0].upper()
        policy_sql = cursor.calls[1][0].upper()
        self.assertIn("FROM SW_AUTH.PRINCIPAL", principal_sql)
        self.assertIn("FROM SW_AUTH.POLICY_VERSION", policy_sql)
        self.assertNotIn("FOR SHARE", principal_sql)
        self.assertNotIn("FOR SHARE", policy_sql)
        self.assertIn("INSERT INTO SW_AUTH.SESSION", cursor.calls[2][0].upper())

    def test_transaction_revoke_is_session_and_principal_scoped(self):
        cursor = Cursor((self.session_id,))
        result = PostgresSessionLifecycle.revoke_in_transaction(
            cursor, self.session_id, principal_id=self.principal_id, now=self.now
        )
        self.assertTrue(result)
        sql, params = cursor.calls[0]
        self.assertIn("status='revoked'", sql)
        self.assertIn("status IN ('active','restricted')", sql)
        self.assertEqual(params, (self.now, self.session_id, self.principal_id, self.principal_id))

    def test_transaction_revoke_returns_false_for_already_inactive_session(self):
        cursor = Cursor(None)
        result = PostgresSessionLifecycle.revoke_in_transaction(
            cursor, self.session_id, principal_id=self.principal_id, now=self.now
        )
        self.assertFalse(result)

    def test_transaction_revoke_rejects_invalid_identity_and_naive_time(self):
        cursor = Cursor((self.session_id,))
        with self.assertRaises(TypeError):
            PostgresSessionLifecycle.revoke_in_transaction(
                cursor, "not-a-uuid", principal_id=self.principal_id, now=self.now
            )
        with self.assertRaises(ValueError):
            PostgresSessionLifecycle.revoke_in_transaction(
                cursor, self.session_id, principal_id=self.principal_id,
                now=datetime(2026, 12, 11),
            )
        self.assertEqual(cursor.calls, [])


if __name__ == "__main__":
    unittest.main()
