#!/usr/bin/env python3
"""BP07 migration runner: read-only by default; guarded disposable/production apply."""
from __future__ import annotations
import argparse, hashlib, os, re
from pathlib import Path
import psycopg

ROOT=Path(__file__).resolve().parents[1]
MIGRATION_DIR=ROOT/"db"/"domain-migrations"/"bp07"
LEDGER="sw_police.bp07_schema_migration"
LOCK_KEY=0x425030375343484D

def migrations():
    files=sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    if not files or [int(p.name[:4]) for p in files]!=list(range(1,len(files)+1)):
        raise RuntimeError("BP07 migrations must be contiguous from 0001")
    return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]

def body(path):
    s=path.read_text(encoding="utf-8")
    a=re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;",s,re.I)
    b=re.search(r"\bCOMMIT\s*;\s*\Z",s,re.I)
    if not a or not b or b.start()<=a.end() or re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;",s[a.end():b.start()],re.I|re.M):
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    return s[a.end():b.start()]

def require_member(conn,role):
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(role,)).fetchone()[0]:
        raise RuntimeError(f"current migration user is not a member of {role}; no GRANT will be issued")

def setup_roles(conn):
    for role in ("sw_police_owner","sw_police_career_owner"):
        exists=conn.execute("SELECT to_regrole(%s) IS NOT NULL",(role,)).fetchone()[0]
        if not exists:
            if role!="sw_police_career_owner": raise RuntimeError(f"required role {role} absent")
            conn.execute("CREATE ROLE sw_police_career_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS")
        profile=conn.execute("SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit FROM pg_roles WHERE rolname=%s",(role,)).fetchone()
        if profile is None or any(profile): raise RuntimeError(f"{role} must be NOLOGIN, NOINHERIT and non-privileged")
        if role=="sw_police_career_owner" and not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(role,)).fetchone()[0]:
            can_grant=conn.execute("SELECT rolcreaterole FROM pg_roles WHERE rolname=current_user").fetchone()[0]
            if not can_grant:
                raise RuntimeError("migration principal cannot provision membership in the non-login BP07 owner role")
            conn.execute("GRANT sw_police_career_owner TO CURRENT_USER")
        require_member(conn,role)
    owner=conn.execute("SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_police'").fetchone()
    if not owner or owner[0]!="sw_police_owner": raise RuntimeError("sw_police schema owner mismatch")
    conn.execute("SET ROLE sw_police_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_police TO sw_police_career_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_police TO sw_game_command")
    conn.execute("GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_career_owner")
    conn.execute("RESET ROLE")
    conn.execute("SET ROLE sw_police_personnel_owner")
    for t in ("personnel","personnel_service_engagement"):
        conn.execute(f"GRANT SELECT,REFERENCES ON TABLE sw_police.{t} TO sw_police_career_owner")
    conn.execute("RESET ROLE")
    conn.execute("SET ROLE sw_police_owner")
    for t in ("rank_definition","authorised_post","position_definition"):
        conn.execute(f"GRANT SELECT,REFERENCES ON TABLE sw_police.{t} TO sw_police_career_owner")
    conn.execute("RESET ROLE")
    conn.execute("SET ROLE sw_police_career_owner")

