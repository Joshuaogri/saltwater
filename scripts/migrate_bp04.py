#!/usr/bin/env python3
"""Independent, checksum- and fingerprint-verified BP04 PostgreSQL migration runner.

BP04 is applied only after global migrations 0001-0011 and BP02 geography.
Default mode verifies; --apply is required to write. Production requires an
additional explicit --allow-production flag.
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

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp04"
MIGRATION_RE = re.compile(r"^(?P<version>\d{4})_(?P<name>[a-z0-9_]+)\.sql$")
LOCK_KEY = 0x425030345343484D
LEDGER = "sw_property.bp04_schema_migration"


@dataclass(frozen=True)
class Migration:
    version: int
    name: str
    path: Path
    checksum: str

    @property
    def filename(self) -> str:
        return self.path.name


def discover(directory: Path = MIGRATION_DIR) -> list[Migration]:
    found = []
    for path in sorted(directory.glob("*.sql")):
        match = MIGRATION_RE.fullmatch(path.name)
        if not match:
            raise ValueError(f"Invalid BP04 migration filename: {path.name}")
        raw = path.read_bytes()
        found.append(Migration(int(match.group("version")), match.group("name"),
                               path, hashlib.sha256(raw).hexdigest()))
    versions = [m.version for m in found]
    if versions != list(range(1, len(versions) + 1)):
        raise ValueError(f"BP04 versions must be contiguous from 0001; found {versions}")
    if len({m.name for m in found}) != len(found):
        raise ValueError("BP04 migration names must be unique")
    return found


def select_migrations(migrations: list[Migration], through_version: int | None = None) -> list[Migration]:
    if through_version is None:
        return migrations
    if through_version < 1 or through_version not in {m.version for m in migrations}:
        raise ValueError(f"Unknown BP04 migration upper bound: {through_version:04d}")
    return [m for m in migrations if m.version <= through_version]


def unwrap_transaction(sql: str) -> str:
    begin = re.match(r"\A((?:\s*--[^\n]*\n)*)\s*BEGIN\s*;", sql, re.IGNORECASE)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", sql, re.IGNORECASE)
    if not begin or not end or end.start() <= begin.end():
        raise ValueError("Each BP04 migration must have one outer BEGIN; ... COMMIT; wrapper")
    body = sql[begin.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", body, re.IGNORECASE | re.MULTILINE):
        raise ValueError("Nested transaction control is not permitted")
    return body


def schema_fingerprint(conn) -> str:
    queries = [
        ("schema", """SELECT nspname,pg_get_userbyid(nspowner),COALESCE(nspacl::text,'') FROM pg_namespace
                       WHERE nspname='sw_property'"""),
        ("relations", """SELECT c.relname,pg_get_userbyid(c.relowner),c.relkind,c.relrowsecurity,c.relforcerowsecurity,
                                COALESCE(c.relacl::text,''),COALESCE(pg_get_viewdef(c.oid,true),'')
                         FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                         WHERE n.nspname='sw_property' AND c.relname<>'bp04_schema_migration'
                           AND c.relkind IN ('r','p','v','m','S') ORDER BY c.relname"""),
        ("columns", """SELECT c.relname,a.attnum,a.attname,pg_catalog.format_type(a.atttypid,a.atttypmod),
                              a.attnotnull,COALESCE(pg_get_expr(d.adbin,d.adrelid),''),
                              a.attidentity,a.attgenerated
                       FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
                       JOIN pg_namespace n ON n.oid=c.relnamespace
                       LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
                       WHERE n.nspname='sw_property' AND c.relname<>'bp04_schema_migration'
                         AND c.relkind IN ('r','p','v','m','S') AND a.attnum>0 AND NOT a.attisdropped
                       ORDER BY c.relname,a.attnum"""),
        ("constraints", """SELECT c.relname,con.conname,con.contype,pg_get_constraintdef(con.oid,true)
                           FROM pg_constraint con JOIN pg_class c ON c.oid=con.conrelid
                           JOIN pg_namespace n ON n.oid=c.relnamespace
                           WHERE n.nspname='sw_property' AND c.relname<>'bp04_schema_migration'
                           ORDER BY c.relname,con.conname"""),
        ("indexes", """SELECT tablename,indexname,indexdef FROM pg_indexes
                       WHERE schemaname='sw_property' AND tablename<>'bp04_schema_migration'
                       ORDER BY tablename,indexname"""),
        ("routines", """SELECT p.proname,pg_get_function_identity_arguments(p.oid),p.prokind,
                               COALESCE(p.proacl::text,''),pg_get_functiondef(p.oid)
                        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                        WHERE n.nspname='sw_property' AND p.prokind IN ('f','p')
                        ORDER BY p.proname,pg_get_function_identity_arguments(p.oid)"""),
        ("triggers", """SELECT c.relname,t.tgname,t.tgenabled,pg_get_triggerdef(t.oid,true)
                        FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
                        JOIN pg_namespace n ON n.oid=c.relnamespace
                        WHERE n.nspname='sw_property' AND NOT t.tgisinternal
                          AND c.relname<>'bp04_schema_migration' ORDER BY c.relname,t.tgname"""),
        ("policies", """SELECT tablename,policyname,permissive,roles,cmd,qual,with_check
                        FROM pg_policies WHERE schemaname='sw_property'
                          AND tablename<>'bp04_schema_migration' ORDER BY tablename,policyname"""),
    ]
    catalogue = []
    with conn.cursor() as cur:
        for label, query in queries:
            cur.execute(query)
            catalogue.append([label, cur.fetchall()])
    payload = json.dumps(catalogue, ensure_ascii=False, separators=(",", ":"), default=str)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def validate_ledger_rows(rows, migrations: list[Migration]) -> set[int]:
    by_version = {m.version: m for m in migrations}
    seen = set()
    for version, name, checksum, _fingerprint in rows:
        migration = by_version.get(version)
        if migration is None:
            raise RuntimeError(f"BP04 ledger contains unknown migration version {version}")
        if name != migration.name:
            raise RuntimeError(f"BP04 migration identity mismatch at {version:04d}")
        if not checksum or checksum.strip().lower() != migration.checksum:
            raise RuntimeError(f"BP04 checksum drift for {migration.filename}")
        seen.add(version)
    if seen != set(range(1, max(seen, default=0) + 1)):
        raise RuntimeError("BP04 migration history contains a version gap")
    return seen


def ledger_exists(conn) -> bool:
    with conn.cursor() as cur:
        cur.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,))
        return cur.fetchone()[0]


def read_ledger(conn):
    with conn.cursor() as cur:
        cur.execute(f"SELECT version,migration_name,checksum_sha256,schema_fingerprint_sha256 FROM {LEDGER} ORDER BY version")
        return cur.fetchall()


def verify(conn, migrations: list[Migration]) -> None:
    if not ledger_exists(conn):
        print(f"BP04 ledger absent; {len(migrations)} migrations pending; read-only verification made no changes")
        return
    rows = read_ledger(conn)
    seen = validate_ledger_rows(rows, migrations)
    if rows:
        actual = schema_fingerprint(conn)
        expected = rows[-1][3]
        if not expected or expected.strip().lower() != actual:
            raise RuntimeError("BP04 live schema drift: catalogue fingerprint differs from the latest BP04 ledger row")
    pending = [m.filename for m in migrations if m.version not in seen]
    print(f"OK: {len(rows)} BP04 migrations applied; checksums and schema fingerprint match" +
          (("; pending: " + ", ".join(pending)) if pending else ""))


def ensure_property_owner(conn, actual_database: str) -> None:
    has_owner = conn.execute("SELECT to_regrole('sw_property_owner') IS NOT NULL").fetchone()[0]
    if not has_owner:
        if actual_database == "neondb":
            raise RuntimeError("Production BP04 migration requires the pre-provisioned sw_property_owner role")
        conn.execute("CREATE ROLE sw_property_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS")
    profile = conn.execute("""SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,
                                      rolreplication,rolbypassrls,rolinherit
                               FROM pg_roles WHERE rolname='sw_property_owner'""").fetchone()
    if profile is None or any(profile):
        raise RuntimeError("sw_property_owner must be a NOLOGIN, NOINHERIT, non-privileged owner role")
    schema = conn.execute("""SELECT pg_get_userbyid(nspowner),
                                    to_regclass('sw_property.bp04_schema_migration') IS NOT NULL
                             FROM pg_namespace WHERE nspname='sw_property'""").fetchone()
    if schema is None:
        conn.execute("CREATE SCHEMA sw_property AUTHORIZATION sw_property_owner")
    else:
        owner, has_ledger = schema
        if has_ledger:
            if owner != "sw_property_owner":
                raise RuntimeError("sw_property schema is not owned by sw_property_owner")
        else:
            has_objects = conn.execute("""SELECT EXISTS (
                SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                WHERE n.nspname='sw_property' AND c.relkind IN ('r','p','v','m','S')
            )""").fetchone()[0]
            if has_objects:
                raise RuntimeError("sw_property already contains objects but has no BP04 ledger; baseline adoption is not automatic")
            conn.execute("ALTER SCHEMA sw_property OWNER TO sw_property_owner")
    conn.execute("SET ROLE sw_property_owner")


def bootstrap_ledger(conn) -> None:
    with conn.cursor() as cur:
        cur.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,))
        if cur.fetchone()[0]:
            return
        cur.execute(f"""CREATE TABLE {LEDGER} (
            version integer PRIMARY KEY CHECK (version>0),
            migration_name text NOT NULL UNIQUE,
            checksum_sha256 char(64) NOT NULL CHECK (checksum_sha256 ~ '^[0-9a-f]{{64}}

def apply(conn, migrations: list[Migration], through_version: int | None = None) -> None:
    selected = select_migrations(migrations, through_version)
    conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        with conn.transaction():
            bootstrap_ledger(conn)
        if ledger_exists(conn):
            rows = read_ledger(conn)
            seen = validate_ledger_rows(rows, migrations)
            if rows:
                actual = schema_fingerprint(conn)
                if not rows[-1][3] or rows[-1][3].strip().lower() != actual:
                    raise RuntimeError("BP04 live schema drift detected before applying pending migrations")
        else:
            seen = set()
        for migration in selected:
            if migration.version in seen:
                continue
            sql = migration.path.read_text(encoding="utf-8")
            body = unwrap_transaction(sql)
            with conn.transaction():
                conn.execute(body, prepare=False)
                fingerprint = schema_fingerprint(conn)
                conn.execute(
                    f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256,schema_fingerprint_sha256) VALUES (%s,%s,%s,%s)",
                    (migration.version,migration.name,migration.checksum,fingerprint),
                )
            seen.add(migration.version)
        verify(conn, migrations)
    finally:
        conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--through-version", type=int)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    args = parser.parse_args()
    if not args.dsn:
        parser.error("--dsn or DATABASE_URL is required")
    migrations = discover()
    if not migrations:
        raise RuntimeError("No BP04 migrations discovered")
    with psycopg.connect(args.dsn, autocommit=True) as conn:
        actual_database = conn.info.dbname
        if actual_database != args.expected_database:
            raise RuntimeError(f"Connected database is {actual_database!r}, expected {args.expected_database!r}")
        if args.allow_production and actual_database != "neondb":
            raise RuntimeError("--allow-production is valid only for the production database neondb")
        if actual_database == "neondb" and not args.allow_production:
            raise RuntimeError("Production BP04 migration is blocked; pass --allow-production only after explicit approval")
        if args.apply:
            ensure_property_owner(conn, actual_database)
            apply(conn, migrations, args.through_version)
        elif ledger_exists(conn):
            if not conn.execute("SELECT to_regrole('sw_property_owner') IS NOT NULL").fetchone()[0]:
                raise RuntimeError("BP04 ledger exists but sw_property_owner is missing")
            conn.execute("SET ROLE sw_property_owner")
            verify(conn, migrations)
        else:
            verify(conn, migrations)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"BP04 migration runner failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
),
            schema_fingerprint_sha256 char(64) NOT NULL CHECK (schema_fingerprint_sha256 ~ '^[0-9a-f]{{64}}

def apply(conn, migrations: list[Migration], through_version: int | None = None) -> None:
    selected = select_migrations(migrations, through_version)
    conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        with conn.transaction():
            bootstrap_ledger(conn)
        if ledger_exists(conn):
            rows = read_ledger(conn)
            seen = validate_ledger_rows(rows, migrations)
            if rows:
                actual = schema_fingerprint(conn)
                if not rows[-1][3] or rows[-1][3].strip().lower() != actual:
                    raise RuntimeError("BP04 live schema drift detected before applying pending migrations")
        else:
            seen = set()
        for migration in selected:
            if migration.version in seen:
                continue
            sql = migration.path.read_text(encoding="utf-8")
            body = unwrap_transaction(sql)
            with conn.transaction():
                conn.execute(body, prepare=False)
                fingerprint = schema_fingerprint(conn)
                conn.execute(
                    f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256,schema_fingerprint_sha256) VALUES (%s,%s,%s,%s)",
                    (migration.version,migration.name,migration.checksum,fingerprint),
                )
            seen.add(migration.version)
        verify(conn, migrations)
    finally:
        conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--through-version", type=int)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    args = parser.parse_args()
    if not args.dsn:
        parser.error("--dsn or DATABASE_URL is required")
    migrations = discover()
    if not migrations:
        raise RuntimeError("No BP04 migrations discovered")
    with psycopg.connect(args.dsn, autocommit=True) as conn:
        actual_database = conn.info.dbname
        if actual_database != args.expected_database:
            raise RuntimeError(f"Connected database is {actual_database!r}, expected {args.expected_database!r}")
        if actual_database == "neondb" and not args.allow_production:
            raise RuntimeError("Production BP04 migration is blocked; pass --allow-production only after explicit approval")
        if args.apply:
            apply(conn, migrations, args.through_version)
        else:
            verify(conn, migrations)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"BP04 migration runner failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
),
            applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
        )""")


def apply(conn, migrations: list[Migration], through_version: int | None = None) -> None:
    selected = select_migrations(migrations, through_version)
    conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        with conn.transaction():
            bootstrap_ledger(conn)
        if ledger_exists(conn):
            rows = read_ledger(conn)
            seen = validate_ledger_rows(rows, migrations)
            if rows:
                actual = schema_fingerprint(conn)
                if not rows[-1][3] or rows[-1][3].strip().lower() != actual:
                    raise RuntimeError("BP04 live schema drift detected before applying pending migrations")
        else:
            seen = set()
        for migration in selected:
            if migration.version in seen:
                continue
            sql = migration.path.read_text(encoding="utf-8")
            body = unwrap_transaction(sql)
            with conn.transaction():
                conn.execute(body, prepare=False)
                fingerprint = schema_fingerprint(conn)
                conn.execute(
                    f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256,schema_fingerprint_sha256) VALUES (%s,%s,%s,%s)",
                    (migration.version,migration.name,migration.checksum,fingerprint),
                )
            seen.add(migration.version)
        verify(conn, migrations)
    finally:
        conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--through-version", type=int)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    args = parser.parse_args()
    if not args.dsn:
        parser.error("--dsn or DATABASE_URL is required")
    migrations = discover()
    if not migrations:
        raise RuntimeError("No BP04 migrations discovered")
    with psycopg.connect(args.dsn, autocommit=True) as conn:
        actual_database = conn.info.dbname
        if actual_database != args.expected_database:
            raise RuntimeError(f"Connected database is {actual_database!r}, expected {args.expected_database!r}")
        if actual_database == "neondb" and not args.allow_production:
            raise RuntimeError("Production BP04 migration is blocked; pass --allow-production only after explicit approval")
        if args.apply:
            apply(conn, migrations, args.through_version)
        else:
            verify(conn, migrations)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"BP04 migration runner failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
