#!/usr/bin/env python3
"""BP32 owner migration runner: checksum-verified, read-only by default."""
from __future__ import annotations

import argparse
import hashlib
import os
import re
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp32"
LEDGER = "sw_training.bp32_schema_migration"
OWNER = "sw_training_owner"
LOCK_KEY = 0x425033325343484D
BP06_WRITER = "sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text)"
BP30_READER = "sw_governance.decision_authorises(text,text,text,text,text,bigint)"


def migration_files():
    files = sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions = [int(path.name[:4]) for path in files]
    if not files or versions != list(range(1, len(files) + 1)):
        raise RuntimeError(f"BP32 migrations must be contiguous from 0001; found {versions}")
    return [(path, hashlib.sha256(path.read_bytes()).hexdigest()) for path in files]


def body(path: Path) -> str:
    source = path.read_text(encoding="utf-8")
    start = re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;", source, re.I)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", source, re.I)
    if not start or not end or end.start() <= start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    payload = source[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", payload, re.I | re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return payload


def ensure_owner(conn, create_schema: bool):
    role = conn.execute(
        "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
        "FROM pg_roles WHERE rolname=%s", (OWNER,)
    ).fetchone()
    if role is None:
        raise RuntimeError("sw_training_owner must be pre-provisioned as a non-login owner role")
    if any(role):
        raise RuntimeError("sw_training_owner must be NOLOGIN, NOINHERIT and non-privileged")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')", (OWNER,)).fetchone()[0]:
        raise RuntimeError("migration principal must be a member of sw_training_owner")
    schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_training'"
    ).fetchone()
    if schema is None:
        if not create_schema:
            return False
        conn.execute("CREATE SCHEMA sw_training AUTHORIZATION sw_training_owner")
    elif schema[0] != OWNER:
        raise RuntimeError(f"sw_training schema owner mismatch: {schema[0]}")
    return True


def prerequisites(conn):
    checks = {
        "BP06 personnel": conn.execute("SELECT to_regclass('sw_police.personnel') IS NOT NULL").fetchone()[0],
        "BP06 qualification reference": conn.execute("SELECT to_regclass('sw_police.personnel_qualification_reference') IS NOT NULL").fetchone()[0],
        "BP06 qualification writer": conn.execute("SELECT to_regprocedure(%s) IS NOT NULL", (BP06_WRITER,)).fetchone()[0],
        "BP30 governance decisions": conn.execute("SELECT to_regclass('sw_governance.governance_decision') IS NOT NULL").fetchone()[0],
        "BP30 authority reader": conn.execute("SELECT to_regprocedure(%s) IS NOT NULL", (BP30_READER,)).fetchone()[0],
        "BP37 runtime state": conn.execute("SELECT to_regclass('sw_runtime.state') IS NOT NULL").fetchone()[0],
        "BP32 owner can read BP06 personnel": conn.execute("SELECT has_table_privilege(%s,'sw_police.personnel','SELECT')", (OWNER,)).fetchone()[0],
        "BP32 owner can reference BP06 personnel": conn.execute("SELECT has_table_privilege(%s,'sw_police.personnel','REFERENCES')", (OWNER,)).fetchone()[0],
        "BP32 owner can call BP06 writer": conn.execute("SELECT has_function_privilege(%s,%s,'EXECUTE')", (OWNER,BP06_WRITER)).fetchone()[0],
        "BP32 owner can reference BP30 decisions": conn.execute("SELECT has_table_privilege(%s,'sw_governance.governance_decision','REFERENCES')", (OWNER,)).fetchone()[0],
        "BP32 owner can call BP30 reader": conn.execute("SELECT has_function_privilege(%s,%s,'EXECUTE')", (OWNER,BP30_READER)).fetchone()[0],
        "BP32 owner can read runtime tick": conn.execute("SELECT has_table_privilege(%s,'sw_runtime.state','SELECT')", (OWNER,)).fetchone()[0],
        "BP32 owner can lock runtime singleton": conn.execute("SELECT has_column_privilege(%s,'sw_runtime.state','singleton','UPDATE')", (OWNER,)).fetchone()[0],
    }
    missing = [name for name, ok in checks.items() if not ok]
    if missing:
        raise RuntimeError("BP32 prerequisite/owner-grant barrier: " + "; ".join(missing))