def verify(conn,items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
        print(f"BP07 ledger absent; {len(items)} migration(s) pending; read-only"); return
    rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
    if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP07 ledger version gap")
    for v,n,h in rows:
        if v>len(items) or items[v-1][0].stem[5:]!=n or items[v-1][1]!=h: raise RuntimeError(f"BP07 checksum/identity mismatch at {v:04d}")
    if len(rows)>=6:
        appointment="sw_police.appoint_npc_to_authorised_post(uuid,text,bigint,bigint,text,text,text,text,text)"
        occupancy="sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)"
        contract=conn.execute("""
          SELECT to_regprocedure(%s) IS NOT NULL,
                 to_regprocedure(%s) IS NOT NULL,
                 (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid=to_regprocedure(%s)),
                 (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid=to_regprocedure(%s)),
                 has_function_privilege('sw_game_command',%s,'EXECUTE'),
                 has_function_privilege('sw_game_readonly',%s,'EXECUTE'),
                 has_function_privilege('public',%s,'EXECUTE'),
                 has_function_privilege('sw_game_command',%s,'EXECUTE'),
                 has_function_privilege('sw_game_readonly',%s,'EXECUTE'),
                 has_function_privilege('public',%s,'EXECUTE')
        """,(appointment,occupancy,appointment,occupancy,appointment,appointment,appointment,
             occupancy,occupancy,occupancy)).fetchone()
        expected=(True,True,"sw_police_career_owner","sw_police_career_owner",
                  True,False,False,True,True,False)
        if contract!=expected:
            raise RuntimeError(f"BP07 controlled post-writer/occupancy contract mismatch: {contract} != {expected}")
    if len(rows)>=7:
        hr=conn.execute("""
          SELECT has_table_privilege('sw_hr_owner','sw_police.career_episode','SELECT'),
                 has_table_privilege('sw_hr_owner','sw_police.career_post_appointment','SELECT'),
                 has_table_privilege('sw_hr_owner','sw_police.career_episode','INSERT'),
                 has_table_privilege('sw_hr_owner','sw_police.career_post_appointment','INSERT'),
                 has_table_privilege('sw_hr_owner','sw_police.career_post_appointment','UPDATE'),
                 has_table_privilege('sw_hr_owner','sw_police.career_post_appointment','DELETE')
        """).fetchone()
        if hr!=(True,True,False,False,False,False):
            raise RuntimeError(f"BP07 BP33 HR reader grant is not read-only: {hr}")
    if len(rows)>=8:
        acl=conn.execute("""
          SELECT has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','SELECT'),
                 has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','INSERT'),
                 has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','UPDATE'),
                 has_table_privilege('sw_police_owner','sw_police.career_rank_assignment','DELETE')
        """).fetchone()
        if acl!=(True,False,False,False):
            raise RuntimeError(f"BP07 BP08 career-rank reader ACL mismatch: {acl}")
    if len(rows)>=9:
        if not conn.execute("SELECT has_table_privilege('sw_police_owner','sw_police.career_post_appointment','TRIGGER')").fetchone()[0]:
            raise RuntimeError("BP07 BP08 career-post trigger grant missing")
    if len(rows)>=11:
        if not conn.execute("""
          SELECT has_function_privilege('sw_police_owner',
            'sw_police.authorised_post_occupancy_at_tick(text,bigint,uuid)','EXECUTE')
        """).fetchone()[0]:
            raise RuntimeError("BP07 BP08 post-occupancy reader grant missing")
    print(f"BP07 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--apply",action="store_true"); ap.add_argument("--allow-disposable",action="store_true")
    ap.add_argument("--allow-production",action="store_true"); ap.add_argument("--expected-database",default="saltwater_test")
    ap.add_argument("--approval-reference",default=""); ap.add_argument("--max-growth-bytes",type=int)
    ap.add_argument("--materialise-opening-careers",action="store_true")
    ap.add_argument("--through-version",type=int,help="apply only the contiguous BP07 migration prefix through this version")
    a=ap.parse_args()
    if a.apply and not a.approval_reference.strip(): raise SystemExit("apply requires approval reference")
    if a.apply and (a.allow_disposable==a.allow_production): raise SystemExit("choose exactly one apply environment")
    if a.allow_production and a.expected_database!="neondb": raise SystemExit("production target must be neondb")
    if a.expected_database=="neondb" and a.apply and not a.allow_production: raise SystemExit("production requires --allow-production")
    if a.allow_production and a.max_growth_bytes is None: raise SystemExit("production requires storage growth ceiling")
    if a.materialise_opening_careers and not a.apply: raise SystemExit("career materialisation requires --apply")
    if not a.apply and (a.allow_disposable or a.allow_production or a.max_growth_bytes is not None): raise SystemExit("apply guards require --apply")
    dsn=os.environ.get("DATABASE_URL")
    if not dsn: raise SystemExit("DATABASE_URL required")
    items=migrations()
    through=a.through_version or len(items)
    if not 1<=through<=len(items): raise SystemExit(f"--through-version must be between 1 and {len(items)}")
    if a.through_version is not None and not a.apply: raise SystemExit("--through-version requires --apply")
    apply_items=items[:through]
    with psycopg.connect(dsn,autocommit=True) as c:
        db=c.execute("SELECT current_database()").fetchone()[0]
        if db!=a.expected_database: raise SystemExit(f"connected to {db}, expected {a.expected_database}")
        if not a.apply:
            c.execute("SET default_transaction_read_only=on")
            if c.execute("SELECT to_regrole('sw_police_career_owner') IS NOT NULL AND pg_has_role(current_user,'sw_police_career_owner','MEMBER')").fetchone()[0]: c.execute("SET ROLE sw_police_career_owner")
            verify(c,items); return
        if a.allow_disposable and db not in ("postgres","saltwater_test","neondb_disposable"): raise SystemExit("unexpected disposable database")
        if a.allow_production and db!="neondb": raise SystemExit("production target must be neondb")
        before=c.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        setup_roles(c); c.execute("SELECT pg_advisory_lock(%s)",(LOCK_KEY,))
        try:
            with c.transaction():
                if not c.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]:
                    c.execute(f"CREATE TABLE {LEDGER}(version integer PRIMARY KEY,migration_name text NOT NULL UNIQUE,checksum_sha256 text NOT NULL,applied_at timestamptz NOT NULL DEFAULT now())")
                rows=c.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
                if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP07 ledger gap")
                for v,n,h in rows:
                    if v>len(items) or items[v-1][0].stem[5:]!=n or items[v-1][1]!=h: raise RuntimeError(f"BP07 checksum mismatch at {v:04d}")
                for v,(p,h) in enumerate(apply_items,1):
                    if v in {r[0] for r in rows}: continue
                    c.execute(body(p),prepare=False)
                    c.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",(v,p.stem[5:],h))
                if a.materialise_opening_careers:
                    created=c.execute(
                        "SELECT sw_police.materialise_opening_careers(%s,%s,%s)",
                        ("BP07-PRODUCTION-OPENING-COHORT-V1","BP07-PRODUCTION-MIGRATION",
                         "Opening career records derived from the verified BP06 personnel cohort")
                    ).fetchone()[0]
                    if created!=500: raise RuntimeError(f"expected 500 opening careers, found {created}")
                    counts=c.execute("""
                      SELECT (SELECT count(*) FROM sw_police.career_episode),
                             (SELECT count(*) FROM sw_police.career_event WHERE event_kind='opening_career_created'),
                             (SELECT count(*) FROM sw_police.career_rank_assignment),
                             (SELECT count(*) FROM sw_police.career_post_appointment),
                             (SELECT count(*) FROM sw_police.career_episode WHERE career_track='sworn'),
                             (SELECT count(*) FROM sw_police.career_episode WHERE career_track='reserve'),
                             (SELECT count(*) FROM sw_police.career_episode WHERE career_track='civilian')
                    """).fetchone()
                    if counts!=(500,500,0,0,398,20,82):
                        raise RuntimeError(f"BP07 opening career reconciliation failed: {counts}")
                verify(c,items)
                after=c.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth=max(0,after-before)
                if a.max_growth_bytes is not None and growth>a.max_growth_bytes: raise RuntimeError(f"BP07 growth {growth} exceeds ceiling {a.max_growth_bytes}; transaction rolled back")
            print(f"BP07 database bytes before={before} after={after} growth={growth}; approval={a.approval_reference}; opening_careers={a.materialise_opening_careers}")
        finally:
            c.execute("SELECT pg_advisory_unlock(%s)",(LOCK_KEY,)); c.execute("RESET ROLE")

if __name__=="__main__": main()
