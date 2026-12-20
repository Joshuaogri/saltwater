#!/usr/bin/env python3
"""Checksum-controlled BP01 SW-UNS owner-adapter migration runner.

The BP01 extension runs after BP04. Default mode is read-only verification;
--apply is required to write. Production additionally requires
--allow-production and an explicit approval reference.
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
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp01"
LEDGER = "sw_names.bp01_schema_migration"
LOCK_KEY = 0x425030315357554E


def discover():
    found = []
    for path in sorted(MIGRATION_DIR.glob("*.sql")):
        match = re.fullmatch(r"(?P<version>\d{4})_(?P<name>[a-z0-9_]+)\.sql", path.name)
        if not match:
            raise RuntimeError(f"Invalid BP01 migration filename: {path.name}")
        found.append((int(match.group("version")), match.group("name"), path,
                      hashlib.sha256(path.read_bytes()).hexdigest()))
    if [row[0] for row in found] != list(range(1, len(found) + 1)):
        raise RuntimeError("BP01 migration versions must be contiguous from 0001")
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


def assume_names_owner(conn):
    if not conn.execute("SELECT to_regrole('sw_names_owner') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("sw_names_owner is missing")
    if not conn.execute("SELECT pg_has_role(current_user,'sw_names_owner','MEMBER')").fetchone()[0]:
        raise RuntimeError("Connected role cannot assume sw_names_owner")


def ledger_exists(conn):
    return conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]


def read_rows(conn):
    conn.execute("SET ROLE sw_names_owner")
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
            raise RuntimeError(f"BP01 ledger has unknown migration version {version}")
        if (name, checksum.strip()) != expected[version]:
            raise RuntimeError(f"BP01 migration identity/checksum mismatch at {version:04d}")
        seen.add(version)
    if seen != set(range(1, max(seen, default=0) + 1)):
        raise RuntimeError("BP01 migration ledger contains a version gap")
    return seen


def apply(conn, migrations):
    conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        with conn.transaction():
            conn.execute("SET LOCAL ROLE sw_names_owner")
            conn.execute(f"""CREATE TABLE IF NOT EXISTS {LEDGER} (
                version integer PRIMARY KEY CHECK (version>0),
                migration_name text NOT NULL UNIQUE,
                checksum_sha256 char(64) NOT NULL CHECK (checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
            )""")
        rows = read_rows(conn)
        seen = validate(rows, migrations)
        for version, name, path, checksum in migrations:
            if version in seen:
                continue
            with conn.transaction():
                conn.execute(body(path), prepare=False)
                conn.execute("SET LOCAL ROLE sw_names_owner")
                conn.execute(
                    f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES (%s,%s,%s)",
                    (version, name, checksum),
                )
        verify(conn, migrations)
    finally:
        conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def verify(conn, migrations):
    if not ledger_exists(conn):
        print(f"BP01 ledger absent; {len(migrations)} migration(s) pending; no changes made")
        return
    rows = read_rows(conn)
    seen = validate(rows, migrations)
    pending = [path.name for version, _name, path, _checksum in migrations if version not in seen]
    print(f"BP01 SW-UNS migration ledger: {len(rows)} applied; pending={pending}; read_only=true")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dsn", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--approval-reference")
    args = parser.parse_args()
    if not args.dsn:
        parser.error("--dsn or DATABASE_URL is required")
    if args.allow_production and not args.apply:
        parser.error("--allow-production requires --apply")
    if args.apply and not args.approval_reference:
        parser.error("--apply requires --approval-reference")
    migrations = discover()
    if not migrations:
        raise RuntimeError("No BP01 migrations found")
    with psycopg.connect(args.dsn, autocommit=True) as conn:
        actual = conn.info.dbname
        if actual != args.expected_database:
            raise RuntimeError(f"Connected to {actual!r}; expected {args.expected_database!r}")
        if actual == "neondb" and not (args.apply and args.allow_production and args.approval_reference):
            raise RuntimeError("Production BP01 migration is blocked without explicit approval")
        if args.allow_production and actual != "neondb":
            raise RuntimeError("--allow-production is valid only for production neondb")
        assume_names_owner(conn)
        if args.apply:
            apply(conn, migrations)
        else:
            verify(conn, migrations)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"BP01 migration runner failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
