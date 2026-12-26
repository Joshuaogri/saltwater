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
EXPECTED_MIGRATIONS = 29
DISPOSABLE_DATABASES = {"saltwater_test", "saltwater_bp10_test", "postgres", "neondb_disposable"}

REQUIRED_RELATIONS = (
    "sw_police.unit_deployment", "sw_police.unit_deployment_member", "sw_police.unit_deployment_resource",
    "sw_police.dispatch_route_update_queue", "sw_police.dispatch_route_update_acknowledgement",
    "sw_police.unit_membership", "sw_police.personnel_service_current",
    "sw_police.career_episode", "sw_police.unit_profile",
    "sw_police.unit_readiness", "sw_police.unit_resource_readiness",
    "sw_police.resource_vehicle_readiness", "sw_police.duty_roster_assignment",
    "sw_police.duty_shift_instance",
    "sw_geo.bp02_release", "sw_geo.bp02_node", "sw_geo.bp02_segment", "sw_geo.bp02_access_point", "sw_geo.bp02_address",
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
    "sw_police.record_dispatch_route_assessment(uuid,integer,text,text,bigint,jsonb,text)",
    "sw_police.record_dispatch_route_correction(uuid,integer,text,text,bigint,jsonb,text,text,text,text,text,text)",
    "sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,text,bigint)",
    "sw_police.acknowledge_dispatch_route_update(uuid,text,text,text,bigint)",
)

