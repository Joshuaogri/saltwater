#!/usr/bin/env python3
"""BP07 operations migration runner; read-only by default, owner-scoped."""
from __future__ import annotations
import argparse,hashlib,os,re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
DIR=ROOT/"db"/"domain-migrations"/"bp07-operations"
LEDGER="sw_police.bp07_operations_schema_migration"
OWNER="sw_police_career_owner"
LOCK_KEY=0x4250374F50534D
AUTH_FN="sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)"
GOV_FN="sw_governance.decision_authorises(text,text,text,text,text,bigint)"
SERVICE_FN="sw_police.transition_personnel_service_engagement(uuid,text,text,text,text,text)"

def files():
    fs=sorted(DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in fs]
    if not fs or versions!=list(range(1,len(fs)+1)):
        raise RuntimeError("BP07 operations migrations must be contiguous from 0001")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in fs]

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

def require_member(c):
    row=c.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()
    if not row or not row[0]:
        raise RuntimeError(f"migration principal must be a member of {OWNER}")
    profile=c.execute("SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",(OWNER,)).fetchone()
    if profile is None or any(profile):
        raise RuntimeError(f"{OWNER} must be NOLOGIN, NOINHERIT and non-privileged")
    schema_owner=c.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_police'").fetchone()
    if not schema_owner or schema_owner[0]!="sw_police_owner":
        raise RuntimeError("sw_police schema owner mismatch")

def preflight(c,fs):
    # A preceding BP07 migration runner may return a pooled backend still SET ROLE'd.
    # Restore the connection's database-owner role before inspecting BP30/BP42 schemas.
    c.execute("RESET ROLE")
    db,principal,size=c.execute("SELECT current_database(),current_user,pg_database_size(current_database())").fetchone()
    if not c.execute("SELECT to_regclass('sw_police.career_episode') IS NOT NULL AND to_regclass('sw_police.career_event') IS NOT NULL AND to_regclass('sw_police.career_rank_assignment') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("BP07 career foundation tables are missing")
    for fn in (SERVICE_FN,AUTH_FN,GOV_FN):
        if not c.execute("SELECT to_regprocedure(%s) IS NOT NULL",(fn,)).fetchone()[0]:
            raise RuntimeError(f"required upstream function is missing: {fn}")
    if not c.execute("SELECT has_function_privilege(%s,%s,'EXECUTE')",(OWNER,SERVICE_FN)).fetchone()[0]:
        raise RuntimeError(f"{OWNER} lacks the BP06 service-transition writer grant")
    if not c.execute("SELECT has_table_privilege(%s,'sw_police.personnel_service_current','SELECT')",(OWNER,)).fetchone()[0]:
        raise RuntimeError(f"{OWNER} lacks SELECT on the BP06 current-service projection")

    c.execute("SET ROLE "+OWNER)
    ledger_exists=c.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]
    applied=0
    if ledger_exists:
        rows=c.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
        if [r[0] for r in rows]!=list(range(1,len(rows)+1)):
            raise RuntimeError("BP07 operations ledger version gap")
        for version,name,digest in rows:
            if version>len(fs) or (fs[version-1][0].stem[5:],fs[version-1][1])!=(name,digest):
                raise RuntimeError(f"BP07 operations checksum/identity mismatch at {version:04d}")
        applied=len(rows)
    c.execute("RESET ROLE")
    auth_ready=c.execute(
      "SELECT has_schema_privilege(%s,'sw_auth','USAGE') AND has_function_privilege(%s,%s,'EXECUTE')",
      (OWNER,OWNER,AUTH_FN)
    ).fetchone()[0]
    gov_ready=c.execute(
      "SELECT has_schema_privilege(%s,'sw_governance','USAGE') AND has_function_privilege(%s,%s,'EXECUTE')",
      (OWNER,OWNER,GOV_FN)
    ).fetchone()[0]
    print(f"BP07-OPS target={db} principal={principal} database_bytes={size} ledger={applied}/{len(fs)} pending={len(fs)-applied}")
    print(f"BP07-OPS owner-reader grants: BP42={auth_ready} BP30={gov_ready}; both are required before apply.")
    for i,(p,h) in enumerate(fs,1):
        print(f"BP07-OPS {i:04d} {p.name} bytes={p.stat().st_size} sha256={h}")
    return db,size,applied,auth_ready,gov_ready

