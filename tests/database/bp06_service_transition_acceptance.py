from __future__ import annotations

import os
import psycopg


def test_bp06_service_transition_writer():
    dsn=os.environ["DATABASE_URL"]
    with psycopg.connect(dsn) as conn:
        with conn.transaction():
            baseline=conn.execute("""
              SELECT (SELECT count(*) FROM sw_police.personnel_service_event),
                     (SELECT count(*) FROM sw_police.career_episode),
                     (SELECT count(*) FROM sw_police.career_event),
                     (SELECT count(*) FROM sw_police.career_rank_assignment)
            """).fetchone()
            assert baseline[0]==500 and baseline[1]==500 and baseline[2]>=918 and baseline[3]==418,baseline
            appointment_id,personnel_id=conn.execute("""
              SELECT e.appointment_id,e.personnel_id
              FROM sw_police.personnel_service_engagement e
              JOIN sw_police.personnel p USING(personnel_id)
              WHERE p.personnel_category='sworn_officer'
                AND e.is_primary AND e.service_state='active'
                AND e.effective_to_tick IS NULL
              AND NOT EXISTS (
                SELECT 1 FROM sw_police.career_post_appointment a
                JOIN sw_police.authorised_post ap ON ap.post_id=a.post_id
                WHERE a.personnel_id=p.personnel_id AND ap.position_id='SWPS-POS-CHIEF'
                  AND a.effective_from_tick<=0 AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=0)
              )
              ORDER BY p.person_id DESC
              LIMIT 1
            """).fetchone()

            conn.execute("""
              UPDATE sw_runtime.state
              SET state=2,player_present=true,bootstrap_open=false,world_tick=1
              WHERE singleton=1
            """)
            conn.execute("SET ROLE sw_police_career_owner")
            leave_id=conn.execute("""
              SELECT sw_police.transition_personnel_service_engagement(
                %s,'leave','BP06-TEST:LEAVE','npc:personnel-command',
                'BP30-TEST:LEAVE','Disposable leave transition'
              )
            """,(appointment_id,)).fetchone()[0]
            conn.execute("RESET ROLE")

            conn.execute("UPDATE sw_runtime.state SET world_tick=2 WHERE singleton=1")
            conn.execute("SET ROLE sw_police_career_owner")
            active_id=conn.execute("""
              SELECT sw_police.transition_personnel_service_engagement(
                %s,'active','BP06-TEST:RETURN','npc:personnel-command',
                'BP30-TEST:RETURN','Disposable return to active duty'
              )
            """,(appointment_id,)).fetchone()[0]
            conn.execute("RESET ROLE")

            conn.execute("UPDATE sw_runtime.state SET world_tick=3 WHERE singleton=1")
            conn.execute("SET ROLE sw_police_career_owner")
            retired_id=conn.execute("""
              SELECT sw_police.transition_personnel_service_engagement(
                %s,'retired','BP06-TEST:RETIRE','system:bp07-retirement',
                'BP07:mandatory-retirement-test','Disposable retirement transition'
              )
            """,(appointment_id,)).fetchone()[0]
            replay_id=conn.execute("""
              SELECT sw_police.transition_personnel_service_engagement(
                %s,'retired','BP06-TEST:RETIRE','system:bp07-retirement',
                'BP07:mandatory-retirement-test','Disposable retirement transition'
              )
            """,(appointment_id,)).fetchone()[0]
            assert retired_id==replay_id
            conn.execute("RESET ROLE")

            conn.execute("UPDATE sw_runtime.state SET world_tick=4 WHERE singleton=1")
            conn.execute("SET ROLE sw_police_career_owner")
            try:
                with conn.transaction():
                    conn.execute("""
                      SELECT sw_police.transition_personnel_service_engagement(
                        %s,'active','BP06-TEST:ILLEGAL-REOPEN','npc:personnel-command',
                        'BP30-TEST:ILLEGAL','Attempt to reopen retired service'
                      )
                    """,(appointment_id,))
            except psycopg.Error:
                pass
            else:
                raise AssertionError("terminal service engagement was reopened")
            conn.execute("RESET ROLE")

            event_rows=conn.execute("""
              SELECT event_kind,prior_state,new_state,effective_tick
              FROM sw_police.personnel_service_event
              WHERE appointment_id=%s AND source_ref LIKE 'BP06-TEST:%%'
              ORDER BY effective_tick,service_event_id
            """,(appointment_id,)).fetchall()
            assert event_rows==[
              ("service_state_changed","active","leave",1),
              ("service_state_changed","leave","active",2),
              ("service_state_changed","active","retired",3),
            ],event_rows
            engagement=conn.execute("""
              SELECT service_state,effective_to_tick
              FROM sw_police.personnel_service_engagement
              WHERE appointment_id=%s
            """,(appointment_id,)).fetchone()
            assert engagement==("retired",3),engagement
            assert conn.execute("SELECT count(*) FROM sw_police.personnel_service_event").fetchone()[0]==baseline[0]+3
            assert conn.execute("SELECT count(*) FROM sw_police.personnel_service_current").fetchone()[0]==499
            assert conn.execute("SELECT count(*) FROM sw_police.career_episode").fetchone()[0]==baseline[1]
            assert conn.execute("SELECT count(*) FROM sw_police.career_event").fetchone()[0]==baseline[2]
            assert conn.execute("SELECT count(*) FROM sw_police.career_rank_assignment").fetchone()[0]==baseline[3]
            fn="sw_police.transition_personnel_service_engagement(uuid,text,text,text,text,text)"
            assert conn.execute("SELECT has_function_privilege('sw_police_career_owner',%s,'EXECUTE')",(fn,)).fetchone()[0]
            assert conn.execute("SELECT has_function_privilege('sw_game_command',%s,'EXECUTE')",(fn,)).fetchone()[0] is False
            assert conn.execute("SELECT has_function_privilege('sw_game_readonly',%s,'EXECUTE')",(fn,)).fetchone()[0] is False
            assert conn.execute("SELECT has_function_privilege('public',%s,'EXECUTE')",(fn,)).fetchone()[0] is False
            try:
                with conn.transaction():
                    conn.execute("UPDATE sw_police.personnel_service_event SET reason='tampered' WHERE service_event_id=%s",(leave_id,))
            except psycopg.Error:
                pass
            else:
                raise AssertionError("service event history accepted UPDATE")
            try:
                with conn.transaction():
                    conn.execute("TRUNCATE sw_police.personnel_service_event")
            except psycopg.Error:
                pass
            else:
                raise AssertionError("service event history accepted TRUNCATE")
            assert active_id!=leave_id and retired_id!=active_id
    print("BP06 service transition PASS: leave/return/retirement, terminal closure, idempotent replay, role boundary and append-only history.")


if __name__=="__main__":
    test_bp06_service_transition_writer()
