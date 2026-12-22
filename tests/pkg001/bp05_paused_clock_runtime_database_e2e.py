"""Verify BP05 lifecycle writes and scheduled execution are held while paused."""
from __future__ import annotations

import json
import os
from uuid import UUID, uuid4

import psycopg

from runtime.application import create_postgres_player_application
from runtime.kernel import Lifecycle
from runtime.player_interface import PlayerProfile


PLAYER_ID = UUID("8f050000-0000-4000-8000-000000000001")


def connect():
    return psycopg.connect(
        host=os.environ.get("PGHOST", "localhost"),
        port=int(os.environ.get("PGPORT", "5432")),
        dbname=os.environ.get("PGDATABASE", "saltwater_test"),
        user=os.environ.get("PGUSER", "saltwater_test"),
        password=os.environ.get("PGPASSWORD", "test-only"),
    )


def expect_rejected(sql: str, params: tuple, message_fragment: str) -> None:
    try:
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(sql, params)
                cur.fetchone()
    except psycopg.Error as exc:
        if message_fragment not in str(exc):
            raise AssertionError(
                f"paused BP05 writer failed for an unexpected reason: {exc}"
            ) from exc
        return
    raise AssertionError("BP05 lifecycle writer unexpectedly mutated state while paused")


def main():
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT t.term_id,t.personnel_id,p.person_id,c.career_id
                FROM sw_police.chief_term t
                JOIN sw_police.personnel p ON p.personnel_id=t.personnel_id
                JOIN sw_police.career_episode c
                  ON c.personnel_id=p.personnel_id AND c.career_status='active'
                ORDER BY t.term_number DESC
                LIMIT 1
                """
            )
            latest = cur.fetchone()
            cur.execute(
                """
                SELECT fixture_id,cycle_id,candidate_personnel_id
                FROM sw_test.bp05_chief_cycle_concurrency_fixture
                WHERE fixture_id='BP05-CHIEF-CYCLE-CONCURRENCY'
                """
            )
            cycle_fixture = cur.fetchone()
    if latest is None or cycle_fixture is None:
        raise AssertionError("BP05 paused-clock fixture could not resolve current Chief identities")

    term_id, personnel_id, person_id, career_id = latest
    term_id = UUID(str(term_id))
    personnel_id = UUID(str(personnel_id))
    cycle_id = UUID(str(cycle_fixture[1]))
    candidate_id = UUID(str(cycle_fixture[2]))
    profile = PlayerProfile(
        player_id=str(PLAYER_ID),
        display_name="BP05 E2E Chief Player",
        officer_person_id=int(person_id),
        career_id=str(career_id),
        career_stage="serving",
    )
    application = create_postgres_player_application(connect, profile)
    tick_before = application.kernel.status().world_tick

    application.kernel.transition(Lifecycle.PAUSED, player_present=True)
    try:
        if application.kernel.status().lifecycle is not Lifecycle.PAUSED:
            raise AssertionError("runtime did not enter the paused lifecycle state")
        if application.kernel.status().world_tick != tick_before:
            raise AssertionError("pausing the runtime changed the committed world tick")

        try:
            application.advance_one_tick(idempotency_key=f"BP05-PAUSE-ADVANCE:{term_id}")
        except RuntimeError as exc:
            if "running with the player present" not in str(exc):
                raise
        else:
            raise AssertionError("retirement tick coordinator advanced a paused game clock")

        valid_metrics = json.dumps({
            "leadership_and_command": 80,
            "operational_performance": 80,
            "integrity_and_professional_conduct": 80,
            "decision_making": 80,
            "staff_development_and_welfare": 80,
            "strategic_and_administrative_performance": 80,
        })
        valid_shortlist = json.dumps([{
            "personnel_id": str(candidate_id),
            "service_number": "SW-PAUSE-TEST",
            "rank_order": 8,
            "service_year": 1,
        }])
        source = str(uuid4())

        expect_rejected(
            "SELECT sw_police.record_chief_term_event(%s,'renewal_offered',%s,%s,%s,%s)",
            (term_id, "SWPS:BP05:PAUSE-TEST", f"{source}:offer",
             "Paused-clock negative test", f"{source}:offer"),
            "running player-present runtime",
        )
        expect_rejected(
            "SELECT sw_police.record_chief_term_review(%s,%s,%s,%s::jsonb)",
            (term_id, "SWPS:BP05:PAUSE-TEST", f"{source}:review", "[]"),
            "running, player-present game",
        )
        expect_rejected(
            """
            SELECT sw_police.record_npc_chief_career_intention(
              %s,'willing_to_continue',%s,NULL,%s,%s
            )
            """,
            (personnel_id, tick_before, "Paused-clock negative test", f"{source}:intention"),
            "running game",
        )
        expect_rejected(
            "SELECT sw_police.evaluate_npc_chief_renewal(%s)",
            (term_id,),
            "running, player-present game",
        )
        expect_rejected(
            """
            SELECT sw_police.record_chief_selection_cycle(
              %s,%s,'highest_rank_below_30_years',NULL,%s::jsonb,%s
            )
            """,
            (uuid4(), term_id, valid_shortlist, f"{source}:cycle"),
            "running, player-present game",
        )
        expect_rejected(
            """
            SELECT sw_police.record_chief_interview_assessment(
              %s,%s,%s,%s,%s::jsonb,%s
            )
            """,
            (uuid4(), cycle_id, candidate_id, "SWPS:BP05:PAUSE-TEST",
             valid_metrics, f"{source}:interview"),
            "running, player-present game",
        )
    finally:
        if application.kernel.status().lifecycle is Lifecycle.PAUSED:
            application.kernel.transition(Lifecycle.RUNNING, player_present=True)

    final = application.kernel.status()
    if final.lifecycle is not Lifecycle.RUNNING or final.world_tick != tick_before:
        raise AssertionError("paused-clock acceptance did not resume cleanly without advancing time")

    print(
        "BP05 paused-clock acceptance passed: Chief lifecycle/review/intention/selection/"
        "interview writers rejected mutations and the scheduler held the tick until resume."
    )


if __name__ == "__main__":
    main()
