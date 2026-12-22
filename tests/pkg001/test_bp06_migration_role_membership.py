"""Regression tests for BP06's non-escalating migration-role membership guard."""
from __future__ import annotations

import unittest
from unittest.mock import Mock

from scripts.migrate_bp06 import ensure_current_user_role_membership


class Bp06RoleMembershipTests(unittest.TestCase):
    def test_existing_membership_is_accepted_without_grant(self):
        conn = Mock()
        conn.execute.return_value.fetchone.return_value = (True,)

        ensure_current_user_role_membership(conn, "sw_police_owner")

        conn.execute.assert_called_once_with(
            "SELECT pg_has_role(current_user, %s, 'MEMBER')",
            ("sw_police_owner",),
        )
        self.assertFalse(any("GRANT" in str(call) for call in conn.mock_calls))

    def test_missing_membership_fails_closed_without_grant(self):
        conn = Mock()
        conn.execute.return_value.fetchone.return_value = (False,)

        with self.assertRaisesRegex(RuntimeError, "refusing to issue GRANT"):
            ensure_current_user_role_membership(conn, "sw_police_owner")

        conn.execute.assert_called_once_with(
            "SELECT pg_has_role(current_user, %s, 'MEMBER')",
            ("sw_police_owner",),
        )
        self.assertFalse(any("GRANT" in str(call) for call in conn.mock_calls))


if __name__ == "__main__":
    unittest.main()
