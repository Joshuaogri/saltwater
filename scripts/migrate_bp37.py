#!/usr/bin/env python3
"""BP37 temporal configuration migration runner; BP37/BP30/core owners stay separate."""
from __future__ import annotations
import argparse, hashlib, os, re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp37"
LEDGER="sw_runtime.bp37_schema_migration"
OWNER="sw_runtime_owner"
CORE_OWNER="sw_core_owner"
LOCK_KEY=0x425033375343484D

def migration_files():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in files]
    if not files or versions!=list(range(1,len(files)+1)):
        raise RuntimeError("BP37 migrations must be contiguous from 0001")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def body(path):
    sql=path.read_text(encoding="utf-8")
    start=re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;",sql,re.I)
    end=re.search(r"\bCOMMIT\s*;\s*\Z",sql,re.I)
    if not start or not end or end.start()<=start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    inner=sql[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;",inner,re.I|re.M):
        raise RuntimeError(f"{path.name}: nested transaction control prohibited")
    return inner

def verify(conn,items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
        print(f"BP37 ledger absent; {len(items)} migration(s) pending; read-only")
        return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)):
        raise RuntimeError("BP37 ledger version gap")
    for v,n,h in rows:
        if v>len(items) or items[v-1][0].stem[5:]!=n or items[v-1][1]!=h:
            raise RuntimeError(f"BP37 checksum/identity mismatch at {v:04d}")
    print(f"BP37 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")

def ensure_dependencies(conn):
    for role in (OWNER,CORE_OWNER,"sw_game_command","sw_game_readonly"):
        if not conn.execute("SELECT to_regrole(%s) IS NOT NULL",(role,)).fetchone()[0]:
            raise RuntimeError(f"required role {role} is absent")
    for role in (OWNER,CORE_OWNER):
        if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(role,)).fetchone()[0]:
            raise RuntimeError(f"migration principal is not a member of {role}")
    profile=conn.execute("SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",(OWNER,)).fetchone()
    if profile is None or any(profile):
        raise RuntimeError("sw_runtime_owner must be NOLOGIN, NOINHERIT and non-privileged")
    schema=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_runtime'").fetchone()
    if not schema or schema[0]!=OWNER:
        raise RuntimeError("sw_runtime schema owner mismatch")
    if not conn.execute("SELECT to_regprocedure('public.digest(bytea,text)') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("pgcrypto digest(bytea,text) is required")
    if not conn.execute("SELECT to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("BP30 authority reader is missing")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]:
        raise RuntimeError("migration principal cannot assume sw_runtime_owner")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(CORE_OWNER,)).fetchone()[0]:
        raise RuntimeError("migration principal cannot assume sw_core_owner")
    if not conn.execute("SELECT has_schema_privilege(%s,'sw_governance','USAGE') AND has_function_privilege(%s,'sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE')",(OWNER,OWNER)).fetchone()[0]:
        raise RuntimeError("BP30 has not granted the runtime-only authority reader interface")
    core_owner=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_core'").fetchone()
    if not core_owner or core_owner[0]!=CORE_OWNER:
        raise RuntimeError("sw_core schema owner mismatch")
    if not conn.execute("SELECT to_regclass('sw_core.event_type') IS NOT NULL AND to_regclass('sw_core.simulation_event') IS NOT NULL AND pg_get_serial_sequence('sw_core.simulation_event','event_id') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("BP37 core event interface or identity sequence is missing")

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--apply",action="store_true")
    ap.add_argument("--allow-disposable",action="store_true")
    ap.add_argument("--allow-production",action="store_true")
    ap.add_argument("--expected-database",default="saltwater_test")
    ap.add_argument("--approval-reference",default="")
    ap.add_argument("--max-growth-bytes",type=int)
    ap.add_argument("--through-version",type=int,help="apply only the contiguous BP37 migration prefix through this version")
    args=ap.parse_args()
    if args.apply and not args.approval_reference.strip():
        raise SystemExit("--apply requires an approval reference")
    if args.apply and (args.allow_disposable==args.allow_production):
        raise SystemExit("choose exactly one of --allow-disposable or --allow-production")
    if args.allow_production and args.expected_database!="neondb":
        raise SystemExit("production target must be exactly neondb")
    if args.allow_production and args.max_growth_bytes is None:
        raise SystemExit("production apply requires a storage growth ceiling")
    if not args.apply and (args.allow_disposable or args.allow_production or args.max_growth_bytes is not None):
        raise SystemExit("apply guards cannot be used without --apply")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    items=migration_files()
    through=args.through_version or len(items)
    if not 1<=through<=len(items):
        raise SystemExit(f"--through-version must be between 1 and {len(items)}")
    if args.through_version is not None and not args.apply:
        raise SystemExit("--through-version requires --apply")
    apply_items=items[:through]
    with psycopg.connect(dsn,autocommit=True) as conn:
        db=conn.execute("SELECT current_database()").fetchone()[0]
        if db!=args.expected_database:
            raise SystemExit(f"connected to {db!r}, expected {args.expected_database!r}")
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
            ensure_dependencies(conn)
            conn.execute("SET ROLE "+OWNER)
            verify(conn,items)
            conn.execute("RESET ROLE")
            return
        if args.allow_disposable and db not in ("postgres","saltwater_test","neondb_disposable"):
            raise SystemExit(f"refusing disposable apply to {db!r}")
        if args.allow_production and db!="neondb":
            raise SystemExit("production target must be exactly neondb")
        ensure_dependencies(conn)
        before=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        conn.execute("SET ROLE "+OWNER)
        conn.execute("GRANT USAGE ON SCHEMA sw_runtime TO sw_game_command,sw_game_readonly")
        conn.execute("SELECT pg_advisory_lock(%s)",(LOCK_KEY,))
        try:
            with conn.transaction():
                if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
                    conn.execute(f"""CREATE TABLE {LEDGER}(
                      version integer PRIMARY KEY,
                      migration_name text NOT NULL UNIQUE,
                      checksum_sha256 text NOT NULL,
                      applied_at timestamptz NOT NULL DEFAULT now()
                    )""")
                rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
                if [r[0] for r in rows]!=list(range(1,len(rows)+1)):
                    raise RuntimeError("BP37 ledger version gap")
                for v,n,h in rows:
                    if v>len(items) or items[v-1][0].stem[5:]!=n or items[v-1][1]!=h:
                        raise RuntimeError(f"BP37 checksum mismatch at {v:04d}")
                applied={r[0] for r in rows}
                for version,(path,digest) in enumerate(apply_items,1):
                    if version in applied: continue
                    conn.execute(body(path),prepare=False)
                    conn.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                                 (version,path.stem[5:],digest))
                verify(conn,items)
                after=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth=max(0,after-before)
                if args.max_growth_bytes is not None and growth>args.max_growth_bytes:
                    raise RuntimeError(f"BP37 growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
            print(f"BP37 database bytes before={before} after={after} growth={growth}; approval={args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,))
            conn.execute("RESET ROLE")

if __name__=="__main__":
    main()
