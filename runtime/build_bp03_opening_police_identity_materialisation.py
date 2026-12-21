"""Render the BP03 opening-police identity materialisation from the canonical 500 seed."""
from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SEED_PATH = ROOT / "data/people/saltwater-opening-police-person-seed-v1.json"
ACADEMY_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"
CATEGORY_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"
SQL_PATH = ROOT / "db/seed/bp03_opening_police_identity_materialisation.sql"


def git_blob_sha(data: bytes) -> str:
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def render_materialisation_sql() -> str:
    seed_bytes = SEED_PATH.read_bytes()
    seed: dict[str, Any] = json.loads(seed_bytes)
    academy = json.loads(ACADEMY_PATH.read_text(encoding="utf-8"))
    categories = json.loads(CATEGORY_PATH.read_text(encoding="utf-8"))

    manifest = dict(seed)
    manifest_sha = manifest.pop("manifest_sha256", None)
    canonical = json.dumps(manifest, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    if manifest_sha != hashlib.sha256(canonical).hexdigest():
        raise ValueError("police identity manifest SHA-256 mismatch")
    source_sha = git_blob_sha(seed_bytes)
    if categories.get("source_seed_blob_sha") != source_sha:
        raise ValueError("category overlay points to a different police seed blob")

    seed_rows = seed.get("records", [])
    category_rows = categories.get("records", [])
    if len(seed_rows) != 500 or len(category_rows) != 500:
        raise ValueError("opening police identity and category datasets must each contain 500 rows")
    category_by_ref = {row["candidate_ref"]: row["personnel_category"] for row in category_rows}
    if len(category_by_ref) != 500:
        raise ValueError("category overlay candidate refs are not unique")
    counts = {
        "sworn_officer": sum(value == "sworn_officer" for value in category_by_ref.values()),
        "civilian_employee": sum(value == "civilian_employee" for value in category_by_ref.values()),
    }
    if counts != {"sworn_officer": 418, "civilian_employee": 82}:
        raise ValueError(f"opening police category split changed: {counts}")

    academy_rows = academy.get("records", [])
    if academy.get("crosswalk_count") != 34 or len(academy_rows) != 34:
        raise ValueError("Academy crosswalk must contain exactly 34 records")
    expected_refs = [f"SWPSEED-{index:06d}" for index in range(419, 453)]
    if [row["candidate_ref"] for row in academy_rows] != expected_refs:
        raise ValueError("Academy crosswalk does not map to civilian candidate slots 419–452")

    seed_by_ref = {row["candidate_ref"]: row for row in seed_rows}
    for row in academy_rows:
        candidate = seed_by_ref.get(row["candidate_ref"])
        if candidate is None or category_by_ref.get(row["candidate_ref"]) != "civilian_employee":
            raise ValueError(f"{row['apf_id']} does not resolve to one of the 82 civilian candidates")
        if (
            candidate["given_name"] != row["canonical_given_name"]
            or candidate["middle_name"] != row["canonical_middle_name"]
            or candidate["family_name"] != row["canonical_family_name"]
        ):
            raise ValueError(f"{row['apf_id']} canonical name differs from BP03 identity seed")
        if row["police_appointment"] is not False:
            raise ValueError(f"{row['apf_id']} must not acquire a sworn police appointment")

    sql = SQL_PATH.read_text(encoding="utf-8")
    rows = []
    for row in seed_rows:
        ref = row["candidate_ref"]
        rows.append({
            "candidate_ref": ref,
            "given_name": row["given_name"],
            "middle_name": row["middle_name"],
            "family_name": row["family_name"],
            "personnel_category": category_by_ref[ref],
        })
    encoded = json.dumps(rows, ensure_ascii=False, separators=(",", ":"))
    match = re.search(r"\$cohort\$.*?\$cohort\$::jsonb", sql, flags=re.DOTALL)
    if not match:
        raise ValueError("BP03 SQL template does not contain the expected $cohort$ JSON payload")
    sql = sql[:match.start()] + "$cohort$" + encoded + "$cohort$::jsonb" + sql[match.end():]
    sql, changed = re.subn(
        r"(?m)^-- Input seed blob: [0-9a-f]{40}$",
        f"-- Input seed blob: {source_sha}",
        sql,
    )
    if changed != 1:
        raise ValueError("BP03 SQL template must contain exactly one input seed blob marker")
    overlay_marker = "-- Category overlay: data/people/saltwater-opening-police-person-category-allocation-v1.json"
    if overlay_marker not in sql:
        raise ValueError("BP03 SQL template is missing its category overlay marker")
    source_marker = f"-- Category overlay source seed blob: {source_sha}"
    if re.search(r"(?m)^-- Category overlay source seed blob: [0-9a-f]{40}$", sql):
        sql = re.sub(
            r"(?m)^-- Category overlay source seed blob: [0-9a-f]{40}$",
            source_marker,
            sql,
        )
    else:
        sql = sql.replace(overlay_marker, overlay_marker + f"\n{source_marker}", 1)
    return sql


def main() -> None:
    rendered = render_materialisation_sql()
    SQL_PATH.write_text(rendered, encoding="utf-8")
    print(json.dumps({
        "sql_path": str(SQL_PATH.relative_to(ROOT)),
        "sql_bytes": SQL_PATH.stat().st_size,
        "input_seed_blob_sha": git_blob_sha(SEED_PATH.read_bytes()),
        "academy_crosswalk_count": 34,
        "police_candidates": 500,
        "sworn_candidates": 418,
        "civilian_candidates": 82,
        "production_import_authorized": False,
    }, indent=2))


if __name__ == "__main__":
    main()
