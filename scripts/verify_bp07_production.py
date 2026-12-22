#!/usr/bin/env python3
"""Read-only BP07 production baseline and dependency preflight."""
from __future__ import annotations

import os
import psycopg

LEDGERS = {
    "sw_police.bp05_schema_migration": 12,
    "sw_police.bp06_schema_migration": 12,
    "sw_police.bp07_schema_migration": 9,
    "sw_governance.bp30_schema_migration": 3,
    "sw_core.bp35_schema_migration": 3,
    "sw_runtime.bp37_schema_migration": 7,
    "sw_auth.bp42_schema_migration": 7,
}

# These are observed BP07/BP30/BP37/BP42 production ledger fingerprints.
# The BP07 migration runner separately verifies the restored 0001-0004
# source files against the production ledger checksums.
PINNED = {
    "sw_police.bp07_schema_migration": [
        (1,"bp07_career_foundation","501d23c4fd194113225677ef5e8cf7fd08dc73880c2961190ca01eb346b48ead"),
        (2,"bp07_career_read_models","3af256fb03aedf920aec3624a5d3978e1c00459a56d110c6f634a665f0704a8f"),
        (3,"bp07_runtime_compatibility","2da3c2488da47aa0c2253fc1f8a5b411729763b57f00ad78689f914f2689d1dc"),
        (4,"bp07_bp06_rank_writer_grants","1b1fc795a6013466c29e6a22d391e56f9711f15b20ab1824c6fb7e69d393ad26"),
        (5,"bp07_bp05_chief_appointment_reader_grant","dc47dc0c77e13b8453fddf625c3f77db320ca4a7ef998921b4810fc55183b673"),
    ],
    "sw_governance.bp30_schema_migration": [
        (1,"bp30_authority_records","e9d429d9b8e8b63e7c879540304046ab4aaf4cf7bc866994209729799448f0a1"),
        (2,"bp30_bp37_authority_reader_grant","b73b821a02847061769c4bc12b0da6e0794e2ffe600f641efb4856609d569ff3"),
    ],
    "sw_runtime.bp37_schema_migration": [
        (1,"bp37_temporal_configuration","cb076a0ced2f3ddb4b37d8ba7d44c7cb4f18ff2f3d89b4e97898efe56b188ba3"),
        (2,"bp37_world_date_at_tick_reader","c62664e6f1e84df8fc0335a2f87113b8b7b33d4ee468eb5508195b71140e3c0f"),
    ],
    "sw_auth.bp42_schema_migration": [
        (1,"bp42_actor_session_authorization","c445480b73eb9b094ca3d02da59c159a7aea1fb90a99cdee9bb1e2a6abf1ac04"),
        (2,"bp42_decision_scoped_permission_reader","8f1990f46a5d4ddabb34f48544205bb2c28b0e28ed77b5c62ebfe622a584b91b"),
    ],
}

