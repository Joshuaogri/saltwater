#!/usr/bin/env python3
"""Guarded BP31 professional-standards schema migration runner."""
from __future__ import annotations
import argparse,hashlib,os
from pathlib import Path
import psycopg
ROOT=Path(__file__).resolve().parents[1]
DIR=ROOT/"db"/"domain-migrations"/"bp31"
LEDGER="sw_professional_standards.bp31_schema_migration"
OWNER="sw_professional_standards_owner"
LOCK=0x425033315343484D

def migrations():
 fs=sorted(DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
 if [int(p.name[:4]) for p in fs]!=list(range(1,len(fs)+1)): raise RuntimeError("BP31 migrations must be contiguous")
 return [(p,hashlib.sha256(p.read_bytes()).hexdigest()) for p in fs]

def strip(sql):
 sql=sql.lstrip()
 if sql.upper().startswith("BEGIN;"): sql=sql[6:]
 sql=sql.rstrip()
 if sql.upper().endswith("COMMIT;"): sql=sql[:-7]
 return sql

def role(conn,name): return conn.execute("SELECT EXISTS(SELECT 1 FROM pg_roles WHERE rolname=%s)",(name,)).fetchone()[0]

def ensure(conn,apply):
 if not role(conn,OWNER):
  if not apply: print("BP31 owner role absent; create only during --apply"); return False
  conn.execute("CREATE ROLE sw_professional_standards_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS")
 if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(OWNER,)).fetchone()[0]:
  if not apply: raise RuntimeError("migration principal is not member of BP31 owner")
  conn.execute("GRANT sw_professional_standards_owner TO CURRENT_USER")
 deps=("sw_people_owner","sw_police_owner","sw_police_personnel_owner","sw_runtime_owner","sw_core_owner")
 for dep in deps:
  if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')",(dep,)).fetchone()[0]:
   raise RuntimeError(f"BP31 requires membership in {dep}")
 for name in ("sw_game_command","sw_game_readonly","sw_police_career_owner"):
  if not role(conn,name): raise RuntimeError(f"required role {name} absent")
 if apply:
  conn.execute("SET ROLE sw_people_owner")
  conn.execute("GRANT USAGE ON SCHEMA sw_people TO sw_professional_standards_owner")
  conn.execute("GRANT SELECT,REFERENCES ON sw_people.person TO sw_professional_standards_owner")
  conn.execute("RESET ROLE")
  conn.execute("SET ROLE sw_police_owner")
  conn.execute("GRANT USAGE ON SCHEMA sw_police TO sw_professional_standards_owner")
  conn.execute("RESET ROLE")
  conn.execute("SET ROLE sw_police_personnel_owner")
  conn.execute("GRANT SELECT ON sw_police.personnel,sw_police.personnel_service_engagement,sw_police.personnel_supervision_link TO sw_professional_standards_owner")
  conn.execute("RESET ROLE")
  conn.execute("SET ROLE sw_runtime_owner")
  conn.execute("GRANT USAGE ON SCHEMA sw_runtime TO sw_professional_standards_owner")
  conn.execute("GRANT SELECT ON sw_runtime.state TO sw_professional_standards_owner")
  conn.execute("GRANT UPDATE(singleton) ON sw_runtime.state TO sw_professional_standards_owner")
  conn.execute("RESET ROLE")
  conn.execute("SET ROLE sw_core_owner")
  conn.execute("GRANT USAGE ON SCHEMA sw_core TO sw_professional_standards_owner")
  conn.execute("GRANT SELECT,INSERT ON sw_core.event_type TO sw_professional_standards_owner")
  conn.execute("GRANT INSERT ON sw_core.simulation_event TO sw_professional_standards_owner")
  conn.execute("GRANT SELECT(event_id) ON sw_core.simulation_event TO sw_professional_standards_owner")
  conn.execute("GRANT REFERENCES(event_id) ON sw_core.simulation_event TO sw_professional_standards_owner")
  conn.execute("RESET ROLE")
 return True

def read_state(conn,files):
 db,principal,size=conn.execute("SELECT current_database(),current_user,pg_database_size(current_database())").fetchone()
 schema=conn.execute("SELECT to_regnamespace('sw_professional_standards') IS NOT NULL").fetchone()[0]
 applied=0
 if schema:
  conn.execute("SET ROLE sw_professional_standards_owner")
  if not conn.execute("SELECT to_regclass(%s) IS NOT NULL",(LEDGER,)).fetchone()[0]: raise RuntimeError("BP31 schema exists without ledger")
  rows=conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
  if [r[0] for r in rows]!=list(range(1,len(rows)+1)): raise RuntimeError("BP31 ledger gap")
  for v,n,h in rows:
   if v>len(files) or (files[v-1][0].stem[5:],files[v-1][1])!=(n,h): raise RuntimeError(f"BP31 checksum mismatch {v}")
  applied=len(rows)
 return db,principal,size,schema,applied

