#!/usr/bin/env python3
"""BP39 checkpoint/recovery owner migration runner; read-only by default."""
from __future__ import annotations
import argparse, hashlib, json, os, re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp39"
LEDGER="sw_runtime.bp39_schema_migration"
OWNER="sw_runtime_owner"
LOCK_KEY=0x425033395343484D

def migration_files():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in files]
    if not files or versions!=list(range(1,len(files)+1)):
        raise RuntimeError(f"BP39 migrations must be contiguous from 0001; found {versions}")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def body(path):
    source=path.read_text(encoding="utf-8")
    start=re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;",source,re.I)
    end=re.search(r"\bCOMMIT\s*;\s*\Z",source,re.I)
    if not start or not end or end.start()<=start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    inner=source[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;",inner,re.I|re.M):
        raise RuntimeError(f"{path.name}: nested transaction control prohibited")
    return inner

def ensure_dependencies(conn):
    required=("sw_runtime_owner","sw_migration_executor","sw_core_owner",
              "sw_people_owner","sw_property_owner","sw_game_command","sw_game_readonly")
    for role in required:
        if not conn.execute("SELECT to_regrole(%s) IS NOT NULL",(role,)).fetchone()[0]:
            raise RuntimeError(f"required role {role} is absent")
    for role in ("sw_runtime_owner","sw_migration_executor","sw_core_owner",
                 "sw_people_owner","sw_property_owner"):
        if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(role,)).fetchone()[0]:
            raise RuntimeError(f"migration principal cannot assume {role}")
    profile=conn.execute(
      "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
      "FROM pg_roles WHERE rolname=%s",(OWNER,)
    ).fetchone()
    if profile is None or any(profile):
        raise RuntimeError("sw_runtime_owner must be NOLOGIN, NOINHERIT and non-privileged")
    schema=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_runtime'").fetchone()
    if not schema or schema[0]!=OWNER:
        raise RuntimeError("sw_runtime schema owner mismatch")
    for table in ("sw_core.schema_migration","sw_core.simulation_event",
                  "sw_core.canonical_record","sw_core.canonical_record_event",
                  "sw_people.population_counter"):
        if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(table,)).fetchone()[0]:
            raise RuntimeError(f"BP39 dependency missing: {table}")
    for table in ("sw_runtime.state","sw_runtime.event_work","sw_runtime.event_work_attempt",
                  "sw_runtime.active_temporal_configuration","sw_runtime.temporal_configuration"):
        if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(table,)).fetchone()[0]:
            raise RuntimeError(f"BP39 runtime dependency missing: {table}")

