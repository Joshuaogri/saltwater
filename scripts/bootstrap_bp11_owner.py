#!/usr/bin/env python3
"""Guarded bootstrap for the least-privilege BP11 communications owner role."""
from __future__ import annotations

import argparse
import os
import sys

import psycopg
from psycopg import sql

from neon_target_guard import EXPECTED_DATABASE, verify_database, verify_provider_target

DISPOSABLE_DATABASES = {"saltwater_bp11_test", "saltwater_test", "postgres", "neondb_disposable"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--expected-database", default="saltwater_bp11_test")
    parser.add_argument("--expected-database-bytes", type=int)
    parser.add_argument("--approval-reference")
    args = parser.parse_args()
    if args.allow_disposable and args.allow_production:
        parser.error("choose one target authorization")
    if args.apply and not (args.allow_disposable or args.allow_production):
        parser.error("--apply requires an explicit target guard")
    if args.apply and not args.approval_reference:
        parser.error("--apply requires --approval-reference")
    if args.allow_production and (args.expected_database != EXPECTED_DATABASE or args.expected_database_bytes is None):
        parser.error("production bootstrap requires exact neondb and reviewed database byte baseline")
    dsn = os.environ.get("DATABASE_URL") or os.environ.get("NEON_DATABASE_URL")
    if not dsn:
        raise RuntimeError("DATABASE_URL or NEON_DATABASE_URL is required")
    if args.allow_disposable:
        with psycopg.connect(dsn, autocommit=True) as target_conn:
            if not args.apply:
                target_conn.execute("SET default_transaction_read_only=on")
            database, size = target_conn.execute(
                "SELECT current_database(),pg_database_size(current_database())"
            ).fetchone()
        identity = {"database": database, "database_bytes": size, "branch_id": None}
        if database != args.expected_database or database not in DISPOSABLE_DATABASES:
            raise RuntimeError("BP11 disposable role-bootstrap target mismatch")
    else:
        if args.allow_production:
            api_key = os.environ.get("NEON_API_KEY")
            if not api_key:
                raise RuntimeError("NEON_API_KEY is required for provider target attestation")
            verify_provider_target(dsn, api_key)
        identity = verify_database(dsn, read_only=not args.apply)
        if identity.get("database") != args.expected_database:
            raise RuntimeError("BP11 role-bootstrap database identity mismatch")
        if args.allow_production and identity.get("database_bytes") != args.expected_database_bytes:
            raise RuntimeError("BP11 production database size changed since reviewed preflight")

    with psycopg.connect(dsn, autocommit=True) as conn:
        current = conn.execute("SELECT current_user").fetchone()[0]
        can_create_role = conn.execute(
            "SELECT rolcreaterole FROM pg_roles WHERE rolname=current_user"
        ).fetchone()[0]
        if args.apply and not can_create_role:
            raise RuntimeError("current database principal lacks CREATEROLE")
        row = conn.execute(
            "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
            "FROM pg_roles WHERE rolname='sw_comms_owner'"
        ).fetchone()
        if row is None:
            if not args.apply:
                raise RuntimeError("sw_comms_owner is absent; read-only preflight found a missing owner role")
            conn.execute(
                "CREATE ROLE sw_comms_owner NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS"
            )
            row = conn.execute(
                "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
                "FROM pg_roles WHERE rolname='sw_comms_owner'"
            ).fetchone()
        if row != (False, False, False, False, False, False, False):
            raise RuntimeError(f"sw_comms_owner privilege profile is unsafe: {row}")
        member = conn.execute(
            "SELECT pg_has_role(%s,'sw_comms_owner','MEMBER')", (current,)
        ).fetchone()[0]
        if not member:
            if not args.apply:
                raise RuntimeError("current principal cannot assume sw_comms_owner")
            conn.execute(
                sql.SQL("GRANT sw_comms_owner TO {}").format(sql.Identifier(current))
            )
        print({
            "database": identity.get("database"),
            "principal": current,
            "owner_role": "sw_comms_owner",
            "owner_role_profile": "NOLOGIN NOINHERIT non-privileged",
            "membership": True,
            "applied": args.apply,
            "approval_reference": args.approval_reference,
        })


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"BP11 owner bootstrap failed: {exc}", file=sys.stderr)
        raise SystemExit(1)
