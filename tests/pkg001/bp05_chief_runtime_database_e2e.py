"""Real PostgreSQL BP05 succession appointment and same-incumbent renewal E2E."""
from __future__ import annotations

import os
from uuid import UUID

import psycopg

from runtime.chief_appointment import PostgresChiefAppointmentService
from runtime.chief_selection_store import PostgresChiefSelectionStore
from runtime.bp07_service_year import PostgresServiceYearReader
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
            cur.execute("""
                SELECT target_tick,term_id,cycle_id,candidate_personnel_id
                FROM sw_test.bp05_chief_cycle_concurrency_fixture
                WHERE fixture_id='BP05-CHIEF-CYCLE-CONCURRENCY'
            """)
            fixture = cur.fetchone()
    if fixture is None:
        raise AssertionError("BP05 Chief runtime/database fixture is missing")
    target_tick, outgoing_term_id, cycle_id, expected_successor = fixture
    outgoing_term_id = UUID(str(outgoing_term_id))
    cycle_id = UUID(str(cycle_id))
    expected_successor = UUID(str(expected_successor))

    if runtime.status().world_tick != target_tick:
        raise AssertionError("runtime tick does not match the opened succession cycle")

    first = appointments.appoint(cycle_id)
    if first.selection_cycle_id != cycle_id or first.effective_tick != target_tick:
        raise AssertionError("Chief appointment did not use the current frozen selection cycle")
    if UUID(first.selection.selected_personnel_id) != expected_successor:
        raise AssertionError("Chief selector did not appoint the frozen shortlisted successor")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT term_id,personnel_id,term_number,ends_at_tick_exclusive
                FROM sw_police.chief_term
                WHERE position_appointment_id=%s
            """, (first.position_appointment_id,))
            first_term = cur.fetchone()
    if first_term is None:
        raise AssertionError("successor appointment did not create a Chief term")
    first_term_id, first_personnel_id, first_term_number, term_end = first_term
    first_term_id = UUID(str(first_term_id))
    if UUID(str(first_personnel_id)) != expected_successor:
        raise AssertionError("successor term incumbent differs from the selected candidate")

    final_tick = int(term_end) - 1
    while runtime.status().world_tick < final_tick:
        next_tick = runtime.status().world_tick + 1
        runtime.advance_tick(idempotency_key=f"BP05-E2E:CLOCK:{first_term_id}:{next_tick}")

    actor_ref = str(expected_successor)
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT sw_police.record_chief_term_event(%s,'renewal_offered',%s,%s,%s,%s)",
                (
                    first_term_id, actor_ref,
                    f"BP05-E2E:RENEWAL-OFFER:{first_term_id}",
                    "E2E NPC incumbent renewal offer",
                    f"BP05-E2E:RENEWAL-OFFER:{first_term_id}",
                ),
            )
            cur.execute(
                "SELECT sw_police.record_chief_term_event(%s,'renewal_accepted',%s,%s,%s,%s)",
                (
                    first_term_id, actor_ref,
                    f"BP05-E2E:RENEWAL-ACCEPT:{first_term_id}",
                    "E2E NPC incumbent accepts renewal",
                    f"BP05-E2E:RENEWAL-ACCEPT:{first_term_id}",
                ),
            )

    runtime.advance_tick(idempotency_key=f"BP05-E2E:BOUNDARY:{first_term_id}")
    boundary = runtime.status().world_tick
    if boundary != int(term_end):
        raise AssertionError("runtime did not reach the exact accepted-renewal boundary")

    renewed = appointments.appoint(renewal_of_term_id=first_term_id)
    if renewed.renewal_of_term_id != first_term_id:
        raise AssertionError("renewal appointment did not preserve prior-term lineage")
    if UUID(renewed.selection.selected_personnel_id) != expected_successor:
        raise AssertionError("renewal changed the incumbent instead of retaining the same person")
    if renewed.effective_tick != boundary:
        raise AssertionError("renewal appointment was not created at the exact term boundary")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT term_id,personnel_id,term_number,renewal_of_term_id,
                       starts_at_tick,ends_at_tick_exclusive
                FROM sw_police.chief_term
                WHERE position_appointment_id=%s
            """, (renewed.position_appointment_id,))
            next_term = cur.fetchone()
    if next_term is None:
        raise AssertionError("accepted renewal appointment did not create its next Chief term")
    next_term_id, next_personnel_id, next_number, renewal_of, starts_at, ends_at = next_term
    if (
        UUID(str(next_personnel_id)) != expected_successor
        or UUID(str(renewal_of)) != first_term_id
        or int(next_number) != int(first_term_number) + 1
        or int(starts_at) != boundary
        or int(ends_at) <= int(starts_at)
    ):
        raise AssertionError("accepted renewal term failed same-incumbent, contiguous-lineage checks")

    print(
        "BP05 runtime/database E2E passed: rejected term -> frozen shortlist -> successor appointment "
        f"({first_term_id}) -> accepted same-incumbent renewal ({next_term_id})."
    )


if __name__ == "__main__":
    main()
