"""Validate the committed production migration inventory without touching a database.

Usage:
  python scripts/validate_migration_inventory.py
"""
from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INVENTORY = ROOT / "docs/production/migration-reconciliation-inventory-2026-12-17.json"
NAME = re.compile(r"^(?P<version>\\d{4})_(?P<stem>[a-z0-9_]+)\\.sql$")


def validate() -> list[str]:
    data = json.loads(INVENTORY.read_text(encoding="utf-8"))
    errors: list[str] = []
    rows = data.get("migrations", [])
    versions = [row.get("version") for row in rows]
    if versions != list(range(1, 118)):
        errors.append(f"expected exactly contiguous versions 1..117, got {versions[:3]}...{versions[-3:]}")
    paths = set()
    for row in rows:
        filename = row.get("filename", "")
        match = NAME.fullmatch(filename)
        version = row.get("version")
        if not match or int(match.group("version")) != version:
            errors.append(f"invalid filename/version pairing: {version!r} {filename!r}")
            continue
        path = ROOT / "db/migrations" / filename
        if not path.is_file():
            errors.append(f"migration source is missing: {path.relative_to(ROOT)}")
        if filename in paths:
            errors.append(f"duplicate migration filename: {filename}")
        paths.add(filename)
        if row.get("path") != f"db/migrations/{filename}":
            errors.append(f"incorrect repository path for {filename}")
        if not isinstance(row.get("status"), str) or not row["status"]:
            errors.append(f"missing status for {filename}")
        for assertion in row.get("expected_object_assertions", []):
            if not isinstance(assertion, str) or not assertion.startswith(("+", "!")):
                errors.append(f"invalid assertion in {filename}: {assertion!r}")
    disk = {p.name for p in (ROOT / "db/migrations").glob("*.sql")}
    if disk != paths:
        errors.append(
            "inventory/source set mismatch: "
            f"unlisted={sorted(disk-paths)}, missing_on_disk={sorted(paths-disk)}"
        )
    return errors


if __name__ == "__main__":
    failures = validate()
    if failures:
        raise SystemExit("\\n".join(failures))
    print("PASS: inventory covers all 117 migration files exactly once.")
