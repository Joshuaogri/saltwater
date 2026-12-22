"""Read-only reconciliation checks against a disposable production-equivalent DB.

Set SALTWATER_DISPOSABLE_DATABASE_URL only for a disposable PostgreSQL clone.
This test refuses Neon hosts and the production database name. It never applies SQL.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
from urllib.parse import urlparse

import pytest

from scripts.validate_migration_inventory import validate

ROOT = Path(__file__).resolve().parents[2]
INVENTORY = ROOT / "docs/production/migration-reconciliation-inventory-2026-12-17.json"


def test_inventory_covers_repository_migrations():
    assert validate() == []


def _exists(conn, assertion: str) -> bool:
    kind, _, name = assertion[1:].partition(":")
    if not _:
        kind, name = "object", assertion[1:]
    if kind == "column":
        schema, table, column = name.split(".", 2)
        return conn.execute(
            """SELECT EXISTS (
                 SELECT 1 FROM information_schema.columns
                 WHERE table_schema=%s AND table_name=%s AND column_name=%s
               )""",
            (schema, table, column),
        ).fetchone()[0]
    if kind == "constraint":
        schema, table, constraint = name.split(".", 2)
        return conn.execute(
            """SELECT EXISTS (
                 SELECT 1 FROM pg_constraint c
                 JOIN pg_class t ON t.oid=c.conrelid
                 JOIN pg_namespace n ON n.oid=t.relnamespace
                 WHERE n.nspname=%s AND t.relname=%s AND c.conname=%s
               )""",
            (schema, table, constraint),
        ).fetchone()[0]
    if kind == "index":
        return conn.execute("SELECT to_regclass(%s) IS NOT NULL", (name,)).fetchone()[0]
    if kind == "trigger":
        schema, table, trigger = name.split(".", 2)
        return conn.execute(
            """SELECT EXISTS (
                 SELECT 1 FROM pg_trigger t
                 JOIN pg_class c ON c.oid=t.tgrelid
                 JOIN pg_namespace n ON n.oid=c.relnamespace
                 WHERE n.nspname=%s AND c.relname=%s
                   AND t.tgname=%s AND NOT t.tgisinternal
               )""",
            (schema, table, trigger),
        ).fetchone()[0]
    if kind == "contract":
        # Contract rows require their migration-specific natural key and are
        # intentionally excluded from generic PostgreSQL object-name checks.
        raise ValueError("contract assertions require a migration-specific contract reader")
    if kind == "object":
        if conn.execute("SELECT to_regclass(%s) IS NOT NULL", (name,)).fetchone()[0]:
            return True
        schema, object_name = name.split(".", 1)
        return conn.execute(
            """SELECT EXISTS (
                 SELECT 1 FROM pg_proc p
                 JOIN pg_namespace n ON n.oid=p.pronamespace
                 WHERE n.nspname=%s AND p.proname=%s
               )""",
            (schema, object_name),
        ).fetchone()[0]
    raise ValueError(f"unknown assertion type: {kind}")


def test_sampled_live_object_assertions_on_disposable_postgres():
    dsn = os.environ.get("SALTWATER_DISPOSABLE_DATABASE_URL")
    if not dsn:
        pytest.skip("SALTWATER_DISPOSABLE_DATABASE_URL is not configured")
    parsed = urlparse(dsn)
    host = (parsed.hostname or "").lower()
    database = (parsed.path or "").lstrip("/").lower()
    if "neon.tech" in host or database == "neondb":
        pytest.fail("Refusing to connect: this test accepts disposable PostgreSQL only.")

    psycopg = pytest.importorskip("psycopg")
    inventory = json.loads(INVENTORY.read_text(encoding="utf-8"))
    assertions = [
        assertion
        for migration in inventory["migrations"]
        for assertion in migration.get("expected_object_assertions", [])
        if not assertion.startswith(("!contract:", "+contract:"))
    ]
    with psycopg.connect(dsn) as conn:
        with conn.transaction():
            conn.execute("SET TRANSACTION READ ONLY")
            for assertion in assertions:
                expected = assertion.startswith("+")
                actual = _exists(conn, assertion)
                assert actual is expected, (
                    f"{assertion}: expected exists={expected}, observed exists={actual}"
                )
