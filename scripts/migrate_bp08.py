#!/usr/bin/env python3
"""BP08 owner migration runner: checksum-verified, read-only by default; guarded disposable/production apply."""
# Production release includes migration 0004 capability qualification readiness and the BP42-protected roster reader.
from __future__ import annotations
import argparse,hashlib,os,re
from pathlib import Path
import psycopg
ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp08"
LEDGER="sw_police.bp08_schema_migration"
OWNER="sw_police_owner"
LOCK_KEY=0x425030385343484D

def migration_files():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in files]
    if not files or versions!=list(range(1,len(files)+1)):
        raise RuntimeError(f"BP08 migrations must be contiguous from 0001; found {versions}")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def body(path:Path)->str:
    source=path.read_text(encoding="utf-8")
    start=re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;",source,re.I)
    end=re.search(r"\bCOMMIT\s*;\s*\Z",source,re.I)
    if start and end and end.start()>start.end():
        payload=source[start.end():end.start()]
    elif not start and not end:
        # The migration runner owns the transaction boundary. New migrations may
        # omit wrappers; legacy migrations retain one outer BEGIN/COMMIT pair.
        payload=source
    else:
        raise RuntimeError(f"{path.name}: incomplete or malformed outer transaction wrapper")
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;",payload,re.I|re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return payload

def ensure_owner(conn):
    role=conn.execute("SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",(OWNER,)).fetchone()
    if role is None or any(role):
        raise RuntimeError("sw_police_owner must be pre-provisioned as NOLOGIN, NOINHERIT and non-privileged")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]:
        raise RuntimeError("migration principal must be a member of sw_police_owner")
    schema=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_police'").fetchone()
    if schema is None or schema[0]!=OWNER:
        raise RuntimeError("BP08 requires the existing sw_police schema to remain owned by sw_police_owner")

