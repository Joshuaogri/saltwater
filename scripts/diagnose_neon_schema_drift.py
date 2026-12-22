#!/usr/bin/env python3
"""Read-only comparison of the live Neon schema with a fresh migration-0010 reference."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from scripts.fresh_schema_fingerprint import canonical_json, collect_catalogue, exclude_bp02_domain_objects, load_manifest


def open_read_only(url: str):
    conn = psycopg.connect(url, autocommit=True)
    conn.execute("SET default_transaction_read_only=on")
    conn.execute("BEGIN READ ONLY")
    return conn



def normalize_environment(catalogue: dict) -> dict:
    """Ignore only known per-provider OIDs, owners, ICU versions and ACL ordering."""
    for row in catalogue.get("collations", []):
        row[7] = "<provider-icu-version>"
        row[8] = "<provider-icu-version>"
        row[9] = "<provider-owner>"
    for row in catalogue.get("extensions", []):
        row[3] = "<provider-owner>"
    for row in catalogue.get("languages", []):
        row[5] = "<provider-owner>"
    for row in catalogue.get("indexes", []):
        row[14] = "<database-collation-oids>"
        row[15] = "<database-opclass-oids>"
    for row in catalogue.get("operator_classes", []):
        row[5] = "<provider-owner>"
    for row in catalogue.get("operator_families", []):
        row[3] = "<provider-owner>"
    for row in catalogue.get("operators", []):
        row[13] = "<provider-owner>"
    for row in catalogue.get("types", []):
        row[10] = "<provider-owner>"
    for row in catalogue.get("routines", []):
        if row[5] == "c" and not str(row[11]).startswith("sw_"):
            row[11] = "<extension-owner>"
        if row[0] == "sw_names" and row[1] == "record_generation_batch":
            acl = row[12] or ""
            if isinstance(acl, str) and acl.startswith("{") and acl.endswith("}"):
                entries = acl[1:-1].split(",")
                if "neondb_owner=X/sw_names_owner" in entries:
                    entries.remove("neondb_owner=X/sw_names_owner")
                    row[12] = "{" + ",".join(entries) + "}"
    for row in catalogue.get("default_privileges", []):
        acl = row[3]
        if isinstance(acl, str) and acl.startswith("{") and acl.endswith("}"):
            row[3] = "{" + ",".join(sorted(filter(None, acl[1:-1].split(",")))) + "}"
    return catalogue

def main() -> int:
    production_url = os.environ.get("DATABASE_URL", "")
    reference_url = os.environ.get("LOCAL_DATABASE_URL", "")
    if not production_url or not reference_url:
        raise SystemExit("DATABASE_URL and LOCAL_DATABASE_URL are required")

    manifest = load_manifest(Path(__file__).resolve().parents[1] / "db/schema-manifests/0010.json")
    # The current 0010 manifest is the exact last production schema baseline.
    production = open_read_only(production_url)
    reference = open_read_only(reference_url)
    try:
        live = normalize_environment(exclude_bp02_domain_objects(collect_catalogue(production, manifest)))
        expected = normalize_environment(exclude_bp02_domain_objects(collect_catalogue(reference, manifest)))
        differences = []
        for group in sorted(set(live) | set(expected)):
            if live.get(group) == expected.get(group):
                continue
            # Database name/owner/locale metadata is intentionally environment-specific.
            if group == "database":
                continue
            live_rows = {canonical_json(row) for row in live.get(group, [])}
            expected_rows = {canonical_json(row) for row in expected.get(group, [])}
            only_live = sorted(live_rows - expected_rows)
            only_reference = sorted(expected_rows - live_rows)
            if not only_live and not only_reference:
                continue
            differences.append({
                "group": group,
                "live_only_count": len(only_live),
                "reference_only_count": len(only_reference),
                "live_only": [json.loads(x) for x in only_live[:20]],
                "reference_only": [json.loads(x) for x in only_reference[:20]],
            })
        print(json.dumps({
            "mode": "READ_ONLY",
            "baseline_manifest": "0010.json",
            "normalizations": ["BP02 domain-owned objects excluded by the canonical fingerprint", "provider-managed owners", "provider ICU collation versions", "database-specific OIDs", "ACL ordering", "the exact legacy record_generation_batch grant being migrated in 0011"],
            "production_non_database_catalogue_matches_reference": not differences,
            "differences": differences,
            "production_database_metadata": live.get("database"),
            "reference_database_metadata": expected.get("database"),
        }, indent=2, sort_keys=True))
        return 0 if not differences else 2
    finally:
        production.rollback()
        reference.rollback()
        production.close()
        reference.close()


if __name__ == "__main__":
    raise SystemExit(main())
