from __future__ import annotations

import os
from datetime import datetime, timedelta, timezone

import psycopg
from uuid import UUID


def main() -> None:
    dsn=os.environ["DATABASE_URL"]
    principal="10000000-0000-0000-0000-000000000001"
    session="20000000-0000-0000-0000-000000000001"
    expired_session="20000000-0000-0000-0000-000000000002"
    officer_principal="10000000-0000-0000-0000-000000000002"
    officer_session="20000000-0000-0000-0000-000000000003"
    now=datetime.now(timezone.utc)
    earlier=now-timedelta(minutes=1)
    with psycopg.connect(dsn) as c:
        with c.transaction():
            c.execute("SET ROLE sw_people_owner")
            c.execute("INSERT INTO sw_people.person(person_id) VALUES (9001) ON CONFLICT DO NOTHING")
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_auth_owner")
            c.execute("""
              INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status,person_id)
              VALUES (%s,'saltwater-test','player-1','player','active',9001)
            """,(principal,))
            c.execute("""
              INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status,person_id)
              VALUES (%s,'saltwater-test','officer-1','officer','active',2)
            """,(officer_principal,))
            standalone_player_id=UUID("30000000-0000-0000-0000-000000000001")
            standalone_principal_id=UUID("10000000-0000-0000-0000-000000000003")
            player_record_id=c.execute(
              "SELECT sw_auth.register_standalone_player(%s,%s,'Winnersroadmap')",
              (standalone_player_id,standalone_principal_id),
            ).fetchone()[0]
            assert c.execute(
              "SELECT person_id FROM sw_auth.principal WHERE principal_id=%s",
              (standalone_principal_id,),
            ).fetchone()[0] is None
            assert c.execute(
              "SELECT player_id,principal_id,display_name FROM sw_auth.player_profile WHERE player_record_id=%s",
              (player_record_id,),
            ).fetchone()==(standalone_player_id,standalone_principal_id,"Winnersroadmap")
            assert c.execute(
              "SELECT sw_auth.register_standalone_player(%s,%s,'Winnersroadmap')",
              (standalone_player_id,standalone_principal_id),
            ).fetchone()[0]==player_record_id
            c.execute("""
              INSERT INTO sw_auth.session(
                session_id,principal_id,credential_digest,status,issued_at,expires_at,
                active_person_id,authentication_strength,policy_version
              ) VALUES
                (%s,%s,%s,'active',%s,%s,9001,'strong','BP42-PLAYER-BASELINE-V1'),
                (%s,%s,%s,'active',%s,%s,9001,'standard','BP42-PLAYER-BASELINE-V1'),
                (%s,%s,%s,'active',%s,%s,2,'strong','BP42-PLAYER-BASELINE-V1')
            """,(session,principal,bytes.fromhex("11"*32),earlier,now+timedelta(hours=1),
                 expired_session,principal,bytes.fromhex("22"*32),now-timedelta(hours=2),now-timedelta(hours=1),
                 officer_session,officer_principal,bytes.fromhex("44"*32),earlier,now+timedelta(hours=1)))
            c.execute("""
              INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_at)
              VALUES (%s,'promotion_panel_reader',%s)
            """,(principal,earlier))
            c.execute("""
              INSERT INTO sw_auth.permission_grant(
                action,resource_pattern,purpose,effect,principal_id,principal_kind,
                role_code,valid_from,expires_at,policy_version
              ) VALUES
                ('career_panel.read','career:42:*','promotion_panel_review','allow',%s,'player',
                 'promotion_panel_reader',%s,%s,'BP42-PLAYER-BASELINE-V1'),
                ('career_panel.read','career:42:*','general_view','allow',%s,'player',
                 'promotion_panel_reader',%s,%s,'BP42-PLAYER-BASELINE-V1'),
                ('career_panel.read','career:43:*','promotion_panel_review','allow',%s,'player',
                 'promotion_panel_reader',%s,%s,'BP42-PLAYER-BASELINE-V1'),
                ('career_panel.read','career:42:*','promotion_panel_review','allow',%s,'player',
                 'promotion_panel_reader',%s,%s,'BP42-PLAYER-BASELINE-V1')
            """,(principal,earlier,now+timedelta(hours=1),
                 principal,earlier,now+timedelta(hours=1),
                 principal,earlier,now+timedelta(hours=1),
                 principal,earlier,now+timedelta(hours=1)))
            c.execute("""
              UPDATE sw_auth.permission_grant SET revoked_at=%s
              WHERE grant_id=(SELECT max(grant_id) FROM sw_auth.permission_grant)
            """,(earlier,))
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_game_command")
            try:
                with c.transaction():
                    c.execute("SELECT count(*) FROM sw_auth.player_profile").fetchone()
            except psycopg.Error:
                pass
            else:
                raise AssertionError("game command can directly read BP42 player profiles")
            try:
                with c.transaction():
                    c.execute("SELECT sw_auth.register_standalone_player(%s,%s,'forbidden')",
                              (standalone_player_id,standalone_principal_id)).fetchone()
            except psycopg.Error:
                pass
            else:
                raise AssertionError("game command can register standalone player identities")
            assert c.execute("SELECT sw_auth.is_player_person_bound(9001)").fetchone()[0] is True
            assert c.execute("SELECT sw_auth.is_player_person_bound(2)").fetchone()[0] is False
            matches=c.execute("""
              SELECT effect,principal_id,principal_kind,role_code
              FROM sw_auth.matching_permission_grants(
                %s,'career_panel.read','career:42:panel','promotion_panel_review',%s)
            """,(session,now)).fetchall()
            assert [(effect,str(pid),kind,role) for effect,pid,kind,role in matches]==[('allow',principal,'player','promotion_panel_reader')],matches
            expired=c.execute("""
              SELECT count(*) FROM sw_auth.matching_permission_grants(
                %s,'career_panel.read','career:42:panel','promotion_panel_review',%s)
            """,(expired_session,now)).fetchone()[0]
            assert expired==0,expired
            wrong_resource=c.execute("""
              SELECT count(*) FROM sw_auth.matching_permission_grants(
                %s,'career_panel.read','career:44:panel','promotion_panel_review',%s)
            """,(session,now)).fetchone()[0]
            assert wrong_resource==0,wrong_resource
            try:
                with c.transaction():
                    c.execute("SELECT count(*) FROM sw_auth.principal").fetchone()
            except psycopg.Error:
                pass
            else:
                raise AssertionError("game command can directly read BP42 principals")
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_game_readonly")
            try:
                with c.transaction():
                    c.execute("""
                      SELECT * FROM sw_auth.matching_permission_grants(
                        %s,'career_panel.read','career:42:panel','promotion_panel_review',%s)
                    """,(session,now)).fetchall()
            except psycopg.Error:
                pass
            else:
                raise AssertionError("read-only role can execute confidential permission reader")
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_police_owner")
            assert c.execute("SELECT sw_auth.is_player_person_bound(9001)").fetchone()[0] is True
            assert c.execute("SELECT sw_auth.is_player_person_bound(2)").fetchone()[0] is False
            assert c.execute("SELECT sw_auth.active_session_person(%s)",(session,)).fetchone()[0]==9001
            assert c.execute("SELECT sw_auth.active_session_person(%s)",(expired_session,)).fetchone()[0] is None
            try:
                with c.transaction():
                    c.execute("SELECT active_person_id FROM sw_auth.session WHERE session_id=%s",(session,)).fetchone()
            except psycopg.Error:
                pass
            else:
                raise AssertionError("BP05 owner can directly read BP42 session table")
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_hr_owner")
            assert c.execute("SELECT sw_auth.is_player_person_bound(9001)").fetchone()[0] is True
            assert c.execute("SELECT sw_auth.is_player_person_bound(2)").fetchone()[0] is False
            try:
                with c.transaction():
                    c.execute("SELECT count(*) FROM sw_auth.principal").fetchone()
            except psycopg.Error:
                pass
            else:
                raise AssertionError("BP33 owner can directly read BP42 principals")
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_auth_owner")
            try:
                with c.transaction():
                    c.execute("UPDATE sw_auth.session SET credential_digest=%s WHERE session_id=%s",
                              (bytes.fromhex("33"*32),session))
            except psycopg.Error:
                pass
            else:
                raise AssertionError("session identity/credential digest accepted mutation")
            c.execute("UPDATE sw_auth.session SET status='revoked',revoked_at=%s WHERE session_id=%s",(now,session))
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_game_command")
            assert c.execute("SELECT sw_auth.is_player_person_bound(9001)").fetchone()[0] is True
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_police_owner")
            assert c.execute("SELECT sw_auth.active_session_person(%s)",(session,)).fetchone()[0] is None
            c.execute("RESET ROLE")
            c.execute("SET ROLE sw_auth_owner")
            revoked=c.execute("""
              SELECT count(*) FROM sw_auth.matching_permission_grants(
                %s,'career_panel.read','career:42:panel','promotion_panel_review',%s)
            """,(session,now)).fetchone()[0]
            assert revoked==0,revoked
            c.execute("""
              INSERT INTO sw_auth.audit(decided_at,principal_id,session_id,action,resource,purpose,
                                        allowed,reason,policy_version)
              VALUES (%s,%s,%s,'career_panel.read','career:42:panel','promotion_panel_review',
                      true,'Disposable acceptance audit','BP42-PLAYER-BASELINE-V1')
            """,(now,principal,session))
            try:
                with c.transaction():
                    c.execute("UPDATE sw_auth.audit SET reason='tampered' WHERE audit_id=1")
            except psycopg.Error:
                pass
            else:
                raise AssertionError("BP42 audit accepted mutation")
            c.execute("RESET ROLE")
    with psycopg.connect(dsn) as c:
        with c.transaction():
            c.execute("SET TRANSACTION READ ONLY")
            acl=c.execute("""
              SELECT has_function_privilege('sw_game_command','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
                     has_function_privilege('sw_game_readonly','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
                     has_function_privilege('public','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
                     has_table_privilege('sw_game_command','sw_auth.principal','SELECT'),
                     has_table_privilege('sw_game_command','sw_auth.principal','INSERT'),
                     has_table_privilege('sw_game_readonly','sw_auth.principal','SELECT'),
                     has_schema_privilege('sw_police_career_owner','sw_auth','USAGE'),
                     has_function_privilege('sw_police_career_owner','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
                     has_table_privilege('sw_police_career_owner','sw_auth.principal','SELECT'),
                     has_table_privilege('sw_police_career_owner','sw_auth.session','SELECT'),
                     has_table_privilege('sw_police_career_owner','sw_auth.permission_grant','SELECT'),
                     has_table_privilege('sw_police_career_owner','sw_auth.audit','SELECT'),
                     has_table_privilege('sw_police_career_owner','sw_auth.principal','INSERT'),
                     (SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_auth'),
                     (SELECT count(*) FROM sw_auth.principal),
                     (SELECT count(*) FROM sw_auth.session),
                     (SELECT count(*) FROM sw_auth.permission_grant),
                     (SELECT count(*) FROM sw_auth.audit),
                     has_function_privilege('sw_game_command','sw_auth.is_player_person_bound(integer)','EXECUTE'),
                     has_function_privilege('sw_game_readonly','sw_auth.is_player_person_bound(integer)','EXECUTE'),
                     has_function_privilege('public','sw_auth.is_player_person_bound(integer)','EXECUTE')
            """).fetchone()
            assert acl==(True,False,False,False,False,False,True,True,False,False,False,False,False, 'sw_auth_owner',3,3,401,1,True,False,False),acl
    print("BP42 PASS: verified-session action/resource/purpose/role matching; expiry and revocation fail-closed; immutable session identity/audit; no direct table access.")


if __name__=="__main__":
    main()
