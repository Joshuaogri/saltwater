"""Database-backed BP05 NPC and authenticated player Chief renewal lifecycle E2E."""
from __future__ import annotations

import json
import os
from uuid import UUID

import psycopg

from runtime.application import create_postgres_player_application
from runtime.bp05_chief_renewal_decision import (
    ChiefRenewalDecisionError, PostgresPlayerChiefRenewalService,
)
from runtime.player_interface import PlayerProfile


def connect():
    return psycopg.connect(
        host=os.environ.get("PGHOST", "localhost"),
        port=int(os.environ.get("PGPORT", "5432")),
        dbname=os.environ.get("PGDATABASE", "saltwater_test"),
        user=os.environ.get("PGUSER", "saltwater_test"),
        password=os.environ.get("PGPASSWORD", "test-only"),
    )


def advance_to(application, target_tick: int, key_prefix: str) -> None:
    while application.kernel.status().world_tick < target_tick:
        next_tick = application.kernel.status().world_tick + 1
        application.advance_one_tick(
            idempotency_key=f"{key_prefix}:{next_tick}"
        )
    if application.kernel.status().world_tick != target_tick:
        raise AssertionError("runtime passed the requested Chief lifecycle tick")


def record_npc_review_and_intention(term_id: UUID, personnel_id: UUID, current_tick: int) -> None:
    dimensions = (
        ("command_leadership", "strong"),
        ("operational_delivery", "strong"),
        ("integrity_conduct", "insufficient_evidence"),
        ("decision_quality", "strong"),
        ("staff_development_welfare", "strong"),
        ("strategic_administrative_delivery", "strong"),
    )
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT event_type_id FROM sw_core.event_type WHERE event_code='BP07_FIXTURE_CREATED'"
            )
            event_type = cur.fetchone()
            if event_type is None:
                raise AssertionError("test evidence event type is missing")
            evidence = []
            for dimension, assessment in dimensions:
                source_ref = f"BP05-E2E:NPC-REVIEW-EVIDENCE:{term_id}:{dimension}"
                cur.execute(
                    """
                    INSERT INTO sw_core.simulation_event(
                      event_type_id,occurred_at,world_tick,subject_kind,source_ref,
                      attributes,idempotency_key
                    ) VALUES (
                      %s,clock_timestamp(),%s,'personnel',%s,%s::jsonb,%s
                    ) RETURNING event_id
                    """,
                    (
                        event_type[0],
                        current_tick,
                        source_ref,
                        json.dumps({"dimension_code": dimension, "assessment": assessment}),
                        source_ref,
                    ),
                )
                evidence.append(int(cur.fetchone()[0]))

            review_dimensions = [
                {
                    "dimension_code": dimension,
                    "assessment": assessment,
                    "evidence_event_id": event_id,
                    "evidence_note": f"Recorded E2E evidence for {dimension}.",
                }
                for (dimension, assessment), event_id in zip(dimensions, evidence)
            ]
            cur.execute(
                """
                SELECT sw_police.record_chief_term_review(%s,%s,%s,%s::jsonb)
                """,
                (
                    term_id,
                    "SWPS:BP05:E2E-REVIEWER",
                    f"BP05-E2E:NPC-REVIEW:{term_id}",
                    json.dumps(review_dimensions),
                ),
            )
            cur.fetchone()
            cur.execute(
                """
                SELECT sw_police.record_npc_chief_career_intention(
                  %s,'willing_to_continue',%s,NULL,%s,%s
                )
                """,
                (
                    personnel_id,
                    current_tick,
                    "E2E NPC incumbent wishes to continue serving.",
                    f"BP05-E2E:NPC-INTENTION:{term_id}",
                ),
            )
            cur.fetchone()


