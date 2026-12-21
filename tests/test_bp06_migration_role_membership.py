"""Regression tests for BP06 migration role-membership safety."""

import unittest

from scripts.migrate_bp06 import ensure_current_user_role_membership


class FakeConnection:
    def __init__(self, is_member):
        self.is_member = is_member
        self.calls = []

    def execute(self, sql, params):
        self.calls.append((sql, params))
        return self

    def fetchone(self):
        return (self.is_member,)


class RoleMembershipTests(unittest.TestCase):
    def test_existing_membership_is_accepted_without_grant(self):
        conn = FakeConnection(True)

        ensure_current_user_role_membership(conn, "sw_people_owner")

        self.assertEqual(
            conn.calls,
            [("SELECT pg_has_role(current_user, %s, 'MEMBER')", ("sw_people_owner",))],
        )

    def test_missing_membership_fails_closed_without_grant(self):
        conn = FakeConnection(False)

        with self.assertRaisesRegex(RuntimeError, "refusing to issue GRANT"):
            ensure_current_user_role_membership(conn, "sw_people_owner")

        self.assertEqual(len(conn.calls), 1)
        self.assertNotIn("GRANT", conn.calls[0][0])


if __name__ == "__main__":
    unittest.main()
