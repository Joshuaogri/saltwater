#!/usr/bin/env python3
"""BP30 owner migration runner: read-only by default, guarded apply only."""
from __future__ import annotations
import argparse, hashlib, os, re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp30"
LEDGER="sw_governance.bp30_schema_migration"
OWNER="sw_governance_owner"
LOCK_KEY=0x425033305343484D

def migration_files():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in files]
    if not files or versions!=list(range(1,len(files)+1)):
        raise RuntimeError("BP30 migrations must be contiguous from 0001")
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
        print(f"BP30 ledger absent; {len(items)} migration(s) pending; read-only")
        return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)):
        raise RuntimeError("BP30 ledger contains a version gap")
    for version,name,digest in rows:
        if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
            raise RuntimeError(f"BP30 checksum/identity mismatch at {version:04d}")
    print(f"BP30 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")
    if len(rows)>=3:
        fn="sw_governance.decision_authorises(text,text,text,text,text,bigint)"
        acl=conn.execute("""
          SELECT has_schema_privilege('sw_police_career_owner','sw_governance','USAGE'),
                 has_function_privilege('sw_police_career_owner',%s,'EXECUTE'),
                 has_table_privilege('sw_police_career_owner','sw_governance.authority_grant','SELECT'),
                 has_table_privilege('sw_police_career_owner','sw_governance.governance_decision','SELECT'),
                 has_table_privilege('sw_police_career_owner','sw_governance.authority_grant_event','SELECT')
        """,(fn,)).fetchone()
        if acl!=(True,True,False,False,False):
            raise RuntimeError(f"BP30 career-owner reader ACL mismatch: {acl}")
    if len(rows)>=7:
        fn="sw_governance.bp30_authorised_decision_refs(text,text,text,text,bigint)"
        acl=conn.execute("""
          SELECT has_schema_privilege('sw_game_command','sw_governance','USAGE'),
                 has_function_privilege('sw_game_command',%s,'EXECUTE'),
                 has_function_privilege('sw_game_readonly',%s,'EXECUTE'),
                 p.prosecdef,
                 pg_get_userbyid(p.proowner)
          FROM pg_proc p
          WHERE p.oid=%s::regprocedure
        """,(fn,fn,fn)).fetchone()
        if acl!=(True,True,False,True,OWNER):
            raise RuntimeError(f"BP30 scoped decision-reference reader ACL mismatch: {acl}")

def ensure_owner_and_schema(conn):
    exists=conn.execute("SELECT to_regrole(%s) IS NOT NULL",(OWNER,)).fetchone()[0]
    if not exists:
        can_create=conn.execute("SELECT rolcreaterole FROM pg_roles WHERE rolname=current_user").fetchone()[0]
        if not can_create:
            raise RuntimeError("migration principal cannot create BP30 owner role")
        conn.execute(f"CREATE ROLE {OWNER} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS")
    member=conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]
    if not member:
        can_grant=conn.execute("SELECT rolcreaterole FROM pg_roles WHERE rolname=current_user").fetchone()[0]
        if not can_grant:
            raise RuntimeError("migration principal is not a member of BP30 owner and cannot grant membership")
        conn.execute(f"GRANT {OWNER} TO CURRENT_USER")
    profile=conn.execute("SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",(OWNER,)).fetchone()
    if profile is None or any(profile):
        raise RuntimeError("BP30 owner role must be NOLOGIN, NOINHERIT and non-privileged")
    schema=conn.execute("SELECT nspowner FROM pg_namespace WHERE nspname='sw_governance'").fetchone()
    if schema is None:
        conn.execute(f"CREATE SCHEMA sw_governance AUTHORIZATION {OWNER}")
    else:
        owner=conn.execute("SELECT pg_get_userbyid(%s)",(schema[0],)).fetchone()[0]
        if owner!=OWNER:
            raise RuntimeError(f"sw_governance schema owner mismatch: {owner}")
    conn.execute(f"SET ROLE {OWNER}")
    conn.execute("GRANT USAGE ON SCHEMA sw_governance TO sw_game_command")
    conn.execute("RESET ROLE")

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--apply",action="store_true")
    ap.add_argument("--allow-disposable",action="store_true")
    ap.add_argument("--allow-production",action="store_true")
    ap.add_argument("--expected-database",default="saltwater_test")
    ap.add_argument("--approval-reference",default="")
    ap.add_argument("--max-growth-bytes",type=int)
    ap.add_argument("--through-version",type=int,help="apply only the contiguous BP30 migration prefix through this version")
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
            can_assume=conn.execute(
                "SELECT to_regrole(%s) IS NOT NULL AND pg_has_role(current_user,%s,'MEMBER')",
                (OWNER,OWNER)
            ).fetchone()[0]
            if can_assume:
                conn.execute("SET ROLE "+OWNER)
            verify(conn,items)
            if can_assume:
                conn.execute("RESET ROLE")
            return
        if args.allow_disposable and db not in ("postgres","saltwater_test","neondb_disposable"):
            raise SystemExit(f"refusing disposable apply to {db!r}")
        if args.allow_production and db!="neondb":
            raise SystemExit("production target must be exactly neondb")
        before=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        ensure_owner_and_schema(conn)
        conn.execute("SET ROLE "+OWNER)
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
                    raise RuntimeError("BP30 ledger contains a version gap")
                for version,name,digest in rows:
                    if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
                        raise RuntimeError(f"BP30 checksum mismatch at {version:04d}")
                applied={r[0] for r in rows}
                for version,(path,digest) in enumerate(apply_items,1):
                    if version in applied:
                        continue
                    conn.execute(body(path),prepare=False)
                    conn.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                                 (version,path.stem[5:],digest))
                verify(conn,items)
                after=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth=max(0,after-before)
                if args.max_growth_bytes is not None and growth>args.max_growth_bytes:
                    raise RuntimeError(f"BP30 growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
            print(f"BP30 database bytes before={before} after={after} growth={growth}; approval={args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,))
            conn.execute("RESET ROLE")

if __name__=="__main__":
    main()