def verify(conn,items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
        print(json.dumps({"blueprint":"BP39","applied":0,"pending":[p.name for p,_ in items],"read_only":True}))
        return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)):
        raise RuntimeError("BP39 ledger contains a version gap")
    for v,n,h in rows:
        if v>len(items) or items[v-1][0].stem[5:]!=n or items[v-1][1]!=h:
            raise RuntimeError(f"BP39 migration identity/checksum mismatch at {v:04d}")
    if len(rows)>=1:
        signatures=(
          "sw_runtime.capture_checkpoint_manifest(text,text,text,text,text,text)",
          "sw_runtime.capture_domain_record_manifest(uuid)",
          "sw_runtime.validate_checkpoint_manifest(uuid)",
          "sw_runtime.validate_domain_record_manifest(uuid)",
          "sw_runtime.begin_event_claim_recovery(text,text)",
          "sw_runtime.reconcile_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)",
          "sw_runtime.resolve_quarantined_event_claim(bigint,uuid,text,text,text,text,text,text,text,text,uuid)",
          "sw_runtime.finish_event_claim_recovery(uuid)",
        )
        missing=[s for s in signatures if not conn.execute("SELECT to_regprocedure(%s)",(s,)).fetchone()[0]]
        if missing: raise RuntimeError("BP39 required functions missing: "+", ".join(missing))
        tables=("sw_runtime.checkpoint_manifest","sw_runtime.checkpoint_domain_record_manifest",
                "sw_runtime.event_claim_recovery")
        missing=[t for t in tables if not conn.execute("SELECT to_regclass(%s)",(t,)).fetchone()[0]]
        if missing: raise RuntimeError("BP39 required tables missing: "+", ".join(missing))
    if len(rows)>=2:
        if not conn.execute("SELECT to_regclass(%s)",("sw_core.record_schema_contract",)).fetchone()[0]:
            raise RuntimeError("BP39 registered record-type catalogue is missing")
        if not conn.execute(
            "SELECT has_table_privilege(%s,%s,'SELECT')",(OWNER,"sw_core.record_schema_contract")
        ).fetchone()[0]:
            raise RuntimeError("BP39 runtime owner cannot read registered canonical record types")
    print(json.dumps({"blueprint":"BP39","applied":len(rows),
      "pending":[p.name for p,_ in items if int(p.name[:4])>len(rows)],
      "checksums":"verified","read_only":True}))

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--apply",action="store_true")
    ap.add_argument("--preflight",action="store_true")
    ap.add_argument("--allow-disposable",action="store_true")
    ap.add_argument("--allow-production",action="store_true")
    ap.add_argument("--expected-database",default="saltwater_test")
    ap.add_argument("--approval-reference",default="")
    ap.add_argument("--expected-plan-sha256")
    ap.add_argument("--expected-database-bytes",type=int)
    ap.add_argument("--max-growth-bytes",type=int)
    args=ap.parse_args()
    if args.apply and args.preflight: raise SystemExit("--apply and --preflight are mutually exclusive")
    if args.apply and not args.approval_reference.strip(): raise SystemExit("--apply requires an approval reference")
    if args.apply and (args.allow_disposable==args.allow_production): raise SystemExit("choose exactly one apply target guard")
    if args.allow_production and (args.expected_database!="neondb" or args.max_growth_bytes is None
       or args.expected_plan_sha256 is None or args.expected_database_bytes is None):
        raise SystemExit("production apply requires neondb, exact preflight plan/size, and a growth ceiling")
    if args.allow_disposable and args.expected_database!="saltwater_test":
        raise SystemExit("disposable target must be saltwater_test")
    if not args.apply and (args.allow_disposable or args.allow_production or args.max_growth_bytes is not None
       or args.expected_plan_sha256 or args.expected_database_bytes is not None):
        raise SystemExit("apply guards cannot be used without --apply")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL is required")
    items=migration_files()
    with psycopg.connect(dsn,autocommit=True) as conn:
        db=conn.execute("SELECT current_database()").fetchone()[0]
        if db!=args.expected_database: raise SystemExit(f"connected to {db!r}, expected {args.expected_database!r}")
        ensure_dependencies(conn)
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
            conn.execute("SET ROLE "+OWNER)
            verify(conn,items)
            conn.execute("RESET ROLE")
            if args.preflight:
                if db=="neondb":
                    from neon_target_guard import verify_provider_target
                    target=verify_provider_target(dsn,os.environ.get("NEON_API_KEY",""))
                else:
                    target={"database":db}
                rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall() if conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0] else []
                applied={r[0] for r in rows}
                pending=[(i,p,d) for i,(p,d) in enumerate(items,1) if i not in applied]
                plan={"target":target,"migrations":[{"version":i,"name":p.stem[5:],"sha256":d,"bytes":p.stat().st_size} for i,p,d in pending]}
                plan_sha=hashlib.sha256(json.dumps(plan,sort_keys=True,separators=(",",":")).encode()).hexdigest()
                db_bytes=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                print(json.dumps({"status":"PREFLIGHT_PASS","target":target,
                  "pending":[p.name for _,p,_ in pending],
                  "migrations":[{"version":i,"name":p.name,"sha256":d,"bytes":p.stat().st_size} for i,p,d in pending],
                  "artifact_bytes":sum(p.stat().st_size for _,p,_ in pending),
                  "database_bytes_before":db_bytes,"plan_sha256":plan_sha,
                  "approval_reference_required":"APPROVED:"+plan_sha,"no_database_writes":True},sort_keys=True))
            return
        if args.allow_disposable and db not in ("saltwater_test","postgres"):
            raise SystemExit("refusing non-disposable BP39 target")
        if args.allow_production:
            from neon_target_guard import verify_provider_target
            target=verify_provider_target(dsn,os.environ.get("NEON_API_KEY",""))
            if target.get("database")!="neondb": raise SystemExit("provider-attested target is not neondb")
        else:
            target={"database":db}
        before=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        conn.execute("SELECT pg_advisory_lock(%s)",(LOCK_KEY,))
        try:
            with conn.transaction():
                conn.execute("SET LOCAL ROLE "+OWNER)
                if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
                    conn.execute(f"""CREATE TABLE {LEDGER}(
                      version integer PRIMARY KEY CHECK(version>0),
                      migration_name text NOT NULL UNIQUE,
                      checksum_sha256 char(64) NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                      applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
                    )""")
                rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
                if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP39 ledger version gap")
                for v,n,h in rows:
                    if v>len(items) or items[v-1][0].stem[5:]!=n or items[v-1][1]!=h:
                        raise RuntimeError(f"BP39 checksum mismatch at {v:04d}")
                applied={r[0] for r in rows}
                pending=[(i,p,d) for i,(p,d) in enumerate(items,1) if i not in applied]
                plan={"target":target,"migrations":[{"version":i,"name":p.stem[5:],"sha256":d,"bytes":p.stat().st_size} for i,p,d in pending]}
                plan_sha=hashlib.sha256(json.dumps(plan,sort_keys=True,separators=(",",":")).encode()).hexdigest()
                if args.allow_production:
                    if plan_sha!=args.expected_plan_sha256: raise RuntimeError("BP39 production plan changed; rerun read-only preflight")
                    if before!=args.expected_database_bytes: raise RuntimeError("BP39 database size changed since preflight")
                    if args.approval_reference!="APPROVED:"+plan_sha: raise RuntimeError("BP39 approval reference does not match plan")
                for version,path,digest in pending:
                    conn.execute("RESET ROLE")
                    conn.execute(body(path),prepare=False)
                    conn.execute("SET LOCAL ROLE "+OWNER)
                    conn.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                      (version,path.stem[5:],digest))
                verify(conn,items)
                after=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth=max(0,after-before)
                if args.max_growth_bytes is not None and growth>args.max_growth_bytes:
                    raise RuntimeError(f"BP39 growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
            print(json.dumps({"blueprint":"BP39","result":"APPLIED","database_bytes_before":before,
              "database_bytes_after":after,"growth_bytes":growth,"approval_reference":args.approval_reference}))
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,))
            conn.execute("RESET ROLE")

if __name__=="__main__": main()
