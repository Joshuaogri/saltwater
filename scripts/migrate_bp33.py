#!/usr/bin/env python3
"""BP33 HR owner migration runner: checksum-verified and read-only by default."""
from __future__ import annotations
import argparse, hashlib, os, re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp33"
LEDGER="sw_hr.bp33_schema_migration"
OWNER="sw_hr_owner"
LOCK_KEY=0x425033335343484D

def migration_files():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions=[int(p.name[:4]) for p in files]
    if not files or versions!=list(range(1,len(files)+1)):
        raise RuntimeError(f"BP33 migrations must be contiguous from 0001; found {versions}")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def body(path):
    source=path.read_text(encoding="utf-8")
    start=re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;",source,re.I)
    end=re.search(r"\bCOMMIT\s*;\s*\Z",source,re.I)
    if start and end and end.start()>start.end():
        payload=source[start.end():end.start()]
    elif not start and not end:
        # The BP33 domain runner owns the transaction boundary for new migrations.
        payload=source
    else:
        raise RuntimeError(f"{path.name}: incomplete or malformed outer transaction wrapper")
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;",payload,re.I|re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return payload

def ensure_owner(conn,create_schema):
    role=conn.execute(
      "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",
      (OWNER,)
    ).fetchone()
    if role is None or any(role):
        raise RuntimeError("sw_hr_owner must be pre-provisioned as NOLOGIN, NOINHERIT and non-privileged")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]:
        raise RuntimeError("migration principal must be a member of sw_hr_owner")
    schema=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_hr'").fetchone()
    if schema is None:
        if not create_schema: return False
        conn.execute("CREATE SCHEMA sw_hr AUTHORIZATION sw_hr_owner")
    elif schema[0]!=OWNER:
        raise RuntimeError(f"sw_hr schema owner mismatch: {schema[0]}")
    return True

