from __future__ import annotations

import os
from datetime import datetime, timedelta, timezone

import psycopg

SESSION="20000000-0000-0000-0000-000000000010"
PRINCIPAL="10000000-0000-0000-0000-000000000010"
PERSON_OK=2
PERSON_BAD=3
PLAYER_PERSON_ID=9001
DECISION="DEC-BP07-RETIRE-TEST-2"
SOURCE="BP07-TEST:RETIRE:PERSONNEL-2"
REASON="Voluntary retirement approved in disposable integration test"


def main() -> None:
    dsn=os.environ["DATABASE_URL"]
    now=datetime.now(timezone.utc)
    issued=now-timedelta(minutes=1)
    expires=now+timedelta(hours=1)
    with psycopg.connect(dsn) as c:
        with c.transaction():
            c.execute("SET ROLE sw_people_owner")
            c.execute("INSERT INTO sw_people.person(person_id) VALUES (%s) ON CONFLICT DO NOTHING",(PLAYER_PERSON_ID,))
            c.execute("RESET ROLE")
            # The two owner grants are applied only in this disposable database.
            c.execute("SET ROLE sw_auth_owner")
            c.execute("GRANT USAGE ON SCHEMA sw_auth TO sw_police_career_owner")
            c.execute("GRANT EXECUTE ON FUNCTION sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz) TO sw_police_career_owner")
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_governance_owner")
            c.execute("GRANT USAGE ON SCHEMA sw_governance TO sw_police_career_owner")
            c.execute("GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint) TO sw_police_career_owner")
            c.execute("RESET ROLE")

            tick=c.execute("SELECT world_tick FROM sw_runtime.state WHERE singleton=1").fetchone()[0]
            assert tick==4,tick
            personnel_ok=c.execute("SELECT personnel_id FROM sw_police.personnel WHERE person_id=%s",(PERSON_OK,)).fetchone()[0]
            personnel_bad=c.execute("SELECT personnel_id FROM sw_police.personnel WHERE person_id=%s",(PERSON_BAD,)).fetchone()[0]
            assert c.execute("SELECT career_status FROM sw_police.career_episode WHERE personnel_id=%s",(personnel_ok,)).fetchone()[0]=="active"
            assert c.execute("SELECT service_state FROM sw_police.personnel_service_engagement WHERE personnel_id=%s AND is_primary",(personnel_ok,)).fetchone()[0]=="active"

            c.execute("SET ROLE sw_auth_owner")
            # Reuse the sole active policy version created by BP42 acceptance.
            c.execute("""
              INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status,person_id)
              VALUES (%s,'saltwater-test','bp07-retirement-player','player','active',9001)
            """,(PRINCIPAL,))
            c.execute("""
              INSERT INTO sw_auth.session(
                session_id,principal_id,credential_digest,status,issued_at,expires_at,
                active_person_id,authentication_strength,policy_version
              ) VALUES (%s,%s,%s,'active',%s,%s,9001,'strong','BP42-TEST-V1')
            """,(SESSION,PRINCIPAL,# Unique disposable digest: distinct from BP42's shared acceptance fixture.
                bytes.fromhex("55"*32),issued,expires))
            c.execute("""
              INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_at)
              VALUES (%s,'career_retirement_authorizer',%s)
            """,(PRINCIPAL,issued))
            c.execute("""
              INSERT INTO sw_auth.permission_grant(
                action,resource_pattern,purpose,effect,principal_id,principal_kind,
                role_code,valid_from,expires_at,policy_version
              ) VALUES
                ('career.retire',%s,'career_retirement','allow',%s,'player',
                 'career_retirement_authorizer',%s,%s,'BP42-TEST-V1'),
                ('career.retire',%s,'career_retirement','allow',%s,'player',
                 'career_retirement_authorizer',%s,%s,'BP42-TEST-V1')
            """,("personnel:"+str(personnel_ok),PRINCIPAL,issued,expires,
                 "personnel:"+str(personnel_bad),PRINCIPAL,issued,expires))
            c.execute("RESET ROLE")

            actor=PRINCIPAL
            c.execute("SET ROLE sw_governance_owner")
            c.execute("""
              INSERT INTO sw_governance.authority_grant(
                authority_grant_id,grantor_ref,recipient_ref,authority_code,
                permitted_action,scope_kind,scope_ref,effective_from_tick,
                effective_to_tick,subdelegation_allowed,source_decision_ref,source_ref
              ) VALUES(
                'AG-BP07-RETIRE-TEST', 'npc:governance-director', %s,
                'career_retirement', 'career.retire', 'personnel', %s,
                %s, NULL, false, %s, 'BP07-TEST:RETIRE:AUTHORITY-GRANT'
              )
            """,(actor,str(personnel_ok),tick,DECISION))
            c.execute("""
              INSERT INTO sw_governance.governance_decision(
                decision_id,decision_class,decision_status,proposer_ref,approver_ref,
                authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
                rationale,conditions,source_ref,idempotency_key
              ) VALUES(
                %s,'career.retire','approved','npc:commandant',%s,
                'AG-BP07-RETIRE-TEST','personnel',%s,%s,NULL,
                'Disposable approved voluntary retirement','{}'::jsonb,
                'BP07-TEST:RETIRE:DECISION','BP07-TEST:RETIRE:DECISION:IDEMPOTENCY'
              )
            """,(DECISION,actor,str(personnel_ok),tick))
            c.execute("RESET ROLE")

            before=c.execute("""
              SELECT (SELECT count(*) FROM sw_police.career_event),
                     (SELECT count(*) FROM sw_police.personnel_service_event)
            """).fetchone()

            # A permission grant alone is insufficient: wrong personnel scope must roll back.
            try:
                with c.transaction():
                    c.execute("SET ROLE sw_game_command")
                    c.execute("""
                      SELECT sw_police.retire_personnel_authorized(%s,%s,%s,%s,%s)
                    """,(SESSION,personnel_bad,DECISION,"BP07-TEST:RETIRE:WRONG-SCOPE","Wrong-scope rejection"))
            except psycopg.Error:
                pass
            else:
                raise AssertionError("BP30 wrong-scope decision was accepted")
            assert c.execute("SELECT service_state FROM sw_police.personnel_service_engagement WHERE personnel_id=%s AND is_primary",(personnel_bad,)).fetchone()[0]=="active"
            assert c.execute("SELECT count(*) FROM sw_police.career_event WHERE source_ref LIKE 'BP07-TEST:RETIRE:WRONG-SCOPE:%'").fetchone()[0]==0

            # The valid session + exact BP30 decision retires one personnel record atomically.
            with c.transaction():
                c.execute("SET ROLE sw_game_command")
                event_id=c.execute("""
                  SELECT sw_police.retire_personnel_authorized(%s,%s,%s,%s,%s)
                """,(SESSION,personnel_ok,DECISION,SOURCE,REASON)).fetchone()[0]
                replay_id=c.execute("""
                  SELECT sw_police.retire_personnel_authorized(%s,%s,%s,%s,%s)
                """,(SESSION,personnel_ok,DECISION,SOURCE,REASON)).fetchone()[0]
                assert event_id==replay_id,(event_id,replay_id)
                c.execute("RESET ROLE")

            after=c.execute("""
              SELECT (SELECT count(*) FROM sw_police.career_event),
                     (SELECT count(*) FROM sw_police.personnel_service_event)
            """).fetchone()
            assert after==(before[0]+1,before[1]+1),(before,after)
            career=c.execute("""
              SELECT career_state,career_status,effective_to_tick
              FROM sw_police.career_episode WHERE personnel_id=%s
            """,(personnel_ok,)).fetchone()
            assert career==("retired","ended",tick),career
            service=c.execute("""
              SELECT service_state,effective_to_tick
              FROM sw_police.personnel_service_engagement
              WHERE personnel_id=%s AND is_primary
            """,(personnel_ok,)).fetchone()
            assert service==("retired",tick),service
            rank=c.execute("""
              SELECT count(*) FROM sw_police.career_rank_assignment
              WHERE personnel_id=%s AND effective_to_tick=%s
            """,(personnel_ok,tick)).fetchone()[0]
            assert rank==1,rank
            event=c.execute("""
              SELECT event_kind,effective_tick,actor_ref,authority_ref,reason
              FROM sw_police.career_event WHERE career_event_id=%s
            """,(event_id,)).fetchone()
            assert event==("retirement_recorded",tick,actor,DECISION,REASON),event

            privileges=c.execute("""
              SELECT has_function_privilege('sw_game_command','sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)','EXECUTE'),
                     has_function_privilege('sw_game_readonly','sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)','EXECUTE'),
                     has_function_privilege('public','sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)','EXECUTE'),
                     has_table_privilege('sw_game_command','sw_police.career_event','INSERT')
            """).fetchone()
            assert privileges==(True,False,False,False),privileges

    print("BP07 RETIREMENT PASS: session-bound BP42 allow + exact BP30 personnel decision; BP06 service transition and BP07 career closure committed atomically; idempotent replay; wrong-scope decision rolled back; no direct game-role table writes.")


if __name__=="__main__":
    main()
