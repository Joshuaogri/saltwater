#!/usr/bin/env python3
"""Read-only preflight for the 500 BP03 police identities and BP01 name reservations."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
from pathlib import Path
from typing import Any

import psycopg

ROOT = Path(__file__).resolve().parents[1]
SEED_PATH = ROOT / "data/people/saltwater-opening-police-person-seed-v1.json"
CATEGORY_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"
ACADEMY_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"
SQL_PATH = ROOT / "db/seed/bp03_opening_police_identity_materialisation.sql"


def git_blob_sha(data: bytes) -> str:
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def canonical_sha256(payload: dict[str, Any]) -> str:
    canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def load_source_package() -> tuple[dict[str, Any], list[dict[str, Any]], str]:
    seed_bytes = SEED_PATH.read_bytes()
    category_bytes = CATEGORY_PATH.read_bytes()
    seed = json.loads(seed_bytes)
    categories = json.loads(category_bytes)
    manifest = dict(seed)
    stored = manifest.pop("manifest_sha256", None)
    if stored != canonical_sha256(manifest):
        raise RuntimeError("BP03 police identity seed manifest SHA-256 mismatch")
    if categories.get("source_seed_blob_sha") != git_blob_sha(seed_bytes):
        raise RuntimeError("BP03 police category overlay does not reference the current seed blob")
    records = seed.get("records", [])
    category_rows = categories.get("records", [])
    if len(records) != 500 or len(category_rows) != 500:
        raise RuntimeError("BP03 police seed and category overlay must each contain exactly 500 records")
    category_by_ref = {row["candidate_ref"]: row["personnel_category"] for row in category_rows}
    if len(category_by_ref) != 500:
        raise RuntimeError("BP03 police category candidate references are not unique")
    if sum(value == "sworn_officer" for value in category_by_ref.values()) != 418:
        raise RuntimeError("BP03 police seed must contain 418 sworn candidates")
    if sum(value == "civilian_employee" for value in category_by_ref.values()) != 82:
        raise RuntimeError("BP03 police seed must contain 82 civilian candidates")
    academy = json.loads(ACADEMY_PATH.read_text(encoding="utf-8"))
    academy_rows = academy.get("records", [])
    academy_refs = [f"SWPSEED-{i:06d}" for i in range(419, 453)]
    if academy.get("crosswalk_count") != 34 or [row.get("candidate_ref") for row in academy_rows] != academy_refs:
        raise RuntimeError("Academy APF-001..034 crosswalk must map to candidate refs 419..452")
    seed_by_ref = {row["candidate_ref"]: row for row in records}
    for row in academy_rows:
        candidate = seed_by_ref[row["candidate_ref"]]
        if category_by_ref[row["candidate_ref"]] != "civilian_employee":
            raise RuntimeError("all 34 Academy identities must be civilian candidates")
        if candidate["display_name"] != row.get("canonical_display_name"):
            raise RuntimeError(f"Academy canonical name does not match BP03 identity for {row['apf_id']}")
        if candidate["given_name"] != row.get("canonical_given_name") or candidate["family_name"] != row.get("canonical_family_name"):
            raise RuntimeError(f"Academy canonical name components do not match BP03 identity for {row['apf_id']}")

    expected_refs = [f"SWPSEED-{i:06d}" for i in range(1, 501)]
    if [row["candidate_ref"] for row in records] != expected_refs:
        raise RuntimeError("BP03 police candidate references must be SWPSEED-000001..000500")
    display_names = [row["display_name"] for row in records]
    if len({name.casefold() for name in display_names}) != 500:
        raise RuntimeError("BP03 police display names must be unique")
    expected_sql_rows = [
        {
            "candidate_ref": row["candidate_ref"],
            "given_name": row["given_name"],
            "middle_name": row.get("middle_name"),
            "family_name": row["family_name"],
            "personnel_category": category_by_ref[row["candidate_ref"]],
        }
        for row in records
    ]
    sql = SQL_PATH.read_text(encoding="utf-8")
    seed_sha = git_blob_sha(seed_bytes)
    if f"-- Input seed blob: {seed_sha}" not in sql or f"-- Category overlay source seed blob: {seed_sha}" not in sql:
        raise RuntimeError("BP03 police SQL import source checksums do not match the current seed")
    match = re.search(r"\$cohort\$(.*?)\$cohort\$::jsonb", sql, re.DOTALL)
    if not match:
        raise RuntimeError("BP03 police SQL import cohort payload is missing")
    embedded = json.loads(match.group(1))
    if embedded != expected_sql_rows:
        raise RuntimeError("BP03 police SQL import payload differs from the canonical 500-person seed")
    return seed, expected_sql_rows, sql


def preflight(conn: psycopg.Connection, expected_bytes: int | None, postflight: bool) -> dict[str, Any]:
    seed, sql_rows, _ = load_source_package()
    db = conn.execute("""
        SELECT current_database(),current_user,current_setting('server_version_num')::integer,
               pg_database_size(current_database())
    """).fetchone()
    if db[0] != "neondb" or db[1] != "neondb_owner" or db[2] < 180000:
        raise RuntimeError(f"BP03 police import requires neondb/neondb_owner/PostgreSQL 18: {db}")
    if expected_bytes is not None and not postflight and db[3] != expected_bytes:
        raise RuntimeError(f"database-size baseline changed: expected {expected_bytes}, found {db[3]}")

    population = conn.execute("""
        SELECT (SELECT count(*) FROM sw_people.person),
               (SELECT count(*) FROM sw_people.person_residence_current),
               (SELECT living_included FROM sw_people.population_counter WHERE singleton=1),
               (SELECT count(*) FROM sw_police.authorised_post),
               (SELECT count(*) FROM sw_names.registry WHERE entity_type='PERSON' AND status='active')
    """).fetchone()
    police = conn.execute("""
        SELECT count(*),
               count(*) FILTER (WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true)
        FROM sw_people.person p
        LEFT JOIN sw_people.population_state ps USING(person_id)
        WHERE p.source_ref LIKE 'SW-OPENING-POLICE-PERSON-SEED-V1:SWPSEED-%'
    """).fetchone()
    names = conn.execute("""
        SELECT count(DISTINCT source_ref)
        FROM sw_names.registry
        WHERE entity_type='PERSON' AND status='active'
          AND source_ref LIKE 'SW-OPENING-POLICE-PERSON-SEED-V1:SWPSEED-%'
    """).fetchone()[0]
    if police[0] not in (0, 500):
        raise RuntimeError(f"BP03 police source set is partial: {police[0]}")

    if postflight:
        if population != (9500,9000,9500,524,9500) or police != (500,500) or names != 500:
            raise RuntimeError(f"BP03 police identity postflight mismatch: population={population}, police={police}, name_refs={names}")
    else:
        if population != (9000,9000,9000,524,9000) or police != (0,0) or names != 0:
            raise RuntimeError(f"BP03 police identity import requires 9,000-person baseline with no police identities: population={population}, police={police}, name_refs={names}")

    runtime = conn.execute("""
        SELECT state,player_present,bootstrap_open,world_tick
        FROM sw_runtime.state WHERE singleton=1
    """).fetchone()
    if runtime != (1,False,True,0):
        raise RuntimeError(f"BP03 police identity import requires untouched tick-zero bootstrap: {runtime}")

    functions = conn.execute("""
        SELECT to_regprocedure('sw_people.create_person(text,text,text,text,text,text)') IS NOT NULL,
               to_regprocedure('sw_people.set_population_qualifications(integer,boolean,boolean,boolean,text,text,text)') IS NOT NULL,
               to_regprocedure('sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)') IS NOT NULL
    """).fetchone()
    if functions != (True,True,True):
        raise RuntimeError(f"BP03/BP01 required owner functions are missing: {functions}")

    candidates = json.dumps(
        [{"candidate_ref": row["candidate_ref"], "display_name": row["display_name"]} for row in seed["records"]],
        ensure_ascii=False,separators=(",",":")
    )
    collisions = conn.execute("""
        WITH candidates AS (
          SELECT x.candidate_ref,x.display_name,sw_names.normalize_name(x.display_name) AS normalized_key
          FROM jsonb_to_recordset(%s::jsonb) AS x(candidate_ref text,display_name text)
        ), active_names AS (
          SELECT entity_ref,display_name,normalized_key,source_ref
          FROM sw_names.registry WHERE entity_type='PERSON' AND status='active'
        )
        SELECT
          (SELECT count(*) FROM candidates c JOIN active_names a USING(normalized_key)
             WHERE a.source_ref NOT LIKE 'SW-OPENING-POLICE-PERSON-SEED-V1:%'),
          (SELECT count(*) FROM candidates c JOIN active_names a
             ON sw_names.similarity(c.display_name,a.display_name)>0.90
             WHERE a.source_ref NOT LIKE 'SW-OPENING-POLICE-PERSON-SEED-V1:%')
    """, (candidates,)).fetchone()
    if not postflight and collisions != (0,0):
        raise RuntimeError(f"500 police names collide with active BP01 names: exact/near={collisions}")
    normalized_unique = conn.execute("""
        SELECT count(DISTINCT sw_names.normalize_name(x.display_name))
        FROM jsonb_to_recordset(%s::jsonb) AS x(candidate_ref text,display_name text)
    """, (candidates,)).fetchone()[0]
    if normalized_unique != 500:
        raise RuntimeError(f"500 police names are not unique under the live BP01 normalizer: {normalized_unique}")
    if postflight and collisions != (0,0):
        raise RuntimeError(f"BP03 police identity postflight found cross-cohort name collisions: {collisions}")

    person_matches = conn.execute("""
        SELECT count(*)
        FROM jsonb_to_recordset(%s::jsonb) AS x(
          candidate_ref text,given_name text,middle_name text,family_name text,personnel_category text
        )
        JOIN sw_people.person p
          ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
         AND ROW(p.given_name,p.middle_name,p.family_name)
             IS NOT DISTINCT FROM ROW(x.given_name,x.middle_name,x.family_name)
    """, (json.dumps(sql_rows,separators=(",",":")),)).fetchone()[0]
    if postflight and person_matches != 500:
        raise RuntimeError(f"BP03 canonical person/name crosswalk is incomplete: {person_matches}")
    if not postflight and person_matches != 0:
        raise RuntimeError(f"BP03 police source refs already exist: {person_matches}")

    return {
        "database": db[0],
        "connected_role": db[1],
        "postgres_version_num": db[2],
        "database_bytes": db[3],
        "population_counts_people_residences_counter_posts_names": population,
        "police_source_refs_and_active_service": police,
        "active_police_name_reservations": names,
        "runtime_state": runtime,
        "required_functions": functions,
        "name_exact_and_near_collisions": collisions,
        "canonical_person_name_matches": person_matches,
        "seed_manifest_sha256": seed["manifest_sha256"],
        "candidate_count": len(seed["records"]),
        "category_totals": {"sworn":418,"civilian":82},
        "academy_crosswalk_count": 34,
        "already_imported": postflight,
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--expected-database-bytes", type=int, required=True)
    parser.add_argument("--max-growth-bytes", type=int, required=True)
    parser.add_argument("--approval-reference", required=True)
    parser.add_argument("--postflight", action="store_true")
    args = parser.parse_args()
    if args.expected_database_bytes <= 0 or args.max_growth_bytes <= 0:
        raise SystemExit("expected database bytes and growth ceiling must be positive")
    if not args.approval_reference.strip() or len(args.approval_reference)>120:
        raise SystemExit("approval reference must be 1..120 characters")
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    with psycopg.connect(dsn) as conn:
        with conn.transaction():
            conn.execute("SET TRANSACTION READ ONLY")
            report = preflight(conn,args.expected_database_bytes,args.postflight)
    print(json.dumps(report,sort_keys=True,default=str))
    print("BP03 police identity preflight passed; this script performs no writes.")


if __name__ == "__main__":
    main()
