#!/usr/bin/env python3
"""Deterministic, explicit-manifest PostgreSQL schema fingerprint for Saltwater."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

import psycopg


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = ROOT / "db/schema-manifests/0001.json"
HEADER_LINES = (
    re.compile(r"^-- Dumped from database version:.*$"),
    re.compile(r"^-- Dumped by pg_dump version:.*$"),
    re.compile(r"^-- Started on .*?$"),
    re.compile(r"^-- Completed on .*?$"),
    re.compile(r"^\\(un)?restrict\s+.*$"),
)


class FingerprintError(RuntimeError):
    pass


def load_manifest(path: Path = DEFAULT_MANIFEST) -> dict[str, Any]:
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise FingerprintError(f"Cannot load schema manifest: {exc}") from exc
    required = {"manifest_version", "schemas", "roles", "role_memberships", "extensions"}
    if not isinstance(manifest, dict) or not required.issubset(manifest):
        raise FingerprintError("Schema manifest is missing required fields")
    if manifest["manifest_version"] != 1:
        raise FingerprintError("Unsupported schema manifest version")
    if manifest["schemas"] != sorted(set(manifest["schemas"])):
        raise FingerprintError("Manifest schemas must be unique and sorted")
    if not isinstance(manifest["roles"], dict):
        raise FingerprintError("Manifest roles must be an object")
    if manifest["extensions"] != sorted(set(manifest["extensions"])):
        raise FingerprintError("Manifest extensions must be unique and sorted")
    return manifest


def canonical_json(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), default=str)


def sha256_json(value: Any) -> str:
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def normalize_pg_dump(output: bytes | str) -> str:
    if isinstance(output, bytes):
        output = output.decode("utf-8")
    kept = []
    for line in output.replace("\r\n", "\n").replace("\r", "\n").splitlines():
        if any(pattern.match(line) for pattern in HEADER_LINES):
            continue
        kept.append(line.rstrip())
    return "\n".join(kept).strip() + "\n"


def collect_metadata(conn, manifest: dict[str, Any]) -> dict[str, Any]:
    schemas = manifest["schemas"]
    roles = sorted(manifest["roles"])
    with conn.cursor() as cur:
        cur.execute("""
            SELECT n.nspname
            FROM pg_namespace n
            WHERE n.nspname NOT LIKE 'pg_%'
              AND n.nspname <> 'information_schema'
              AND n.nspname <> 'public'
            ORDER BY n.nspname
        """)
        actual_schemas = [row[0] for row in cur.fetchall()]
        if actual_schemas != schemas:
            raise FingerprintError(
                f"Schema manifest mismatch: expected {schemas!r}, found {actual_schemas!r}"
            )

        cur.execute("""
            SELECT rolname,rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,
                   rolinherit,rolreplication,rolbypassrls
            FROM pg_roles
            WHERE rolname LIKE 'sw_%'
            ORDER BY rolname
        """)
        actual_roles = cur.fetchall()
        expected_roles = sorted(roles)
        if [row[0] for row in actual_roles] != expected_roles:
            raise FingerprintError(
                f"Role manifest mismatch: expected {expected_roles!r}, "
                f"found {[row[0] for row in actual_roles]!r}"
            )
        role_rows = [
            {
                "name": row[0], "login": row[1], "superuser": row[2],
                "createdb": row[3], "createrole": row[4], "inherit": row[5],
                "replication": row[6], "bypassrls": row[7],
            }
            for row in actual_roles
        ]
        for row in role_rows:
            expected = manifest["roles"][row["name"]]
            for key, value in expected.items():
                if row.get(key) != value:
                    raise FingerprintError(
                        f"Role attribute mismatch for {row['name']}.{key}: "
                        f"expected {value!r}, found {row.get(key)!r}"
                    )

        cur.execute("""
            SELECT granted.rolname,member.rolname,
                   am.admin_option,am.inherit_option,am.set_option
            FROM pg_auth_members am
            JOIN pg_roles granted ON granted.oid=am.roleid
            JOIN pg_roles member ON member.oid=am.member
            WHERE granted.rolname LIKE 'sw_%'
               OR member.rolname LIKE 'sw_%'
            ORDER BY granted.rolname,member.rolname
        """)
        actual_memberships = [
            {
                "granted_role": row[0], "member": row[1],
                "admin_option": row[2], "inherit_option": row[3],
                "set_option": row[4],
            }
            for row in cur.fetchall()
        ]
        expected_memberships = sorted(
            manifest["role_memberships"],
            key=lambda x: (x["granted_role"], x["member"]),
        )
        if actual_memberships != expected_memberships:
            raise FingerprintError(
                f"Role membership mismatch: expected {expected_memberships!r}, "
                f"found {actual_memberships!r}"
            )

        cur.execute("""
            SELECT e.extname,e.extversion,n.nspname,pg_get_userbyid(e.extowner)
            FROM pg_extension e
            JOIN pg_namespace n ON n.oid=e.extnamespace
            ORDER BY e.extname
        """)
        actual_extensions = [row[0] for row in cur.fetchall()]
        if actual_extensions != manifest["extensions"]:
            raise FingerprintError(
                f"Extension manifest mismatch: expected {manifest['extensions']!r}, "
                f"found {actual_extensions!r}"
            )
        # Re-query after validating names so version/schema/owner are fingerprinted.
        cur.execute("""
            SELECT e.extname,e.extversion,n.nspname,pg_get_userbyid(e.extowner)
            FROM pg_extension e
            JOIN pg_namespace n ON n.oid=e.extnamespace
            ORDER BY e.extname
        """)
        extensions = [list(row) for row in cur.fetchall()]

        cur.execute("""
            SELECT pg_get_userbyid(d.defaclrole),n.nspname,d.defaclobjtype,
                   COALESCE(d.defaclacl::text,'')
            FROM pg_default_acl d
            LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
            WHERE d.defaclnamespace=0
               OR n.nspname = ANY(%s)
            ORDER BY 1,2,3
        """, (schemas,))
        default_privileges = [list(row) for row in cur.fetchall()]

        cur.execute("""
            SELECT r.rolname,s.setconfig
            FROM pg_db_role_setting s
            LEFT JOIN pg_roles r ON r.oid=s.setrole
            WHERE s.setdatabase=(SELECT oid FROM pg_database WHERE datname=current_database())
              AND (s.setrole=0 OR r.rolname=ANY(%s))
            ORDER BY r.rolname NULLS FIRST
        """, (roles,))
        database_settings = [list(row) for row in cur.fetchall()]

        cur.execute("""
            SELECT pubname,puballtables,pubinsert,pubupdate,pubdelete,pubtruncate,pubviaroot
            FROM pg_publication ORDER BY pubname
        """)
        publications = [list(row) for row in cur.fetchall()]

        cur.execute("""
            SELECT p.pubname,n.nspname
            FROM pg_publication_namespace pn
            JOIN pg_publication p ON p.oid=pn.pnpubid
            JOIN pg_namespace n ON n.oid=pn.pnnspid
            ORDER BY p.pubname,n.nspname
        """)
        publication_schemas = [list(row) for row in cur.fetchall()]

    return {
        "schemas": actual_schemas,
        "roles": role_rows,
        "role_memberships": actual_memberships,
        "extensions": extensions,
        "default_privileges": default_privileges,
        "database_settings": database_settings,
        "publications": publications,
        "publication_schemas": publication_schemas,
    }


def schema_dump(database_url: str, schemas: list[str], pg_dump: str = "pg_dump") -> str:
    command = [pg_dump, "--schema-only", "--no-password", "--quote-all-identifiers"]
    for schema in schemas:
        command.extend(["--schema", schema])
    command.append(database_url)
    try:
        completed = subprocess.run(
            command, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            timeout=120,
        )
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        raise FingerprintError(f"pg_dump schema catalogue failed: {type(exc).__name__}") from exc
    return normalize_pg_dump(completed.stdout)


def fingerprint(conn, database_url: str, manifest: dict[str, Any], pg_dump: str = "pg_dump") -> tuple[str, dict]:
    metadata = collect_metadata(conn, manifest)
    # The public schema is part of the baseline too; Architecture V1 requires it to remain empty.
    dump = schema_dump(database_url, ["public", *manifest["schemas"]], pg_dump=pg_dump)
    payload = {
        "manifest_version": manifest["manifest_version"],
        "schemas": manifest["schemas"],
        "roles_manifest": manifest["roles"],
        "extensions_manifest": manifest["extensions"],
        "catalogue": metadata,
        "schema_dump": dump,
    }
    return sha256_json(payload), {
        "schema_count": len(metadata["schemas"]),
        "role_count": len(metadata["roles"]),
        "extension_count": len(metadata["extensions"]),
        "schema_dump_bytes": len(dump.encode("utf-8")),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--pg-dump", default="pg_dump")
    args = parser.parse_args()
    if not args.database_url:
        parser.error("DATABASE_URL is required")
    try:
        manifest = load_manifest(args.manifest)
        with psycopg.connect(args.database_url, autocommit=True) as conn:
            with conn.cursor() as cur:
                cur.execute("SET default_transaction_read_only=on")
            digest, components = fingerprint(conn, args.database_url, manifest, args.pg_dump)
        print(json.dumps({"sha256": digest, "components": components}, indent=2, sort_keys=True))
        return 0
    except Exception as exc:
        print(f"FINGERPRINT FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
