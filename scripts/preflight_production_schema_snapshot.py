#!/usr/bin/env python3
"""Preflight a private plain-SQL PostgreSQL schema-only dump.

This does not connect to PostgreSQL, restore the dump, or prove how it was
captured. The operator must attest that pg_dump --schema-only was used.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

DATA_PATTERNS = {
    "COPY data block": re.compile(r"^COPY\s+.+\s+FROM\s+stdin;?\s*$", re.I | re.M),
    "INSERT data statement": re.compile(r"^INSERT\s+INTO\s+", re.I | re.M),
    "sequence data statement": re.compile(r"^SELECT\s+pg_catalog\.setval\(", re.I | re.M),
}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dump", type=Path, help="private plain-SQL schema dump")
    parser.add_argument("--project-id", required=True)
    parser.add_argument("--branch-id", required=True)
    parser.add_argument("--database-name", required=True)
    parser.add_argument("--server-version", required=True)
    parser.add_argument("--pg-dump-version", required=True)
    parser.add_argument(
        "--schema-only-confirmed",
        action="store_true",
        help="attest that the capture used pg_dump --schema-only",
    )
    parser.add_argument("--output", type=Path, help="write metadata JSON (never dump contents)")
    args = parser.parse_args()

    if not args.schema_only_confirmed:
        parser.error("confirm the capture used --schema-only with --schema-only-confirmed")
    if not args.dump.is_file():
        parser.error(f"dump file not found: {args.dump}")

    raw = args.dump.read_bytes()
    if not raw:
        parser.error("dump file is empty")
    content = raw.decode("utf-8", errors="replace")
    if "PostgreSQL database dump" not in content[:8192]:
        parser.error("file does not look like a plain-text pg_dump output")

    findings = [
        label for label, pattern in DATA_PATTERNS.items()
        if pattern.search(content)
    ]
    if findings:
        print("REJECTED: possible table/sequence data statements detected:", file=sys.stderr)
        for finding in findings:
            print(f"- {finding}", file=sys.stderr)
        return 2

    header = content[:8192]
    source_version = re.search(r"Dumped from database version ([^\\n]+)", header)
    client_version = re.search(r"Dumped by pg_dump version ([^\\n]+)", header)
    report = {
        "report_version": 1,
        "captured_at_utc": datetime.now(timezone.utc).isoformat(),
        "project_id": args.project_id,
        "branch_id": args.branch_id,
        "database_name": args.database_name,
        "server_version_operator_supplied": args.server_version,
        "pg_dump_version_operator_supplied": args.pg_dump_version,
        "dump_header_server_version": source_version.group(1).strip() if source_version else None,
        "dump_header_client_version": client_version.group(1).strip() if client_version else None,
        "capture_mode_operator_attestation": "pg_dump --schema-only",
        "file_name": args.dump.name,
        "file_size_bytes": len(raw),
        "file_size_mb_decimal": round(len(raw) / 1_000_000, 3),
        "sha256": hashlib.sha256(raw).hexdigest(),
        "data_statement_scan": "passed",
        "manual_secret_review": "required",
        "restore_and_catalog_comparison": "not_run",
        "production_changed": False,
    }
    rendered = json.dumps(report, indent=2) + "\\n"
    if args.output:
        args.output.write_text(rendered, encoding="utf-8")
    print(rendered, end="")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