def verify(conn,hashes):
 row=conn.execute("""
 SELECT (SELECT count(*) FROM sw_professional_standards.bp31_schema_migration),
 (SELECT max(version) FROM sw_professional_standards.bp31_schema_migration),
 (SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_professional_standards'),
 to_regclass('sw_professional_standards.matter') IS NOT NULL,
 to_regclass('sw_professional_standards.allegation') IS NOT NULL,
 to_regclass('sw_professional_standards.investigator_assignment') IS NOT NULL,
 to_regclass('sw_professional_standards.final_finding') IS NOT NULL,
 to_regclass('sw_professional_standards.bp31_downstream_finding_reference') IS NOT NULL,
 has_function_privilege('sw_game_command','sw_professional_standards.record_matter(text,text,text,integer,integer,text,text)','EXECUTE'),
 has_function_privilege('sw_game_command','sw_professional_standards.record_allegation(text,text,integer,text,text,integer,text)','EXECUTE'),
 has_function_privilege('sw_game_command','sw_professional_standards.assign_investigator(text,text,integer,integer,text,text,text,text)','EXECUTE'),
 has_function_privilege('sw_game_command','sw_professional_standards.record_final_finding(text,text,integer,text,text,text,jsonb,jsonb,text,jsonb,jsonb,jsonb,text,text,text,text)','EXECUTE'),
 has_table_privilege('sw_game_command','sw_professional_standards.matter','SELECT'),
 has_table_privilege('sw_game_readonly','sw_professional_standards.matter','SELECT'),
 has_table_privilege('sw_game_readonly','sw_professional_standards.bp31_downstream_finding_reference','SELECT'),
 has_schema_privilege('sw_police_career_owner','sw_professional_standards','USAGE'),
 has_table_privilege('sw_police_career_owner','sw_professional_standards.bp31_downstream_finding_reference','SELECT')
 """).fetchone()
 exp=(2,2,OWNER,True,True,True,True,True,True,True,True,True,False,False,True,True,True)
 if row!=exp: raise RuntimeError(f"BP31 postflight mismatch {row} != {exp}")
 for v,h in hashes.items():
  if conn.execute(f"SELECT checksum_sha256 FROM {LEDGER} WHERE version=%s",(v,)).fetchone()[0]!=h: raise RuntimeError(f"BP31 checksum mismatch {v}")

def main():
 p=argparse.ArgumentParser()
 p.add_argument("--expected-database",required=True);p.add_argument("--apply",action="store_true")
 g=p.add_mutually_exclusive_group();g.add_argument("--allow-disposable",action="store_true");g.add_argument("--allow-production",action="store_true")
 p.add_argument("--approval-reference");p.add_argument("--max-growth-bytes",type=int,default=2_097_152)
 a=p.parse_args()
 if a.apply:
  if a.allow_disposable==a.allow_production: raise SystemExit("--apply requires exactly one allow flag")
  if not a.approval_reference: raise SystemExit("--approval-reference required")
 elif a.allow_disposable or a.allow_production: raise SystemExit("allow flags require --apply")
 dsn=os.environ.get("DATABASE_URL")
 if not dsn: raise SystemExit("DATABASE_URL required")
 fs=migrations();hashes={i:h for i,(_,h) in enumerate(fs,1)}
 with psycopg.connect(dsn,autocommit=True) as c:
  db=c.execute("SELECT current_database()").fetchone()[0]
  if db!=a.expected_database: raise RuntimeError(f"database mismatch: {db}")
  if a.allow_production and db!="neondb": raise RuntimeError("production restricted to neondb")
  if a.allow_disposable and db!="saltwater_test": raise RuntimeError("disposable restricted to saltwater_test")
  ready=ensure(c,a.apply)
  db,principal,before,schema,applied=read_state(c,fs)
  print(f"BP31 target={db} principal={principal} bytes={before} schema={schema} ledger={applied}/{len(fs)}")
  for i,(p,h) in enumerate(fs,1): print(f"{i:04d} {p.name} bytes={p.stat().st_size} sha256={h}")
  if not a.apply:
   if schema: c.execute("RESET ROLE")
   print("BP31 read-only preflight; no writes");return
  if not ready: raise RuntimeError("BP31 owner role unavailable")
  if applied==len(fs): verify(c,hashes);c.execute("RESET ROLE");print("BP31 already current");return
  with c.transaction():
   c.execute("SELECT pg_advisory_xact_lock(%s)",(LOCK,))
   if applied==0:
    c.execute("CREATE SCHEMA sw_professional_standards AUTHORIZATION sw_professional_standards_owner")
    c.execute("SET ROLE sw_professional_standards_owner")
    c.execute(strip(fs[0][0].read_text()),prepare=False)
    c.execute(f"CREATE TABLE {LEDGER}(version integer PRIMARY KEY,migration_name text NOT NULL UNIQUE,checksum_sha256 text NOT NULL,applied_at timestamptz NOT NULL DEFAULT now())")
    c.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(1,%s,%s)",(fs[0][0].stem[5:],fs[0][1]))
    applied=1
   else: c.execute("SET ROLE sw_professional_standards_owner")
   for v in range(applied+1,len(fs)+1):
    pth,h=fs[v-1];c.execute(strip(pth.read_text()),prepare=False)
    c.execute(f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",(v,pth.stem[5:],h))
   verify(c,hashes);c.execute("RESET ROLE")
  with c.transaction():
   c.execute("SET TRANSACTION READ ONLY");c.execute("SET ROLE sw_professional_standards_owner");verify(c,hashes);c.execute("RESET ROLE")
   after=c.execute("SELECT pg_database_size(current_database())").fetchone()[0]
  growth=after-before
  if growth<0 or growth>a.max_growth_bytes: raise RuntimeError(f"BP31 storage growth {growth} exceeds ceiling {a.max_growth_bytes}")
  print(f"BP31 applied {len(fs)} migration(s); bytes={after}; growth={growth}; approval={a.approval_reference}")
if __name__=="__main__":main()
