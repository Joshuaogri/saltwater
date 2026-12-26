#!/usr/bin/env python3
"""BP11 communications owner migration runner; read-only by default."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path

import psycopg
from psycopg import sql

from neon_target_guard import EXPECTED_DATABASE, verify_database, verify_provider_target

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp11"
OWNER = "sw_comms_owner"
LEDGER = "sw_comms.bp11_schema_migration"
LOCK_KEY = 0x425031315343484D
EXPECTED_MIGRATIONS = 17
DISPOSABLE_DATABASES = {"saltwater_bp11_test", "saltwater_test", "postgres", "neondb_disposable"}


def migration_files():
    paths = sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions = [int(path.name[:4]) for path in paths]
    if len(paths) != EXPECTED_MIGRATIONS or versions != list(range(1, EXPECTED_MIGRATIONS + 1)):
        raise RuntimeError(f"BP11 requires {EXPECTED_MIGRATIONS} contiguous migrations; found {versions}")
    return [(path, hashlib.sha256(path.read_bytes()).hexdigest()) for path in paths]


def migration_body(path: Path) -> str:
    source = path.read_text(encoding="utf-8")
    start = re.match(r"\A((?:\s*--[^\n]*\n)*)\s*BEGIN\s*;", source, re.I)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", source, re.I)
    if not start or not end or end.start() <= start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT wrapper")
    body = source[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", body, re.I | re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return body


def expected_objects(files):
    tables, views, functions = set(), set(), set()
    for path, _digest in files:
        source = path.read_text(encoding="utf-8")
        tables.update(match.group(1) for match in re.finditer(
            r"CREATE\s+(?:OR\s+REPLACE\s+)?TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?"
            r"(sw_comms\.[a-z_][a-z0-9_]*)", source, re.I))
        views.update(match.group(1) for match in re.finditer(
            r"CREATE\s+(?:OR\s+REPLACE\s+)?VIEW\s+(sw_comms\.[a-z_][a-z0-9_]*)",
            source, re.I))
        functions.update(match.group(1) for match in re.finditer(
            r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(sw_comms\.[a-z_][a-z0-9_]*)",
            source, re.I))
    return sorted(tables), sorted(views), sorted(functions)


def require_owner_membership(conn):
    role = conn.execute(
        "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
        "FROM pg_roles WHERE rolname=%s", (OWNER,)
    ).fetchone()
    if role is None or any(role):
        raise RuntimeError("sw_comms_owner must be a NOLOGIN, NOINHERIT, non-privileged owner role")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')", (OWNER,)).fetchone()[0]:
        raise RuntimeError("connected migration principal cannot assume sw_comms_owner")


def require_prerequisites(conn):
    relations = (
        "sw_runtime.state",
        "sw_police.unit_deployment",
        "sw_police.duty_roster_assignment",
        "sw_police.duty_shift_instance",
        "sw_police.personnel_service_current",
        "sw_police.unit_profile",
        "sw_police.unit_membership",
        "sw_police.career_episode",
        "sw_police.career_rank_assignment",
        "sw_police.rank_definition",
        "sw_police.unit_deployment_member",
        "sw_police.field_activity",
        "sw_police.resource_asset",
        "sw_police.digital_resource_catalog",
        "sw_police.bp09_communications_console",
        "sw_police.bp09_communications_channel",
        "sw_police.bp09_communications_recipient",
        "sw_police.bp09_communications_fallback",
        "sw_property.business",
        "sw_property.bp04_interagency_service_registry",
        "sw_people.person",
    )
    missing = [name for name in relations
               if conn.execute("SELECT to_regclass(%s)", (name,)).fetchone()[0] is None]
    for signature in (
        "sw_police.roster_slot_eligibility_at_tick(bigint)",
        "sw_police.digital_entitlement_allows(text,text,text,text,bigint)",
    ):
        if conn.execute("SELECT to_regprocedure(%s)", (signature,)).fetchone()[0] is None:
            missing.append(signature)
    if missing:
        raise RuntimeError("BP11 upstream owner dependencies missing: " + ", ".join(missing))

    schema_grants = ("sw_runtime", "sw_police", "sw_property", "sw_people")
    for schema in schema_grants:
        if not conn.execute(
            "SELECT has_schema_privilege(%s::name,%s::name,'USAGE')", (OWNER, schema)
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks USAGE on {schema}")
    required_select = (
        "sw_runtime.state", "sw_police.unit_deployment",
        "sw_police.bp09_communications_console", "sw_police.bp09_communications_channel",
        "sw_police.bp09_communications_recipient", "sw_police.bp09_communications_fallback",
        "sw_property.business", "sw_property.bp04_interagency_service_registry",
        "sw_people.person",
    )
    for relation in required_select:
        if not conn.execute(
            "SELECT has_table_privilege(%s::name,%s::text,'SELECT')", (OWNER, relation)
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks SELECT on {relation}")
    for relation in ("sw_property.business", "sw_people.person"):
        if not conn.execute(
            "SELECT has_table_privilege(%s::name,%s::text,'REFERENCES')", (OWNER, relation)
        ).fetchone()[0]:
            raise RuntimeError(f"{OWNER} lacks REFERENCES on {relation}")
    if not conn.execute("SELECT to_regprocedure('public.digest(bytea,text)') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("pgcrypto digest(bytea,text) is required for migration checksums")


def read_ledger(conn, files):
    if conn.execute("SELECT to_regclass(%s)", (LEDGER,)).fetchone()[0] is None:
        return []
    rows = conn.execute(
        f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
    ).fetchall()
    if [row[0] for row in rows] != list(range(1, len(rows) + 1)):
        raise RuntimeError("BP11 migration ledger contains a gap or duplicate version")
    for version, name, digest in rows:
        if version > len(files):
            raise RuntimeError("BP11 ledger is ahead of the repository source")
        path, expected = files[version - 1]
        if name != path.stem[5:] or digest.strip() != expected:
            raise RuntimeError(f"BP11 migration checksum/name mismatch at {version:04d}")
    return rows


def verify_schema(conn, files):
    tables, views, functions = expected_objects(files)
    schema_owner = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_comms'"
    ).fetchone()
    if not schema_owner or schema_owner[0] != OWNER:
        raise RuntimeError("sw_comms schema owner mismatch")
    for relation in tables + views:
        if conn.execute("SELECT to_regclass(%s)", (relation,)).fetchone()[0] is None:
            raise RuntimeError(f"BP11 relation missing: {relation}")
        owner = conn.execute(
            "SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid=to_regclass(%s)",
            (relation,),
        ).fetchone()[0]
        if owner != OWNER:
            raise RuntimeError(f"BP11 relation owner mismatch: {relation} owned by {owner}")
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
            raise RuntimeError(f"BP11 function missing or owner mismatch: {function}")
    for relation in tables:
        if conn.execute(f"SELECT count(*) FROM {relation}").fetchone()[0]:
            raise RuntimeError(f"BP11 migration unexpectedly seeded operational data in {relation}")
        for role in ("sw_game_command", "sw_game_readonly"):
            for privilege in ("INSERT", "UPDATE", "DELETE", "TRUNCATE"):
                if conn.execute(
                    "SELECT has_table_privilege(%s::name,%s::text,%s::text)",
                    (role, relation, privilege),
                ).fetchone()[0]:
                    raise RuntimeError(f"{role} has direct {privilege} on {relation}")
    count = conn.execute(f"SELECT count(*) FROM {LEDGER}").fetchone()[0]
    if count != len(files):
        raise RuntimeError(f"BP11 ledger incomplete: {count}/{len(files)}")
    return {
        "tables": len(tables), "views": len(views), "functions": len(functions),
        "operational_tables_empty": True,
        "bp12_incident_owner_available": conn.execute(
            "SELECT EXISTS (SELECT 1 FROM pg_catalog.pg_class c "
            "JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace "
            "WHERE n.nspname='sw_incident' AND c.relname='incident')"
        ).fetchone()[0],
        "bp38_retention_owner_available": conn.execute(
            "SELECT EXISTS (SELECT 1 FROM pg_catalog.pg_class c "
            "JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace "
            "WHERE n.nspname='sw_core' AND c.relname='current_record_retention_policy') "
            "AND EXISTS (SELECT 1 FROM pg_catalog.pg_class c "
            "JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace "
            "WHERE n.nspname='sw_core' AND c.relname='current_record_legal_hold')"
        ).fetchone()[0],
    }


def preflight(conn, files):
    require_owner_membership(conn)
    with conn.transaction():
        conn.execute("SET LOCAL ROLE " + OWNER)
        require_prerequisites(conn)
        rows = read_ledger(conn, files)
        schema = verify_schema(conn, files) if len(rows) == len(files) else None
        return {
            "applied": len(rows), "total": len(files),
            "pending_versions": list(range(len(rows) + 1, len(files) + 1)),
            "schema": schema,
        }


def apply(conn, files, args):
    require_owner_membership(conn)
    before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
    if args.expected_database_bytes is not None and before != args.expected_database_bytes:
        raise RuntimeError("database size changed since reviewed BP11 preflight")
    applied = []
    with conn.transaction():
        conn.execute("SELECT pg_advisory_xact_lock(%s)", (LOCK_KEY,))
        database_name = conn.execute("SELECT current_database()").fetchone()[0]
        principal = conn.execute(
            "SELECT current_user,session_user,rolsuper,has_database_privilege(current_user,current_database(),'CREATE') "
            "FROM pg_roles WHERE rolname=current_user"
        ).fetchone()
        print({"bp11_schema_bootstrap_principal": principal, "database": database_name})
        try:
            conn.execute(
                sql.SQL("GRANT CREATE ON DATABASE {} TO {}").format(
                    sql.Identifier(database_name), sql.Identifier(OWNER)
                )
            )
        except Exception as exc:
            raise RuntimeError(f"temporary CREATE grant for {OWNER} failed under {principal}") from exc
        if conn.execute("SELECT to_regnamespace('sw_comms') IS NULL").fetchone()[0]:
            try:
                conn.execute("CREATE SCHEMA sw_comms")
                conn.execute("ALTER SCHEMA sw_comms OWNER TO " + OWNER)
            except Exception as exc:
                raise RuntimeError(f"creating/transferring sw_comms schema failed under {principal}") from exc
        try:
            conn.execute(
                sql.SQL("REVOKE CREATE ON DATABASE {} FROM {}").format(
                    sql.Identifier(database_name), sql.Identifier(OWNER)
                )
            )
        except Exception as exc:
            raise RuntimeError(f"temporary CREATE revoke for {OWNER} failed under {principal}") from exc
        schema_owner = conn.execute(
            "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_comms'"
        ).fetchone()[0]
        if schema_owner != OWNER:
            raise RuntimeError("existing sw_comms schema is not owned by sw_comms_owner")
        conn.execute("SET LOCAL ROLE " + OWNER)
        require_prerequisites(conn)
        conn.execute(
            f"""CREATE TABLE IF NOT EXISTS {LEDGER} (
                version integer PRIMARY KEY CHECK(version>0),
                migration_name text NOT NULL UNIQUE,
                checksum_sha256 char(64) NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                applied_at timestamptz NOT NULL DEFAULT clock_timestamp()
            )"""
        )
        rows = read_ledger(conn, files)
        for version, (path, digest) in enumerate(files[len(rows):], start=len(rows) + 1):
            conn.execute(migration_body(path), prepare=False)
            conn.execute(
                f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                (version, path.stem[5:], digest),
            )
            applied.append(version)
        schema = verify_schema(conn, files)
        after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        growth = after - before
        if args.max_growth_bytes is not None and growth > args.max_growth_bytes:
            raise RuntimeError(f"BP11 database growth {growth} exceeds ceiling {args.max_growth_bytes}")
    return {
        "applied_versions": applied, "total": len(files),
        "database_bytes_before": before, "database_bytes_after": after,
        "growth_bytes": growth, "schema": schema,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--expected-database", default="saltwater_bp11_test")
    parser.add_argument("--expected-database-bytes", type=int)
    parser.add_argument("--max-growth-bytes", type=int)
    parser.add_argument("--approval-reference")
    args = parser.parse_args()
    if args.allow_disposable and args.allow_production:
        parser.error("choose one target authorization")
    if args.apply and not (args.allow_disposable or args.allow_production):
        parser.error("--apply requires --allow-disposable or --allow-production")
    if args.apply and not args.approval_reference:
        parser.error("--apply requires --approval-reference")
    if args.allow_production and (args.expected_database != EXPECTED_DATABASE
                                  or args.expected_database_bytes is None
                                  or args.max_growth_bytes is None):
        parser.error("production apply requires exact neondb, reviewed size baseline and growth ceiling")
    if not args.apply and (args.allow_disposable or args.allow_production or args.approval_reference):
        parser.error("apply guards and approval reference require --apply")

    dsn = os.environ.get("DATABASE_URL") or os.environ.get("NEON_DATABASE_URL")
    if not dsn:
        raise RuntimeError("DATABASE_URL or NEON_DATABASE_URL is required")
    if args.allow_disposable:
        with psycopg.connect(dsn, autocommit=True) as target_conn:
            if not args.apply:
                target_conn.execute("SET default_transaction_read_only=on")
            database, size = target_conn.execute(
                "SELECT current_database(),pg_database_size(current_database())"
            ).fetchone()
        identity = {"database": database, "database_bytes": size, "branch_id": None}
        if database != args.expected_database or database not in DISPOSABLE_DATABASES:
            raise RuntimeError("BP11 disposable database target mismatch")
    else:
        if args.allow_production:
            api_key = os.environ.get("NEON_API_KEY")
            if not api_key:
                raise RuntimeError("NEON_API_KEY is required for provider target attestation")
            verify_provider_target(dsn, api_key)
        identity = verify_database(dsn, read_only=not args.apply)
        if identity.get("database") != args.expected_database:
            raise RuntimeError("BP11 database identity mismatch")
        if args.allow_production and identity.get("database_bytes") != args.expected_database_bytes:
            raise RuntimeError("BP11 production database size changed since reviewed preflight")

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
    try:
        main()
    except Exception as exc:
        print(f"BP11 migration runner failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