def verify(conn, items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]:
        print(f"BP32 ledger absent; {len(items)} migration(s) pending; read_only=true")
        return
    rows = conn.execute(
        f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
    ).fetchall()
    if [row[0] for row in rows] != list(range(1, len(rows) + 1)):
        raise RuntimeError("BP32 migration ledger contains a version gap")
    for version, name, digest in rows:
        if version > len(items) or items[version - 1][0].stem[5:] != name or items[version - 1][1] != digest:
            raise RuntimeError(f"BP32 migration checksum/identity mismatch at {version:04d}")
    print(f"BP32 ledger verified: {len(rows)} applied; pending={[p.name for p,_ in items if int(p.name[:4])>len(rows)]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--expected-database", default="saltwater_test")
    parser.add_argument("--approval-reference", default="")
    parser.add_argument("--max-growth-bytes", type=int)
    args = parser.parse_args()
    if args.apply and not args.approval_reference.strip():
        raise SystemExit("--apply requires an approval reference")
    if args.apply and (args.allow_disposable == args.allow_production):
        raise SystemExit("choose exactly one of --allow-disposable or --allow-production")
    if args.allow_production and args.expected_database != "neondb":
        raise SystemExit("production target must be exactly neondb")
    if args.allow_production and args.max_growth_bytes is None:
        raise SystemExit("production apply requires a storage-growth ceiling")
    if not args.apply and (args.allow_disposable or args.allow_production or args.max_growth_bytes is not None):
        raise SystemExit("apply guards cannot be used without --apply")
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    items = migration_files()
    with psycopg.connect(dsn, autocommit=True) as conn:
        database = conn.execute("SELECT current_database()").fetchone()[0]
        if database != args.expected_database:
            raise SystemExit(f"connected to {database!r}, expected {args.expected_database!r}")
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
            if not ensure_owner(conn, create_schema=False):
                print(f"BP32 schema absent; {len(items)} migration(s) pending; read_only=true")
                return
            conn.execute("SET ROLE " + OWNER)
            prerequisites(conn)
            verify(conn, items)
            conn.execute("RESET ROLE")
            return
        if args.allow_disposable and database not in ("postgres", "saltwater_test", "neondb_disposable"):
            raise SystemExit(f"refusing disposable apply to {database!r}")
        if args.allow_production and database != "neondb":
            raise SystemExit("production target must be exactly neondb")
        before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        ensure_owner(conn, create_schema=True)
        conn.execute("SET ROLE " + OWNER)
        prerequisites(conn)
        conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
        try:
            with conn.transaction():
                if not conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]:
                    conn.execute(f"""CREATE TABLE {LEDGER}(
                      version integer PRIMARY KEY CHECK(version>0),
                      migration_name text NOT NULL UNIQUE,
                      checksum_sha256 char(64) NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
                      applied_at timestamptz NOT NULL DEFAULT transaction_timestamp()
                    )""")
                rows = conn.execute(f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version").fetchall()
                if [row[0] for row in rows] != list(range(1, len(rows) + 1)):
                    raise RuntimeError("BP32 migration ledger contains a version gap")
                for version, name, digest in rows:
                    if version > len(items) or items[version - 1][0].stem[5:] != name or items[version - 1][1] != digest:
                        raise RuntimeError(f"BP32 migration checksum mismatch at {version:04d}")
                applied = {row[0] for row in rows}
                for version, (path, digest) in enumerate(items, 1):
                    if version in applied:
                        continue
                    conn.execute(body(path), prepare=False)
                    conn.execute(
                        f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                        (version, path.stem[5:], digest),
                    )
                verify(conn, items)
                after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth = max(0, after - before)
                if args.max_growth_bytes is not None and growth > args.max_growth_bytes:
                    raise RuntimeError(f"BP32 growth {growth} exceeds ceiling {args.max_growth_bytes}; transaction rolled back")
            print(f"BP32 database bytes before={before} after={after} growth={growth}; approval={args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))
            conn.execute("RESET ROLE")


if __name__ == "__main__":
    main()