def migration_files(through_version=None):
    paths = sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions = [int(path.name[:4]) for path in paths]
    if len(paths) != EXPECTED_MIGRATIONS or versions != list(range(1, EXPECTED_MIGRATIONS + 1)):
        raise RuntimeError(f"BP10 requires {EXPECTED_MIGRATIONS} contiguous migrations; found {versions}")
    files = [(path, hashlib.sha256(path.read_bytes()).hexdigest()) for path in paths]
    if through_version is not None:
        if through_version < 1 or through_version > len(files):
            raise RuntimeError(f"invalid BP10 through-version: {through_version}")
        files = files[:through_version]
    return files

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
               if conn.execute("SELECT to_regclass(%s)", (name,)).fetchone()[0] is None]
    missing += [name for name in REQUIRED_FUNCTIONS
                if conn.execute("SELECT to_regprocedure(%s)", (name,)).fetchone()[0] is None]
    if missing:
        raise RuntimeError("BP10 upstream prerequisites missing: " + ", ".join(missing))
    for signature in REQUIRED_FUNCTIONS:
        if not conn.execute(
            "SELECT has_function_privilege(%s::name,%s::text,'EXECUTE')",
            (OWNER, signature),
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks EXECUTE on {signature}")
    for signature in (
        "sw_runtime.add_event_prerequisite(bigint,bigint)",
        "sw_runtime.claim_due_event_work()",
        "sw_runtime.finish_event_work(bigint,uuid,boolean,text,text,bigint,boolean)",
    ):
        if not conn.execute("SELECT to_regprocedure(%s)", (signature,)).fetchone()[0]:
            raise RuntimeError(f"BP35 event-work function missing: {signature}")

    for ledger, expected in (
        ("sw_geo.bp02_schema_migration", 8),
        ("sw_police.bp08_schema_migration", 17),
        ("sw_police.bp09_schema_migration", 26),
        ("sw_incident.bp12_schema_migration", 5),
        ("sw_governance.bp30_schema_migration", 6),
        ("sw_core.bp35_schema_migration", 9),
        ("sw_runtime.bp37_schema_migration", 22),
        ("sw_auth.bp42_schema_migration", 10),
    ):
        row = conn.execute(f"SELECT count(*),COALESCE(max(version),0) FROM {ledger}").fetchone()
        if row != (expected, expected):
            raise RuntimeError(f"{ledger} must be {expected}/{expected}; found {row[0]}/{row[1]}")

    for schema in ("sw_auth", "sw_geo", "sw_runtime", "sw_core", "sw_governance", "sw_hr"):
        if not conn.execute(
            "SELECT has_schema_privilege(%s::name,%s::name,'USAGE')", (OWNER, schema)
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks USAGE on {schema}")
    for table in (
        "sw_geo.bp02_release", "sw_geo.bp02_node", "sw_geo.bp02_segment",
        "sw_geo.bp02_access_point", "sw_auth.session", "sw_core.simulation_event",
    ):
        if not conn.execute(
            "SELECT has_table_privilege(%s::name,%s::text,'REFERENCES')", (OWNER, table)
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks REFERENCES on {table}")
    for table in (
        "sw_geo.bp02_release", "sw_geo.bp02_node", "sw_geo.bp02_segment",
        "sw_geo.bp02_access_point", "sw_governance.authority_grant",
        "sw_governance.authority_grant_event", "sw_governance.governance_decision",
        "sw_runtime.state", "sw_core.event_type", "sw_core.simulation_event",
    ):
        if not conn.execute(
            "SELECT has_table_privilege(%s::name,%s::text,'SELECT')", (OWNER, table)
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks SELECT on {table}")
    if conn.execute(
        "SELECT has_table_privilege(%s::name,'sw_auth.session','SELECT') "
        "OR has_table_privilege(%s::name,'sw_auth.principal','SELECT')",
        (OWNER, OWNER),
    ).fetchone()[0]:
        raise RuntimeError("BP42 private principal/session SELECT must remain denied")
    for table in ("sw_core.event_type", "sw_core.simulation_event"):
        if not conn.execute(
            "SELECT has_table_privilege(%s::name,%s::text,'INSERT')", (OWNER, table)
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks INSERT on {table}")

    if conn.execute("SELECT to_regclass(%s)", (LEDGER,)).fetchone()[0] is None:
        tables, _, _ = expected_objects(migration_files())
        existing = [t for t in tables if conn.execute("SELECT to_regclass(%s)", (t,)).fetchone()[0]]
        if existing:
            raise RuntimeError("BP10 relations exist without a migration ledger: " + ", ".join(existing))

def require_bp11_prerequisites(conn):
    if conn.execute("SELECT to_regclass('sw_comms.bp11_schema_migration')").fetchone()[0] is None:
        raise RuntimeError("BP10 migration 0025 requires the installed BP11 communications ledger")
    ledger = conn.execute(
        "SELECT count(*),COALESCE(max(version),0) FROM sw_comms.bp11_schema_migration"
    ).fetchone()
    if ledger != (17, 17):
        raise RuntimeError(f"BP11 communications ledger must be 17/17 before BP10 0025; found {ledger[0]}/{ledger[1]}")
    for relation in (
        "sw_comms.operator_console_session", "sw_comms.contact",
        "sw_comms.contact_event", "sw_comms.message",
        "sw_comms.message_recipient", "sw_comms.interagency_request",
        "sw_comms.service_outage", "sw_property.bp04_interagency_service_registry",
        "sw_police.bp09_communications_console",
        "sw_police.bp09_communications_channel",
        "sw_police.bp09_communications_recipient",
        "sw_police.bp09_communications_fallback",
    ):
        if conn.execute("SELECT to_regclass(%s)", (relation,)).fetchone()[0] is None:
            raise RuntimeError(f"BP10 0025 dependency missing: {relation}")
    for schema in ("sw_comms", "sw_property"):
        if not conn.execute(
            "SELECT has_schema_privilege('sw_police_owner',%s,'USAGE')", (schema,)
        ).fetchone()[0]:
            raise RuntimeError(f"sw_police_owner lacks USAGE on {schema}")
    if not conn.execute(
        "SELECT has_table_privilege('sw_police_owner','sw_property.bp04_interagency_service_registry','SELECT')"
    ).fetchone()[0]:
        raise RuntimeError("BP10 0025 requires BP04-owned service registry SELECT grant")


def read_ledger(conn, files):
    if conn.execute("SELECT to_regclass(%s)", (LEDGER,)).fetchone()[0] is None:
        return []
    rows = conn.execute(
        f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
    ).fetchall()
    if [row[0] for row in rows] != list(range(1, len(rows) + 1)):
        raise RuntimeError("BP10 migration ledger has a gap or duplicate version")
    for row, (path, digest) in zip(rows, files):
        if row[1] != path.stem[5:] or row[2].strip() != digest:
            raise RuntimeError(f"BP10 migration checksum/name mismatch at version {row[0]}")
    if len(rows) > len(files):
        raise RuntimeError("BP10 ledger is ahead of repository migration source")
    return rows

def verify_schema(conn, files):
    tables, views, functions = expected_objects(files)
    for relation in tables + views:
        if conn.execute("SELECT to_regclass(%s)", (relation,)).fetchone()[0] is None:
            raise RuntimeError(f"BP10 relation missing: {relation}")
        if relation.startswith("sw_police."):
            owner = conn.execute(
                "SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid=to_regclass(%s)",
                (relation,),
            ).fetchone()[0]
            if owner != OWNER:
                raise RuntimeError(f"BP10 relation owner mismatch: {relation} owned by {owner}")
    for function in functions:
        schema, name = function.split(".", 1)
        row = conn.execute(
            """
            SELECT count(*),bool_and(pg_get_userbyid(p.proowner)=%s)
            FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
            WHERE n.nspname=%s AND p.proname=%s
            """, (OWNER, schema, name),
        ).fetchone()
        if not row[0] or not row[1]:
            raise RuntimeError(f"BP10 function missing or owner mismatch: {function}")

    for relation in tables:
        if relation.startswith("sw_police.") and conn.execute(
            f"SELECT count(*) FROM {relation}"
        ).fetchone()[0]:
            raise RuntimeError(f"BP10 migration unexpectedly seeded operational rows in {relation}")
        if relation.startswith("sw_police."):
            for role in ("sw_game_command", "sw_game_readonly"):
                for privilege in ("INSERT", "UPDATE", "DELETE", "TRUNCATE"):
                    if conn.execute(
                        "SELECT has_table_privilege(%s::name,%s::text,%s::text)",
                        (role, relation, privilege),
                    ).fetchone()[0]:
                        raise RuntimeError(f"{role} has direct {privilege} on {relation}")

    for signature in (
        "sw_police.start_field_activity(uuid,uuid,text,text,text,text,text,text,bigint)",
        "sw_police.resolve_patrol_access_node(text,bigint)",
        "sw_police.roster_assignment_attendance_at_tick(bigint)",
    ):
        if not conn.execute(
            "SELECT has_function_privilege('sw_game_command'::name,%s::text,'EXECUTE')",
            (signature,),
        ).fetchone()[0]:
            raise RuntimeError(f"sw_game_command cannot execute {signature}")
    if not conn.execute(
        "SELECT has_function_privilege('sw_game_readonly'::name,"
        "'sw_police.roster_assignment_attendance_at_tick(bigint)'::text,'EXECUTE')"
    ).fetchone()[0]:
        raise RuntimeError("sw_game_readonly cannot execute BP08 attendance evidence reader")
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
        if len(files) >= 25:
            require_bp11_prerequisites(conn)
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
        if len(files) >= 25:
            require_bp11_prerequisites(conn)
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
    parser.add_argument("--through-version", type=int)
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

    files = migration_files(args.through_version)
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