def main() -> None:
    dsn=os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    with psycopg.connect(dsn,autocommit=True) as conn:
        # The preceding BP07 checksum runner may leave a pooled backend under
        # sw_police_career_owner. Restore the connection's database-owner role
        # before the cross-owner read-only audit.
        conn.execute("RESET ROLE")
        db=conn.execute("SELECT current_database()").fetchone()[0]
        if db!="neondb":
            raise RuntimeError(f"production preflight expected neondb, received {db}")
        conn.execute("SET default_transaction_read_only=on")
        with conn.transaction():
            conn.execute("SET TRANSACTION READ ONLY")
            size=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
            for ledger,expected_count in LEDGERS.items():
                rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {ledger} ORDER BY version").fetchall()
                if len(rows)!=expected_count or [r[0] for r in rows]!=list(range(1,expected_count+1)):
                    raise RuntimeError(f"{ledger}: expected contiguous {expected_count} rows, observed {rows}")
                if ledger in PINNED and rows[:len(PINNED[ledger])]!=PINNED[ledger]:
                    raise RuntimeError(f"{ledger}: production fingerprint differs from pinned baseline: {rows}")
                print(f"LEDGER PASS {ledger} {len(rows)}/{expected_count}")

            observed=conn.execute("""
              SELECT
                (SELECT count(*) FROM sw_police.personnel),
                (SELECT count(*) FROM sw_police.personnel_service_engagement),
                (SELECT count(*) FROM sw_police.personnel_service_event),
                (SELECT count(*) FROM sw_police.personnel_service_current),
                (SELECT count(*) FROM sw_police.career_episode),
                (SELECT count(*) FROM sw_police.career_event),
                (SELECT count(*) FROM sw_police.career_event WHERE event_kind='opening_career_created'),
                (SELECT count(*) FROM sw_police.career_event WHERE event_kind='rank_changed'),
                (SELECT count(*) FROM sw_police.career_rank_assignment),
                (SELECT count(*) FROM sw_police.career_post_appointment),
                (SELECT count(*) FROM sw_police.v_career_profile),
                (SELECT count(*) FROM sw_police.v_career_timeline),
                (SELECT count(*) FROM sw_governance.authority_grant),
                (SELECT count(*) FROM sw_governance.governance_decision),
                (SELECT count(*) FROM sw_governance.authority_grant_event),
                (SELECT count(*) FROM sw_runtime.temporal_configuration),
                (SELECT count(*) FROM sw_runtime.temporal_configuration_activation),
                (SELECT count(*) FROM sw_runtime.active_temporal_configuration),
                (SELECT count(*) FROM sw_auth.policy_version),
                (SELECT count(*) FROM sw_auth.principal),
                (SELECT count(*) FROM sw_auth.session),
                (SELECT count(*) FROM sw_auth.principal_role),
                (SELECT count(*) FROM sw_auth.permission_grant),
                (SELECT count(*) FROM sw_auth.audit),
                (SELECT state::text||':'||player_present::text||':'||bootstrap_open::text||':'||world_tick::text
                   FROM sw_runtime.state WHERE singleton=1)
            """).fetchone()
            expected=(500,500,500,500,500,918,500,418,418,0,500,918,
                      0,0,0,0,0,0,0,0,0,0,0,0,'0:false:true:0')
            if observed!=expected:
                raise RuntimeError(f"production record baseline mismatch: observed={observed}, expected={expected}")

            gates=conn.execute("""
              SELECT
                to_regprocedure('sw_police.transition_personnel_service_engagement(uuid,text,text,text,text,text)') IS NOT NULL,
                to_regprocedure('sw_police.assign_npc_initial_constable_rank(uuid,text,bigint,text,text,text,text,text,text)') IS NOT NULL,
                to_regprocedure('sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)') IS NOT NULL,
                to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NOT NULL,
                to_regprocedure('sw_runtime.world_date_at_tick(bigint)') IS NOT NULL,
                to_regclass('sw_police.unit_membership') IS NOT NULL,
                to_regclass('sw_professional_standards.bp31_downstream_finding_reference') IS NOT NULL,
                to_regclass('sw_training.qualification_definition') IS NOT NULL,
                to_regclass('sw_police.chief_term') IS NOT NULL,
                to_regclass('sw_player.identity_binding') IS NOT NULL,
                has_function_privilege('sw_game_command','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
                has_function_privilege('sw_game_readonly','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
                has_function_privilege('public','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
                has_function_privilege('sw_game_command','sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE'),
                has_function_privilege('sw_game_readonly','sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE'),
                has_function_privilege('public','sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE')
            """).fetchone()
            expected_gates=(True,True,True,True,True,False,False,False,True,False,
                           True,False,False,True,False,False)
            if gates!=expected_gates:
                raise RuntimeError(f"dependency/ACL gate mismatch: observed={gates}, expected={expected_gates}")

            release=conn.execute("""
              SELECT
                to_regprocedure('sw_police.personnel_service_at_tick(uuid,bigint)') IS NOT NULL,
                to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NOT NULL,
                to_regprocedure('sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)') IS NOT NULL,
                to_regprocedure('sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)') IS NOT NULL,
                (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid=to_regprocedure('sw_police.personnel_service_at_tick(uuid,bigint)')),
                (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid=to_regprocedure('sw_auth.is_player_person_bound(integer)')),
                (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid=to_regprocedure('sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)')),
                has_function_privilege('sw_police_career_owner','sw_police.personnel_service_at_tick(uuid,bigint)','EXECUTE'),
                has_function_privilege('sw_police_career_owner','sw_auth.is_player_person_bound(integer)','EXECUTE'),
                has_function_privilege('sw_game_command','sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)','EXECUTE'),
                has_function_privilege('sw_game_readonly','sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)','EXECUTE'),
                has_function_privilege('public','sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)','EXECUTE'),
                has_table_privilege('sw_hr_owner','sw_police.career_episode','SELECT'),
                has_table_privilege('sw_hr_owner','sw_police.career_post_appointment','SELECT'),
                has_table_privilege('sw_hr_owner','sw_police.career_post_appointment','INSERT'),
                has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','SELECT'),
                has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','INSERT'),
                has_table_privilege('sw_police_owner','sw_police.career_post_appointment','TRIGGER'),
                has_table_privilege('sw_police_owner','sw_police.career_post_appointment','INSERT'),
                has_schema_privilege('sw_police_career_owner','sw_core','USAGE'),
                has_table_privilege('sw_police_career_owner','sw_core.event_type','SELECT'),
                has_table_privilege('sw_police_career_owner','sw_core.simulation_event','INSERT'),
                has_column_privilege('sw_police_career_owner','sw_runtime.state','singleton','UPDATE'),
                has_column_privilege('sw_police_career_owner','sw_runtime.state','last_event_id','UPDATE'),
                has_table_privilege('sw_police_career_owner','sw_auth.principal','SELECT'),
                has_table_privilege('sw_police_career_owner','sw_auth.session','SELECT'),
                EXISTS(SELECT 1 FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED')
            """).fetchone()
            expected_release=(True,True,True,True,"sw_police_personnel_owner","sw_auth_owner",
                              "sw_police_career_owner",True,True,True,False,False,True,True,False,
                              True,False,True,False,True,True,True,True,True,False,False,True)
            if release!=expected_release:
                raise RuntimeError(f"BP07 release contract/ACL mismatch: observed={release}, expected={expected_release}")

    print(f"BP07 PRODUCTION READ-ONLY PREFLIGHT PASS: {size} bytes ({size/1048576:.2f} MiB); 500 personnel, 500 career episodes, 918 timeline events, 418 initial ranks, 0 post appointments.")
    print("Installed owner ledgers: BP05 12, BP06 12, BP07 9, BP30 3, BP35 3, BP37 7, BP42 7.")
    print("BP07 schema and owner interfaces are installed. Operational appointment remains fail-closed: no player-bound NPC identity, no authority grant/decision, no active BP37 calendar, and BP08/BP31/BP32 eligibility interfaces remain absent.")
    print("No production data was inserted, updated, or deleted.")
    
if __name__=="__main__":
    main()
