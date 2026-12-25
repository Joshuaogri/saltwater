#!/usr/bin/env python3
"""Read-only preflight and guarded installation of BP10 owner migrations."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
from pathlib import Path

import psycopg

from scripts.neon_target_guard import EXPECTED_DATABASE, verify_database, verify_provider_target

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp10"
OWNER = "sw_police_owner"
LEDGER = "sw_police.bp10_schema_migration"
LOCK_KEY = 1010
EXPECTED_MIGRATIONS = 24
DISPOSABLE_DATABASES = {"saltwater_test", "saltwater_bp10_test", "postgres", "neondb_disposable"}

REQUIRED_RELATIONS = (
    "sw_police.unit_deployment", "sw_police.unit_deployment_member",
    "sw_police.unit_membership", "sw_police.personnel_service_current",
    "sw_police.career_episode", "sw_police.unit_profile",
    "sw_police.unit_readiness", "sw_police.unit_resource_readiness",
    "sw_police.resource_vehicle_readiness", "sw_police.duty_roster_assignment",
    "sw_police.duty_shift_instance",
    "sw_geo.bp02_release", "sw_geo.bp02_node", "sw_geo.bp02_segment", "sw_geo.bp02_access_point",
    "sw_runtime.state", "sw_runtime.event_work", "sw_runtime.event_work_prerequisite",
    "sw_runtime.event_work_attempt", "sw_core.event_type", "sw_core.simulation_event",
    "sw_auth.session", "sw_auth.permission_grant",
    "sw_governance.authority_grant", "sw_governance.authority_grant_event", "sw_governance.governance_decision",
)
REQUIRED_FUNCTIONS = (
    "sw_auth.is_player_person_bound(integer)",
    "sw_auth.active_session_person(uuid)",
    "sw_auth.matching_permission_grants(uuid,text,text,text,timestamp with time zone)",
    "sw_geo.resolve_bp02_location_record(text)",
    "sw_runtime.lock_committed_world_tick(bigint)",
    "sw_hr.employment_availability_at_tick(bigint)",
    "sw_police.roster_assignment_attendance_at_tick(bigint)",
    "sw_runtime.submit_event_work(text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer)",
)

EVENT_WORK_FUNCTIONS = (
    "sw_runtime.submit_event_work(text,text,text,integer,integer,bigint,integer,text,text,text,text,bigint,uuid,text,integer)",
    "sw_runtime.add_event_prerequisite(bigint,bigint)",
    "sw_runtime.claim_due_event_work()",
    "sw_runtime.finish_event_work(bigint,uuid,boolean,text,text,bigint,boolean)",
)

def migration_files():
    paths = sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions = [int(path.name[:4]) for path in paths]
    if len(paths) != EXPECTED_MIGRATIONS or versions != list(range(1, EXPECTED_MIGRATIONS + 1)):
        raise RuntimeError(f"BP10 requires {EXPECTED_MIGRATIONS} contiguous migrations; found {versions}")
    return [(path, hashlib.sha256(path.read_bytes()).hexdigest()) for path in paths]

def migration_body(path: Path) -> str:
    sql = path.read_text(encoding="utf-8")
    sql = re.sub(r"(?m)^\s*BEGIN;\s*$", "", sql, count=1)
    sql = re.sub(r"(?m)^\s*COMMIT;\s*$", "", sql, count=1)
    return sql.strip()

def expected_objects(files):
    tables, views, functions = set(), set(), set()
    for path, _ in files:
        sql = path.read_text(encoding="utf-8")
        tables.update(m.group(1) for m in re.finditer(
            r"CREATE\s+(?:OR\s+REPLACE\s+)?TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?"
            r"([a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*)", sql, re.I))
        views.update(m.group(1) for m in re.finditer(
            r"CREATE\s+(?:OR\s+REPLACE\s+)?VIEW\s+"
            r"([a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*)", sql, re.I))
        functions.update(m.group(1) for m in re.finditer(
            r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+"
            r"([a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*)", sql, re.I))
    return sorted(tables), sorted(views), sorted(functions)

def require_owner_membership(conn):
    row = conn.execute(
        """
        SELECT pg_get_userbyid(n.nspowner),
               (current_user=%s OR pg_has_role(current_user,%s,'MEMBER'))
        FROM pg_namespace n WHERE n.nspname='sw_police'
        """, (OWNER, OWNER),
    ).fetchone()
    if not row or row[0] != OWNER or not row[1]:
        raise RuntimeError("connection cannot SET ROLE sw_police_owner or sw_police schema owner differs")

def require_prerequisites(conn):
    missing = [name for name in REQUIRED_RELATIONS
           .fetchone()[0]:
        raise RuntimeError("BP10 internal event writer must not be directly executable by game roles")

    count = conn.execute(f"SELECT count(*) FROM {LEDGER}").fetchone()[0]
    if count != len(files):
        raise RuntimeError(f"BP10 ledger incomplete: {count}/{len(files)}")
    return {
        "tables": len(tables),
        "views": len(views),
        "functions": len(functions),
        "bp12_incident_schema_available": conn.execute(
            "SELECT to_regclass('sw_incident.incident') IS NOT NULL"
        ).fetchone()[0],
        "operational_tables_empty": True,
    }

def preflight(conn, files):
    require_owner_membership(conn)
    with conn.transaction():
        conn.execute("SET LOCAL ROLE sw_police_owner")
        require_prerequisites(conn)
        rows = read_ledger(conn, files)
        schema = verify_schema(conn, files) if len(rows) == len(files) else None
        return {
            "applied": len(rows),
            "total": len(files),
            "pending_versions": list(range(len(rows) + 1, len(files) + 1)),
            "schema": schema,
        }

def apply(conn, files, args):
    require_owner_membership(conn)
    before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
    applied = []
    with conn.transaction():
        conn.execute("SELECT pg_advisory_xact_lock(%s)", (LOCK_KEY,))
        conn.execute("SET LOCAL ROLE sw_police_owner")
        require_prerequisites(conn)
        conn.execute(
            f"""
            CREATE TABLE IF NOT EXISTS {LEDGER} (
                version integer PRIMARY KEY CHECK (version > 0),
                migration_name text NOT NULL UNIQUE,
                checksum_sha256 text NOT NULL CHECK (checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                applied_at timestamptz NOT NULL DEFAULT clock_timestamp()
            )
            """
        )
        rows = read_ledger(conn, files)
        for version, (path, digest) in enumerate(files[len(rows):], start=len(rows) + 1):
            conn.execute(migration_body(path), prepare=False)
            conn.execute(
                f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES (%s,%s,%s)",
                (version, path.stem[5:], digest),
            )
            applied.append(version)
        schema = verify_schema(conn, files)
        after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        growth = after - before
        if args.max_growth_bytes is not None and growth > args.max_growth_bytes:
            raise RuntimeError(f"BP10 growth {growth} exceeds ceiling {args.max_growth_bytes}")
    return {
        "applied_versions": applied,
        "total": len(files),
        "database_bytes_before": before,
        "database_bytes_after": after,
        "growth_bytes": growth,
        "schema": schema,
    }

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--expected-database")
    parser.add_argument("--expected-database-bytes", type=int)
    parser.add_argument("--max-growth-bytes", type=int)
    parser.add_argument("--approval-reference")
    args = parser.parse_args()

    if args.allow_disposable and args.allow_production:
        parser.error("choose one target authorization")
    if args.apply and not (args.allow_disposable or args.allow_production):
        parser.error("--apply requires --allow-disposable or --allow-production")
    if args.apply and not args.approval_reference:
        parser.error("every BP10 apply requires --approval-reference")

    dsn = os.environ.get("DATABASE_URL") or os.environ.get("NEON_DATABASE_URL")
    if not dsn:
        raise RuntimeError("DATABASE_URL or NEON_DATABASE_URL is required")

    if args.allow_disposable:
        identity = verify_database(dsn, read_only=not args.apply)
        expected = args.expected_database or "saltwater_bp10_test"
        if identity.get("database") != expected or expected not in DISPOSABLE_DATABASES:
            raise RuntimeError("disposable database target mismatch")
    else:
        api_key = os.environ.get("NEON_API_KEY")
        if not api_key:
            raise RuntimeError("NEON_API_KEY is required for Neon production target verification")
        verify_provider_target(dsn, api_key)
        identity = verify_database(dsn, read_only=not args.apply)
        if identity.get("database") != EXPECTED_DATABASE:
            raise RuntimeError("Neon database identity mismatch")
        if args.apply:
            if not args.allow_production:
                raise RuntimeError("production apply requires --allow-production")
            if args.expected_database_bytes is None or args.max_growth_bytes is None:
                raise RuntimeError("production apply requires expected database bytes and growth ceiling")
            if identity.get("database_bytes") != args.expected_database_bytes:
                raise RuntimeError("production database size changed since reviewed preflight")

    files = migration_files()
    with psycopg.connect(dsn) as conn:
        report = apply(conn, files, args) if args.apply else preflight(conn, files)
    report.update({
        "target_database": identity.get("database"),
        "target_branch_id": identity.get("branch_id"),
        "approval_reference": args.approval_reference,
    })
    print(json.dumps(report, sort_keys=True, default=str))

if __name__ == "__main__":
    main()
