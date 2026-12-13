"""Disposable PostgreSQL integration check for the BP33 roster read adapter."""
from __future__ import annotations

import os

import psycopg

from runtime.bp33_civilian_roster_postgres import PostgresBP33CivilianRosterReadPort
from runtime.bp33_civilian_roster_planner import plan_explicit_weekly_roster
from runtime.bp33_civilian_roster import RosterError


def main() -> None:
    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        raise RuntimeError("DATABASE_URL is required for disposable BP33 PostgreSQL acceptance")

    port = PostgresBP33CivilianRosterReadPort(
        lambda: psycopg.connect(database_url)
    )
    snapshot = port(world_tick=12)
    assignment = snapshot["assignment"]

    assert assignment.assignment_id == "BP33-ROSTER-READ-EMPLOYMENT"
    assert assignment.person_ref.isdecimal()
    assert snapshot["employer_status"] == "active"
    assert snapshot["employer_operating_hours"] == {
        1: (480, 1080), 2: (480, 1080), 3: (480, 1080),
        4: (480, 1080), 5: (480, 1080),
    }
    assert len(snapshot["existing_shifts"]) == 5
    assert all(
        shift.person_ref == assignment.person_ref
        for shift in snapshot["existing_shifts"]
    )

    try:
        plan_explicit_weekly_roster(
            assignment,
            employer_status=snapshot["employer_status"],
            employer_operating_hours=snapshot["employer_operating_hours"],
            effective_from_tick=12,
            existing_shifts=snapshot["existing_shifts"],
        )
    except RosterError as exc:
        assert "overlapping" in str(exc)
    else:
        raise AssertionError("planner failed to detect the employee's existing cross-employer shift")

    print(
        "PASS: PostgreSQL BP33 read adapter resolved canonical employment and BP04 hours, "
        "loaded five employee-wide shifts, and the planner rejected the real overlap"
    )


if __name__ == "__main__":
    main()
