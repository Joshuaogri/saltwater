#!/usr/bin/env python3
"""Deterministic Saltwater PostgreSQL migration runner.

Default mode is read-only verification. Applying migrations requires --apply.
The runner refuses legacy ledger rows without checksums; baseline adoption is a
separate, explicitly reviewed operation and is deliberately not automated here.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path

import psycopg

MIGRATION_RE = re.compile(r"^(?P<version>\d{4})_(?P<name>[a-z0-9_]+)\.sql$")
LOCK_KEY = 0x5357414C54574152  # "SWALTWAR"


@dataclass(frozen=True)
class Migration:
    version: int
    name: str
    path: Path
    checksum: str

    @property
    def filename(self) -> str:
        return self.path.name


def discover(directory: Path) -> list[Migration]:
    found: list[Migration] = []
    for path in sorted(directory.glob("*.sql")):
        match = MIGRATION_RE.fullmatch(path.name)
        if not match:
            raise ValueError(f"Invalid migration filename: {path.name}")
        raw = path.read_bytes()
        found.append(Migration(
            int(match.group("version")),
            match.group("name"),
            path,
            hashlib.sha256(raw).hexdigest(),
        ))
    versions = [m.version for m in found]
    if versions != list(range(1, len(versions) + 1)):
        raise ValueError(f"Migration versions must be contiguous from 0001; found {versions}")
    if len({m.name for m in found}) != len(found):
        raise ValueError("Migration names must be unique")
    return found


def select_migrations(migrations: list[Migration], through_version: int | None = None) -> list[Migration]:
    """Return the ordered migration prefix ending at an exact known version."""
    if through_version is None:
        return migrations
    if through_version < 1 or not any(m.version == through_version for m in migrations):
        raise ValueError(f"Unknown migration upper bound: {through_version:04d}")
    return [m for m in migrations if m.version <= through_version]


def unwrap_transaction(sql: str) -> str:
    """Remove only a single outer BEGIN/COMMIT pair; runner owns atomicity."""
    begin = re.match(r"\A((?:\s*--[^\n]*\n)*)\s*BEGIN\s*;", sql, re.IGNORECASE)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", sql, re.IGNORECASE)
    if not begin or not end or end.start() <= begin.end():
        raise ValueError("Each migration must have one outer BEGIN; ... COMMIT; wrapper")
    body = sql[begin.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", body, re.IGNORECASE | re.MULTILINE):
        raise ValueError("Nested transaction control is not permitted in migration body")
    return body


def ledger_rows(conn) -> list[tuple[int, str, str | None, str | None]]:
    has_fingerprint = has_fingerprint_column(conn)
    columns = "version, migration_name, checksum_sha256"
    if has_fingerprint:
        columns += ", schema_fingerprint_sha256"
    with conn.cursor() as cur:
        cur.execute(f"SELECT {columns} FROM sw_ops.schema_migration ORDER BY version")
        rows = cur.fetchall()
    if has_fingerprint:
        return rows
    return [(version, name, checksum, None) for version, name, checksum in rows]


def schema_fingerprint_catalogue(conn) -> list[list[object]]:
    """Return the exact catalogue rows used by the global migration fingerprint."""
    catalogue = []
    queries = [
        ("schemas", """
            SELECT nspname,COALESCE(nspacl::text,'')
            FROM pg_namespace
            WHERE left(nspname,3)='sw_' AND nspname NOT IN ('sw_geo','sw_property')
            ORDER BY nspname
        """),
        ( "relations", """
            SELECT n.nspname, c.relname, c.relkind,
                   c.relrowsecurity,c.relforcerowsecurity,COALESCE(c.relacl::text,''),
                   COALESCE(pg_get_viewdef(c.oid, true), '')
            FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE left(n.nspname,3)='sw_' AND n.nspname NOT IN ('sw_geo','sw_property')
              AND NOT (n.nspname='sw_runtime' AND c.relname='bp02_identity_map')
              AND c.relkind IN ('r','p','v','m','S')
            ORDER BY n.nspname,c.relname
        """),
        ( "columns", """
            SELECT n.nspname,c.relname,a.attnum,a.attname,
                   pg_catalog.format_type(a.atttypid,a.atttypmod),
                   a.attnotnull,COALESCE(pg_get_expr(d.adbin,d.adrelid),''),
                   a.attidentity,a.attgenerated
            FROM pg_attribute a
            JOIN pg_class c ON c.oid=a.attrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
            WHERE left(n.nspname,3)='sw_' AND n.nspname NOT IN ('sw_geo','sw_property')
              AND NOT (n.nspname='sw_runtime' AND c.relname='bp02_identity_map')
              -- The BP02 bridge owns its indexes too; pg_attribute exposes each
              -- index key as a separate relation and must not fingerprint it.
              AND NOT EXISTS (
                SELECT 1
                FROM pg_index bp02_idx
                JOIN pg_class bp02_table ON bp02_table.oid=bp02_idx.indrelid
                JOIN pg_namespace bp02_ns ON bp02_ns.oid=bp02_table.relnamespace
                WHERE bp02_idx.indexrelid=c.oid
                  AND bp02_ns.nspname='sw_runtime'
                  AND bp02_table.relname='bp02_identity_map'
              )
              AND a.attnum>0 AND NOT a.attisdropped
            ORDER BY n.nspname,c.relname,a.attnum
        """),
        ( "constraints", """
            SELECT n.nspname,c.relname,con.conname,con.contype,
                   pg_get_constraintdef(con.oid,true)
            FROM pg_constraint con
            JOIN pg_class c ON c.oid=con.conrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE left(n.nspname,3)='sw_' AND n.nspname NOT IN ('sw_geo','sw_property')
              AND NOT (n.nspname='sw_runtime' AND c.relname='bp02_identity_map')
            ORDER BY n.nspname,c.relname,con.conname
        """),
        ( "indexes", """
            SELECT schemaname,tablename,indexname,indexdef
            FROM pg_indexes
            WHERE left(schemaname,3)='sw_' AND schemaname NOT IN ('sw_geo','sw_property')
              AND NOT (schemaname='sw_runtime' AND tablename='bp02_identity_map')
            ORDER BY schemaname,tablename,indexname
        """),
        ( "routines", """
            SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),
                   p.prokind,COALESCE(p.proacl::text,''),pg_get_functiondef(p.oid)
            FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
            WHERE left(n.nspname,3)='sw_' AND n.nspname NOT IN ('sw_geo','sw_property') AND p.prokind IN ('f','p')
              AND NOT (n.nspname='sw_runtime' AND p.proname='resolve_bp02_location')
              -- Migration 0056 owns these additive BP02/person-name integration hooks.
              AND NOT (
                (n.nspname='sw_names' AND p.proname IN ('sync_geography_name','sync_person_name'))
                OR (n.nspname='sw_people' AND p.proname IN (
                  'validate_person_routine_location',
                  'validate_person_movement_locations',
                  'validate_person_name_completeness'
                ))
                OR (n.nspname='sw_police' AND p.proname='sync_recruit_person_name')
              )
            ORDER BY n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
        """),
        ( "triggers", """
            SELECT n.nspname,c.relname,t.tgname,t.tgenabled,pg_get_triggerdef(t.oid,true)
            FROM pg_trigger t
            JOIN pg_class c ON c.oid=t.tgrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE left(n.nspname,3)='sw_' AND n.nspname NOT IN ('sw_geo','sw_property') AND NOT t.tgisinternal
              AND NOT (n.nspname='sw_runtime' AND c.relname='bp02_identity_map')
              -- Exact trigger objects installed or replaced by migration 0056.
              AND NOT (
                (n.nspname='sw_people' AND c.relname='person'
                 AND t.tgname IN ('person_name_completeness_guard','person_name_registry_sync'))
                OR (n.nspname='sw_people' AND c.relname='person_routine'
                    AND t.tgname='person_routine_bp02_location_guard')
                OR (n.nspname='sw_people' AND c.relname='person_movement_event'
                    AND t.tgname='person_movement_bp02_location_guard')
                OR (n.nspname='sw_police' AND c.relname='personnel'
                    AND t.tgname='recruit_person_name_registry_sync')
              )
            ORDER BY n.nspname,c.relname,t.tgname
        """),
        ( "policies", """
            SELECT schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check
            FROM pg_policies
            WHERE left(schemaname,3)='sw_' AND schemaname NOT IN ('sw_geo','sw_property')
              AND NOT (schemaname='sw_runtime' AND tablename='bp02_identity_map')
            ORDER BY schemaname,tablename,policyname
        """),
    ]
    with conn.cursor() as cur:
        for label, query in queries:
            cur.execute(query)
            catalogue.append([label, cur.fetchall()])
    return catalogue


def schema_fingerprint_column_rows(conn) -> list[list[object]]:
    """Return exact global-fingerprint column rows for read-only drift diagnosis."""
    return next(rows for label, rows in schema_fingerprint_catalogue(conn) if label == "columns")


def schema_fingerprint_components(conn) -> dict[str, dict[str, object]]:
    """Return per-catalogue diagnostics without changing fingerprint semantics."""
    components = {}
    for label, rows in schema_fingerprint_catalogue(conn):
        payload = json.dumps(rows, ensure_ascii=False, separators=(',', ':'), default=str)
        components[label] = {
            "row_count": len(rows),
            "sha256": hashlib.sha256(payload.encode('utf-8')).hexdigest(),
        }
    return components


def schema_fingerprint(conn) -> str:
    """Hash schemas owned by this runner, excluding BP02 sw_geo and BP04 sw_property (separate ledgers)."""
    payload = json.dumps(
        schema_fingerprint_catalogue(conn),
        ensure_ascii=False, separators=(',', ':'), default=str
    )
    return hashlib.sha256(payload.encode('utf-8')).hexdigest()


def has_fingerprint_column(conn) -> bool:
    with conn.cursor() as cur:
        cur.execute("""
            SELECT EXISTS (
                SELECT 1 FROM information_schema.columns
                WHERE table_schema='sw_ops' AND table_name='schema_migration'
                  AND column_name='schema_fingerprint_sha256'
            )
        """)
        return cur.fetchone()[0]


def validate_ledger_rows(
    rows: list[tuple[int, str, str | None, str | None]],
    migrations: list[Migration],
) -> set[int]:
    """Validate every recorded identity/checksum and require a gap-free prefix."""
    by_version = {m.version: m for m in migrations}
    seen: set[int] = set()
    for version, name, checksum, _fingerprint in rows:
        migration = by_version.get(version)
        if migration is None:
            raise RuntimeError(f"Database has unknown migration version {version}")
        if name != migration.name:
            raise RuntimeError(
                f"Migration identity mismatch at {version}: database={name}, source={migration.name}"
            )
        if checksum is None:
            raise RuntimeError(
                f"Legacy migration {version:04d}_{name} has no checksum; "
                "verification stops pending an explicit baseline-adoption review"
            )
        if checksum.strip().lower() != migration.checksum:
            raise RuntimeError(f"Checksum drift for {migration.filename}")
        seen.add(version)
    if seen != set(range(1, max(seen, default=0) + 1)):
        raise RuntimeError("Database migration history contains a version gap")
    return seen


def verify(conn, migrations: list[Migration], allow_pending: bool = False) -> None:
    with conn.cursor() as cur:
        cur.execute("""
            SELECT to_regclass('sw_ops.schema_migration') IS NOT NULL
        """)
        if not cur.fetchone()[0]:
            raise RuntimeError("Migration ledger is absent; apply the foundation migration first")
    rows = ledger_rows(conn)
    seen = validate_ledger_rows(rows, migrations)
    pending = [m.path.name for m in migrations if m.version not in seen]
    if pending and not allow_pending:
        raise RuntimeError("Pending migrations: " + ", ".join(pending))
    if rows and has_fingerprint_column(conn):
        latest_fingerprint = rows[-1][3]
        actual_fingerprint = schema_fingerprint(conn)
        if not latest_fingerprint:
            raise RuntimeError("Latest migration has no schema fingerprint")
        if latest_fingerprint.strip().lower() != actual_fingerprint:
            raise RuntimeError("Live schema drift detected: catalogue fingerprint differs from latest migration")
    print(f"OK: {len(rows)} applied migrations; checksums match" +
          ("; live schema fingerprint matches" if rows and has_fingerprint_column(conn) else "") +
          (("; pending migrations: " + ", ".join(pending)) if pending else ""))




def apply(conn, migrations: list[Migration], through_version: int | None = None, *, allow_reviewed_fingerprint_drift: bool = False, approval_reference: str | None = None, target_project_id: str | None = None, target_branch_id: str | None = None) -> None:
    selected = select_migrations(migrations, through_version)
    with conn.cursor() as cur:
        cur.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT to_regclass('sw_ops.schema_migration') IS NOT NULL")
            ledger_exists = cur.fetchone()[0]
        if ledger_exists:
            # Validate the complete recorded history and live fingerprint before
            # executing any pending SQL. This prevents a later unknown/conflicting
            # ledger row from being discovered only after earlier migrations ran.
            if allow_reviewed_fingerprint_drift:
                applied = ledger_rows(conn)
                seen = validate_ledger_rows(applied, migrations)
                pending = [m.filename for m in migrations if m.version not in seen]
                if pending != ["0012_bp35_bp05_chief_term_event_interface.sql"]:
                    raise RuntimeError("Reviewed fingerprint-drift allowance is restricted to the single BP35 Chief-term checkpoint migration")
                if not approval_reference or not approval_reference.strip():
                    raise RuntimeError("Reviewed fingerprint-drift allowance requires an approval reference")
                if not has_fingerprint_column(conn):
                    raise RuntimeError("Reviewed fingerprint-drift allowance requires the global fingerprint ledger")
            else:
                verify(conn, migrations, allow_pending=True)
                applied = ledger_rows(conn)
        else:
            applied = []
        if through_version is not None and applied and applied[-1][0] > through_version:
            raise RuntimeError(
                f"Database is already at migration {applied[-1][0]:04d}, beyond requested upper bound {through_version:04d}"
            )
        by_version = {row[0]: row for row in applied}
        for migration in selected:
            existing = by_version.get(migration.version)
            if existing:
                _, name, checksum, fingerprint = existing
                if name != migration.name:
                    raise RuntimeError(f"Migration identity mismatch at {migration.version}")
                if checksum is None:
                    raise RuntimeError(
                        f"Legacy migration {migration.version:04d}_{name} has no checksum; "
                        "explicit baseline adoption is required before applying later migrations"
                    )
                if checksum.strip().lower() != migration.checksum:
                    raise RuntimeError(f"Checksum drift for {migration.filename}")
                continue

            expected = len(by_version) + 1
            if migration.version != expected:
                raise RuntimeError(f"Refusing out-of-order migration {migration.version}; expected {expected}")
            sql = unwrap_transaction(migration.path.read_text(encoding="utf-8"))
            print(f"Applying {migration.filename} ({len(migration.path.read_bytes())} source bytes)")
            with conn.transaction():
                if allow_reviewed_fingerprint_drift:
                    before_bytes = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                    conn.execute("SELECT set_config('sw_migration.approval_reference',%s,true)", (approval_reference,))
                    conn.execute("SELECT set_config('sw_migration.database_bytes_before',%s,true)", (str(before_bytes),))
                    conn.execute("SELECT set_config('sw_migration.target_project_id',%s,true)", (target_project_id or "misty-breeze-20463094",))
                    conn.execute("SELECT set_config('sw_migration.target_branch_id',%s,true)", (target_branch_id or "production",))
                with conn.cursor() as cur:
                    cur.execute(sql)
                    cur.execute("""
                        INSERT INTO sw_ops.schema_migration
                            (version, migration_name, checksum_sha256)
                        VALUES (%s, %s, %s)
                        ON CONFLICT (version) DO UPDATE
                        SET checksum_sha256 = EXCLUDED.checksum_sha256
                        WHERE sw_ops.schema_migration.migration_name = EXCLUDED.migration_name
                          AND sw_ops.schema_migration.checksum_sha256 IS NULL
                    """, (migration.version, migration.name, migration.checksum))
                    if has_fingerprint_column(conn):
                        fingerprint = schema_fingerprint(conn)
                        cur.execute("""
                            UPDATE sw_ops.schema_migration
                            SET schema_fingerprint_sha256 = %s
                            WHERE version = %s
                        """, (fingerprint, migration.version))
                    cur.execute("""
                        SELECT migration_name, checksum_sha256
                        FROM sw_ops.schema_migration WHERE version = %s
                    """, (migration.version,))
                    recorded = cur.fetchone()
                    if not recorded or recorded[0] != migration.name or recorded[1].strip() != migration.checksum:
                        raise RuntimeError(f"Ledger write did not verify for {migration.filename}")
            by_version[migration.version] = (migration.version, migration.name, migration.checksum, None)
        verify(conn, migrations, allow_pending=through_version is not None)
    finally:
        with conn.cursor() as cur:
            cur.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--migrations", default="db/migrations")
    parser.add_argument("--apply", action="store_true", help="apply pending migrations (never implied)")
    parser.add_argument("--through-version", type=int, help="apply only through this exact migration version; later migrations remain pending")
    parser.add_argument("--allow-pending", action="store_true", help="read-only verification may report unapplied migrations without failing")
    parser.add_argument("--fingerprint-components", action="store_true", help="print read-only per-component schema fingerprint diagnostics")
    parser.add_argument("--fingerprint-column-rows", action="store_true", help="print read-only exact column rows included in the global schema fingerprint")
    parser.add_argument("--allow-reviewed-fingerprint-drift", action="store_true",
                        help="apply only the BP35 Chief-term checkpoint after verifying its named owner prerequisites")
    parser.add_argument("--approval-reference", help="approval reference persisted in sw_core.database_operation")
    parser.add_argument("--target-project-id", default="misty-breeze-20463094")
    parser.add_argument("--target-branch-id", default="production")
    args = parser.parse_args()
    if not args.database_url:
        parser.error("DATABASE_URL or --database-url is required")
    if args.through_version is not None and not args.apply:
        parser.error("--through-version requires --apply")
    if args.allow_reviewed_fingerprint_drift and not args.apply:
        parser.error("--allow-reviewed-fingerprint-drift requires --apply")
    if args.allow_reviewed_fingerprint_drift and args.through_version is not None:
        parser.error("--allow-reviewed-fingerprint-drift cannot be combined with --through-version")
    if args.allow_reviewed_fingerprint_drift and (not args.approval_reference or not args.approval_reference.strip()):
        parser.error("--allow-reviewed-fingerprint-drift requires --approval-reference")
    if args.approval_reference and not args.allow_reviewed_fingerprint_drift:
        parser.error("--approval-reference is only valid with --allow-reviewed-fingerprint-drift")
    if (args.fingerprint_components or args.fingerprint_column_rows) and args.apply:
        parser.error("fingerprint diagnostics are read-only and cannot be combined with --apply")
    migrations = discover(Path(args.migrations))
    if not migrations:
        parser.error("No migrations found")
    try:
        with psycopg.connect(args.database_url, autocommit=True) as conn:
            if args.fingerprint_components:
                print(json.dumps(schema_fingerprint_components(conn), indent=2, sort_keys=True))
                return 0
            if args.fingerprint_column_rows:
                print(json.dumps(schema_fingerprint_column_rows(conn), indent=2, sort_keys=True, default=str))
                return 0
            if args.apply and args.allow_reviewed_fingerprint_drift:
                if conn.info.dbname != "neondb":
                    raise RuntimeError("Reviewed fingerprint-drift allowance is restricted to production database neondb")
                apply(conn, migrations, through_version=args.through_version,
                      allow_reviewed_fingerprint_drift=True,
                      approval_reference=args.approval_reference,
                      target_project_id=args.target_project_id,
                      target_branch_id=args.target_branch_id)
            elif args.apply:
                apply(conn, migrations, through_version=args.through_version)
            else:
                verify(conn, migrations, allow_pending=args.allow_pending)
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