def verify(c,fs):
    c.execute("SET ROLE "+OWNER)
    row=c.execute("""
      SELECT to_regprocedure('sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)') IS NOT NULL,
             (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid='sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)'::regprocedure),
             has_function_privilege('sw_game_command','sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)','EXECUTE'),
             has_function_privilege('sw_game_readonly','sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)','EXECUTE'),
             has_function_privilege('public','sw_police.retire_personnel_authorized(uuid,uuid,text,text,text)','EXECUTE'),
             (SELECT count(*) FROM sw_police.bp07_operations_schema_migration),
             (SELECT max(version) FROM sw_police.bp07_operations_schema_migration)
    """).fetchone()
    expected=(True,OWNER,True,False,False,len(fs),len(fs))
    if row!=expected: raise RuntimeError(f"BP07 operations postflight mismatch: observed={row}, expected={expected}")
    rows=c.execute(f"SELECT version,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    for version,digest in enumerate((h for _,h in fs),1):
        if rows[version-1]!=(version,digest): raise RuntimeError(f"BP07 operations ledger checksum mismatch at {version:04d}")
    c.execute("RESET ROLE")

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--expected-database",default="saltwater_test")
    p.add_argument("--apply",action="store_true")
    g=p.add_mutually_exclusive_group()
    g.add_argument("--allow-disposable",action="store_true")
    g.add_argument("--allow-production",action="store_true")
    p.add_argument("--approval-reference",default="")
    p.add_argument("--max-growth-bytes",type=int)
    a=p.parse_args()
    if a.apply:
        if a.allow_disposable==a.allow_production: raise SystemExit("--apply requires exactly one environment flag")
        if not a.approval_reference.strip(): raise SystemExit("--apply requires approval reference")
        if a.allow_production and a.max_growth_bytes is None: raise SystemExit("production apply requires storage growth ceiling")
    elif a.allow_disposable or a.allow_production or a.max_growth_bytes is not None:
        raise SystemExit("environment and growth flags are valid only with --apply")
    if a.max_growth_bytes is not None and a.max_growth_bytes<0: raise SystemExit("growth ceiling cannot be negative")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL is required")
    fs=files()
    with psycopg.connect(dsn,autocommit=True) as c:
        db=c.execute("SELECT current_database()").fetchone()[0]
        if db!=a.expected_database: raise RuntimeError(f"database mismatch: expected {a.expected_database}, got {db}")
        if a.allow_disposable and db!="saltwater_test": raise RuntimeError("disposable mode is restricted to saltwater_test")
        if a.allow_production and db!="neondb": raise RuntimeError("production mode is restricted to neondb")
        if not a.apply:
            c.execute("SET default_transaction_read_only=on")
            require_member(c)
            preflight(c,fs)
            print("BP07 operations read-only preflight complete; no writes performed")
            return
        require_member(c)
        before=c.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        db,size,applied,auth_ready,gov_ready=preflight(c,fs)
        if not auth_ready or not gov_ready:
            raise RuntimeError("BP42 and BP30 owners must grant schema USAGE and reader EXECUTE to sw_police_career_owner before BP07 operations can be applied")
        with c.transaction():
            c.execute("SELECT pg_advisory_xact_lock(%s)",(LOCK_KEY,))
            c.execute("SET ROLE "+OWNER)
            if applied==0 and not c.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
                c.execute(f"""CREATE TABLE {LEDGER}(
                  version integer PRIMARY KEY,
                  migration_name text NOT NULL UNIQUE,
                  checksum_sha256 text NOT NULL,
                  applied_at timestamptz NOT NULL DEFAULT now()
                )""")
            for version in range(applied+1,len(fs)+1):
                path,digest=fs[version-1]
                c.execute(body(path),prepare=False)
                c.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                          (version,path.stem[5:],digest))
            verify(c,fs)
        with c.transaction():
            c.execute("SET TRANSACTION READ ONLY")
            c.execute("SET ROLE "+OWNER)
            verify(c,fs)
            c.execute("RESET ROLE")
            after=c.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        growth=after-before
        if a.allow_production and (growth<0 or growth>a.max_growth_bytes):
            raise RuntimeError(f"BP07 operations storage growth {growth} exceeds ceiling {a.max_growth_bytes}")
        print(f"BP07 operations applied {len(fs)-applied} migration(s); database_bytes={after}; growth_bytes={growth}; approval={a.approval_reference}")

if __name__=="__main__": main()
