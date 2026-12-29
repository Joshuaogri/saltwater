#!/usr/bin/env python3
"""BP44 persistent change-control migration runner; read-only by default."""
from __future__ import annotations
import argparse, hashlib, os, re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp44"
OWNER="sw_change_control_owner"
LEDGER="sw_change_control.bp44_schema_migration"
LOCK_KEY=0x425034345343484D

def migrations():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in files]
    if not files or versions!=list(range(1,len(files)+1)):
        raise RuntimeError("BP44 migrations must be contiguous from 0001")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def body(path):
    sql=path.read_text(encoding="utf-8")
    start=re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;",sql,re.I)
    end=re.search(r"\bCOMMIT\s*;\s*\Z",sql,re.I)
    if not start or not end or end.start()<=start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    inner=sql[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;",inner,re.I|re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return inner

def verify(conn,items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
        print(f"BP44 ledger absent; {len(items)} migration(s) pending; read-only")
        return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)):
        raise RuntimeError("BP44 ledger contains a version gap")
    for version,name,digest in rows:
        if version>len(items) or (items[version-1][0].stem[5:],items[version-1][1])!=(name,digest):
            raise RuntimeError(f"BP44 checksum/identity mismatch at {version:04d}")
    if len(rows)==len(items):
        expected=("decision_record","change_request","change_impact_assessment","change_approval",
          "change_event","configuration_schema","configuration_snapshot","configuration_snapshot_value",
          "artifact_registry","release_record")
        present=conn.execute("""SELECT count(*) FROM information_schema.tables
          WHERE table_schema='sw_change_control' AND table_type='BASE TABLE' AND table_name=ANY(%s)""",
          (list(expected),)).fetchone()[0]
        if present!=len(expected): raise RuntimeError(f"BP44 table verification failed: {present}/{len(expected)}")
        owner=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_change_control'").fetchone()[0]
        if owner!=OWNER: raise RuntimeError(f"BP44 schema owner mismatch: {owner}")
        runtime_role=conn.execute("SELECT to_regrole('sw_change_control_runtime') IS NOT NULL").fetchone()[0]
        if not runtime_role: raise RuntimeError("BP44 runtime role is missing")
        access=conn.execute("SELECT has_schema_privilege('sw_change_control_runtime','sw_change_control','USAGE'), has_table_privilege('sw_change_control_runtime','sw_change_control.change_request','SELECT'), has_table_privilege('sw_change_control_runtime','sw_change_control.change_request','INSERT'), has_table_privilege('sw_change_control_runtime','sw_change_control.change_request','UPDATE')").fetchone()
        if access!=(True,True,True,False): raise RuntimeError(f"BP44 runtime role verification failed: {access}")
        if conn.execute("SELECT to_regrole('saltwater_player_api') IS NOT NULL").fetchone()[0]:
            if not conn.execute("SELECT pg_has_role('saltwater_player_api','sw_change_control_runtime','USAGE')").fetchone()[0]:
                raise RuntimeError("player API role does not inherit BP44 runtime access")

        triggers=conn.execute("""SELECT count(*) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
          JOIN pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname='sw_change_control' AND NOT t.tgisinternal AND t.tgname LIKE '%_no_update_delete'""").fetchone()[0]
        if triggers!=len(expected)+1: raise RuntimeError(f"BP44 append-only trigger verification failed: {triggers}/{len(expected)+1}")
    print(f"BP44 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")

