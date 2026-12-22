#!/usr/bin/env python3
"""Guarded BP15/BP16 persistence migration runner.

Read-only verification is the default. Writes are disposable-only; this runner
cannot target Neon production. BP15 owns case identity/chronology, BP16 owns
investigation snapshots and typed specialist owner snapshots.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[1]
BP15_DIR = ROOT / "db" / "domain-migrations" / "bp15"
BP16_DIR = ROOT / "db" / "domain-migrations" / "bp16"
BP15_LEDGER = "sw_police.bp15_schema_migration"
BP16_LEDGER = "sw_police.bp16_schema_migration"
LOCK_KEY = 0x425031364D494752
MIGRATION_RE = re.compile(r"^(?P<version>\d{4})_(?P<name>[a-z0-9_]+)\.sql$")


def discover(directory: Path):
    found = []
    for path in sorted(directory.glob("*.sql")):
        match = MIGRATION_RE.fullmatch(path.name)
        if not match:
            raise RuntimeError(f"Invalid migration filename: {path.name}")
        found.append((int(match.group("version")), match.group("name"), path,
                      hashlib.sha256(path.read_bytes()).hexdigest()))
    versions = [item[0] for item in found]
    if versions != list(range(1, len(versions) + 1)):
        raise RuntimeError(f"{directory.name} versions must be contiguous from 0001: {versions}")
    if not found:
        raise RuntimeError(f"No migrations found in {directory}")
    return found


def body(path: Path) -> str:
    source = path.read_text(encoding="utf-8")
    start = re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;", source, re.I)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", source, re.I)
    if not start or not end or end.start() <= start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    result = source[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", result, re.I | re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return result


def require_owner(conn, role: str):
    profile = conn.execute(
        "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
        "FROM pg_roles WHERE rolname=%s", (role,)
    ).fetchone()
    if profile is None or any(profile):
        raise RuntimeError(f"{role} must exist as NOLOGIN, NOINHERIT and non-privileged")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')", (role,)).fetchone()[0]:
        raise RuntimeError(f"migration principal is not a member of {role}; no role grant is issued")


def verify_ledger(conn, ledger: str, items, owner: str, domain_objects: tuple[str, ...]):
    conn.execute(f"SET ROLE {owner}")
    try:
        exists = conn.execute("SELECT to_regclass(%s) IS NOT NULL", (ledger,)).fetchone()[0]
        if not exists:
            existing = [name for name in domain_objects
                        if conn.execute("SELECT to_regclass(%s) IS NOT NULL",
                                        (f"sw_police.{name}",)).fetchone()[0]]
            if existing:
                raise RuntimeError(
                    f"{ledger} is absent while owned objects already exist: {existing}; baseline adoption is blocked"
                )
            return set()
        rows = conn.execute(
            f"SELECT version,migration_name,checksum_sha256 FROM {ledger} ORDER BY version"
        ).fetchall()
        if [row[0] for row in rows] != list(range(1, len(rows) + 1)):
            raise RuntimeError(f"{ledger} has a version gap")
        by_version = {item[0]: item for item in items}
        for version, name, checksum in rows:
            item = by_version.get(version)
            if item is None or item[1] != name or item[3] != checksum:
                raise RuntimeError(f"{ledger} identity/checksum mismatch at {version:04d}")
        return {row[0] for row in rows}
    finally:
        conn.execute("RESET ROLE")


def create_ledger(conn, ledger: str, owner: str):
    conn.execute(f"SET ROLE {owner}")
    conn.execute(
        f"""CREATE TABLE IF NOT EXISTS {ledger}(
          version integer PRIMARY KEY CHECK(version>0),
          migration_name text NOT NULL UNIQUE,
          checksum_sha256 text NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{{64}}$'),
          applied_at timestamptz NOT NULL DEFAULT now()
        )"""
    )
    conn.execute("RESET ROLE")


def apply_item(conn, item, ledger: str, owner: str):
    version, name, path, checksum = item
    conn.execute(f"SET ROLE {owner}")
    with conn.transaction():
        conn.execute(body(path), prepare=False)
        conn.execute(
            f"INSERT INTO {ledger}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
            (version, name, checksum),
        )
    conn.execute("RESET ROLE")
    print(f"applied {path.name} checksum={checksum}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--expected-database", default="saltwater_bp16_test")
    parser.add_argument("--approval-reference", default="")
    args = parser.parse_args()

    if args.apply:
        if not args.allow_disposable:
            raise SystemExit("BP15/BP16 writes are disposable-only; --allow-disposable is required")
        if args.expected_database != "saltwater_bp16_test":
            raise SystemExit("BP15/BP16 apply is restricted to saltwater_bp16_test")
        if not args.approval_reference.strip():
            raise SystemExit("--apply requires a non-empty approval reference")
    elif args.allow_disposable or args.approval_reference:
        raise SystemExit("apply guards cannot be supplied without --apply")

    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    bp15 = discover(BP15_DIR)
    bp16 = discover(BP16_DIR)

    with psycopg.connect(dsn, autocommit=True) as conn:
        database = conn.execute("SELECT current_database()").fetchone()[0]
        if database != args.expected_database:
            raise SystemExit(f"connected to {database}, expected {args.expected_database}")
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
        require_owner(conn, "sw_police_owner")
        require_owner(conn, "sw_police_investigation_owner")
        schema_owner = conn.execute(
            "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_police'"
        ).fetchone()
        if not schema_owner or schema_owner[0] != "sw_police_owner":
            raise RuntimeError("sw_police schema must remain owned by sw_police_owner")
        for role in ("sw_game_command", "sw_game_readonly"):
            if not conn.execute("SELECT to_regrole(%s) IS NOT NULL", (role,)).fetchone()[0]:
                raise RuntimeError(f"required game role {role} is absent")

        if args.apply:
            conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
            try:
                conn.execute("SET ROLE sw_police_owner")
                conn.execute("GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_investigation_owner")
                conn.execute("GRANT USAGE ON SCHEMA sw_police TO sw_game_command,sw_game_readonly")
                conn.execute("RESET ROLE")
                create_ledger(conn, BP15_LEDGER, "sw_police_owner")
                create_ledger(conn, BP16_LEDGER, "sw_police_investigation_owner")

                applied15 = verify_ledger(conn, BP15_LEDGER, bp15, 'sw_police_owner', ('case_record','case_event'))
                applied16 = verify_ledger(conn, BP16_LEDGER, bp16, 'sw_police_investigation_owner', ('investigation_record','investigation_event','investigation_specialist_owner_record','investigation_specialist_owner_event'))
                for item in bp15[:2]:
                    if item[0] not in applied15:
                        apply_item(conn, item, BP15_LEDGER, "sw_police_owner")
                applied15 = verify_ledger(conn, BP15_LEDGER, bp15, 'sw_police_owner', ('case_record','case_event'))

                conn.execute("SET ROLE sw_police_owner")
                conn.execute("GRANT SELECT,REFERENCES ON TABLE sw_police.case_record TO sw_police_investigation_owner")
                conn.execute("RESET ROLE")
                if 1 not in applied16:
                    apply_item(conn, bp16[0], BP16_LEDGER, "sw_police_investigation_owner")
                conn.execute("SET ROLE sw_police_investigation_owner")
                conn.execute("GRANT SELECT ON TABLE sw_police.investigation_record TO sw_police_owner")
                conn.execute("RESET ROLE")

                applied15 = verify_ledger(conn, BP15_LEDGER, bp15, 'sw_police_owner', ('case_record','case_event'))
                if 3 not in applied15:
                    apply_item(conn, bp15[2], BP15_LEDGER, "sw_police_owner")
                applied16 = verify_ledger(conn, BP16_LEDGER, bp16, 'sw_police_investigation_owner', ('investigation_record','investigation_event','investigation_specialist_owner_record','investigation_specialist_owner_event'))
                for item in bp16[1:]:
                    if item[0] not in applied16:
                        apply_item(conn, item, BP16_LEDGER, "sw_police_investigation_owner")
                applied15 = verify_ledger(conn, BP15_LEDGER, bp15, 'sw_police_owner', ('case_record','case_event'))
                applied16 = verify_ledger(conn, BP16_LEDGER, bp16, 'sw_police_investigation_owner', ('investigation_record','investigation_event','investigation_specialist_owner_record','investigation_specialist_owner_event'))
                if applied15 != {1, 2, 3} or applied16 != {1, 2}:
                    raise RuntimeError(f"incomplete final ledgers: BP15={sorted(applied15)} BP16={sorted(applied16)}")
                print(f"BP15 3/3 and BP16 2/2 installed on disposable database {database}; approval={args.approval_reference}")
            finally:
                conn.execute("RESET ROLE")
                conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))
        else:
            applied15 = verify_ledger(conn, BP15_LEDGER, bp15, 'sw_police_owner', ('case_record','case_event'))
            applied16 = verify_ledger(conn, BP16_LEDGER, bp16, 'sw_police_investigation_owner', ('investigation_record','investigation_event','investigation_specialist_owner_record','investigation_specialist_owner_event'))
            print(f"read-only: BP15 {len(applied15)}/3; BP16 {len(applied16)}/2")
            print("BP39 checkpoint-binding functions are a separate dependency and are not claimed installed.")


if __name__ == "__main__":
    main()
