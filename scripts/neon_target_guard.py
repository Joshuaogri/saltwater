#!/usr/bin/env python3
"""Fail-closed identity check for the one permitted Saltwater Neon target.

This is a read-only guard. It never creates branches, endpoints, roles or data.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlparse
from psycopg.conninfo import conninfo_to_dict
from urllib.request import Request, urlopen

import psycopg

EXPECTED_PROJECT_ID = "misty-breeze-20463094"
EXPECTED_BRANCH_ID = "br-still-cloud-bdvaw8u4"
EXPECTED_BRANCH_NAME = "production"
EXPECTED_DATABASE = "neondb"
EXPECTED_ENDPOINT_ID = "ep-rough-shadow-bdexbsy3"
API_ROOT = "https://console.neon.tech/api/v2"


class TargetGuardError(RuntimeError):
    pass


def _api_get(path: str, api_key: str, opener=urlopen) -> dict:
    request = Request(
        API_ROOT + path,
        headers={"Authorization": f"Bearer {api_key}", "Accept": "application/json"},
        method="GET",
    )
    try:
        with opener(request, timeout=20) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except (HTTPError, URLError, TimeoutError, OSError, ValueError) as exc:
        raise TargetGuardError(f"Neon provider identity lookup failed: {type(exc).__name__}") from exc
    if not isinstance(payload, dict):
        raise TargetGuardError("Neon provider returned a malformed identity response")
    return payload


def verify_provider_target(database_url: str, api_key: str, opener=urlopen) -> dict:
    if not database_url or not api_key:
        raise TargetGuardError("DATABASE_URL and NEON_API_KEY are both required")
    parsed = urlparse(database_url)
    if parsed.scheme in {"postgres", "postgresql"} and parsed.hostname:
        host = parsed.hostname
        database_name = parsed.path.lstrip("/").split("/", 1)[0]
        sslmode = parse_qs(parsed.query).get("sslmode", [""])[0].lower()
    else:
        # GitHub Actions and psycopg secrets are often stored in libpq keyword
        # form (host=... dbname=... sslmode=require), not URI form.
        try:
            info = conninfo_to_dict(database_url)
        except Exception as exc:
            raise TargetGuardError("DATABASE_URL must be a PostgreSQL URL or valid libpq connection string") from exc
        host = info.get("host", "")
        database_name = info.get("dbname", info.get("database", ""))
        sslmode = info.get("sslmode", "").lower()
    if not host:
        raise TargetGuardError("DATABASE_URL must identify a Neon host")
    if database_name != EXPECTED_DATABASE:
        raise TargetGuardError(f"Connection URL database must be {EXPECTED_DATABASE}")
    if sslmode not in {"require", "verify-ca", "verify-full"}:
        raise TargetGuardError("Neon production connections must require TLS")
    if "-pooler" in host:
        raise TargetGuardError("Pooled Neon connections are prohibited for migrations")

    branch_payload = _api_get(
        f"/projects/{EXPECTED_PROJECT_ID}/branches/{EXPECTED_BRANCH_ID}", api_key, opener
    )
    branch = branch_payload.get("branch", branch_payload)
    if (
        branch.get("id") != EXPECTED_BRANCH_ID
        or branch.get("project_id") != EXPECTED_PROJECT_ID
        or branch.get("name") != EXPECTED_BRANCH_NAME
        or branch.get("current_state") != "ready"
    ):
        raise TargetGuardError("Neon API did not attest the exact ready production branch")

    endpoint_payload = _api_get(
        f"/projects/{EXPECTED_PROJECT_ID}/branches/{EXPECTED_BRANCH_ID}/endpoints",
        api_key,
        opener,
    )
    endpoints = endpoint_payload.get("endpoints")
    if not isinstance(endpoints, list):
        raise TargetGuardError("Neon API endpoint response is malformed")
    matching = [
        item for item in endpoints
        if item.get("id") == EXPECTED_ENDPOINT_ID
        and item.get("project_id") == EXPECTED_PROJECT_ID
        and item.get("branch_id") == EXPECTED_BRANCH_ID
        and item.get("type") == "read_write"
        and item.get("current_state") in {"active", "idle"}
        and item.get("disabled") is False
        and item.get("pooler_enabled") is False
    ]
    if len(matching) != 1:
        raise TargetGuardError("Neon API did not attest the single expected direct read-write endpoint in active or idle state")
    endpoint = matching[0]
    if host != endpoint.get("host"):
        raise TargetGuardError("DATABASE_URL host does not match the provider-attested production endpoint")
    return {
        "project_id": EXPECTED_PROJECT_ID,
        "branch_id": EXPECTED_BRANCH_ID,
        "branch_name": EXPECTED_BRANCH_NAME,
        "endpoint_id": EXPECTED_ENDPOINT_ID,
        "host": endpoint["host"],
        "database": EXPECTED_DATABASE,
        "connection_mode": "direct",
    }


def verify_database(database_url: str, read_only: bool = False, connect=psycopg.connect) -> dict:
    try:
        with connect(database_url, autocommit=True) as conn:
            with conn.cursor() as cursor:
                if read_only:
                    # Enforce read-only mode at the PostgreSQL session level before
                    # running the identity query; autocommit applies it to the next
                    # statement's transaction.
                    cursor.execute("SET default_transaction_read_only=on")
                cursor.execute("""
                    SELECT current_database(), current_user,
                           current_setting('server_version'),
                           pg_database_size(current_database()),
                           current_setting('transaction_read_only')
                """)
                database, role, version, size_bytes, transaction_read_only = cursor.fetchone()
    except Exception as exc:
        raise TargetGuardError(f"PostgreSQL identity check failed: {type(exc).__name__}") from exc
    if database != EXPECTED_DATABASE:
        raise TargetGuardError(f"Connected database must be {EXPECTED_DATABASE}")
    if not version.startswith("18."):
        raise TargetGuardError(f"Expected PostgreSQL 18; connected server is {version}")
    if read_only and transaction_read_only != "on":
        raise TargetGuardError("Read-only verification requires server-enforced transaction_read_only=on")
    return {
        "database": database,
        "connected_role": role,
        "postgres_version": version,
        "database_bytes": int(size_bytes),
        "database_mb_decimal": round(int(size_bytes) / 1_000_000, 3),
        "transaction_read_only": transaction_read_only == "on",
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--read-only", action="store_true")
    args = parser.parse_args()
    try:
        target = verify_provider_target(
            os.environ.get("DATABASE_URL", ""),
            os.environ.get("NEON_API_KEY", ""),
        )
        database = verify_database(os.environ.get("DATABASE_URL", ""), read_only=args.read_only)
        print(json.dumps({"status": "PASS", "provider_target": target, "database": database}, indent=2))
        return 0
    except TargetGuardError as exc:
        print(f"TARGET GUARD FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
