#!/usr/bin/env python3
"""BP35 core-event owner migration runner, read-only by default."""
from __future__ import annotations
import argparse, hashlib, os, re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp35"
LEDGER="sw_core.bp35_schema_migration"
OWNER="sw_core_owner"
LOCK_KEY=0x425033355343484D

def migration_files():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in files]
    if not files or versions!=list(range(1,len(files)+1)):
        raise RuntimeError(f"BP35 migrations must be contiguous from 0001; found {versions}")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def body(path):
    source=path.read_text(encoding="utf-8")
    start=re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;",source,re.I)
    end=re.search(r"\bCOMMIT\s*;\s*\Z",source,re.I)
    if not start or not end or end.start()<=start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    payload=source[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;",payload,re.I|re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return payload

def ensure_owner(conn):
    role=conn.execute(
      "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",
      (OWNER,)
    ).fetchone()
    if role is None or any(role):
        raise RuntimeError("sw_core_owner must exist as a NOLOGIN, NOINHERIT, non-privileged role")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]:
        raise RuntimeError("migration principal must be a member of sw_core_owner")
    schema=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_core'").fetchone()
    if schema is None or schema[0]!=OWNER:
        raise RuntimeError("sw_core schema must already be owned by sw_core_owner")
    runtime=conn.execute(
        "SELECT pg_get_userbyid(n.nspowner),pg_has_role(current_user,'sw_runtime_owner','MEMBER') "
        "FROM pg_namespace n WHERE n.nspname='sw_runtime'"
    ).fetchone()
    if runtime is None or runtime[0]!="sw_runtime_owner" or not runtime[1]:
        raise RuntimeError("migration principal must be able to SET ROLE sw_runtime_owner for BP35-01")

def verify(conn,items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
        print(f"BP35 ledger absent; {len(items)} migration(s) pending; read_only=true"); return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)):
        raise RuntimeError("BP35 migration ledger has a version gap")
    for version,name,digest in rows:
        if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
            raise RuntimeError(f"BP35 migration checksum mismatch at {version:04d}")
    if len(rows)>=4:
        with conn.transaction():
            conn.execute("SET LOCAL ROLE sw_runtime_owner")
            required=("sw_runtime.event_work","sw_runtime.event_work_prerequisite","sw_runtime.event_work_attempt")
            missing=[name for name in required if not conn.execute("SELECT to_regclass(%s)",(name,)).fetchone()[0]]
            if missing: raise RuntimeError("BP35 event-work relations missing: "+", ".join(missing))
            if not conn.execute("SELECT has_schema_privilege('sw_runtime_owner','sw_core','USAGE') AND has_table_privilege('sw_runtime_owner','sw_core.simulation_event','REFERENCES')").fetchone()[0]:
                raise RuntimeError("BP35 runtime owner lacks event-log provider privileges")
            for signature in (
                "sw_runtime.submit_event_work(text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer)",
                "sw_runtime.add_event_prerequisite(bigint,bigint)",
                "sw_runtime.claim_due_event_work()",
                "sw_runtime.finish_event_work(bigint,uuid,boolean,text,text,bigint,boolean)",
            ):
                if not conn.execute("SELECT to_regprocedure(%s)",(signature,)).fetchone()[0]:
                    raise RuntimeError("BP35 event-work function missing: "+signature)
    if len(rows)>=7:
        if not conn.execute(
            "SELECT EXISTS(SELECT 1 FROM information_schema.columns "
            "WHERE table_schema='sw_core' AND table_name='simulation_event' "
            "AND column_name='subject_ref' AND data_type='text')"
        ).fetchone()[0]:
            raise RuntimeError("BP35 canonical text subject_ref column is missing")
    if len(rows)>=8 and not conn.execute("SELECT EXISTS(SELECT 1 FROM sw_core.event_type WHERE event_code='UNIT_DEPLOYMENT_RESOURCE_ASSIGNED')").fetchone()[0]:
        raise RuntimeError("BP35 deployment-resource event type is missing")
    print(f"BP35 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--apply",action="store_true")
    ap.add_argument("--allow-disposable",action="store_true")
    ap.add_argument("--allow-production",action="store_true")
    ap.add_argument("--expected-database",default="saltwater_test")
    ap.add_argument("--approval-reference",default="")
    ap.add_argument("--max-growth-bytes",type=int)
    args=ap.parse_args()
    if args.apply and not args.approval_reference.strip(): raise SystemExit("--apply requires an approval reference")
    if args.apply and (args.allow_disposable==args.allow_production): raise SystemExit("choose exactly one apply target guard")
    if args.allow_production and (args.expected_database!="neondb" or args.max_growth_bytes is None):
        raise SystemExit("production requires exact neondb target and storage-growth ceiling")
    if not args.apply and (args.allow_disposable or args.allow_production or args.max_growth_bytes is not None):
        raise SystemExit("apply guards require --apply")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL is required")
    items=migration_files()
    with psycopg.connect(dsn,autocommit=True) as conn:
        database=conn.execute("SELECT current_database()").fetchone()[0]
        if database!=args.expected_database: raise SystemExit(f"connected to {database!r}, expected {args.expected_database!r}")
        ensure_owner(conn)
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
            conn.execute("SET ROLE "+OWNER)
            verify(conn,items)
            conn.execute("RESET ROLE")
            return
        if args.allow_disposable and database not in ("saltwater_test","saltwater_bp35_test","postgres"):
            raise SystemExit(f"refusing disposable apply to {database!r}")
        before=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        conn.execute("SET ROLE "+OWNER)
        conn.execute("SELECT pg_advisory_lock(%s)",(LOCK_KEY,))
        try:
            with conn.transaction():
                if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
                    conn.execute(f"""CREATE TABLE {LEDGER}(
                      version integer PRIMARY KEY CHECK(version>0),
                      migration_name text NOT NULL UNIQUE,
                      checksum_sha256 char(64) NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                      applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
                    )""")
                rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
                if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP35 migration ledger has a version gap")
                for version,name,digest in rows:
                    if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
                        raise RuntimeError(f"BP35 migration checksum mismatch at {version:04d}")
                applied={r[0] for r in rows}
                for version,(path,digest) in enumerate(items,1):
                    if version in applied: continue
                    if path.name == "0004_bp35_durable_event_work.sql":
                        # BP35's runtime queue has an FK into the BP35-owned
                        # append-only event log. Grant its runtime owner only
                        # the provider privileges needed to create that FK.
                        conn.execute("GRANT USAGE ON SCHEMA sw_core TO sw_runtime_owner")
                        conn.execute("GRANT SELECT, REFERENCES ON TABLE sw_core.simulation_event TO sw_runtime_owner")
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_runtime_owner")
                        conn.execute(body(path),prepare=False)
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE "+OWNER)
                    elif path.name == "0006_bp35_submit_event_work_definer_access.sql":
                        # The SECURITY DEFINER intake function is owned by the
                        # queue owner; callers receive execute-only access.
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_runtime_owner")
                        conn.execute(body(path),prepare=False)
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE "+OWNER)
                    else:
                        conn.execute(body(path),prepare=False)
                    conn.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                                 (version,path.stem[5:],digest))
                verify(conn,items)
                after=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth=max(0,after-before)
                if args.max_growth_bytes is not None and growth>args.max_growth_bytes:
                    raise RuntimeError(f"BP35 growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
            print(f"BP35 database bytes before={before} after={after} growth={growth}; approval={args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,))
            conn.execute("RESET ROLE")

if __name__=="__main__": main()
