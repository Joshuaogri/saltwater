#!/usr/bin/env python3
"""Read-only preflight and explicitly guarded BP06 opening 500-person cohort provisioning."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
from typing import Any

import psycopg

ROOT = Path(__file__).resolve().parents[1]
MANIFEST_PATH = ROOT / "data/people/saltwater-opening-bp06-personnel-cohort-v1.json"
SOURCE_PATHS = {
    "source_seed_blob_sha": ROOT / "data/people/saltwater-opening-police-person-seed-v1.json",
    "source_category_blob_sha": ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json",
    "source_academy_blob_sha": ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json",
    "source_staffing_allocation_blob_sha": ROOT / "data/people/saltwater-opening-police-initial-staffing-allocation-v1.json",
}


def git_blob_sha(data: bytes) -> str:
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def verify_manifest() -> dict[str, Any]:
    payload = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    manifest = dict(payload)
    stored = manifest.pop("manifest_sha256", None)
    canonical = json.dumps(manifest, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    if stored != hashlib.sha256(canonical).hexdigest():
        raise RuntimeError("BP06 personnel cohort manifest SHA-256 mismatch")
    for field, path in SOURCE_PATHS.items():
        if payload.get(field) != git_blob_sha(path.read_bytes()):
            raise RuntimeError(f"BP06 cohort source checksum mismatch: {path.name}")
    if payload.get("production_import_authorized") is not False:
        raise RuntimeError("cohort manifest must remain non-authorising; workflow confirmation is separate")
    records = payload.get("records", [])
    if len(records) != 500 or payload.get("member_count") != 500:
        raise RuntimeError("BP06 cohort manifest must contain exactly 500 records")
    if payload.get("category_counts") != {
        "sworn_officer": 398, "reserve": 20, "civilian_employee": 82
    } or payload.get("academy_employee_count") != 34:
        raise RuntimeError("BP06 cohort category split or Academy count is invalid")
    if len({row["candidate_ref"] for row in records}) != 500:
        raise RuntimeError("BP06 cohort candidate references are not unique")
    if len({row["service_number"] for row in records}) != 500:
        raise RuntimeError("BP06 cohort service numbers are not unique")
    expected_refs = [f"SWPSEED-{i:06d}" for i in range(1, 501)]
    if [row["candidate_ref"] for row in records] != expected_refs:
        raise RuntimeError("BP06 cohort must contain candidate refs SWPSEED-000001..000500 in order")
    for index, row in enumerate(records, start=1):
        if row["service_number"] != f"SWP-{index:08d}":
            raise RuntimeError(f"invalid service number for {row['candidate_ref']}")
    academy = json.loads(SOURCE_PATHS["source_academy_blob_sha"].read_text(encoding="utf-8"))
    if academy.get("crosswalk_count") != 34:
        raise RuntimeError("BP06 requires the reconciled 34-person Academy crosswalk")
    member_by_ref = {row["candidate_ref"]: row for row in records}
    for row in academy["records"]:
        member = member_by_ref.get(row["candidate_ref"], {})
        if member.get("personnel_category") != "civilian_employee":
            raise RuntimeError(f"Academy employee {row['apf_id']} is not a civilian BP06 member")
        if member.get("academy_file_ref") != row["apf_id"]:
            raise RuntimeError(f"Academy employee {row['apf_id']} is missing its BP06 personnel-file crosswalk")
    if sum(row.get("academy_file_ref") is not None for row in records) != 34:
        raise RuntimeError("BP06 cohort must persist exactly 34 Academy personnel-file references")
    return payload


def read_only_preflight(conn: psycopg.Connection, payload: dict[str, Any], expected_database: str) -> dict[str, Any]:
    db = conn.execute("""
        SELECT current_database(),current_user,current_setting('server_version_num')::integer,
               pg_database_size(current_database())
    """).fetchone()
    if db[0] != expected_database:
        raise RuntimeError(f"connected to {db[0]!r}, expected {expected_database!r}")
    if db[2] < 180000:
        raise RuntimeError(f"PostgreSQL 18 required, found {db[2]}")
    if expected_database == "neondb" and db[1] != "neondb_owner":
        raise RuntimeError(f"production migration role must be neondb_owner, found {db[1]!r}")

    ledgers = conn.execute("SELECT count(*),max(version) FROM sw_police.bp06_schema_migration").fetchone()
    if ledgers not in ((3, 3), (4, 4)):
        raise RuntimeError(f"BP06 core migrations 0001-0003 must be applied first; optional service-number migration 0004 may also be present, found {ledgers}")

    records_json = json.dumps(payload["records"], separators=(",", ":"))
    source_refs = conn.execute("""
        SELECT count(*),count(DISTINCT p.person_id),
               count(*) FILTER (WHERE ps.life_status=1 AND ps.scope_status=1 AND ps.active_police_service=true)
        FROM jsonb_to_recordset(%s::jsonb) AS x(
          candidate_ref text,personnel_category text,service_number text
        )
        JOIN sw_people.person p
          ON p.source_ref='SW-OPENING-POLICE-PERSON-SEED-V1:'||x.candidate_ref
        JOIN sw_people.population_state ps ON ps.person_id=p.person_id
    """, (records_json,)).fetchone()
    if source_refs != (500, 500, 500):
        raise RuntimeError(f"all 500 BP03 police identities must already exist and be active: {source_refs}")
    total_police_refs = conn.execute("""
        SELECT count(*) FROM sw_people.person
        WHERE source_ref LIKE 'SW-OPENING-POLICE-PERSON-SEED-V1:SWPSEED-%'
    """).fetchone()[0]
    if total_police_refs != 500:
        raise RuntimeError(f"BP03 must contain exactly 500 opening police identity source refs: {total_police_refs}")

    if expected_database == "neondb":
        population = conn.execute("""
            SELECT (SELECT count(*) FROM sw_people.person),
                   (SELECT count(*) FROM sw_people.person_residence_current),
                   (SELECT living_included FROM sw_people.population_counter WHERE singleton=1),
                   (SELECT count(*) FROM sw_police.authorised_post)
        """).fetchone()
        if population != (9500, 9000, 9500, 524):
            raise RuntimeError(f"BP03/BP05 opening world must be 9,500 people, 9,000 residences and 524 posts: {population}")
    runtime = conn.execute("""
        SELECT state,player_present,bootstrap_open,world_tick
        FROM sw_runtime.state WHERE singleton=1
    """).fetchone()
    if runtime is None or runtime[0] not in (0, 1) or runtime[1:] != (False, True, 0):
        raise RuntimeError(f"opening cohort requires stopped, no-player, bootstrap-open tick-zero state (state 0 or 1): {runtime}")

    role = conn.execute("""
        SELECT pg_has_role(current_user,'sw_police_personnel_owner','MEMBER'),
               has_column_privilege('sw_police_personnel_owner','sw_runtime.state','singleton','UPDATE'),
               has_column_privilege('sw_police_personnel_owner','sw_runtime.state','world_tick','UPDATE'),
               has_column_privilege('sw_police_personnel_owner','sw_runtime.state','bootstrap_open','UPDATE'),
               has_table_privilege('sw_police_personnel_owner','sw_people.person','SELECT'),
               has_table_privilege('sw_police_personnel_owner','sw_people.population_state','SELECT'),
               has_table_privilege('sw_police_personnel_owner','sw_runtime.state','SELECT')
    """).fetchone()
    if role != (True, True, False, False, True, True, True):
        raise RuntimeError(f"BP06 owner/runtime access is not narrowly configured: {role}")

    state = conn.execute("""
        SELECT
          (SELECT count(*) FROM sw_police.personnel),
          (SELECT count(*) FROM sw_police.personnel_service_engagement),
          (SELECT count(*) FROM sw_police.personnel_service_event),
          (SELECT count(*) FROM sw_police.service_number_history),
          (SELECT count(*) FROM sw_police.personnel_supervision_link),
          (SELECT count(*) FROM sw_police.personnel_file_reference),
          (SELECT count(*) FROM sw_police.opening_personnel_cohort),
          (SELECT count(*) FROM sw_police.opening_personnel_cohort_member)
    """).fetchone()
    existing = conn.execute("""
        SELECT manifest_sha256,member_count
        FROM sw_police.opening_personnel_cohort
        WHERE cohort_code='OPENING-POLICE-500'
    """).fetchone()
    if existing:
        if existing != (payload["manifest_sha256"], 500) or state != (500,500,500,500,0,34,1,500):
            raise RuntimeError(f"existing BP06 cohort does not match the approved manifest: {existing}, {state}")
        already = True
    else:
        if state != (0,0,0,0,0,0,0,0):
            raise RuntimeError(f"BP06 must be empty before first opening cohort provisioning: {state}")
        already = False

    return {
        "database": db[0],
        "connected_role": db[1],
        "postgres_version_num": db[2],
        "database_bytes": db[3],
        "bp06_ledger": ledgers,
        "bp03_police_source_ref_matches": source_refs,
        "bp03_total_police_source_refs": total_police_refs,
        "runtime_state": runtime,
        "bp06_counts": state,
        "manifest_sha256": payload["manifest_sha256"],
        "academy_employee_count": payload["academy_employee_count"],
        "already_provisioned": already,
    }


def apply_cohort(conn: psycopg.Connection, payload: dict[str, Any], args: argparse.Namespace) -> dict[str, int]:
    with conn.transaction():
        before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        conn.execute("SET LOCAL ROLE sw_police_personnel_owner")
        result = conn.execute("""
            SELECT sw_police.provision_opening_personnel_cohort(
              %s::jsonb,%s,%s,%s,%s,%s
            )
        """, (
            json.dumps(payload["records"], separators=(",", ":")),
            "SW-OPENING-POLICE-PERSONNEL-COHORT-V1",
            args.actor_reference,
            args.authority_reference,
            args.approval_reference,
            payload["manifest_sha256"],
        )).fetchone()[0]
        after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        growth = max(0, after-before)
        if args.max_growth_bytes is not None and growth > args.max_growth_bytes:
            raise RuntimeError(
                f"BP06 cohort storage guard exceeded: {growth} bytes > {args.max_growth_bytes}; transaction rolled back"
            )
    return {"members_provisioned": result, "database_bytes_before": before,
            "database_bytes_after": after, "growth_bytes": growth}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--expected-database", default="neondb")
    parser.add_argument("--approval-reference", default="")
    parser.add_argument("--actor-reference", default="")
    parser.add_argument("--authority-reference", default="")
    parser.add_argument("--max-growth-bytes", type=int)
    args = parser.parse_args()

    if args.apply and not args.approval_reference.strip():
        raise SystemExit("--apply requires a non-empty approval reference")
    if args.apply and not (args.allow_disposable ^ args.allow_production):
        raise SystemExit("--apply requires exactly one of --allow-disposable or --allow-production")
    if args.allow_production and args.expected_database != "neondb":
        raise SystemExit("--allow-production is valid only for neondb")
    if args.allow_disposable and args.expected_database not in ("saltwater_test", "neondb_disposable"):
        raise SystemExit("--allow-disposable requires a disposable database name")
    if args.allow_production and args.max_growth_bytes is None:
        raise SystemExit("production cohort provisioning requires --max-growth-bytes")
    if args.max_growth_bytes is not None and args.max_growth_bytes < 0:
        raise SystemExit("--max-growth-bytes must be non-negative")
    if args.apply and (not args.actor_reference.strip() or not args.authority_reference.strip()):
        raise SystemExit("--apply requires explicit actor and authority references")

    payload = verify_manifest()
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")

    with psycopg.connect(dsn) as conn:
        with conn.transaction():
            conn.execute("SET TRANSACTION READ ONLY")
            report = read_only_preflight(conn, payload, args.expected_database)
        print(json.dumps({"stage": "read_only_preflight", **report}, sort_keys=True, default=str))
        if report["already_provisioned"]:
            print("BP06 opening cohort already exists and matches this exact manifest; idempotent no-op.")
            return
        if not args.apply:
            print("Read-only preflight passed. No BP06 personnel rows were written.")
            return
        if args.expected_database == "neondb" and not args.allow_production:
            raise SystemExit("production cohort import requires --allow-production")
        result = apply_cohort(conn, payload, args)
        with conn.transaction():
            conn.execute("SET TRANSACTION READ ONLY")
            post = read_only_preflight(conn, payload, args.expected_database)
        if not post["already_provisioned"]:
            raise RuntimeError("BP06 opening cohort postflight did not detect the committed cohort")
        print(json.dumps({"stage": "production_apply" if args.allow_production else "disposable_apply",
                          **result,"postflight":post}, sort_keys=True, default=str))


if __name__ == "__main__":
    main()