def prerequisites(conn):
    checks={
      "BP05 authorised posts":conn.execute("SELECT to_regclass('sw_police.authorised_post') IS NOT NULL").fetchone()[0],
      "BP08 game roles":conn.execute("SELECT to_regrole('sw_game_command') IS NOT NULL AND to_regrole('sw_game_readonly') IS NOT NULL").fetchone()[0],
      "BP05 organisation components":conn.execute("SELECT to_regclass('sw_police.organisation_component') IS NOT NULL AND to_regclass('sw_police.current_organisation_component') IS NOT NULL").fetchone()[0],
      "BP05 post-owner reader":conn.execute("SELECT to_regprocedure('sw_police.authorised_post_component_owner_at(text,bigint)') IS NOT NULL").fetchone()[0],
      "BP07 occupancy reader":conn.execute("SELECT to_regprocedure('sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)') IS NOT NULL").fetchone()[0],
      "BP05 reporting relationships":conn.execute("SELECT to_regclass('sw_police.position_reporting_relationship') IS NOT NULL").fetchone()[0],
      "BP06 personnel and service":conn.execute("SELECT to_regclass('sw_police.personnel') IS NOT NULL AND to_regclass('sw_police.personnel_service_current') IS NOT NULL AND to_regprocedure('sw_police.personnel_service_at_tick(uuid,bigint)') IS NOT NULL").fetchone()[0],
      "BP06 personnel read-only grant":conn.execute("SELECT has_table_privilege(%s,'sw_police.personnel','SELECT') AND NOT has_table_privilege(%s,'sw_police.personnel','INSERT') AND NOT has_table_privilege(%s,'sw_police.personnel','UPDATE') AND NOT has_table_privilege(%s,'sw_police.personnel','DELETE')",(OWNER,OWNER,OWNER,OWNER)).fetchone()[0],
      "BP06 qualification history":conn.execute("SELECT to_regclass('sw_police.personnel_qualification_reference') IS NOT NULL").fetchone()[0],
      "BP07 career/post/rank history":conn.execute("SELECT to_regclass('sw_police.career_episode') IS NOT NULL AND to_regclass('sw_police.career_post_appointment') IS NOT NULL AND to_regclass('sw_police.career_rank_assignment') IS NOT NULL AND to_regclass('sw_police.rank_definition') IS NOT NULL").fetchone()[0],
      "BP33 employment/leave/attendance/work-rest":conn.execute("SELECT to_regclass('sw_hr.employment') IS NOT NULL AND to_regclass('sw_hr.leave_decision') IS NOT NULL AND to_regclass('sw_hr.leave_cancellation_event') IS NOT NULL AND to_regclass('sw_hr.actual_attendance_reference') IS NOT NULL AND to_regclass('sw_hr.work_rest_policy_version') IS NOT NULL").fetchone()[0],
      "BP33 availability and leave readers":conn.execute("SELECT to_regprocedure('sw_hr.employment_availability_at_tick(bigint)') IS NOT NULL AND to_regprocedure('sw_hr.approved_leave_at_tick(bigint)') IS NOT NULL").fetchone()[0],
      "BP35 simulation event ledger":conn.execute("SELECT to_regclass('sw_core.event_type') IS NOT NULL AND to_regclass('sw_core.simulation_event') IS NOT NULL").fetchone()[0],
      "BP35 deployment-resource event type":conn.execute("SELECT EXISTS(SELECT 1 FROM sw_core.event_type WHERE event_code='UNIT_DEPLOYMENT_RESOURCE_ASSIGNED')").fetchone()[0],
      "BP09 resource inventory":conn.execute("SELECT to_regclass('sw_police.resource_asset') IS NOT NULL AND to_regclass('sw_police.resource_model') IS NOT NULL AND to_regclass('sw_police.resource_allocation') IS NOT NULL").fetchone()[0],
      "BP09 unit resource readiness projection":conn.execute("SELECT to_regclass('sw_police.unit_resource_readiness_projection') IS NOT NULL").fetchone()[0],
      "BP37 runtime state":conn.execute("SELECT to_regclass('sw_runtime.state') IS NOT NULL").fetchone()[0],
       "BP02 accepted geography resolver":conn.execute("SELECT to_regprocedure('sw_geo.resolve_bp02_location_record(text)') IS NOT NULL AND has_schema_privilege(%s,'sw_geo','USAGE') AND has_function_privilege(%s,'sw_geo.resolve_bp02_location_record(text)','EXECUTE')",(OWNER,OWNER)).fetchone()[0],
       "BP37 temporal configuration reader":conn.execute("SELECT to_regprocedure('sw_runtime.get_active_temporal_configuration()') IS NOT NULL AND has_function_privilege(%s,'sw_runtime.get_active_temporal_configuration()','EXECUTE')",(OWNER,)).fetchone()[0],
      "BP42 player-binding predicate":conn.execute("SELECT to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NOT NULL").fetchone()[0],
      "BP06 BP08 service reader grant":conn.execute("SELECT has_table_privilege(%s,'sw_police.personnel_service_current','SELECT') AND has_function_privilege(%s,'sw_police.personnel_service_at_tick(uuid,bigint)','EXECUTE')",(OWNER,OWNER)).fetchone()[0],
      "BP06 BP08 qualification reader grant":conn.execute("SELECT has_table_privilege(%s,'sw_police.personnel_qualification_reference','SELECT')",(OWNER,)).fetchone()[0],
      "BP07 career readers":conn.execute("SELECT has_table_privilege(%s,'sw_police.career_episode','SELECT') AND has_table_privilege(%s,'sw_police.career_post_appointment','SELECT') AND has_table_privilege(%s,'sw_police.career_rank_assignment','SELECT') AND has_table_privilege(%s,'sw_police.career_post_appointment','TRIGGER') AND NOT has_table_privilege(%s,'sw_police.career_rank_assignment','INSERT') AND NOT has_table_privilege(%s,'sw_police.career_rank_assignment','UPDATE') AND NOT has_table_privilege(%s,'sw_police.career_rank_assignment','DELETE')",(OWNER,OWNER,OWNER,OWNER,OWNER,OWNER,OWNER)).fetchone()[0],
      "BP33 HR read-only grant":conn.execute("SELECT has_table_privilege(%s,'sw_hr.employment','SELECT') AND has_table_privilege(%s,'sw_hr.leave_decision','SELECT') AND has_table_privilege(%s,'sw_hr.leave_cancellation_event','SELECT') AND has_table_privilege(%s,'sw_hr.actual_attendance_reference','SELECT') AND has_table_privilege(%s,'sw_hr.work_rest_policy_version','SELECT')",(OWNER,OWNER,OWNER,OWNER,OWNER)).fetchone()[0],
      "BP33 exact work/rest FK grant":conn.execute("SELECT has_table_privilege(%s,'sw_hr.work_rest_policy_version','REFERENCES') AND NOT has_table_privilege(%s,'sw_hr.work_rest_policy_version','INSERT') AND NOT has_table_privilege(%s,'sw_hr.work_rest_policy_version','UPDATE') AND NOT has_table_privilege(%s,'sw_hr.work_rest_policy_version','DELETE')",(OWNER,OWNER,OWNER,OWNER)).fetchone()[0],
      "BP33 controlled HR writer schema access":conn.execute("SELECT has_schema_privilege('sw_game_command','sw_hr','USAGE') AND has_function_privilege('sw_game_command','sw_hr.record_work_rest_policy_version(text,integer,text,bigint,bigint,bigint,bigint,bigint,bigint,integer,text,text,text,text,text)','EXECUTE')").fetchone()[0],
      "BP33 reader grants":conn.execute("SELECT has_function_privilege(%s,'sw_hr.employment_availability_at_tick(bigint)','EXECUTE') AND has_function_privilege(%s,'sw_hr.approved_leave_at_tick(bigint)','EXECUTE')",(OWNER,OWNER)).fetchone()[0],
      "BP42 execute-only reader grant":conn.execute("SELECT has_function_privilege(%s,'sw_auth.is_player_person_bound(integer)','EXECUTE')",(OWNER,)).fetchone()[0],
      "BP42 principal/session isolation":not conn.execute("SELECT has_table_privilege(%s,'sw_auth.principal','SELECT') OR has_table_privilege(%s,'sw_auth.session','SELECT')",(OWNER,OWNER)).fetchone()[0],
      "BP33 no HR writes":not conn.execute("SELECT has_table_privilege(%s,'sw_hr.employment','INSERT') OR has_table_privilege(%s,'sw_hr.employment','UPDATE') OR has_table_privilege(%s,'sw_hr.employment','DELETE')",(OWNER,OWNER,OWNER)).fetchone()[0],
      "BP06 no qualification writes":not conn.execute("SELECT has_table_privilege(%s,'sw_police.personnel_qualification_reference','INSERT') OR has_table_privilege(%s,'sw_police.personnel_qualification_reference','UPDATE') OR has_table_privilege(%s,'sw_police.personnel_qualification_reference','DELETE')",(OWNER,OWNER,OWNER)).fetchone()[0],
    }
    missing=[name for name,ok in checks.items() if not ok]
    if missing: raise RuntimeError("BP08 upstream contract barrier: "+"; ".join(missing))