def prerequisites(conn,through):
    checks={
      "BP03 person":conn.execute("SELECT to_regclass('sw_people.person') IS NOT NULL").fetchone()[0],
      "BP04 business":conn.execute("SELECT to_regclass('sw_property.business') IS NOT NULL").fetchone()[0],
      "BP04 organisation":conn.execute("SELECT to_regclass('sw_property.organisation') IS NOT NULL").fetchone()[0],
      "BP04 establishment":conn.execute("SELECT to_regclass('sw_property.establishment') IS NOT NULL").fetchone()[0],
      "BP35 event type":conn.execute("SELECT to_regclass('sw_core.event_type') IS NOT NULL").fetchone()[0],
      "BP35 event log":conn.execute("SELECT to_regclass('sw_core.simulation_event') IS NOT NULL").fetchone()[0],
      "BP37 runtime state":conn.execute("SELECT to_regclass('sw_runtime.state') IS NOT NULL").fetchone()[0],
      "BP33 owner can read BP03 people":conn.execute("SELECT has_table_privilege(%s,'sw_people.person','SELECT')",(OWNER,)).fetchone()[0],
      "BP33 owner can reference BP03 people":conn.execute("SELECT has_table_privilege(%s,'sw_people.person','REFERENCES')",(OWNER,)).fetchone()[0],
      "BP33 owner can read BP04 organisation":conn.execute("SELECT has_table_privilege(%s,'sw_property.organisation','SELECT')",(OWNER,)).fetchone()[0],
      "BP33 owner can read BP04 establishment":conn.execute("SELECT has_table_privilege(%s,'sw_property.establishment','SELECT')",(OWNER,)).fetchone()[0],
      "BP33 owner can reference BP04 employer relations":all(conn.execute("SELECT has_table_privilege(%s,%s,'REFERENCES')",(OWNER,t)).fetchone()[0] for t in ("sw_property.business","sw_property.organisation","sw_property.establishment")),
      "BP33 owner can append/read core event types":conn.execute("SELECT has_table_privilege(%s,'sw_core.event_type','SELECT,INSERT')",(OWNER,)).fetchone()[0],
      "BP33 owner can append/reference core events":conn.execute("SELECT has_table_privilege(%s,'sw_core.simulation_event','SELECT,INSERT,REFERENCES')",(OWNER,)).fetchone()[0],
      "BP33 owner can read/lock runtime state":conn.execute("SELECT has_table_privilege(%s,'sw_runtime.state','SELECT') AND has_column_privilege(%s,'sw_runtime.state','singleton','UPDATE') AND has_column_privilege(%s,'sw_runtime.state','last_event_id','UPDATE')",(OWNER,OWNER,OWNER)).fetchone()[0],
    }
    if through>=5:
      checks["BP08 police owner exists"]=conn.execute("SELECT to_regrole('sw_police_owner') IS NOT NULL").fetchone()[0]
    if through>=6:
      checks.update({
        "BP04 canonical police employer":conn.execute("SELECT EXISTS(SELECT 1 FROM sw_property.organisation WHERE organisation_id='SWPS-DEP-001' AND status='active')").fetchone()[0],
        "BP05 chief-term ledger":conn.execute("SELECT to_regclass('sw_police.chief_term') IS NOT NULL").fetchone()[0],
        "BP05 chief-term events":conn.execute("SELECT to_regclass('sw_police.chief_term_event') IS NOT NULL").fetchone()[0],
        "BP06 personnel":conn.execute("SELECT to_regclass('sw_police.personnel') IS NOT NULL").fetchone()[0],
        "BP06 service-at-tick reader":conn.execute("SELECT to_regprocedure('sw_police.personnel_service_at_tick(uuid,bigint)') IS NOT NULL").fetchone()[0],
        "BP07 career episode":conn.execute("SELECT to_regclass('sw_police.career_episode') IS NOT NULL").fetchone()[0],
        "BP07 career post appointment":conn.execute("SELECT to_regclass('sw_police.career_post_appointment') IS NOT NULL").fetchone()[0],
        "BP42 player-binding reader":conn.execute("SELECT to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NOT NULL").fetchone()[0],
        "BP33 owner can read BP05/06/07 police relations":all(conn.execute("SELECT has_table_privilege(%s,%s,'SELECT')",(OWNER,t)).fetchone()[0] for t in ("sw_police.chief_term","sw_police.chief_term_event","sw_police.authorised_post","sw_police.position_definition","sw_police.personnel","sw_police.career_episode","sw_police.career_post_appointment")),
        "BP33 owner can execute BP06 service reader":conn.execute("SELECT has_function_privilege(%s,'sw_police.personnel_service_at_tick(uuid,bigint)','EXECUTE')",(OWNER,)).fetchone()[0],
        "BP33 owner can execute BP42 player reader":conn.execute("SELECT has_function_privilege(%s,'sw_auth.is_player_person_bound(integer)','EXECUTE')",(OWNER,)).fetchone()[0],
        "BP33 owner can use police/auth schemas":conn.execute("SELECT has_schema_privilege(%s,'sw_police','USAGE') AND has_schema_privilege(%s,'sw_auth','USAGE')",(OWNER,OWNER)).fetchone()[0],
      })
    if through>=6:
      checks.update({
        "BP05 Chief term":conn.execute("SELECT to_regclass('sw_police.chief_term') IS NOT NULL").fetchone()[0],
        "BP05 Chief term events":conn.execute("SELECT to_regclass('sw_police.chief_term_event') IS NOT NULL").fetchone()[0],
        "BP05 Chief term reader grant":all(conn.execute("SELECT has_table_privilege(%s,%s,'SELECT')",(OWNER,t)).fetchone()[0] for t in ("sw_police.chief_term","sw_police.chief_term_event")),
        "BP06 personnel":conn.execute("SELECT to_regclass('sw_police.personnel') IS NOT NULL").fetchone()[0],
        "BP06 personnel service reader":conn.execute("SELECT to_regprocedure('sw_police.personnel_service_at_tick(uuid,bigint)') IS NOT NULL").fetchone()[0],
        "BP06 personnel reader grant":conn.execute("SELECT has_table_privilege(%s,'sw_police.personnel','SELECT') AND has_function_privilege(%s,'sw_police.personnel_service_at_tick(uuid,bigint)','EXECUTE')",(OWNER,OWNER)).fetchone()[0],
        "BP42 player-binding reader":conn.execute("SELECT to_regprocedure('sw_auth.is_player_person_bound(integer)') IS NOT NULL").fetchone()[0],
        "BP42 BP33 consumer grant":conn.execute("SELECT has_function_privilege(%s,'sw_auth.is_player_person_bound(integer)','EXECUTE')",(OWNER,)).fetchone()[0],
        "BP42 no direct principal access":not conn.execute("SELECT has_table_privilege(%s,'sw_auth.principal','SELECT') OR has_table_privilege(%s,'sw_auth.session','SELECT')",(OWNER,OWNER)).fetchone()[0],
        "BP04 canonical Police Service employer":conn.execute("SELECT EXISTS(SELECT 1 FROM sw_property.organisation WHERE organisation_id='SWPS-DEP-001' AND display_name='Saltwater Police Service' AND status='active')").fetchone()[0],
        "BP04 employer read grant":conn.execute("SELECT has_table_privilege(%s,'sw_property.organisation','SELECT')",(OWNER,)).fetchone()[0],
      })
    missing=[k for k,v in checks.items() if not v]
    if missing: raise RuntimeError("BP33 prerequisite/owner-grant barrier: "+"; ".join(missing))

