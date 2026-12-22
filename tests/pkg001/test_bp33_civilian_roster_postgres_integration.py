"""Disposable PostgreSQL integration check for the BP33 roster read adapter."""
from __future__ import annotations

import os

import psycopg

from runtime.bp33_civilian_roster_postgres import PostgresBP33CivilianRosterReadPort
from runtime.bp33_civilian_roster_planner import plan_explicit_weekly_roster
from runtime.bp33_civilian_roster import RosterError
from runtime.bp33_civilian_roster_store import PostgresCivilianRosterStore


def main() -> None:
    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        raise RuntimeError("DATABASE_URL is required for disposable BP33 PostgreSQL acceptance")

    port = PostgresBP33CivilianRosterReadPort(
        lambda: psycopg.connect(database_url)
    )
    # Player-facing roster inspection uses the separately restricted read adapter.
    player_roster_store = PostgresCivilianRosterStore(
        lambda: psycopg.connect(database_url)
    )
    visible_roster = player_roster_store.list_for_employment(
        "BP33-FIXTURE-EMPLOYMENT", at_tick=12
    )
    assert len(visible_roster) == 5
    assert {shift.day_of_week for shift in visible_roster} == {1, 2, 3, 4}
    assert any(
        shift.day_of_week == 1 and shift.start_minute == 1020
        and shift.end_minute == 1080
        for shift in visible_roster
    )

    snapshot = port(world_tick=12)
    assignment = snapshot["assignment"]

    assert assignment.assignment_id == "BP33-ROSTER-READ-EMPLOYMENT"
    assert assignment.employer_ref == "BP33-ROSTER-READ-ORGANISATION"
    assert assignment.person_ref.isdecimal()
    assert snapshot["employer_status"] == "active"
    assert snapshot["employer_operating_hours"] == {
        1: (540, 1020), 2: (540, 1020), 3: (540, 1020),
        4: (540, 1020), 5: (540, 1020),
    }
    # The second Monday schedule version becomes effective at tick 20;
    # the earlier version remains the correct result at tick 12.
    later_snapshot = port(world_tick=20)
    assert later_snapshot["employer_operating_hours"][1] == (600, 960)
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
        "PASS: PostgreSQL BP33 read adapter resolved organisation employment and BP04 organisation hours, "
        "loaded five employee-wide shifts, the player reader displayed the persisted five-shift roster, and the planner rejected the real overlap"
    )


if __name__ == "__main__":
    main()