def verify(conn,items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
        print(f"BP08 ledger absent; {len(items)} migration(s) pending; read_only=true"); return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP08 migration ledger contains a version gap")
    for version,name,digest in rows:
        if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
            raise RuntimeError(f"BP08 migration checksum/identity mismatch at {version:04d}")
    if len(rows)==len(items):
        objects=["sw_police.unit_profile","sw_police.unit_membership","sw_police.unit_deployment","sw_police.duty_roster_plan","sw_police.duty_shift_instance","sw_police.duty_roster_coverage_slot","sw_police.duty_roster_assignment","sw_police.duty_roster_plan_event","sw_police.position_qualification_policy","sw_police.position_qualification_requirement","sw_police.personnel_civilian_classification","sw_police.position_civilian_classification_requirement","sw_police.unit_capability_qualification_requirement","sw_police.unit_capability_qualification_readiness","sw_police.opening_personnel_allocation","sw_police.unit_resource_readiness","sw_police.unit_deployment_resource","sw_police.unit_deployment_resource_event","sw_police.unit_readiness"]
        missing=[o for o in objects if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(o,)).fetchone()[0]]
        funcs=["sw_police.unit_command_roles_at_tick(bigint)","sw_police.unit_post_staffing_at_tick(bigint)","sw_police.unit_assigned_post_qualification_candidates_at_tick(bigint)","sw_police.roster_slot_npc_candidates_at_tick(bigint)","sw_police.roster_slot_work_rest_readiness_at_tick(bigint)","sw_police.roster_slot_leave_coverage_at_tick(bigint)","sw_police.roster_slot_eligibility_at_tick(bigint)","sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)","sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)","sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)","sw_police.guard_unit_capability_qualification_requirement()","sw_police.reject_unit_capability_requirement_mutation()","sw_police.unit_roster_at_tick(uuid,text,bigint)","sw_police.bp08_command_authority_matches_unit(text,text,text,bigint)","sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)","sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)","sw_police.create_bp08_opening_roster_plan(text,uuid,text,text,integer,text,text)","sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)","sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,integer,text,text,text,text,bigint)","sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)","sw_police.assign_unit_deployment_vehicle(uuid,text,text,text,text,text,text,text,bigint)","sw_police.release_deployment_vehicles_on_terminal_event()","sw_police.reject_deployment_resource_event_mutation()","sw_police.bp11_dispatch_crew_candidates_at_tick(text,bigint,integer)"]
        missing += [f for f in funcs if not conn.execute("SELECT to_regprocedure(%s) IS NOT NULL",(f,)).fetchone()[0]]
        if missing: raise RuntimeError("BP08 installed objects missing: "+"; ".join(missing))
        deployment_acl=conn.execute("""SELECT
          has_function_privilege('sw_game_command','sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)','EXECUTE'),
          has_function_privilege('sw_game_command','sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.transition_bp08_unit_deployment_order(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment','INSERT'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment','UPDATE')
        """).fetchone()
        if deployment_acl!=(True,True,False,False,False,False): raise RuntimeError(f"BP08 deployment-writer ACL mismatch: {deployment_acl}")
        incident_dispatch_acl=conn.execute("""SELECT
          has_function_privilege('sw_game_command','sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,integer,text,text,text,text,bigint)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.create_authorised_unit_deployment(text,text,integer,uuid[],text,integer,text,text,text,text,bigint)','EXECUTE'),
          has_function_privilege('sw_game_command','sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.transition_unit_deployment(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE'),
          has_function_privilege('sw_game_command','sw_police.assign_unit_deployment_vehicle(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.assign_unit_deployment_vehicle(uuid,text,text,text,text,text,text,text,bigint)','EXECUTE'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource','SELECT'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource','INSERT'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource_event','SELECT'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource_event','INSERT'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource','UPDATE'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource','DELETE'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource_event','UPDATE'),
          has_table_privilege('sw_game_command','sw_police.unit_deployment_resource_event','DELETE')
        """).fetchone()
        if incident_dispatch_acl!=(True,False,True,False,True,False,True,False,True,False,False,False,False,False):
            raise RuntimeError(f"BP08 incident-dispatch ACL mismatch: {incident_dispatch_acl}")
        task_capability=conn.execute("SELECT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='sw_police' AND table_name='unit_deployment' AND column_name='task_capability_code')").fetchone()[0]
        if not task_capability: raise RuntimeError("BP08 unit deployment task capability column is missing")
        opening_roster_acl=conn.execute("""SELECT
          has_function_privilege('sw_game_command','sw_police.create_bp08_opening_roster_plan(text,uuid,text,text,integer,text,text)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.create_bp08_opening_roster_plan(text,uuid,text,text,integer,text,text)','EXECUTE'),
          has_table_privilege('sw_game_command','sw_police.duty_roster_plan','INSERT'),
          has_table_privilege('sw_game_command','sw_police.duty_shift_instance','INSERT'),
          has_table_privilege('sw_game_command','sw_police.duty_roster_coverage_slot','INSERT')
        """).fetchone()
        if opening_roster_acl!=(True,False,False,False,False): raise RuntimeError(f"BP08 opening-roster writer ACL mismatch: {opening_roster_acl}")
        allocation_acl=conn.execute("""SELECT
          has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','SELECT'),
          has_table_privilege('sw_game_readonly','sw_police.opening_personnel_allocation','SELECT'),
          has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','INSERT'),
          has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','UPDATE'),
          has_table_privilege('sw_game_command','sw_police.opening_personnel_allocation','DELETE')
        """).fetchone()
        if allocation_acl!=(True,True,False,False,False): raise RuntimeError(f"BP08 opening-allocation ledger ACL mismatch: {allocation_acl}")
        if not conn.execute("SELECT has_schema_privilege('sw_game_command','sw_police','USAGE') AND has_schema_privilege('sw_game_readonly','sw_police','USAGE')").fetchone()[0]:
            raise RuntimeError("BP08 game roles lack USAGE on the police schema")
        acl=conn.execute("""SELECT
          has_function_privilege('sw_game_command','sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)','EXECUTE'),
          has_function_privilege('sw_game_command','sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)','EXECUTE'),
          has_function_privilege('sw_game_command','sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.assign_npc_to_roster_slot(uuid,uuid,uuid,uuid,text,text,text,text)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.close_npc_roster_assignment(uuid,text,uuid,text,text,text,text)','EXECUTE'),
          has_function_privilege('sw_game_readonly','sw_police.transition_duty_roster_plan(uuid,text,uuid,text,text,text,text,text)','EXECUTE')""").fetchone()
        if acl!=(True,True,True,False,False,False): raise RuntimeError(f"BP08 controlled-writer ACL mismatch: {acl}")
        roster_acl=conn.execute("""
          SELECT has_function_privilege('sw_game_command','sw_police.unit_roster_at_tick(uuid,text,bigint)','EXECUTE'),
                 has_function_privilege('sw_game_readonly','sw_police.unit_roster_at_tick(uuid,text,bigint)','EXECUTE'),
                 has_table_privilege('sw_game_command','sw_police.unit_capability_qualification_requirement','SELECT'),
                 has_table_privilege('sw_game_readonly','sw_police.unit_capability_qualification_requirement','SELECT'),
                 has_table_privilege('sw_game_command','sw_police.unit_capability_qualification_requirement','INSERT'),
                 has_table_privilege('sw_game_readonly','sw_police.unit_capability_qualification_requirement','UPDATE')
        """).fetchone()
        if roster_acl!=(True,False,True,True,False,False): raise RuntimeError(f"BP08 qualification/roster ACL mismatch: {roster_acl}")
        resource_acl=conn.execute("""
          SELECT has_function_privilege('sw_game_command','sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)','EXECUTE'),
                 has_function_privilege('sw_game_readonly','sw_police.record_unit_resource_readiness(text,text,text,text,text,bigint,text,text)','EXECUTE'),
                 has_table_privilege('sw_game_command','sw_police.unit_resource_readiness','SELECT'),
                 has_table_privilege('sw_game_command','sw_police.unit_resource_readiness','INSERT'),
                 has_table_privilege('sw_game_command','sw_police.unit_resource_readiness','UPDATE'),
                 has_table_privilege('sw_game_command','sw_police.unit_resource_readiness','DELETE'),
                 has_table_privilege('sw_game_readonly','sw_police.unit_resource_readiness','SELECT')
        """).fetchone()
        if resource_acl!=(True,False,True,False,False,False,False):
            raise RuntimeError(f"BP08 resource-readiness ACL mismatch: {resource_acl}")
        allocation_constraints=conn.execute("""
          SELECT conname,pg_get_constraintdef(oid)
          FROM pg_constraint
          WHERE conrelid='sw_police.opening_personnel_allocation'::regclass
            AND conname IN ('opening_personnel_allocation_personnel_category_check','opening_personnel_allocation_category_role_check')
        """).fetchall()
        if len(allocation_constraints)!=2 or not all('reserve' in definition for _,definition in allocation_constraints):
            raise RuntimeError(f"BP08 reserve allocation constraints missing or incomplete: {allocation_constraints}")
        schema_acl=conn.execute("""
          SELECT has_schema_privilege('sw_game_command','sw_police','USAGE'),
                 has_schema_privilege('sw_game_readonly','sw_police','USAGE')
        """).fetchone()
        if schema_acl!=(True,True): raise RuntimeError(f"BP08 game schema ACL mismatch: {schema_acl}")
        unit_count=conn.execute("SELECT count(*) FROM sw_police.unit_profile").fetchone()[0]
        if unit_count!=31: raise RuntimeError(f"BP08 unit catalogue expected 31 profiles, found {unit_count}")
        operational_counts=conn.execute("""
          SELECT (SELECT count(*) FROM sw_police.unit_membership),
                 (SELECT count(*) FROM sw_police.unit_deployment),
                 (SELECT count(*) FROM sw_police.duty_roster_plan),
                 (SELECT count(*) FROM sw_police.duty_shift_instance),
                 (SELECT count(*) FROM sw_police.duty_roster_coverage_slot),
                 (SELECT count(*) FROM sw_police.duty_roster_assignment),
                 (SELECT count(*) FROM sw_police.duty_roster_plan_event),
                 (SELECT count(*) FROM sw_police.opening_personnel_allocation),
                 (SELECT count(*) FROM sw_police.unit_resource_readiness),
                 (SELECT count(*) FROM sw_police.unit_deployment_resource),
                 (SELECT count(*) FROM sw_police.unit_deployment_resource_event)
        """).fetchone()
        empty_opening=(0,0,0,0,0,0,0,0,0,0,0)
        completed_opening=(384,14,14,14,25,384,42,500,5,0,0)
        if operational_counts not in (empty_opening,completed_opening):
            raise RuntimeError(
              "BP08 operational records must be either wholly unmaterialised or match "
              f"the reconciled 500-person opening release; found {operational_counts}"
            )
        owner=conn.execute("""
          SELECT pg_get_userbyid(c.relowner)
          FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname='sw_police' AND c.relname='unit_profile'
        """).fetchone()[0]
        if owner!=OWNER: raise RuntimeError(f"BP08 unit catalogue owner mismatch: {owner}")
        resource_owner=conn.execute("""
          SELECT pg_get_userbyid(c.relowner)
          FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname='sw_police' AND c.relname='unit_resource_readiness'
        """).fetchone()[0]
        if resource_owner!=OWNER: raise RuntimeError(f"BP08 resource-readiness owner mismatch: {resource_owner}")
        dispatch_resource_owner=conn.execute("""
          SELECT pg_get_userbyid(c.relowner) FROM pg_class c
          JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname='sw_police' AND c.relname='unit_deployment_resource'
        """).fetchone()[0]
        if dispatch_resource_owner!=OWNER: raise RuntimeError(f"BP08 deployment-resource owner mismatch: {dispatch_resource_owner}")
        dispatch_event_owner=conn.execute("""
          SELECT pg_get_userbyid(c.relowner) FROM pg_class c
          JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname='sw_police' AND c.relname='unit_deployment_resource_event'
        """).fetchone()[0]
        if dispatch_event_owner!=OWNER: raise RuntimeError(f"BP08 deployment-resource-event owner mismatch: {dispatch_event_owner}")
        readiness_view_owner=conn.execute("""
          SELECT pg_get_userbyid(c.relowner) FROM pg_class c
          JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname='sw_police' AND c.relname='unit_readiness'
        """).fetchone()[0]
        if readiness_view_owner!=OWNER: raise RuntimeError(f"BP08 unit-readiness view owner mismatch: {readiness_view_owner}")
        for fn in ("create_authorised_unit_deployment","transition_unit_deployment","assign_unit_deployment_vehicle"):
            fn_owner=conn.execute("""
              SELECT pg_get_userbyid(p.proowner) FROM pg_proc p
              JOIN pg_namespace n ON n.oid=p.pronamespace
              WHERE n.nspname='sw_police' AND p.proname=%s
            """,(fn,)).fetchone()[0]
            if fn_owner!=OWNER: raise RuntimeError(f"BP08 {fn} owner mismatch: {fn_owner}")
    print(f"BP08 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply",action="store_true")
    parser.add_argument("--allow-disposable",action="store_true")
    parser.add_argument("--allow-production",action="store_true")
    parser.add_argument("--expected-database",default="saltwater_bp08_test")
    parser.add_argument("--approval-reference",default="")
    parser.add_argument("--max-growth-bytes",type=int)
    args=parser.parse_args()
    if args.apply and (args.allow_disposable==args.allow_production or not args.approval_reference.strip()):
        raise SystemExit("--apply requires exactly one target guard and an approval reference")
    if args.allow_production and (not args.apply or args.expected_database!="neondb" or args.max_growth_bytes is None or args.max_growth_bytes<0):
        raise SystemExit("production apply requires --apply, --expected-database neondb and a non-negative --max-growth-bytes ceiling")
    if args.allow_disposable and args.max_growth_bytes is not None:
        raise SystemExit("--max-growth-bytes is reserved for production apply")
    if not args.apply and (args.allow_disposable or args.allow_production or args.max_growth_bytes is not None):
        raise SystemExit("apply guards and growth ceiling require --apply")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL is required")
    items=migration_files()
    with psycopg.connect(dsn,autocommit=True) as conn:
        database=conn.execute("SELECT current_database()").fetchone()[0]
        if database!=args.expected_database: raise SystemExit(f"connected to {database!r}, expected {args.expected_database!r}")
        if args.allow_production and database!="neondb": raise SystemExit("--allow-production is valid only for production neondb")
        if args.allow_disposable and database not in ("postgres","saltwater_test","saltwater_bp08_test","neondb_disposable"):
            raise SystemExit(f"refusing disposable apply to {database!r}")
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
            ensure_owner(conn); conn.execute("SET ROLE "+OWNER); prerequisites(conn); verify(conn,items); conn.execute("RESET ROLE"); return
        before=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        ensure_owner(conn); conn.execute("SET ROLE "+OWNER); prerequisites(conn)
        conn.execute("SELECT pg_advisory_lock(%s)",(LOCK_KEY,))
        try:
            with conn.transaction():
                if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
                    conn.execute(f"""CREATE TABLE {LEDGER}(
                      version integer PRIMARY KEY CHECK(version>0),migration_name text NOT NULL UNIQUE,
                      checksum_sha256 char(64) NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                      applied_at timestamptz NOT NULL DEFAULT transaction_timestamp())""")
                rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
                if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP08 migration ledger contains a version gap")
                for version,name,digest in rows:
                    if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
                        raise RuntimeError(f"BP08 migration checksum mismatch at {version:04d}")
                applied={r[0] for r in rows}
                for version,(path,digest) in enumerate(items,1):
                    if version in applied: continue
                    conn.execute(body(path),prepare=False)
                    conn.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",(version,path.stem[5:],digest))
                verify(conn,items)
                after=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth=max(0,after-before)
                if args.max_growth_bytes is not None and growth>args.max_growth_bytes:
                    raise RuntimeError(f"BP08 database growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
            print(f"BP08 migrations applied and verified; database_bytes_before={before}; after={after}; growth={growth}; approval={args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,)); conn.execute("RESET ROLE")
if __name__=="__main__": main()