def verify(conn,items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
      print(f"BP33 ledger absent; {len(items)} migration(s) pending; read_only=true"); return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP33 migration ledger has a version gap")
    for version,name,digest in rows:
      if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
        raise RuntimeError(f"BP33 migration checksum/identity mismatch at {version:04d}")
    print(f"BP33 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")
    if len(rows)>=8:
      acl=conn.execute("""
        SELECT has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','SELECT'),
               has_schema_privilege('sw_game_command','sw_hr','USAGE'),
               has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','REFERENCES'),
               has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','INSERT'),
               has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','UPDATE'),
               has_table_privilege('sw_police_owner','sw_hr.work_rest_policy_version','DELETE')
      """).fetchone()
      if acl!=(True,True,True,False,False,False):
        raise RuntimeError(f"BP33 BP08 work/rest policy grant mismatch: {acl}")


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--apply",action="store_true")
    ap.add_argument("--allow-disposable",action="store_true")
    ap.add_argument("--allow-production",action="store_true")
    ap.add_argument("--expected-database",default="saltwater_test")
    ap.add_argument("--approval-reference",default="")
    ap.add_argument("--max-growth-bytes",type=int)
    ap.add_argument("--expected-database-bytes",type=int)
    ap.add_argument("--through-version",type=int)
    args=ap.parse_args()
    if args.apply and not args.approval_reference.strip(): raise SystemExit("--apply requires an approval reference")
    if args.apply and (args.allow_disposable==args.allow_production): raise SystemExit("choose exactly one apply target guard")
    if args.allow_production and (
      args.expected_database!="neondb" or args.max_growth_bytes is None
      or args.expected_database_bytes is None
    ):
      raise SystemExit("production requires exact neondb target, expected database bytes, and a storage-growth ceiling")
    if not args.apply and (
      args.allow_disposable or args.allow_production or args.max_growth_bytes is not None
      or args.expected_database_bytes is not None
    ):
      raise SystemExit("apply guards and expected database bytes require --apply")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL is required")
    items=migration_files()
    through=args.through_version or len(items)
    if through<1 or through>len(items): raise SystemExit(f"--through-version must be between 1 and {len(items)}")
    with psycopg.connect(dsn,autocommit=True) as conn:
      database=conn.execute("SELECT current_database()").fetchone()[0]
      if database!=args.expected_database: raise SystemExit(f"connected to {database!r}, expected {args.expected_database!r}")
      if not args.apply:
        conn.execute("SET default_transaction_read_only=on")
        if not ensure_owner(conn,False):
          print(f"BP33 schema absent; {len(items)} migration(s) pending; read_only=true"); return
        conn.execute("SET ROLE "+OWNER)
        prerequisites(conn,through)
        verify(conn,items)
        conn.execute("RESET ROLE")
        return
      if args.allow_disposable and database not in ("saltwater_test","saltwater_bp33_test","postgres"):
        raise SystemExit(f"refusing disposable apply to {database!r}")
      before=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
      if args.allow_production and before!=args.expected_database_bytes:
        raise SystemExit(
          f"production database size changed: expected {args.expected_database_bytes} bytes, found {before}"
        )
      ensure_owner(conn,True)
      conn.execute("SET ROLE "+OWNER)
      prerequisites(conn,through)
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
          if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP33 migration ledger has a version gap")
          for version,name,digest in rows:
            if version>len(items) or items[version-1][0].stem[5:]!=name or items[version-1][1]!=digest:
              raise RuntimeError(f"BP33 migration checksum mismatch at {version:04d}")
          applied={r[0] for r in rows}
          for version,(path,digest) in enumerate(items,1):
            if version>through or version in applied: continue
            conn.execute(body(path),prepare=False)
            conn.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                         (version,path.stem[5:],digest))
          verify(conn,items)
          after=conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
          growth=max(0,after-before)
          if args.max_growth_bytes is not None and growth>args.max_growth_bytes:
            raise RuntimeError(f"BP33 growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
        print(f"BP33 database bytes before={before} after={after} growth={growth}; through={through}; approval={args.approval_reference}")
      finally:
        conn.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,))
        conn.execute("RESET ROLE")

if __name__=="__main__": main()
