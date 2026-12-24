"""Build the BP06 500-person personnel cohort from the BP03 police seed and owner allocations."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SEED_PATH = ROOT / "data/people/saltwater-opening-police-person-seed-v1.json"
CATEGORY_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"
ACADEMY_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"
ALLOCATION_PATH = ROOT / "data/people/saltwater-opening-police-initial-staffing-allocation-v1.json"
OUTPUT_PATH = ROOT / "data/people/saltwater-opening-bp06-personnel-cohort-v1.json"


def git_blob_sha(data: bytes) -> str:
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def canonical_sha256(payload: dict[str, Any]) -> str:
    canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def build_opening_personnel_cohort() -> dict[str, Any]:
    seed_bytes = SEED_PATH.read_bytes()
    category_bytes = CATEGORY_PATH.read_bytes()
    academy_bytes = ACADEMY_PATH.read_bytes()
    allocation_bytes = ALLOCATION_PATH.read_bytes()
    seed = json.loads(seed_bytes)
    categories = json.loads(category_bytes)
    academy = json.loads(academy_bytes)
    allocation = json.loads(allocation_bytes)

    if seed.get("candidate_count") != 500 or len(seed.get("records", [])) != 500:
        raise ValueError("BP06 opening personnel cohort requires exactly 500 BP03 police identities")
    seed_manifest = dict(seed)
    stored_seed_sha = seed_manifest.pop("manifest_sha256", None)
    if stored_seed_sha != canonical_sha256(seed_manifest):
        raise ValueError("BP03 police identity manifest SHA-256 mismatch")

    if categories.get("source_seed_blob_sha") != git_blob_sha(seed_bytes):
        raise ValueError("BP03 category overlay is not bound to the current police seed blob")
    category_rows = categories.get("records", [])
    if len(category_rows) != 500:
        raise ValueError("BP03 category overlay must contain exactly 500 rows")
    category_by_ref = {row["candidate_ref"]: row["personnel_category"] for row in category_rows}
    if len(category_by_ref) != 500:
        raise ValueError("BP03 category overlay candidate references are not unique")
    if sum(value == "sworn_officer" for value in category_by_ref.values()) != 398:
        raise ValueError("BP03 category overlay must contain 398 sworn-officer candidates")
    if sum(value == "reserve" for value in category_by_ref.values()) != 20:
        raise ValueError("BP03 category overlay must contain 20 reserve candidates")
    if sum(value == "civilian_employee" for value in category_by_ref.values()) != 82:
        raise ValueError("BP03 category overlay must contain 82 civilian candidates")

    academy_rows = academy.get("records", [])
    expected_academy_refs = [f"SWPSEED-{index:06d}" for index in range(419, 453)]
    if academy.get("crosswalk_count") != 34 or [row.get("candidate_ref") for row in academy_rows] != expected_academy_refs:
        raise ValueError("Academy personnel crosswalk must map APF-001..034 to candidate refs 419..452")
    for row in academy_rows:
        if category_by_ref.get(row["candidate_ref"]) != "civilian_employee":
            raise ValueError(f"{row['apf_id']} must map to a civilian employee identity")

    allocation_rows = allocation.get("records", [])
    if len(allocation_rows) != 500:
        raise ValueError("opening staffing allocation must contain 500 candidate rows")
    allocation_by_ref = {row["candidate_ref"]: row for row in allocation_rows}
    if len(allocation_by_ref) != 500 or set(allocation_by_ref) != set(category_by_ref):
        raise ValueError("opening staffing allocation does not cover the exact 500-person cohort")
    reserve_refs = {
        row["candidate_ref"] for row in allocation_rows if row.get("allocation_role") == "reserve"
    }
    if len(reserve_refs) != 20:
        raise ValueError("opening staffing allocation must identify exactly 20 reserves")
    if any(category_by_ref[ref] != "reserve" for ref in reserve_refs):
        raise ValueError("the 20 reserved allocation identities must match the reserve category overlay")

    academy_by_candidate = {row["candidate_ref"]: row["apf_id"] for row in academy_rows}
    records = []
    for row in sorted(seed["records"], key=lambda item: item["candidate_ref"]):
        candidate_ref = row["candidate_ref"]
        number = int(candidate_ref.rsplit("-", 1)[1])
        source_category = category_by_ref[candidate_ref]
        personnel_category = "reserve" if candidate_ref in reserve_refs else source_category
        records.append({
            "candidate_ref": candidate_ref,
            "personnel_category": personnel_category,
            "service_number": f"SWP-{number:08d}",
            "academy_file_ref": academy_by_candidate.get(candidate_ref),
        })

    category_counts = {
        "sworn_officer": sum(row["personnel_category"] == "sworn_officer" for row in records),
        "reserve": sum(row["personnel_category"] == "reserve" for row in records),
        "civilian_employee": sum(row["personnel_category"] == "civilian_employee" for row in records),
    }
    if category_counts != {"sworn_officer": 398, "reserve": 20, "civilian_employee": 82}:
        raise ValueError(f"BP06 personnel categories do not reconcile: {category_counts}")

    payload = {
        "schema_version": "SW-BP06-OPENING-PERSONNEL-COHORT-V1",
        "cohort_code": "OPENING-POLICE-500",
        "source_seed_blob_sha": git_blob_sha(seed_bytes),
        "source_category_blob_sha": git_blob_sha(category_bytes),
        "source_academy_blob_sha": git_blob_sha(academy_bytes),
        "source_staffing_allocation_blob_sha": git_blob_sha(allocation_bytes),
        "member_count": 500,
        "sworn_service_count": 418,
        "civilian_employee_count": 82,
        "reserve_count": 20,
        "academy_employee_count": 34,
        "academy_candidate_ref_range": ["SWPSEED-000419", "SWPSEED-000452"],
        "category_counts": category_counts,
        "service_number_policy": "SWP- plus the six-digit candidate sequence left-padded to eight digits",
        "personnel_service_state": "active",
        "effective_tick": 0,
        "bp03_person_creation": False,
        "bp03_population_mutation": False,
        "bp05_post_assignment": False,
        "bp08_unit_assignment": False,
        "production_import_authorized": False,
        "records": records,
    }
    payload["manifest_sha256"] = canonical_sha256(payload)
    return payload


def main() -> None:
    payload = build_opening_personnel_cohort()
    OUTPUT_PATH.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "output": str(OUTPUT_PATH.relative_to(ROOT)),
        "member_count": payload["member_count"],
        "category_counts": payload["category_counts"],
        "academy_employee_count": payload["academy_employee_count"],
        "manifest_sha256": payload["manifest_sha256"],
        "production_import_authorized": payload["production_import_authorized"],
    }, indent=2))


if __name__ == "__main__":
    main()
