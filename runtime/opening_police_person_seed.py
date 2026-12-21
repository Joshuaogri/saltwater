"""Build the unreserved 500-person opening police identity candidate seed.

Names are proposals until the SW-UNS PostgreSQL registry accepts them. This
module creates no BP03 person rows and makes no personnel-category decisions.
"""
from __future__ import annotations

import gzip
import hashlib
import json
from pathlib import Path
from typing import Any

from runtime.naming import (
    GeneratorConfig,
    generate_candidates,
    normalize_name,
    pg_trgm_similarity,
)

ROOT = Path(__file__).resolve().parents[1]
VOCAB_PATH = ROOT / "data/naming/saltwater-person-naming-v1.json"
OUTPUT_PATH = ROOT / "data/people/saltwater-opening-police-person-seed-v1.json"
ACADEMY_PATH = ROOT / "data/people/saltwater-opening-academy-personnel-seed-v1.json"
CATEGORY_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"
ALLOCATION_PATH = ROOT / "data/people/saltwater-opening-police-initial-staffing-allocation-v1.json"
COMPRESSED_PATH = OUTPUT_PATH.with_suffix(OUTPUT_PATH.suffix + ".gz")
SEED = 20261126
TARGET_COUNT = 500
GENERATOR_VERSION = 1
NORMALIZER_VERSION = 1
CONFIG_VERSION = "saltwater-opening-police-person-seed-v1"
SOURCE_REF = "SW-OPENING-POLICE-PERSON-SEED-V1"


def _load_config() -> GeneratorConfig:
    payload = json.loads(VOCAB_PATH.read_text(encoding="utf-8"))
    if payload.get("schema") != "saltwater-person-naming-vocabulary/1.0":
        raise ValueError("unsupported person naming vocabulary schema")
    sections = {}
    for key in ("given_names", "middle_names", "family_names"):
        values = tuple(str(x).strip() for x in payload.get(key, []) if str(x).strip())
        if len(values) < 60 or len({normalize_name(x) for x in values}) != len(values):
            raise ValueError(f"{key} must contain at least 60 unique curated components")
        sections[key] = values
    return GeneratorConfig(
        given_names=sections["given_names"],
        middle_names=sections["middle_names"],
        family_names=sections["family_names"],
        place_roots=(),
        business_roots=(),
        config_version=str(payload.get("config_version", "")),
    )


def _git_blob_sha(data: bytes) -> str:
    return hashlib.sha1(f"blob {len(data)}\0".encode("ascii") + data).hexdigest()


def _academy_crosswalk_payload() -> dict[str, Any]:
    payload = json.loads(ACADEMY_PATH.read_text(encoding="utf-8"))
    rows = payload.get("records", [])
    if len(rows) != 34 or payload.get("target_count") != 34:
        raise ValueError("Academy personnel source must contain exactly 34 APF records")
    for index, row in enumerate(rows):
        expected_apf = f"APF-{index + 1:03d}"
        candidate_ref = f"SWPSEED-{419 + index:06d}"
        if row.get("apf_id") != expected_apf:
            raise ValueError(f"Academy APF order is not stable at {expected_apf}")
        if row.get("personnel_category") != "civilian_employee" or row.get("police_appointment") is not False:
            raise ValueError(f"{expected_apf} must remain a civilian without a police appointment")
        if row.get("employment_status") != "active" or row.get("effective_day") != 0:
            raise ValueError(f"{expected_apf} opening employment state is invalid")
        original_name = str(row.get("display_name", "")).strip()
        honorific = None
        for prefix in ("Dr.", "Captain"):
            if original_name.casefold().startswith(prefix.casefold() + " "):
                honorific = prefix
                original_name = original_name[len(prefix):].strip()
                break
        parts = original_name.split()
        if len(parts) != 2:
            raise ValueError(f"{expected_apf} needs a title-free two-part canonical name")
        row["candidate_ref"] = candidate_ref
        row["source_ref"] = f"SW-OPENING-ACADEMY-PERSONNEL-SEED-V1:{expected_apf}"
        row["honorific"] = honorific
        row["canonical_given_name"] = parts[0]
        row["canonical_middle_name"] = None
        row["canonical_family_name"] = parts[1]
        row["canonical_display_name"] = " ".join(parts)
    payload["crosswalk_status"] = "ONE_TO_ONE_WITHIN_500_POLICE_CANDIDATES"
    payload["crosswalk_candidate_range"] = ["SWPSEED-000419", "SWPSEED-000452"]
    payload["crosswalk_count"] = 34
    payload["crosswalk_rule"] = (
        "APF-001 through APF-034 map in order to the first 34 civilian candidate "
        "slots SWPSEED-000419 through SWPSEED-000452. Honorifics remain display "
        "metadata; only title-free given/family names form the BP03 canonical identity."
    )
    return payload


