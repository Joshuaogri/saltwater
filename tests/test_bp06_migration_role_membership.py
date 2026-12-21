"""Regression tests for BP06 migration role-membership safety."""

import pytest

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


def test_existing_membership_is_accepted_without_grant():
    conn = FakeConnection(True)

    ensure_current_user_role_membership(conn, "sw_people_owner")

    assert conn.calls == [
        ("SELECT pg_has_role(current_user, %s, 'MEMBER')", ("sw_people_owner",))
    ]


def test_missing_membership_fails_closed_without_grant():
    conn = FakeConnection(False)

    with pytest.raises(RuntimeError, match="refusing to issue GRANT"):
        ensure_current_user_role_membership(conn, "sw_people_owner")

    assert len(conn.calls) == 1
    assert "GRANT" not in conn.calls[0][0]
