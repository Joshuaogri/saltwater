#!/usr/bin/env python3
"""Independent, checksum- and fingerprint-verified BP05 PostgreSQL migration runner.

Read-only verification is the default. Applying requires --apply and an
approval reference. Production additionally requires --allow-production.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
from dataclasses import dataclass
from pathlib import Path

import psycopg
from psycopg import sql

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp05"
MIGRATION_RE = re.compile(r"^(?P<version>\d{4})_(?P<name>[a-z0-9_]+)\.sql$")
LEDGER = "sw_police.bp05_schema_migration"
LOCK_KEY = 0x425030355343484D


@dataclass(frozen=True)
class Migration:
    version: int
    name: str
    path: Path
    checksum: str


def discover() -> list[Migration]:
    found = []
    for path in sorted(MIGRATION_DIR.glob("*.sql")):
        match = MIGRATION_RE.fullmatch(path.name)
        if not match:
            raise ValueError(f"Invalid BP05 migration filename: {path.name}")
        found.append(Migration(int(match.group("version")), match.group("name"),
                               path, hashlib.sha256(path.read_bytes()).hexdigest()))
    versions = [m.version for m in found]
    if versions != list(range(1, len(versions) + 1)):
        raise ValueError(f"BP05 versions must be contiguous from 0001; found {versions}")
    if len({m.name for m in found}) != len(found):
        raise ValueError("BP05 migration names must be unique")
    if not found:
        raise RuntimeError("No BP05 migrations discovered")
    return found


def unwrap_transaction(source: str) -> str:
    begin = re.match(r"\A((?:\s*--[^\n]*\n)*)\s*BEGIN\s*;", source, re.IGNORECASE)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", source, re.IGNORECASE)
    if not begin or not end or end.start() <= begin.end():
        raise ValueError("Each BP05 migration must have one outer BEGIN; ... COMMIT; wrapper")
    body = source[begin.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", body, re.IGNORECASE | re.MULTILINE):
        raise ValueError("Nested transaction control is not permitted")
    return body


def schema_fingerprint(conn) -> str:
    # Fingerprint only BP05-owned police objects. BP06/BP07/BP33/BP35/BP37
    # may add their own relations or consumer grants inside shared schemas;
    # those are verified by their owning migrations and must not look like
    # drift in BP05's independent migration ledger.
    owner = "(SELECT oid FROM pg_roles WHERE rolname='sw_police_owner')"
    queries = [
        ("schema", """SELECT nspname,pg_get_userbyid(nspowner)
                      FROM pg_namespace WHERE nspname='sw_police'"""),
        ("relations", f"""SELECT c.relname,pg_get_userbyid(c.relowner),c.relkind,c.relrowsecurity,
                                   c.relforcerowsecurity,COALESCE(pg_get_viewdef(c.oid,true),'')
                            FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                            WHERE n.nspname='sw_police' AND c.relname<>'bp05_schema_migration'
                              AND c.relowner={owner}
                              AND c.relkind IN ('r','p','v','m','S') ORDER BY c.relname"""),
        ("columns", f"""SELECT c.relname,a.attnum,a.attname,pg_catalog.format_type(a.atttypid,a.atttypmod),
                                 a.attnotnull,COALESCE(pg_get_expr(d.adbin,d.adrelid),''),
                                 a.attidentity,a.attgenerated
                          FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
                          JOIN pg_namespace n ON n.oid=c.relnamespace
                          LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
                          WHERE n.nspname='sw_police' AND c.relname<>'bp05_schema_migration'
                            AND c.relowner={owner}
                            AND c.relkind IN ('r','p','v','m','S')
                            AND a.attnum>0 AND NOT a.attisdropped
                          ORDER BY c.relname,a.attnum"""),
        ("constraints", f"""SELECT c.relname,con.conname,con.contype,pg_get_constraintdef(con.oid,true)
                              FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
                              JOIN pg_namespace n ON n.oid=c.relnamespace
                              WHERE n.nspname='sw_police' AND c.relowner={owner}
                              ORDER BY c.relname,con.conname"""),
        ("indexes", f"""SELECT i.tablename,i.indexname,i.indexdef FROM pg_indexes i
                          JOIN pg_class t ON t.relname=i.tablename
                          JOIN pg_namespace n ON n.oid=t.relnamespace
                          WHERE i.schemaname='sw_police' AND i.tablename<>'bp05_schema_migration'
                            AND n.nspname='sw_police' AND t.relowner={owner}
                          ORDER BY i.tablename,i.indexname"""),
        ("routines", f"""SELECT p.proname,pg_get_userbyid(p.proowner),
                                 pg_get_function_identity_arguments(p.oid),p.prokind,
                                 COALESCE(p.proacl::text,''),pg_get_functiondef(p.oid)
                          FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                          WHERE n.nspname='sw_police' AND p.proowner={owner}
                            AND p.prokind IN ('f','p')
                          ORDER BY p.proname,pg_get_function_identity_arguments(p.oid)"""),
        ("triggers", f"""SELECT c.relname,t.tgname,t.tgenabled,pg_get_triggerdef(t.oid,true)
                          FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
                          JOIN pg_namespace n ON n.oid=c.relnamespace
                          WHERE n.nspname='sw_police' AND c.relowner={owner}
                            AND NOT t.tgisinternal
                          ORDER BY c.relname,t.tgname"""),
        ("policies", f"""SELECT p.tablename,p.policyname,p.permissive,p.roles,p.cmd,p.qual,p.with_check
                          FROM pg_policies p JOIN pg_class c ON c.relname=p.tablename
                          JOIN pg_namespace n ON n.oid=c.relnamespace
                          WHERE p.schemaname='sw_police' AND n.nspname='sw_police'
                            AND c.relowner={owner}
                          ORDER BY p.tablename,p.policyname"""),
        ("required_extension", """SELECT e.extname,e.extversion,n.nspname
                                   FROM pg_extension e JOIN pg_namespace n ON n.oid=e.extnamespace
                                   WHERE e.extname='pgcrypto'"""),
    ]
    catalogue = []
    with conn.cursor() as cur:
        for label, query in queries:
            cur.execute(query)
            catalogue.append([label, cur.fetchall()])
    payload = json.dumps(catalogue, ensure_ascii=False, separators=(",", ":"), default=str)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def ledger_exists(conn) -> bool:
    return conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]


def read_ledger(conn):
    return conn.execute(
        f"SELECT version,migration_name,checksum_sha256,schema_fingerprint_sha256 "
        f"FROM {LEDGER} ORDER BY version"
    ).fetchall()


def validate_ledger_rows(rows, migrations: list[Migration]) -> set[int]:
    by_version = {m.version: m for m in migrations}
    seen = set()
    for version, name, checksum, _fingerprint in rows:
        migration = by_version.get(version)
        if migration is None:
            raise RuntimeError(f"BP05 ledger contains unknown migration version {version}")
        if name != migration.name:
            raise RuntimeError(f"BP05 migration identity mismatch at {version:04d}")
        if not checksum or checksum.strip().lower() != migration.checksum:
            raise RuntimeError(f"BP05 checksum drift for {migration.path.name}")
        seen.add(version)
    if seen != set(range(1, max(seen, default=0) + 1)):
        raise RuntimeError("BP05 migration history contains a version gap")
    return seen


def schema_has_objects(conn) -> bool:
    return conn.execute("""SELECT
        EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                WHERE n.nspname='sw_police' AND c.relkind IN ('r','p','v','m','S'))
        OR EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                  WHERE n.nspname='sw_police')""").fetchone()[0]


def verify(conn, migrations: list[Migration]) -> None:
    schema_exists = conn.execute(
        "SELECT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname='sw_police')"
    ).fetchone()[0]
    if not schema_exists:
        print(f"BP05 schema absent; {len(migrations)} migrations pending; read-only verification made no changes")
        return
    if not ledger_exists(conn):
        if schema_has_objects(conn):
            raise RuntimeError("sw_police contains objects but has no BP05 ledger; baseline adoption is not automatic")
        print(f"Empty sw_police schema has no ledger; {len(migrations)} migrations pending")
        return
    rows = read_ledger(conn)
    seen = validate_ledger_rows(rows, migrations)
    if rows:
        actual = schema_fingerprint(conn)
        if not rows[-1][3] or rows[-1][3].strip().lower() != actual:
            raise RuntimeError("BP05 live schema drift: catalogue fingerprint differs from latest ledger row")
    pending = [m.path.name for m in migrations if m.version not in seen]
    print(f"OK: {len(rows)} BP05 migrations applied; checksums and schema fingerprint match" +
          (("; pending: " + ", ".join(pending)) if pending else ""))


def ensure_owner_and_dependencies(conn) -> None:
    role_exists = conn.execute("SELECT to_regrole('sw_police_owner') IS NOT NULL").fetchone()[0]
    if not role_exists:
        conn.execute("""CREATE ROLE sw_police_owner NOLOGIN NOSUPERUSER NOCREATEDB
                        NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS""")
    profile = conn.execute("""SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,
                                      rolreplication,rolbypassrls,rolinherit
                               FROM pg_roles WHERE rolname='sw_police_owner'""").fetchone()
    if profile is None or any(profile):
        raise RuntimeError("sw_police_owner must be NOLOGIN, NOINHERIT and non-privileged")
    conn.execute("GRANT sw_police_owner TO CURRENT_USER")

    schema = conn.execute("""SELECT pg_get_userbyid(nspowner),
                                    to_regclass('sw_police.bp05_schema_migration') IS NOT NULL
                             FROM pg_namespace WHERE nspname='sw_police'""").fetchone()
    if schema is None:
        conn.execute("CREATE SCHEMA sw_police AUTHORIZATION sw_police_owner")
    else:
        owner, has_ledger = schema
        if owner != "sw_police_owner":
            if has_ledger or schema_has_objects(conn):
                raise RuntimeError("sw_police already contains objects but is not owned by sw_police_owner")
            conn.execute("ALTER SCHEMA sw_police OWNER TO sw_police_owner")

    runtime = conn.execute("""SELECT pg_get_userbyid(nspowner),
                                     to_regclass('sw_runtime.state') IS NOT NULL
                              FROM pg_namespace WHERE nspname='sw_runtime'""").fetchone()
    if runtime is None or not runtime[1]:
        raise RuntimeError("BP05 requires the existing sw_runtime.state singleton; it will not create a substitute")
    runtime_owner = runtime[0]
    can_assume_runtime_owner = conn.execute(
        "SELECT pg_has_role(current_user,%s,'MEMBER')", (runtime_owner,)
    ).fetchone()[0]
    if not can_assume_runtime_owner:
        raise RuntimeError(f"Current migration role cannot assume required runtime owner {runtime_owner}")
    conn.execute(sql.SQL("SET ROLE {}").format(sql.Identifier(runtime_owner)))
    conn.execute("GRANT USAGE ON SCHEMA sw_runtime TO sw_police_owner")
    conn.execute("GRANT SELECT ON TABLE sw_runtime.state TO sw_police_owner")
    # PostgreSQL row-locking SELECT clauses require UPDATE on at least one column.
    # singleton is an immutable key constrained to 1; no simulation-state column is writable.
    conn.execute("GRANT UPDATE (singleton) ON TABLE sw_runtime.state TO sw_police_owner")
    conn.execute("RESET ROLE")
    if not conn.execute("SELECT has_column_privilege('sw_police_owner','sw_runtime.state','singleton','UPDATE')").fetchone()[0]:
        raise RuntimeError("BP05 requires the narrowly scoped runtime singleton row-lock privilege")
    if not conn.execute("SELECT has_column_privilege('sw_police_owner','sw_runtime.state','last_event_id','UPDATE')").fetchone()[0]:
        raise RuntimeError("BP05 requires BP37's column-scoped last_event_id writer grant")
    for column in ("state","player_present","bootstrap_open","world_tick","calendar_day","minute_of_day","updated_at"):
        if conn.execute("SELECT has_column_privilege('sw_police_owner','sw_runtime.state',%s,'UPDATE')",(column,)).fetchone()[0]:
            raise RuntimeError(f"BP05 must not receive UPDATE on sw_runtime.state.{column}")

    extension = conn.execute("""SELECT n.nspname FROM pg_extension e
                                JOIN pg_namespace n ON n.oid=e.extnamespace
                                WHERE e.extname='pgcrypto'""").fetchone()
    if extension is None:
        conn.execute("CREATE EXTENSION pgcrypto WITH SCHEMA public")
    elif extension[0] != "public":
        raise RuntimeError(f"pgcrypto exists in {extension[0]!r}, expected public for BP05 search paths")

    conn.execute("SET ROLE sw_police_owner")
    if conn.execute("SELECT current_user").fetchone()[0] != "sw_police_owner":
        raise RuntimeError("Unable to assume sw_police_owner")


def bootstrap_ledger(conn) -> None:
    conn.execute(f"""CREATE TABLE IF NOT EXISTS {LEDGER} (
        version integer PRIMARY KEY CHECK(version>0),
        migration_name text NOT NULL UNIQUE,
        checksum_sha256 char(64) NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
        schema_fingerprint_sha256 char(64) NOT NULL CHECK(schema_fingerprint_sha256 ~ '^[0-9a-f]{{64}}$'),
        applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
    )""")


def apply(conn, migrations: list[Migration], through_version: int | None = None,
          max_growth_bytes: int | None = None) -> None:
    selected = migrations if through_version is None else [
        m for m in migrations if m.version <= through_version
    ]
    if through_version is not None and through_version not in {m.version for m in migrations}:
        raise ValueError(f"Unknown BP05 migration upper bound {through_version:04d}")
    size_before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
    ensure_owner_and_dependencies(conn)
    conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        # All pending BP05 migrations and their ledger rows commit as one unit.
        # A failed migration or storage-limit breach rolls back the entire BP05 batch.
        with conn.transaction():
            bootstrap_ledger(conn)
            rows = read_ledger(conn)
            seen = validate_ledger_rows(rows, migrations)
            if rows:
                actual = schema_fingerprint(conn)
                if not rows[-1][3] or rows[-1][3].strip().lower() != actual:
                    raise RuntimeError("BP05 live schema drift detected before applying pending migrations")
            for migration in selected:
                if migration.version in seen:
                    continue
                body = unwrap_transaction(migration.path.read_text(encoding="utf-8"))
                conn.execute(body, prepare=False)
                fingerprint = schema_fingerprint(conn)
                conn.execute(
                    f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256,schema_fingerprint_sha256) "
                    "VALUES (%s,%s,%s,%s)",
                    (migration.version,migration.name,migration.checksum,fingerprint),
                )
                seen.add(migration.version)
            verify(conn, migrations)
            size_after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
            growth = max(0, size_after - size_before)
            if max_growth_bytes is not None and growth > max_growth_bytes:
                raise RuntimeError(
                    f"BP05 storage guard exceeded: growth {growth} bytes > limit {max_growth_bytes} bytes; "
                    "all BP05 migrations were rolled back"
                )
        print(
            f"BP05 database size before={size_before} after={size_after} "
            f"growth={growth} bytes"
            + (f" limit={max_growth_bytes} bytes" if max_growth_bytes is not None else "")
        )
    finally:
        conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))



def refresh_upstream_fingerprint(conn, migrations: list[Migration], approval_reference: str, max_growth_bytes: int | None) -> None:
    """Record a reviewed upstream-owner ACL/schema delta before BP05 applies its own migrations."""
    before_bytes = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
    ensure_owner_and_dependencies(conn)
    if not ledger_exists(conn):
        raise RuntimeError("BP05 ledger is absent; upstream fingerprint reconciliation is not applicable")
    rows = read_ledger(conn)
    seen = validate_ledger_rows(rows, migrations)
    latest_version = rows[-1][0] if rows else 0
    if latest_version == 10 and seen == set(range(1, 11)):
        if conn.execute("SELECT to_regclass('sw_police.chief_term') IS NOT NULL").fetchone()[0]:
            raise RuntimeError("BP05 10-migration baseline unexpectedly contains Chief-term objects")
    elif latest_version == 12 and seen == set(range(1, 13)):
        # BP05 v12 exists before and after the separately-owned BP35 event-FK
        # checkpoint. Accept exactly zero or both expected FKs; reject partial.
        # Catalogue joins avoid requiring USAGE on sw_core before BP35 grants
        # that narrow interface to sw_police_owner.
        if not conn.execute("""
            SELECT
              EXISTS (
                SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                WHERE n.nspname='sw_police' AND c.relname='chief_term'
              )
              AND EXISTS (
                SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                WHERE n.nspname='sw_police' AND c.relname='chief_term_event'
              )
              AND (
                SELECT count(*)
                FROM pg_constraint con
                JOIN pg_class src ON src.oid=con.conrelid
                JOIN pg_namespace src_ns ON src_ns.oid=src.relnamespace
                JOIN pg_class dst ON dst.oid=con.confrelid
                JOIN pg_namespace dst_ns ON dst_ns.oid=dst.relnamespace
                WHERE src_ns.nspname='sw_police'
                  AND dst_ns.nspname='sw_core' AND dst.relname='simulation_event'
                  AND (
                    (src.relname='chief_term' AND con.conname='chief_term_source_event_fk')
                    OR
                    (src.relname='chief_term_event' AND con.conname='chief_term_event_source_event_fk')
                  )
                  AND con.contype='f'
              ) IN (0,2)
        """).fetchone()[0]:
            raise RuntimeError("BP05 v12 baseline has missing term tables or a partial BP35 event-FK checkpoint")
    elif latest_version == 19 and seen == set(range(1, 20)):
        # BP08 migrations 0005-0014 were applied after BP05 v19 and add
        # BP08-owned objects to the shared sw_police schema under the same
        # PostgreSQL owner. Reconcile only this exact, checksum-verified BP08
        # checkpoint; never accept an arbitrary v19 catalogue change.
        expected_bp08 = [
            "bp08_unit_membership_and_command_readers",
            "bp08_roster_eligibility_and_hr",
            "bp08_controlled_assignment_lifecycle",
            "bp08_capability_readiness_and_protected_roster_reader",
            "bp08_controlled_nonincident_deployment_orders",
            "bp08_opening_roster_plan_initialiser",
            "bp08_opening_personnel_allocation_ledger",
            "bp08_controlled_unit_resource_readiness",
            "bp08_reserve_personnel_category_support",
            "bp08_offline_tick_zero_roster_writers",
            "bp08_tick_zero_first_shift_work_rest_baseline",
            "bp08_unit_supervisor_roster_qualification_policy",
            "bp08_roster_eligibility_uses_authoritative_post_occupancy",
            "bp08_opening_dispatch_capability_requirements",
        ]
        bp08_rows = conn.execute(
            "SELECT version,migration_name,applied_at FROM sw_police.bp08_schema_migration ORDER BY version"
        ).fetchall()
        if [row[0] for row in bp08_rows] != list(range(1, 15)) or [row[1] for row in bp08_rows] != expected_bp08:
            raise RuntimeError("BP05 v19 reconciliation requires the exact contiguous BP08 1-14 migration checkpoint")
        bp05_applied_at = rows[-1][4] if len(rows[-1]) > 4 else conn.execute(
            "SELECT applied_at FROM sw_police.bp05_schema_migration WHERE version=19"
        ).fetchone()[0]
        if any(row[2] <= bp05_applied_at for row in bp08_rows[4:]):
            raise RuntimeError("BP05 v19 reconciliation requires BP08 migrations 0005-0014 to post-date BP05 v19")
        if not conn.execute("""
            SELECT to_regclass('sw_police.unit_membership') IS NOT NULL
               AND to_regclass('sw_police.unit_deployment') IS NOT NULL
               AND to_regclass('sw_police.duty_roster_plan') IS NOT NULL
               AND to_regclass('sw_police.unit_resource_readiness') IS NOT NULL
               AND to_regprocedure('sw_police.propose_unit_deployment_order(uuid,text,text,text,text,text,smallint,uuid[],text[],text,text,bigint,bigint,text,text)') IS NOT NULL
               AND to_regprocedure('sw_police.create_bp08_opening_roster_plan(text,uuid,text,text,integer,text,text)') IS NOT NULL
        """).fetchone()[0]:
            raise RuntimeError("BP05 v19 reconciliation found an incomplete BP08 1-14 object checkpoint")
    else:
        raise RuntimeError(f"Unexpected BP05 reconciliation state at version {latest_version}: {sorted(seen)}")
    actual = schema_fingerprint(conn)
    if rows[-1][3] and rows[-1][3].strip().lower() == actual.lower():
        print("BP05 fingerprint already current; no reconciliation write required")
        return
    with conn.transaction():
        conn.execute("""
            ALTER TABLE sw_police.bp05_schema_migration
              ADD COLUMN IF NOT EXISTS schema_fingerprint_reconciliation_ref text,
              ADD COLUMN IF NOT EXISTS schema_fingerprint_reconciled_at timestamptz
        """)
        conn.execute("""
            UPDATE sw_police.bp05_schema_migration
            SET schema_fingerprint_sha256=%s,
                schema_fingerprint_reconciliation_ref=%s,
                schema_fingerprint_reconciled_at=transaction_timestamp()
            WHERE version=%s
        """, (actual, approval_reference, latest_version))
        if conn.execute("SELECT count(*) FROM sw_police.bp05_schema_migration WHERE version=%s AND schema_fingerprint_sha256=%s AND schema_fingerprint_reconciliation_ref=%s",
                        (latest_version, actual, approval_reference)).fetchone()[0] != 1:
            raise RuntimeError("BP05 upstream fingerprint reconciliation did not verify")
        after_bytes = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        growth = max(0, after_bytes-before_bytes)
        if max_growth_bytes is not None and growth > max_growth_bytes:
            raise RuntimeError(f"BP05 fingerprint reconciliation growth {growth} exceeds ceiling {max_growth_bytes}; transaction rolled back")
    print(f"BP05 upstream fingerprint reconciled against reviewed owner migrations; approval={approval_reference}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--through-version", type=int)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--approval-reference")
    parser.add_argument("--max-growth-bytes", type=int)
    parser.add_argument("--refresh-fingerprint", action="store_true",
                        help="record a reviewed upstream-owner schema/ACL delta before BP05 migrations")
    args = parser.parse_args()
    if not args.dsn:
        parser.error("--dsn or DATABASE_URL is required")
    if args.allow_production and not args.apply:
        parser.error("--allow-production is valid only with --apply")
    if args.max_growth_bytes is not None and (not args.apply or args.max_growth_bytes < 0):
        parser.error("--max-growth-bytes requires --apply and a non-negative limit")
    if args.apply and not args.approval_reference:
        parser.error("--apply requires --approval-reference")
    if args.refresh_fingerprint and (not args.apply or not args.allow_production or args.expected_database != "neondb"):
        parser.error("--refresh-fingerprint requires --apply --allow-production --expected-database neondb")
    if args.refresh_fingerprint and args.through_version is not None:
        parser.error("--refresh-fingerprint cannot be combined with --through-version")
    if args.expected_database == "neondb" and args.apply and not args.allow_production:
        parser.error("Production Neon requires --allow-production explicitly")
    if args.allow_production and args.expected_database != "neondb":
        parser.error("--allow-production is valid only with --expected-database neondb")
    migrations = discover()
    with psycopg.connect(args.dsn, autocommit=True) as conn:
        actual = conn.info.dbname
        if actual != args.expected_database:
            raise RuntimeError(f"Connected database is {actual!r}, expected {args.expected_database!r}")
        if args.apply and args.refresh_fingerprint:
            refresh_upstream_fingerprint(conn, migrations, args.approval_reference, args.max_growth_bytes)
            print(f"BP05 fingerprint reconciliation approval reference: {args.approval_reference}")
        elif args.apply:
            apply(conn, migrations, args.through_version, args.max_growth_bytes)
            print(f"BP05 apply approval reference: {args.approval_reference}")
        else:
            verify(conn, migrations)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
