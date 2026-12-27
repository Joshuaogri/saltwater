#!/usr/bin/env python3
"""Guarded BP42 actor/session authorization migration runner."""
from __future__ import annotations
import argparse, hashlib, json, os
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp42"
LEDGER="sw_auth.bp42_schema_migration"
OWNER="sw_auth_owner"
LOCK_KEY=0x425034325343484D

def migrations():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    if [int(p.name[:4]) for p in files] != list(range(1,len(files)+1)):
        raise RuntimeError("BP42 migration files must be contiguous from 0001")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def strip_transaction(sql):
    sql=sql.lstrip()
    if sql.upper().startswith("BEGIN;"): sql=sql[6:]
    sql=sql.rstrip()
    if sql.upper().endswith("COMMIT;"): sql=sql[:-7]
    return sql

def role_exists(conn,role):
    return conn.execute("SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=%s)",(role,)).fetchone()[0]

def ensure_owner(conn,apply):
    if not role_exists(conn,OWNER):
        if not apply:
            print("BP42 owner role absent; it will be created only during --apply")
            return False
        conn.execute("CREATE ROLE sw_auth_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]:
        if not apply: raise RuntimeError("migration principal is not a member of sw_auth_owner")
        conn.execute("GRANT sw_auth_owner TO CURRENT_USER")
    if not conn.execute("SELECT pg_has_role(current_user,'sw_people_owner','MEMBER')").fetchone()[0]:
        raise RuntimeError("migration principal must be a member of BP03 sw_people_owner")
    for role in ("sw_game_command","sw_game_readonly","sw_police_owner","sw_hr_owner"):
        if not role_exists(conn,role): raise RuntimeError(f"required role {role} is absent")
    if not conn.execute("SELECT to_regclass('sw_people.person') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("BP42 requires BP03 sw_people.person")
    if apply:
        conn.execute("SET ROLE sw_people_owner")
        conn.execute("GRANT USAGE ON SCHEMA sw_people TO sw_auth_owner")
        conn.execute("GRANT REFERENCES ON sw_people.person TO sw_auth_owner")
        conn.execute("RESET ROLE")
    return True

def read_state(conn,files):
    db,principal,size=conn.execute("SELECT current_database(),current_user,pg_database_size(current_database())").fetchone()
    schema=conn.execute("SELECT to_regnamespace('sw_auth') IS NOT NULL").fetchone()[0]
    applied=0
    if schema:
        conn.execute("SET ROLE sw_auth_owner")
        if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
            raise RuntimeError("sw_auth schema exists without BP42 migration ledger")
        rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
        if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP42 ledger gap")
        for version,name,digest in rows:
            if version>len(files) or (files[version-1][0].stem[5:],files[version-1][1])!=(name,digest):
                raise RuntimeError(f"BP42 checksum/identity mismatch at {version:04d}")
        applied=len(rows)
    return db,principal,size,schema,applied

def verify(conn,hashes):
    row=conn.execute("""
      SELECT
        (SELECT count(*) FROM sw_auth.bp42_schema_migration),
        (SELECT max(version) FROM sw_auth.bp42_schema_migration),
        (SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_auth'),
        to_regclass('sw_auth.principal') IS NOT NULL,
        to_regclass('sw_auth.session') IS NOT NULL,
        to_regclass('sw_auth.permission_grant') IS NOT NULL,
        to_regclass('sw_auth.audit') IS NOT NULL,
        to_regprocedure('sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)') IS NOT NULL,
        has_function_privilege('sw_game_command','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
        has_schema_privilege('sw_police_career_owner','sw_auth','USAGE'),
        has_function_privilege('sw_police_career_owner','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
        has_function_privilege('sw_game_readonly','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
        has_function_privilege('public','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
        has_table_privilege('sw_game_command','sw_auth.principal','SELECT'),
        has_table_privilege('sw_game_command','sw_auth.principal','INSERT'),
        has_table_privilege('sw_game_readonly','sw_auth.principal','SELECT'),
        has_table_privilege('sw_police_career_owner','sw_auth.principal','SELECT'),
        has_table_privilege('sw_police_career_owner','sw_auth.session','SELECT'),
        has_table_privilege('sw_police_career_owner','sw_auth.permission_grant','SELECT'),
        has_table_privilege('sw_police_career_owner','sw_auth.audit','SELECT'),
        has_table_privilege('sw_police_career_owner','sw_auth.principal','INSERT'),
        to_regprocedure('sw_auth.active_session_person(uuid)') IS NOT NULL,
        has_function_privilege('sw_police_owner','sw_auth.active_session_person(uuid)','EXECUTE'),
        has_function_privilege('sw_police_owner','sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE'),
        has_table_privilege('sw_police_owner','sw_auth.session','SELECT'),
        has_table_privilege('sw_police_owner','sw_auth.principal','SELECT'),
        has_table_privilege('sw_police_owner','sw_auth.permission_grant','SELECT'),
        to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NOT NULL,
        has_function_privilege('sw_game_command','sw_auth.is_player_person_bound(integer)','EXECUTE'),
        has_function_privilege('sw_game_readonly','sw_auth.is_player_person_bound(integer)','EXECUTE'),
        has_function_privilege('public','sw_auth.is_player_person_bound(integer)','EXECUTE'),
        has_schema_privilege('sw_police_owner','sw_auth','USAGE'),
        has_function_privilege('sw_police_owner','sw_auth.is_player_person_bound(integer)','EXECUTE'),
        has_schema_privilege('sw_hr_owner','sw_auth','USAGE'),
        has_function_privilege('sw_hr_owner','sw_auth.is_player_person_bound(integer)','EXECUTE'),
        has_table_privilege('sw_police_owner','sw_auth.principal','SELECT'),
        has_table_privilege('sw_police_owner','sw_auth.session','SELECT'),
        has_table_privilege('sw_hr_owner','sw_auth.principal','SELECT'),
        has_table_privilege('sw_hr_owner','sw_auth.session','SELECT'),
        to_regprocedure('sw_auth.resource_writer_session_context(uuid,uuid,timestamptz)') IS NOT NULL,
        has_function_privilege('sw_police_owner','sw_auth.resource_writer_session_context(uuid,uuid,timestamptz)','EXECUTE')
    """).fetchone()
    expected=(len(hashes),len(hashes),OWNER,True,True,True,True,True,True,True,True,False,False,False,False,False,False,False,False,False,False,
              True,True,True,False,False,False,True,True,False,False,True,True,True,True,False,False,False,False,True,True)
    if row!=expected: raise RuntimeError(f"BP42 postflight mismatch: observed={row}, expected={expected}")
    standalone=conn.execute("""
      SELECT to_regclass('sw_auth.player_profile') IS NOT NULL,
             to_regclass('sw_auth.oauth_authorization_code') IS NOT NULL,
             to_regprocedure('sw_auth.register_standalone_player(uuid,uuid,text)') IS NOT NULL,
             EXISTS (
               SELECT 1 FROM pg_proc p
               CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl,acldefault('f',p.proowner))) acl
               WHERE p.oid='sw_auth.register_standalone_player(uuid,uuid,text)'::regprocedure
                 AND acl.grantee=0 AND acl.privilege_type='EXECUTE'
             ),
             has_function_privilege('sw_game_command','sw_auth.register_standalone_player(uuid,uuid,text)','EXECUTE'),
             has_function_privilege('sw_auth_owner','sw_auth.register_standalone_player(uuid,uuid,text)','EXECUTE'),
             has_table_privilege('sw_auth_owner','sw_auth.player_profile','SELECT'),
             has_table_privilege('sw_auth_owner','sw_auth.oauth_authorization_code','SELECT'),
             has_table_privilege('sw_game_command','sw_auth.player_profile','SELECT'),
             has_table_privilege('sw_game_command','sw_auth.oauth_authorization_code','SELECT'),
             (SELECT count(*) FROM sw_auth.policy_version WHERE policy_version='BP42-PLAYER-BASELINE-V1' AND active),
             (SELECT count(*) FROM sw_auth.permission_grant WHERE policy_version='BP42-PLAYER-BASELINE-V1'
               AND principal_kind='player' AND purpose='gameplay' AND effect='allow')
    """).fetchone()
    if standalone!=(True,True,True,False,False,True,True,True,False,False,1,16):
        raise RuntimeError(f"BP42 standalone player postflight mismatch: observed={standalone}")
    for version,digest in hashes.items():
        actual=conn.execute(f"SELECT checksum_sha256 FROM {LEDGER} WHERE version=%s",(version,)).fetchone()[0]
        if actual!=digest: raise RuntimeError(f"BP42 checksum mismatch at {version:04d}")

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--expected-database",required=True)
    p.add_argument("--apply",action="store_true")
    p.add_argument("--preflight",action="store_true")
    g=p.add_mutually_exclusive_group()
    g.add_argument("--allow-disposable",action="store_true")
    g.add_argument("--allow-production",action="store_true")
    p.add_argument("--approval-reference")
    p.add_argument("--expected-plan-sha256")
    p.add_argument("--expected-database-bytes",type=int)
    p.add_argument("--max-growth-bytes",type=int,default=1_048_576)
    a=p.parse_args()
    if a.apply and a.preflight: raise SystemExit("--apply and --preflight are mutually exclusive")
    if a.apply:
        if a.allow_disposable==a.allow_production: raise SystemExit("--apply requires exactly one allow flag")
        if not a.approval_reference or not a.approval_reference.strip(): raise SystemExit("--approval-reference required")
        if a.allow_production and (not a.expected_plan_sha256 or a.expected_database_bytes is None):
            raise SystemExit("production apply requires exact preflight plan hash and database byte baseline")
    elif a.allow_disposable or a.allow_production:
        raise SystemExit("allow flags require --apply")
    elif a.expected_plan_sha256 or a.expected_database_bytes is not None:
        raise SystemExit("expected preflight values are accepted only with --apply")
    if a.max_growth_bytes<0: raise SystemExit("growth ceiling cannot be negative")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL required")
    files=migrations()
    hashes={i:d for i,(_,d) in enumerate(files,1)}
    with psycopg.connect(dsn,autocommit=True) as c:
        db=c.execute("SELECT current_database()").fetchone()[0]
        if db!=a.expected_database: raise RuntimeError(f"database mismatch: expected {a.expected_database}, got {db}")
        if a.allow_production and db!="neondb": raise RuntimeError("production mode restricted to neondb")
        if a.allow_disposable and db!="saltwater_test": raise RuntimeError("disposable mode restricted to saltwater_test")
        owner_ready=ensure_owner(c,a.apply and a.allow_disposable)
        db,principal,before,schema,applied=read_state(c,files)
        target={"database":db}
        if (a.preflight or a.allow_production) and db=="neondb":
            from neon_target_guard import verify_provider_target
            target=verify_provider_target(dsn,os.environ.get("NEON_API_KEY",""))
        pending=[(i,path,digest) for i,(path,digest) in enumerate(files,1) if i>applied]
        plan={
            "target":target,
            "schema_exists":schema,
            "applied_version":applied,
            "migrations":[{"version":i,"name":path.stem[5:],"sha256":digest,
                           "bytes":path.stat().st_size} for i,path,digest in pending],
        }
        plan_sha=hashlib.sha256(json.dumps(plan,sort_keys=True,separators=(",",":")).encode()).hexdigest()
        artifact_bytes=sum(path.stat().st_size for _,path,_ in pending)
        print(f"BP42 target={db} principal={principal} bytes={before} schema={schema} ledger={applied}/{len(files)} pending={len(pending)}")
        for i,(path,digest) in enumerate(files,1):
            print(f"{i:04d} {path.name} bytes={path.stat().st_size} sha256={digest}")
        if not a.apply:
            if schema and applied==len(files):
                verify(c,hashes)
                print("BP42 full read-only postflight passed")
            if schema: c.execute("RESET ROLE")
            if a.preflight:
                print(json.dumps({
                    "status":"PREFLIGHT_PASS","target":target,"applied_version":applied,
                    "pending":[path.name for _,path,_ in pending],
                    "artifact_bytes":artifact_bytes,"database_bytes_before":before,
                    "plan_sha256":plan_sha,
                    "approval_reference_required":"APPROVED:"+plan_sha,
                    "owner_ready":owner_ready,"no_database_writes":True,
                },sort_keys=True))
            else:
                print("BP42 read-only verification complete; no writes performed")
            return
        if not owner_ready: raise RuntimeError("BP42 owner role is unavailable")
        if a.allow_production:
            if before!=a.expected_database_bytes: raise RuntimeError("BP42 database size changed since preflight")
            if plan_sha!=a.expected_plan_sha256: raise RuntimeError("BP42 migration plan changed since preflight")
            if a.approval_reference!="APPROVED:"+plan_sha: raise RuntimeError("BP42 approval reference does not match preflight plan")
        if applied==len(files):
            verify(c,hashes); c.execute("RESET ROLE")
            print("BP42 already current; no migration writes required")
            return
        with c.transaction():
            c.execute("SELECT pg_advisory_xact_lock(%s)",(LOCK_KEY,))
            if applied==0:
                c.execute("CREATE SCHEMA sw_auth AUTHORIZATION sw_auth_owner")
                c.execute("SET ROLE sw_auth_owner")
                c.execute(strip_transaction(files[0][0].read_text()),prepare=False)
                c.execute(f"""CREATE TABLE {LEDGER}(
                  version integer PRIMARY KEY,
                  migration_name text NOT NULL UNIQUE,
                  checksum_sha256 text NOT NULL,
                  applied_at timestamptz NOT NULL DEFAULT now()
                )""")
                c.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(1,%s,%s)",(files[0][0].stem[5:],files[0][1]))
                applied=1
            else:
                c.execute("SET ROLE sw_auth_owner")
            for version in range(applied+1,len(files)+1):
                path,digest=files[version-1]
                c.execute(strip_transaction(path.read_text()),prepare=False)
                c.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",(version,path.stem[5:],digest))
            verify(c,hashes)
            c.execute("RESET ROLE")
            after=c.execute("SELECT pg_database_size(current_database())").fetchone()[0]
            growth=after-before
            if growth<0 or growth>a.max_growth_bytes:
                raise RuntimeError(f"BP42 storage growth {growth} exceeds ceiling {a.max_growth_bytes}; transaction rolled back")
        with c.transaction():
            c.execute("SET TRANSACTION READ ONLY")
            c.execute("SET ROLE sw_auth_owner")
            verify(c,hashes)
            c.execute("RESET ROLE")
            after=c.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        print(f"BP42 applied {len(files)} migration(s); bytes={after}; growth={after-before}; approval={a.approval_reference}")

if __name__=="__main__": main()
