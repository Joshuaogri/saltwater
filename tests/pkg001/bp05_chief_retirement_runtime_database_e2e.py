"""Authenticated runtime-to-database BP05 succession after mandatory retirement."""
from __future__ import annotations

import os
from uuid import UUID

import psycopg

from runtime.bp07_service_year import PostgresServiceYearReader
from runtime.chief_appointment import PostgresChiefAppointmentService
from runtime.chief_selection_store import PostgresChiefSelectionStore
from runtime.kernel import PostgresRuntimeStore, RuntimeKernel
from runtime.temporal import PostgresTemporalConfigurationStore


def connect():
    return psycopg.connect(
        host=os.environ.get("PGHOST", "localhost"),
        port=int(os.environ.get("PGPORT", "5432")),
        dbname=os.environ.get("PGDATABASE", "saltwater_test"),
        user=os.environ.get("PGUSER", "saltwater_test"),
        password=os.environ.get("PGPASSWORD", "test-only"),
    )


def main():
    runtime = RuntimeKernel(PostgresRuntimeStore(connect))
    temporal = PostgresTemporalConfigurationStore(connect)
    service_years = PostgresServiceYearReader(connect, temporal, runtime)
    selection = PostgresChiefSelectionStore(connect, service_years, runtime)
    appointments = PostgresChiefAppointmentService(
        connect, selection, service_years, runtime, temporal
    )

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT target_tick,outgoing_term_id,cycle_id,successor_personnel_id
                FROM sw_test.bp07_chief_retirement_successor_fixture
                WHERE fixture_id='BP07-CHIEF-RETIREMENT-SUCCESSOR'
                """
            )
            fixture = cur.fetchone()
    if fixture is None:
        raise AssertionError("BP07 mandatory-retirement successor fixture is missing")

    target_tick, outgoing_term_id, cycle_id, expected_successor = fixture
    outgoing_term_id = UUID(str(outgoing_term_id))
    cycle_id = UUID(str(cycle_id))
    expected_successor = UUID(str(expected_successor))
    if runtime.status().world_tick != target_tick:
        raise AssertionError("runtime is not at the exact mandatory-retirement boundary")

    result = appointments.appoint(cycle_id)
    if (
        result.selection_cycle_id != cycle_id
        or result.effective_tick != target_tick
        or result.selection.selection_route != "highest_rank_below_30_years"
        or UUID(result.selection.selected_personnel_id) != expected_successor
    ):
        raise AssertionError("runtime did not appoint the frozen successor after mandatory retirement")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT term_id,personnel_id,term_number,renewal_of_term_id,
                       starts_at_tick,ends_at_tick_exclusive
                FROM sw_police.chief_term
                WHERE position_appointment_id=%s
                """,
                (result.position_appointment_id,),
            )
            term = cur.fetchone()
            cur.execute(
                """
                SELECT sw_police.authorised_post_occupancy_at_tick(%s,%s,NULL)
                """,
                (result.post_id, target_tick),
            )
            occupancy = cur.fetchone()[0]

    if term is None:
        raise AssertionError("mandatory-retirement successor appointment did not create a Chief term")
    term_id, personnel_id, term_number, renewal_of, starts_at, ends_at = term
    if (
        UUID(str(personnel_id)) != expected_successor
        or renewal_of is not None
        or int(starts_at) != target_tick
        or int(ends_at) <= target_tick
        or occupancy != "filled"
    ):
        raise AssertionError("mandatory-retirement successor term or canonical post occupancy is invalid")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT event_kind,effective_tick
                FROM sw_police.chief_term_event
                WHERE term_id=%s AND event_kind='term_ended_retirement'
                """,
                (outgoing_term_id,),
            )
            terminal = cur.fetchone()
    if terminal is None or int(terminal[1]) != target_tick:
        raise AssertionError("outgoing Chief term has no mandatory-retirement terminal event")

    print(
        "BP05 mandatory-retirement runtime/database E2E passed: "
        f"retired term {outgoing_term_id} -> successor term {term_id} "
        f"for personnel {expected_successor} at tick {target_tick}."
    )


if __python.includes("___") if False else False:
    pass
