#!/usr/bin/env python3
"""Checksum-controlled BP03 SW-UNS person-verifier migration runner.

Default mode is read-only verification. --apply is required to write;
production additionally requires --allow-production and an approval reference.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
import sys
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp03"
LEDGER = "sw_people.bp03_schema_migration"
LOCK_KEY = 0x425030335357554E


def discover():
    found = []
    for path in sorted(MIGRATION_DIR.glob("*.sql")):
        match = re.fullmatch(r"(?P<version>\d{4})_(?P<name>[a-z0-9_]+)\.sql", path.name)
        if not match:
            raise RuntimeError(f"Invalid BP03 migration filename: {path.name}")
        found.append((int(match.group("version")), match.group("name"), path,
                      hashlib.sha256(path.read_bytes()).hexdigest()))
    if [row[0] for row in found] != list(range(1, len(found) + 1)):
        raise RuntimeError("BP03 migration versions must be contiguous from 0001")
    return found


def body(path: Path) -> str:
    sql = path.read_text(encoding="utf-8")
    begin = re.match(r"\A((?:\s*--[^\n]*\n)*)\s*BEGIN\s*;", sql, re.I)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", sql, re.I)
    if not begin or not end or end.start() <= begin.end():
        raise RuntimeError(f"{path.name} must have one outer BEGIN/COMMIT wrapper")
    payload = sql[begin.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", payload, re.I | re.M):
        raise RuntimeError(f"{path.name} contains nested transaction control")
    return payload


def assume_people_owner(conn):
    if not conn.execute("SELECT to_regrole('sw_people_owner') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("sw_people_owner is missing")
    if not conn.execute("SELECT pg_has_role(current_user,'sw_people_owner','MEMBER')").fetchone()[0]:
        raise RuntimeError("Connected role cannot assume sw_people_owner")


def ledger_exists(conn):
    return conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]


def read_rows(conn):
    conn.execute("SET ROLE sw_people_owner")
    try:
        return conn.execute(
            f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
        ).fetchall()
    finally:
        conn.execute("RESET ROLE")


def validate(rows, migrations):
    expected = {v: (name, checksum) for v, name, _path, checksum in migrations}
    seen = set()
    for version, name, checksum in rows:
        if version not in expected:
            raise RuntimeError(f"BP03 ledger has unknown migration version {version}")
        if (name, checksum.strip()) != expected[version]:
            raise RuntimeError(f"BP03 migration identity/checksum mismatch at {version:04d}")
        seen.add(version)
    if seen != set(range(1, max(seen, default=0) + 1)):
        raise RuntimeError("BP03 migration ledger contains a version gap")
    return seen


def apply(conn, migrations, through_version=None, *, expected_database_bytes=None,
          max_growth_bytes=None):
    conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        if expected_database_bytes is not None and before != expected_database_bytes:
            raise RuntimeError(
                f"production database size changed: expected {expected_database_bytes}, found {before}"
            )
        # Apply the selected pending BP03 migrations and ledger entries in one
        # transaction. Any migration or growth-limit failure rolls back the batch.
        with conn.transaction():
            conn.execute("SET LOCAL ROLE sw_people_owner")
            conn.execute(f"""CREATE TABLE IF NOT EXISTS {LEDGER} (
                version integer PRIMARY KEY CHECK (version>0),
                migration_name text NOT NULL UNIQUE,
                checksum_sha256 char(64) NOT NULL CHECK (checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
            )""")
            conn.execute("RESET ROLE")
            rows = read_rows(conn)
            seen = validate(rows, migrations)
            selected = [
                row for row in migrations
                if through_version is None or row[0] <= through_version
            ]
            applied_now = []
            for version, name, path, checksum in selected:
                if version in seen:
                    continue
                conn.execute(body(path), prepare=False)
                conn.execute("SET LOCAL ROLE sw_people_owner")
                conn.execute(
                    f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES (%s,%s,%s)",
                    (version, name, checksum),
                )
                conn.execute("RESET ROLE")
                applied_now.append(version)
            verify(conn, migrations, through_version=through_version)
            after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
            growth = max(0, after - before)
            if max_growth_bytes is not None and growth > max_growth_bytes:
                raise RuntimeError(
                    f"BP03 growth {growth} exceeds ceiling {max_growth_bytes}; entire BP03 batch rolled back"
                )
        print(
            f"BP03 database bytes before={before} after={after} growth={growth}; "
            f"applied={applied_now}; through={through_version}"
        )
    finally:
        conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def verify(conn, migrations, through_version=None):
    if not ledger_exists(conn):
        print(f"BP03 ledger absent; {len(migrations)} migration(s) pending; no changes made")
        return
    rows = read_rows(conn)
    seen = validate(rows, migrations)
    pending = [path.name for version, _name, path, _checksum in migrations
               if version not in seen and (through_version is None or version <= through_version)]
    scope = f" through_version={through_version}" if through_version is not None else ""
    print(f"BP03 SW-UNS migration ledger: {len(rows)} applied; pending={pending}; read_only=true{scope}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--approval-reference")
    parser.add_argument("--through-version", type=int, help="Apply/verify only migrations up to this version; ledger validation still recognises the full chain")
    parser.add_argument("--expected-database-bytes", type=int)
    parser.add_argument("--max-growth-bytes", type=int)
    args = parser.parse_args()
    if not args.dsn:
        parser.error("--dsn or DATABASE_URL is required")
    if args.allow_production and not args.apply:
        parser.error("--allow-production requires --apply")
    if args.allow_production and (args.expected_database_bytes is None or args.max_growth_bytes is None):
        parser.error("production apply requires exact expected database bytes and a growth ceiling")
    if not args.apply and (args.expected_database_bytes is not None or args.max_growth_bytes is not None):
        parser.error("database byte guards require --apply")
    if args.max_growth_bytes is not None and args.max_growth_bytes < 0:
        parser.error("--max-growth-bytes cannot be negative")
    if args.apply and not args.approval_reference:
        parser.error("--apply requires --approval-reference")
    migrations = discover()
    if args.through_version is not None and (args.through_version < 1 or args.through_version > len(migrations)):
        parser.error(f"--through-version must be between 1 and {len(migrations)}")
    if not migrations:
        raise RuntimeError("No BP03 migrations found")
    with psycopg.connect(args.dsn, autocommit=True) as conn:
        actual = conn.info.dbname
        if actual != args.expected_database:
            raise RuntimeError(f"Connected to {actual!r}; expected {args.expected_database!r}")
        if args.allow_production and actual != "neondb":
            raise RuntimeError("--allow-production is valid only for production neondb")
        if args.allow_production and not args.apply:
            raise RuntimeError("--allow-production is valid only with --apply")
        if actual == "neondb" and args.apply and not (args.allow_production and args.approval_reference):
            raise RuntimeError("Production BP03 apply requires --allow-production and an approval reference")
        assume_people_owner(conn)
        if args.apply:
            apply(conn, migrations, through_version=args.through_version,
                  expected_database_bytes=args.expected_database_bytes,
                  max_growth_bytes=args.max_growth_bytes)
        else:
            verify(conn, migrations, through_version=args.through_version)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"BP03 migration runner failed: {exc}", file=sys.stderr)
        diag = getattr(exc, "diag", None)
        if diag is not None:
            for field in ("context", "statement_position", "internal_position", "internal_query", "schema_name", "table_name", "column_name", "constraint_name"):
                value = getattr(diag, field, None)
                if value:
                    print(f"BP03 database diagnostic {field}: {value}", file=sys.stderr)
        raise SystemExit(1)