def ensure_owner_and_schema(conn):
    if not conn.execute("SELECT to_regrole(%s) IS NOT NULL",(OWNER,)).fetchone()[0]:
        can_create=conn.execute("SELECT rolcreaterole FROM pg_roles WHERE rolname=current_user").fetchone()[0]
        if not can_create: raise RuntimeError("migration principal cannot create BP44 owner role")
        conn.execute(f"CREATE ROLE {OWNER} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]:
        can_grant=conn.execute("SELECT rolcreaterole FROM pg_roles WHERE rolname=current_user").fetchone()[0]
        if not can_grant: raise RuntimeError("migration principal is not a member of BP44 owner and cannot grant membership")
        conn.execute(f"GRANT {OWNER} TO CURRENT_USER")
    profile=conn.execute("SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",(OWNER,)).fetchone()
    if profile is None or any(profile): raise RuntimeError("BP44 owner role must be NOLOGIN, NOINHERIT and non-privileged")
    if not conn.execute("SELECT to_regrole('sw_change_control_runtime') IS NOT NULL").fetchone()[0]:
        can_create=conn.execute("SELECT rolcreaterole FROM pg_roles WHERE rolname=current_user").fetchone()[0]
        if not can_create: raise RuntimeError("migration principal cannot create BP44 runtime role")
        conn.execute("CREATE ROLE sw_change_control_runtime NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS")
    runtime_profile=conn.execute("SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname='sw_change_control_runtime'").fetchone()
    if runtime_profile is None or any(runtime_profile): raise RuntimeError("BP44 runtime role must be NOLOGIN, NOINHERIT and non-privileged")
    if conn.execute("SELECT to_regrole('saltwater_player_api') IS NOT NULL").fetchone()[0]:
        conn.execute("GRANT sw_change_control_runtime TO saltwater_player_api")
    schema=conn.execute("SELECT nspowner FROM pg_namespace WHERE nspname='sw_change_control'").fetchone()
    if schema is None:
        conn.execute(f"CREATE SCHEMA sw_change_control AUTHORIZATION {OWNER}")
    elif conn.execute("SELECT pg_get_userbyid(%s)",(schema[0],)).fetchone()[0]!=OWNER:
        raise RuntimeError("sw_change_control schema owner mismatch")

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--apply",action="store_true")
    ap.add_argument("--allow-disposable",action="store_true")
    ap.add_argument("--allow-production",action="store_true")
    ap.add_argument("--expected-database",default="saltwater_test")
    ap.add_argument("--approval-reference",default="")
    ap.add_argument("--max-growth-bytes",type=int)
    args=ap.parse_args()
    if args.apply and args.allow_disposable==args.allow_production:
        raise SystemExit("apply requires exactly one of --allow-disposable or --allow-production")
    if args.apply and not args.approval_reference.strip(): raise SystemExit("apply requires --approval-reference")
    if args.allow_production and (args.expected_database!="neondb" or args.max_growth_bytes is None):
        raise SystemExit("production apply requires neondb and an explicit storage growth ceiling")
    if not args.apply and (args.allow_disposable or args.allow_production or args.max_growth_bytes is not None):
        raise SystemExit("apply-only guards cannot be used without --apply")
    if args.max_growth_bytes is not None and args.max_growth_bytes<0: raise SystemExit("storage growth ceiling cannot be negative")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL is required")
    items=migrations()
    with psycopg.connect(dsn,autocommit=True) as conn:
        db=conn.execute("SELECT current_database()").fetchone()[0]
        if db!=args.expected_database: raise SystemExit(f"connected to {db!r}, expected {args.expected_database!r}")
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
            if conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]: conn.execute("SET ROLE "+OWNER)
            verify(conn,items)
            return
        if args.allow_disposable and db not in ("postgres","saltwater_test","neondb_disposable"):
            raise SystemExit(f"refusing disposable apply to {db!r}")
        if args.allow_production and db!="neondb": raise SystemExit("production target must be exactly neondb")
        before=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        ensure_owner_and_schema(conn)
        conn.execute("SET ROLE "+OWNER)
        conn.execute("SELECT pg_advisory_lock(%s)",(LOCK_KEY,))
        try:
            with conn.transaction():
                if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
                    conn.execute(f"""CREATE TABLE {LEDGER}(
                      version integer PRIMARY KEY CHECK(version>0),
                      migration_name text NOT NULL UNIQUE,
                      checksum_sha256 text NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                      applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
                    )""")
                    conn.execute(f"""CREATE FUNCTION sw_change_control.reject_ledger_mutation()
                      RETURNS trigger LANGUAGE plpgsql AS $bp44ledger$
                      BEGIN RAISE EXCEPTION 'BP44 migration ledger is append-only' USING ERRCODE='55000'; END
                      $bp44ledger$""")
                    conn.execute(f"CREATE TRIGGER bp44_schema_migration_no_update_delete BEFORE UPDATE OR DELETE ON {LEDGER} FOR EACH ROW EXECUTE FUNCTION sw_change_control.reject_ledger_mutation()")
                    conn.execute(f"CREATE TRIGGER bp44_schema_migration_no_truncate BEFORE TRUNCATE ON {LEDGER} FOR EACH STATEMENT EXECUTE FUNCTION sw_change_control.reject_ledger_mutation()")
                rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
                if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP44 ledger contains a version gap")
                for version,name,digest in rows:
                    if version>len(items) or (items[version-1][0].stem[5:],items[version-1][1])!=(name,digest):
                        raise RuntimeError(f"BP44 checksum mismatch at {version:04d}")
                for version,(path,digest) in enumerate(items,1):
                    if version>len(rows):
                        conn.execute(body(path),prepare=False)
                        conn.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                                     (version,path.stem[5:],digest))
                verify(conn,items)
                after=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth=max(0,after-before)
                if args.max_growth_bytes is not None and growth>args.max_growth_bytes:
                    raise RuntimeError(f"BP44 database growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
            print(f"BP44 database bytes before={before} after={after} growth={growth}; approval={args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,))
            conn.execute("RESET ROLE")

if __name__=="__main__":
    main()