def main():
    fixture_player_id = UUID("8f050000-0000-4000-8000-000000000001")
    fixture_principal_id = UUID("8f050000-0000-4000-8000-000000000002")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT target_tick,term_id,cycle_id,candidate_personnel_id
                FROM sw_test.bp05_chief_cycle_concurrency_fixture
                WHERE fixture_id='BP05-CHIEF-CYCLE-CONCURRENCY'
                """
            )
            fixture = cur.fetchone()
    if fixture is None:
        raise AssertionError("BP05 Chief runtime/database fixture is missing")

    target_tick, outgoing_term_id, cycle_id, expected_successor = fixture
    outgoing_term_id = UUID(str(outgoing_term_id))
    cycle_id = UUID(str(cycle_id))
    expected_successor = UUID(str(expected_successor))

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT p.person_id,c.career_id
                FROM sw_police.personnel p
                JOIN sw_police.career_episode c
                  ON c.personnel_id=p.personnel_id AND c.career_status='active'
                WHERE p.personnel_id=%s
                """,
                (expected_successor,),
            )
            identity = cur.fetchone()
    if identity is None:
        raise AssertionError("selected Chief successor has no active person/career identity")
    person_id, career_id = identity

    profile = PlayerProfile(
        player_id=str(fixture_player_id),
        display_name="BP05 E2E Chief Player",
        officer_person_id=int(person_id),
        career_id=str(career_id),
        career_stage="serving",
    )
    application = create_postgres_player_application(connect, profile)
    if application.kernel.status().world_tick != target_tick:
        raise AssertionError("runtime tick does not match the opened succession cycle")

    first = application.chief_appointment.appoint(cycle_id)
    if first.selection_cycle_id != cycle_id or first.effective_tick != target_tick:
        raise AssertionError("Chief appointment did not use the current frozen selection cycle")
    if UUID(first.selection.selected_personnel_id) != expected_successor:
        raise AssertionError("Chief selector did not appoint the frozen shortlisted successor")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT term_id,personnel_id,term_number,ends_at_tick_exclusive
                FROM sw_police.chief_term
                WHERE position_appointment_id=%s
                """,
                (first.position_appointment_id,),
            )
            first_term = cur.fetchone()
    if first_term is None:
        raise AssertionError("successor appointment did not create a Chief term")
    first_term_id, first_personnel_id, first_term_number, first_term_end = first_term
    first_term_id = UUID(str(first_term_id))
    if UUID(str(first_personnel_id)) != expected_successor:
        raise AssertionError("successor term incumbent differs from the selected candidate")

    # Verify the normal Chief term is exactly five BP37 calendar years,
    # rather than assuming a fixed number of simulation ticks per year.
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT sw_runtime.world_date_at_tick(%s),
                       sw_runtime.world_date_at_tick(%s)
                """,
                (application.kernel.status().world_tick, first_term_end),
            )
            term_start_date, term_end_date = cur.fetchone()
    if (
        int(term_end_date["year"]) != int(term_start_date["year"]) + 5
        or int(term_end_date["month"]) != int(term_start_date["month"])
        or int(term_end_date["day"]) != int(term_start_date["day"])
    ):
        raise AssertionError("normal Chief term does not end on its exact five-calendar-year BP37 anniversary")

    # Bind the selected incumbent to the player before the first renewal offer.
    # This proves player agency while ensuring the same incumbent receives only
    # one renewal, not an NPC renewal followed by a second player renewal.
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                INSERT INTO sw_player.profile(player_id,display_name)
                VALUES(%s,'BP05 E2E Chief Player')
                """,
                (fixture_player_id,),
            )
            cur.execute(
                """
                INSERT INTO sw_auth.principal(
                  principal_id,issuer,subject,principal_kind,status,person_id
                ) VALUES(%s,'saltwater-test','bp05-e2e-chief-player','player','active',%s)
                """,
                (fixture_principal_id, person_id),
            )
            cur.execute(
                """
                INSERT INTO sw_player.identity_binding(
                  principal_id,player_id,person_id,source_code
                ) VALUES(%s,%s,%s,'accepted_recruit_career')
                """,
                (fixture_principal_id, fixture_player_id, person_id),
            )

    player_final_tick = int(first_term_end) - 1
    advance_to(application, player_final_tick, f"BP05-E2E:PLAYER-CLOCK:{first_term_id}")

    status = application.commands.execute("chief status")
    if not status.ok or "renewal offer" not in status.message.lower():
        raise AssertionError("authenticated player command did not expose the incumbent's pending renewal offer")

    other_player = PostgresPlayerChiefRenewalService(
        connect, "8f050000-0000-4000-8000-000000000003"
    )
    if other_player.pending_offer() is not None:
        raise AssertionError("a different player could read this incumbent's renewal offer")
    try:
        other_player.respond("accept")
    except ChiefRenewalDecisionError:
        pass
    else:
        raise AssertionError("a different player could decide this incumbent's renewal offer")

    decision = application.commands.execute("chief accept")
    if not decision.ok or "accepted" not in decision.message.lower():
        raise AssertionError(f"player Chief renewal command failed: {decision.message}")
    retry = application.commands.execute("chief accept")
    if not retry.ok or retry.message != decision.message:
        raise AssertionError("same-term player renewal command replay did not return the original decision")
    if application.chief_renewal.pending_offer() is not None:
        raise AssertionError("accepted player renewal offer remained pending")

    player_source_ref = f"bp05:chief-term-player-decision:{first_term_id}:accept"
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT actor_ref,effective_tick,event_kind
                FROM sw_police.chief_term_event
                WHERE term_id=%s AND source_ref=%s
                """,
                (first_term_id, player_source_ref),
            )
            player_decision = cur.fetchone()
    if (
        player_decision is None
        or player_decision[0] != str(fixture_principal_id)
        or int(player_decision[1]) != player_final_tick
        or player_decision[2] != "renewal_accepted"
    ):
        raise AssertionError("player renewal command did not persist the authenticated principal as decision actor")

    application.advance_one_tick(
        idempotency_key=f"BP05-E2E:PLAYER-RENEWAL-BOUNDARY:{first_term_id}"
    )
    player_boundary = application.kernel.status().world_tick
    if player_boundary != int(first_term_end):
        raise AssertionError("player accepted renewal did not advance to the exact term boundary")

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT term_id,personnel_id,term_number,renewal_of_term_id,
                       starts_at_tick,ends_at_tick_exclusive
                FROM sw_police.chief_term
                WHERE renewal_of_term_id=%s
                """,
                (first_term_id,),
            )
            player_next_term = cur.fetchone()
    if player_next_term is None:
        raise AssertionError("player accepted renewal did not create the second Chief term")
    player_term_id, player_personnel_id, player_term_number, player_renewal_of, player_starts, player_ends = player_next_term
    player_term_id = UUID(str(player_term_id))
    if (
        UUID(str(player_personnel_id)) != expected_successor
        or UUID(str(player_renewal_of)) != first_term_id
        or int(player_term_number) != int(first_term_number) + 1
        or int(player_starts) != player_boundary
        or int(player_ends) <= int(player_starts)
    ):
        raise AssertionError("player renewal appointment failed same-incumbent contiguous-term checks")

    # The same incumbent has now served the initial term and one renewal.
    # A third term must be rejected by the database guard even if a caller
    # attempts to bypass the normal renewal-decision path.
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT post_id,position_appointment_id,
                       ends_at_tick_exclusive-starts_at_tick,
                       temporal_configuration_id,temporal_configuration_version,
                       source_event_id
                FROM sw_police.chief_term WHERE term_id=%s
                """,
                (player_term_id,),
            )
            term_basis = cur.fetchone()
            if term_basis is None:
                raise AssertionError("second Chief term disappeared before cap check")
            post_id, appointment_id, term_length, temporal_id, temporal_version, source_event_id = term_basis
            try:
                with conn.transaction():
                    cur.execute(
                        """
                        INSERT INTO sw_police.chief_term(
                          term_id,personnel_id,position_appointment_id,post_id,
                          term_number,renewal_of_term_id,starts_at_tick,
                          ends_at_tick_exclusive,temporal_configuration_id,
                          temporal_configuration_version,source_event_id,source_ref
                        ) VALUES (
                          %s,%s,%s,%s,3,%s,%s,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            UUID("8f050000-0000-4000-8000-000000000099"),
                            expected_successor,
                            appointment_id,
                            post_id,
                            player_term_id,
                            int(player_ends),
                            int(player_ends) + int(term_length),
                            temporal_id,
                            temporal_version,
                            source_event_id,
                            f"BP05-E2E:FORBIDDEN-THIRD-TERM:{player_term_id}",
                        ),
                    )
            except psycopg.errors.RaiseException as exc:
                if "two-term (ten-year) maximum" not in str(exc):
                    raise
            else:
                raise AssertionError("Chief database guard allowed the same incumbent a third term")

    # CAREER-025: at the end of the second five-year term, the incumbent leaves
    # the Chief post but remains an active police officer with an active career.
    second_term_final_tick = int(player_ends) - 1
    advance_to(
        application, second_term_final_tick,
        f"BP05-E2E:SECOND-TERM-FINAL:{player_term_id}",
    )
    status = application.commands.execute("chief status")
    if not status.ok or "renewal offer" not in status.message.lower():
        raise AssertionError("the incumbent did not receive the final-term renewal decision")
    rejection = application.commands.execute("chief reject")
    if not rejection.ok or "reject" not in rejection.message.lower():
        raise AssertionError(f"player rejection of the final permitted renewal failed: {rejection.message}")
    application.advance_one_tick(
        idempotency_key=f"BP05-E2E:SECOND-TERM-EXIT:{player_term_id}"
    )
    tenure_exit_tick = application.kernel.status().world_tick
    if tenure_exit_tick != int(player_ends):
        raise AssertionError("the Chief post did not reach the exact ten-year exclusive boundary")

    cycle_id = application.chief_selection_cycle.open_for_current_outgoing_term()
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT shortlist FROM sw_police.chief_selection_cycle
                WHERE cycle_id=%s AND outgoing_term_id=%s AND opened_tick=%s
                """,
                (cycle_id,player_term_id,tenure_exit_tick),
            )
            cycle_row = cur.fetchone()
            cur.execute(
                """
                SELECT c.career_id,c.career_status,s.service_state,
                       sw_police.authorised_post_occupancy_at_tick(%s,%s,NULL)
                FROM sw_police.career_episode c
                JOIN sw_police.personnel_service_current s
                  ON s.personnel_id=c.personnel_id
                WHERE c.personnel_id=%s AND c.career_status='active'
                  AND s.is_primary
                """,
                (post_id,tenure_exit_tick,expected_successor),
            )
            serving_state = cur.fetchone()
            cur.execute(
                "SELECT count(*) FROM sw_police.chief_term WHERE personnel_id=%s",
                (expected_successor,),
            )
            term_count = int(cur.fetchone()[0])
            cur.execute(
                """
                SELECT event_kind,effective_tick,actor_ref
                FROM sw_police.chief_term_event
                WHERE term_id=%s AND event_kind='renewal_rejected'
                """,
                (player_term_id,),
            )
            final_decision = cur.fetchone()
    if cycle_row is None:
        raise AssertionError("Chief succession cycle did not open at the ten-year boundary")
    if any(item.get("personnel_id") == str(expected_successor) for item in cycle_row[0]):
        raise AssertionError("ten-year-capped incumbent remained eligible for another Chief selection")
    if (
        serving_state is None
        or serving_state[1] != "active"
        or serving_state[2] != "active"
        or serving_state[3] != "vacant"
        or term_count != 2
        or final_decision is None
        or int(final_decision[1]) != second_term_final_tick
        or final_decision[2] != str(fixture_principal_id)
    ):
        raise AssertionError("ten-year tenure exit did not leave the incumbent in ordinary active police service")

    print(
        "BP05 runtime/database E2E passed: five-year Chief term -> one player renewal -> "
        "third-term rejection -> exact ten-year Chief-post exit with ordinary service retained."
    )


if __name__ == "__main__":
    main()