def _apply_academy_identity_overlay(records: list[dict[str, Any]]) -> dict[str, Any]:
    academy = _academy_crosswalk_payload()
    for index, row in enumerate(academy["records"]):
        target = records[418 + index]
        if target["candidate_ref"] != row["candidate_ref"]:
            raise ValueError("Academy candidate slot does not align with the 82-person civilian block")
        target.update({
            "given_name": row["canonical_given_name"],
            "middle_name": None,
            "family_name": row["canonical_family_name"],
            "display_name": row["canonical_display_name"],
        })
    names = [row["display_name"] for row in records]
    keys = [normalize_name(name) for name in names]
    if len(set(keys)) != TARGET_COUNT:
        raise ValueError("Academy identity overlay introduced an exact duplicate")
    for index, name in enumerate(names):
        for other in names[index + 1:]:
            if pg_trgm_similarity(name, other) > 0.90:
                raise ValueError(f"Academy identity overlay introduced a near duplicate: {name!r} / {other!r}")
    return academy


def build_opening_police_person_seed() -> dict[str, Any]:
    config = _load_config()
    # A generous deterministic pool allows quality screening without predictable
    # sequence suffixes or fallback placeholder names.
    candidates = generate_candidates(
        "person", TARGET_COUNT * 20, seed=SEED, config=config
    )
    accepted: list[dict[str, Any]] = []
    exact_keys: set[str] = set()
    accepted_names: list[str] = []

    for full_name in candidates:
        parts = full_name.split()
        if len(parts) != 3:
            continue
        key = normalize_name(full_name)
        if key in exact_keys:
            continue
        if any(pg_trgm_similarity(full_name, prior) > 0.90 for prior in accepted_names):
            continue
        given, middle, family = parts
        candidate_ref = f"SWPSEED-{len(accepted) + 1:06d}"
        accepted.append({
            "candidate_ref": candidate_ref,
            "source_ref": f"{SOURCE_REF}:{candidate_ref}",
            "given_name": given,
            "middle_name": middle,
            "family_name": family,
            "display_name": full_name,
            "identity_status": "UNMATERIALISED_CANDIDATE",
            "name_reservation_status": "PENDING_AUTHORITATIVE_REGISTRY_CHECK",
            "personnel_category": None,
            "person_id": None,
        })
        exact_keys.add(key)
        accepted_names.append(full_name)
        if len(accepted) == TARGET_COUNT:
            break

    if len(accepted) != TARGET_COUNT:
        raise ValueError(
            f"person vocabulary yielded only {len(accepted)} candidates after "
            "exact and PostgreSQL-compatible near-duplicate screening"
        )

    _apply_academy_identity_overlay(accepted)

    candidate_payload = {
        "schema": "saltwater-opening-person-seed/1.0",
        "dataset_id": "SW-OPENING-POLICE-PERSON-SEED-V1",
        "generator_version": GENERATOR_VERSION,
        "normalizer_version": NORMALIZER_VERSION,
        "config_version": CONFIG_VERSION,
        "seed": SEED,
        "target_count": TARGET_COUNT,
        "candidate_count": len(accepted),
        "intended_cohort": "opening_police_personnel",
        "cohort_basis": "BP-03 and SW-CANON-001 exact opening target of 500 active police-service people",
        "category_allocation_status": "NOT_ASSIGNED_PENDING_BP05_BP06_STAFFING_ALLOCATION",
        "academy_crosswalk_status": "34_OF_82_CIVILIAN_IDENTITIES_MAPPED",
        "identity_materialisation_status": "CANDIDATES_ONLY_NO_BP03_PERSON_ROWS_CREATED",
        "name_reservation_status": "PENDING_SW_UNS_001_AUTHORITATIVE_DATABASE_RESERVATION",
        "demographic_policy": "No date of birth, age, sex, gender, ethnicity, nationality, citizenship, address, residence or personal history is inferred by this seed.",
        "production_import_authorized": False,
        "records": accepted,
    }
    canonical = json.dumps(
        candidate_payload, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")
    candidate_payload["manifest_sha256"] = hashlib.sha256(canonical).hexdigest()
    return candidate_payload


def write_opening_police_person_seed() -> dict[str, Any]:
    payload = build_opening_police_person_seed()
    academy_payload = _academy_crosswalk_payload()
    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    OUTPUT_PATH.write_text(text, encoding="utf-8")
    with COMPRESSED_PATH.open("wb") as raw:
        with gzip.GzipFile(fileobj=raw, mode="wb", mtime=0, compresslevel=9) as stream:
            stream.write(text.encode("utf-8"))

    academy_text = json.dumps(academy_payload, ensure_ascii=False, indent=2) + "\n"
    ACADEMY_PATH.write_text(academy_text, encoding="utf-8")
    category_payload = json.loads(CATEGORY_PATH.read_text(encoding="utf-8"))
    category_payload["source_seed_blob_sha"] = _git_blob_sha(text.encode("utf-8"))
    category_text = json.dumps(category_payload, ensure_ascii=False, indent=2) + "\n"
    CATEGORY_PATH.write_text(category_text, encoding="utf-8")

    allocation_payload = json.loads(ALLOCATION_PATH.read_text(encoding="utf-8"))
    allocation_payload["academy_staffing_reconciled"] = False
    allocation_payload["staffing_allocation_status"] = (
        "BLOCKED_PENDING_BP05_BP08_ACADEMY_POST_AND_CIVILIAN_CLASSIFICATION_RECONCILIATION"
    )
    allocation_payload["academy_candidate_count"] = 34
    allocation_payload["academy_candidate_ref_range"] = ["SWPSEED-000419", "SWPSEED-000452"]
    allocation_payload["staffing_allocation_block_reason"] = (
        "The 34 Academy employees are now mapped into the 82 civilian identities, but the existing "
        "staffing lottery still assigns those identities to six non-Academy classifications and "
        "assigns the 10 SWPS-POS-TRAINING posts to sworn officers. BP05 defines all 34 Academy "
        "incumbents as civilian. Do not materialise BP08 staffing appointments until the Academy "
        "post and civilian-classification mapping is reconciled."
    )
    allocation_text = json.dumps(allocation_payload, ensure_ascii=False, indent=2) + "\n"
    ALLOCATION_PATH.write_text(allocation_text, encoding="utf-8")

    return {
        "dataset_id": payload["dataset_id"],
        "candidate_count": payload["candidate_count"],
        "academy_crosswalk_count": academy_payload["crosswalk_count"],
        "academy_candidate_range": academy_payload["crosswalk_candidate_range"],
        "manifest_sha256": payload["manifest_sha256"],
        "source_seed_blob_sha": _git_blob_sha(text.encode("utf-8")),
        "json_bytes": OUTPUT_PATH.stat().st_size,
        "gzip_bytes": COMPRESSED_PATH.stat().st_size,
        "name_reservation_status": payload["name_reservation_status"],
        "identity_materialisation_status": payload["identity_materialisation_status"],
        "production_import_authorized": payload["production_import_authorized"],
    }


if __name__ == "__main__":
    print(json.dumps(write_opening_police_person_seed(), indent=2))
