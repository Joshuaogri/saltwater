"""Authenticated runtime-to-database BP05 succession after mandatory retirement."""
from __future__ import annotations

import os
from uuid import UUID, uuid4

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

    # CAREER-027: capture a deterministic baseline, introduce an explicitly
    # authorised but erroneous service-credit record, then reverse it. The
    # reader must hold while the decision is unresolved and reproduce the
    # original service-year projection after the approved reversal.
    baseline = service_years.read(expected_successor, int(target_tick))
    if baseline.status != "resolved" or baseline.projection is None:
        raise AssertionError("service-year baseline for the serving successor is not resolved")
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT e.appointment_id,c.career_id,e.effective_from_tick
                FROM sw_police.personnel_service_engagement e
                JOIN sw_police.career_episode c
                  ON c.personnel_id=e.personnel_id AND c.career_status='active'
                WHERE e.personnel_id=%s AND e.is_primary
                  AND e.service_state='active'
                """,
                (expected_successor,),
            )
            service = cur.fetchone()
    if service is None:
        raise AssertionError("serving successor has no canonical engagement/career for service correction")
    service_appointment, service_career, service_start_tick = service
    erroneous_credit_id = uuid4()
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT sw_police.record_service_credit_decision(
                  %s,%s,%s,%s,'credit',%s,NULL,5,NULL,
                  'BP07-E2E:CORRECTION','test-v1',
                  'BP07-E2E:ERRONEOUS-CREDIT','BP05:AUTHORITY:SERVICE-CORRECTION',
                  'fixture:evidence:erroneous-credit','BP07-E2E:ERRONEOUS-CREDIT',
                  'Test-only incorrect credit, to be reversed by the approved correction',
                  'bp07-e2e-erroneous-credit-0001'
                )
                """,
                (
                    erroneous_credit_id,expected_successor,service_appointment,
                    service_career,service_start_tick,
                ),
            )
            cur.fetchone()
    unresolved = service_years.read(expected_successor, int(target_tick))
    if unresolved.status != "unresolved" or "service-credit decisions" not in (unresolved.reason or ""):
        raise AssertionError("service-year reader did not hold on the unapproved credit calculation")
    reversal_id = uuid4()
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT sw_police.record_service_credit_decision(
                  %s,%s,%s,%s,'reverse',%s,NULL,NULL,%s,
                  'BP07-E2E:CORRECTION','test-v1',
                  'BP07-E2E:ERRONEOUS-CREDIT-REVERSAL','BP05:AUTHORITY:SERVICE-CORRECTION',
                  'fixture:evidence:approved-credit-reversal','BP07-E2E:ERRONEOUS-CREDIT-REVERSAL',
                  'Approved correction reverses the erroneous credit and restores the verified base calculation',
                  'bp07-e2e-erroneous-credit-reversal-0001'
                )
                """,
                (
                    reversal_id,expected_successor,service_appointment,
                    service_career,service_start_tick,erroneous_credit_id,
                ),
            )
            cur.fetchone()
    corrected = service_years.read(expected_successor, int(target_tick))
    if (
        corrected.status != "resolved" or corrected.projection is None
        or corrected.projection.completed_service_years != baseline.projection.completed_service_years
        or corrected.projection.thirty_fifth_anniversary_tick != baseline.projection.thirty_fifth_anniversary_tick
        or corrected.projection.retirement_due != baseline.projection.retirement_due
    ):
        raise AssertionError("approved service-credit reversal did not deterministically restore the baseline service calculation")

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


