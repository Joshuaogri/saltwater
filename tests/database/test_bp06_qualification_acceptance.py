from __future__ import annotations

import os
import psycopg


def main() -> None:
    dsn=os.environ["DATABASE_URL"]
    qualification_ref="SWPS-QUAL-PATROL-FOUNDATION"
    authority_ref="BP32:TEST:AUTHORITY:001"
    source_ref="BP32:TEST:QUALIFICATION-REFERENCE:001"
    idempotency="BP32:TEST:QUALIFICATION-REFERENCE:IDEMPOTENCY-001"
    reason="Disposable BP06 qualification reference acceptance"

    with psycopg.connect(dsn) as c:
        with c.transaction():
            original=c.execute("""
              SELECT state,player_present,bootstrap_open,world_tick
              FROM sw_runtime.state WHERE singleton=1
            """).fetchone()
            personnel_id=c.execute("""
              SELECT personnel_id FROM sw_police.personnel
              WHERE person_id=10001
            """).fetchone()[0]
            c.execute("""
              UPDATE sw_runtime.state
              SET state=2,player_present=true,bootstrap_open=false,world_tick=5
              WHERE singleton=1
            """)
            before=c.execute("""
              SELECT (SELECT count(*) FROM sw_police.personnel_qualification_reference),
                     (SELECT count(*) FROM sw_core.simulation_event
                       WHERE event_type_id=(SELECT event_type_id FROM sw_core.event_type
                         WHERE event_code='PERSONNEL_QUALIFICATION_REFERENCE_RECORDED'))
            """).fetchone()
            with c.transaction():
                c.execute("SET ROLE sw_game_command")
                record_id=c.execute("""
                  SELECT sw_police.record_personnel_qualification_reference(
                    %s,%s,'1.0','BP32:TEST:ACADEMY','unverified',5,NULL,
                    'npc:registrar:test',%s,%s,%s,%s)
                """,(personnel_id,qualification_ref,authority_ref,reason,source_ref,idempotency)).fetchone()[0]
                replay_id=c.execute("""
                  SELECT sw_police.record_personnel_qualification_reference(
                    %s,%s,'1.0','BP32:TEST:ACADEMY','unverified',5,NULL,
                    'npc:registrar:test',%s,%s,%s,%s)
                """,(personnel_id,qualification_ref,authority_ref,reason,source_ref,idempotency)).fetchone()[0]
                assert record_id==replay_id,(record_id,replay_id)
                c.execute("RESET ROLE")
            after=c.execute("""
              SELECT (SELECT count(*) FROM sw_police.personnel_qualification_reference),
                     (SELECT count(*) FROM sw_core.simulation_event
                       WHERE event_type_id=(SELECT event_type_id FROM sw_core.event_type
                         WHERE event_code='PERSONNEL_QUALIFICATION_REFERENCE_RECORDED'))
            """).fetchone()
            assert after==(before[0]+1,before[1]+1),(before,after)
            row=c.execute("""
              SELECT personnel_id,qualification_ref,qualification_version,issuer_ref,
                     verification_status,effective_from_tick,valid_to_tick,authority_ref,
                     actor_ref,source_ref,idempotency_key
              FROM sw_police.personnel_qualification_reference
              WHERE qualification_record_id=%s
            """,(record_id,)).fetchone()
            assert row==(personnel_id,qualification_ref,'1.0','BP32:TEST:ACADEMY',
                         'unverified',5,None,authority_ref,'npc:registrar:test',source_ref,idempotency),row

            try:
                with c.transaction():
                    c.execute("SET ROLE sw_game_command")
                    c.execute("INSERT INTO sw_police.personnel_qualification_reference(personnel_id,qualification_ref,qualification_version,issuer_ref,verification_status,effective_from_tick,source_event_id,actor_ref,authority_ref,reason,source_ref,idempotency_key) VALUES (%s,'SWPS-QUAL-RAW-INSERT','1','BP32:RAW','unverified',5,1,'npc:test','BP32:TEST','raw insert','BP32:RAW:INSERT','BP32:RAW:INSERT')",(personnel_id,))
            except psycopg.Error:
                pass
            else:
                raise AssertionError("game command can directly insert qualification references")

            c.execute("SET ROLE sw_police_personnel_owner")
            for statement in (
              "UPDATE sw_police.personnel_qualification_reference SET reason='tampered' WHERE qualification_record_id=%s",
              "DELETE FROM sw_police.personnel_qualification_reference WHERE qualification_record_id=%s"
            ):
                try:
                    with c.transaction():
                        c.execute(statement,(record_id,))
                except psycopg.Error:
                    pass
                else:
                    raise AssertionError("qualification reference accepted mutation")
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_game_readonly")
            assert not c.execute("""
              SELECT has_function_privilege('sw_game_readonly',
                'sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text)','EXECUTE')
            """).fetchone()[0]
            c.execute("RESET ROLE")
            c.execute("""
              UPDATE sw_runtime.state SET state=%s,player_present=%s,bootstrap_open=%s,world_tick=%s
              WHERE singleton=1
            """,original)

    print("BP06 QUALIFICATION REFERENCE PASS: controlled BP32-sourced record, BP30/BP32 authority provenance, core simulation event, idempotent replay, no direct game-role table writes, immutable history, runtime restored.")


if __name__=="__main__":
    main()
