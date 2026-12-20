#!/usr/bin/env python3
"""BP06 local migration runner: read-only by default; disposable apply only."""
from __future__ import annotations

import argparse
import hashlib
import os
import re
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp06"
LEDGER = "sw_police.bp06_schema_migration"
LOCK_KEY = 0x425030365343484D


def migration_files():
    files = sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    if not files or [int(p.name[:4]) for p in files] != list(range(1, len(files) + 1)):
        raise RuntimeError("BP06 migrations must be contiguous from 0001")
    return [(p, hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]


def body(path: Path) -> str:
    source = path.read_text(encoding="utf-8")
    start = re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;", source, re.I)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", source, re.I)
    if not start or not end or end.start() <= start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    payload = source[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", payload, re.I | re.M):
        raise RuntimeError(f"{path.name}: nested transaction control")
    return payload


def ensure_roles(conn):
    for role in ("sw_police_owner", "sw_people_owner", "sw_police_personnel_owner"):
        exists = conn.execute("SELECT to_regrole(%s) IS NOT NULL", (role,)).fetchone()[0]
        if not exists:
            if role != "sw_police_personnel_owner":
                raise RuntimeError(f"required existing owner role {role} is absent")
            conn.execute("""CREATE ROLE sw_police_personnel_owner NOLOGIN NOSUPERUSER
                            NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS""")
        profile = conn.execute(
            "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
            "FROM pg_roles WHERE rolname=%s", (role,)
        ).fetchone()
        if profile is None or any(profile):
            raise RuntimeError(f"{role} must be NOLOGIN, NOINHERIT and non-privileged")
        conn.execute(psycopg.sql.SQL("GRANT {} TO CURRENT_USER").format(psycopg.sql.Identifier(role)))

    schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_police'"
    ).fetchone()
    if not schema or schema[0] != "sw_police_owner":
        raise RuntimeError("existing sw_police schema must remain owned by sw_police_owner")
    conn.execute("SET ROLE sw_police_owner")
    conn.execute("GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")

    people_schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_people'"
    ).fetchone()
    person_table = conn.execute("SELECT to_regclass('sw_people.person')").fetchone()[0]
    if not people_schema or people_schema[0] != "sw_people_owner" or person_table is None:
        raise RuntimeError("BP06 requires the existing BP03-owned sw_people.person table")
    conn.execute("SET ROLE sw_people_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_people TO sw_police_personnel_owner")
    conn.execute("GRANT REFERENCES ON TABLE sw_people.person TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")
    conn.execute("SET ROLE sw_police_personnel_owner")


def verify(conn, migrations):
    exists = conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]
    if not exists:
        print(f"BP06 ledger absent; {len(migrations)} migration(s) pending; read-only")
        return
    rows = conn.execute(
        f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
    ).fetchall()
    by_version = {int(p.name[:4]): (p, digest) for p, digest in migrations}
    if [r[0] for r in rows] != list(range(1, len(rows) + 1)):
        raise RuntimeError("BP06 ledger contains a version gap")
    for version, name, digest in rows:
        item = by_version.get(version)
        if item is None or item[0].stem[5:] != name or item[1] != digest:
            raise RuntimeError(f"BP06 migration checksum/identity mismatch at {version:04d}")
    pending = [p.name for p, _ in migrations if int(p.name[:4]) > len(rows)]
    print(f"BP06 ledger verified: {len(rows)} applied; pending={pending}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--approval-reference", default="")
    args = parser.parse_args()
    if args.apply and (not args.allow_disposable or not args.approval_reference.strip()):
        raise SystemExit("apply requires --allow-disposable and a non-empty approval reference")
    if not args.apply and args.allow_disposable:
        raise SystemExit("--allow-disposable is meaningful only with --apply")
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    migrations = migration_files()
    with psycopg.connect(dsn, autocommit=True) as conn:
        conn.execute("SET default_transaction_read_only = on")
        verify(conn, migrations)
        if not args.apply:
            return
        dbname = conn.execute("SELECT current_database()").fetchone()[0]
        if dbname not in ("postgres", "saltwater_test", "neondb_disposable"):
            raise SystemExit(f"refusing disposable apply to unexpected database {dbname!r}")
        conn.execute("SET default_transaction_read_only = off")
        ensure_roles(conn)
        conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
        try:
            if conn.execute("SELECT to_regclass(%s) IS NULL", (LEDGER,)).fetchone()[0]:
                conn.execute(f"""CREATE TABLE {LEDGER} (
                    version integer PRIMARY KEY,
                    migration_name text NOT NULL UNIQUE,
                    checksum_sha256 text NOT NULL,
                    applied_at timestamptz NOT NULL DEFAULT now()
                )""")
            for path, digest in migrations:
                version = int(path.name[:4])
                prior = conn.execute(
                    f"SELECT migration_name,checksum_sha256 FROM {LEDGER} WHERE version=%s",
                    (version,)
                ).fetchone()
                if prior:
                    if prior != (path.stem[5:], digest):
                        raise RuntimeError(f"BP06 checksum drift at {path.name}")
                    continue
                with conn.transaction():
                    conn.execute(body(path), prepare=False)
                    conn.execute(
                        f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                        (version, path.stem[5:], digest)
                    )
            verify(conn, migrations)
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))
            conn.execute("RESET ROLE")


if __name__ == "__main__":
    main()
