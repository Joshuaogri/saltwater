"""Reconcile the pinned BP04 archive with the BP03 production residence allocation.

This is a read-only source-to-source check. It does not import data, create
people/residences/households, or write to Neon.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
from pathlib import Path
from typing import Any

EXPECTED_WORLD_SHA256 = "426e62cbf112f2d5db8b7e3d67d4faf3e85a61e6d8695dc9a83484aa184c1d49"
EXPECTED_ALLOCATION_SHA256 = "22fe2c5a90d87f831ce75f04ac196c6c5fdb03e475c9da12fa86a526cd7506f1"
EXPECTED_ROWS = 9000


def sha256(raw: bytes) -> str:
    return hashlib.sha256(raw).hexdigest()


def stable_id(prefix: str, source_id: str) -> str:
    return f"{prefix}-{sha256(source_id.encode('utf-8'))[:16].upper()}"


def read_columnar(raw: bytes) -> dict[str, list[dict[str, Any]]]:
    document = json.loads(gzip.decompress(raw))
    if document.get("storage_format") != "textual_json_columnar_v1":
        raise ValueError("Unsupported property-world storage format")
    if document.get("metadata", {}).get("dataset_id") != "SW-PROPERTY-WORLD-V1":
        raise ValueError("Unexpected property-world dataset identity")
    result = {}
    for name in ("properties", "addresses", "buildings", "premises", "units"):
        collection = document.get("tables", {}).get(name)
        if not isinstance(collection, dict):
            raise ValueError(f"Missing property-world collection: {name}")
        columns, values = collection.get("columns"), collection.get("rows")
        if not isinstance(columns, list) or not isinstance(values, list):
            raise ValueError(f"Malformed property-world collection: {name}")
        rows = []
        for index, values_row in enumerate(values):
            if not isinstance(values_row, list) or len(values_row) != len(columns):
                raise ValueError(f"Malformed {name}[{index}] column count")
            rows.append(dict(zip(columns, values_row)))
        result[name] = rows
    return result


def reconcile(property_world_path: Path, allocation_path: Path) -> dict[str, Any]:
    world_raw = property_world_path.read_bytes()
    world_sha = sha256(world_raw)
    if world_sha != EXPECTED_WORLD_SHA256:
        raise ValueError(f"Property-world archive SHA mismatch: {world_sha}")
    collections = read_columnar(world_raw)
    allocation_raw = allocation_path.read_bytes()
    allocation = json.loads(gzip.decompress(allocation_raw))

    supplied_manifest_sha = allocation.get("manifest_sha256")
    canonical = dict(allocation)
    canonical.pop("manifest_sha256", None)
    canonical_bytes = json.dumps(
        canonical, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")
    actual_manifest_sha = sha256(canonical_bytes)
    if actual_manifest_sha != supplied_manifest_sha:
        raise ValueError("BP03 allocation manifest checksum is invalid")
    if supplied_manifest_sha != EXPECTED_ALLOCATION_SHA256:
        raise ValueError(f"Unexpected BP03 allocation release: {supplied_manifest_sha}")
    source = allocation.get("source_datasets", {}).get("property_world", {})
    if source.get("dataset_id") != "SW-PROPERTY-WORLD-V1" or source.get("compressed_sha256") != world_sha:
        raise ValueError("BP03 allocation does not reference the pinned BP04 archive")

    indexes = {}
    for collection_name, id_field in (
        ("properties", "property_id"),
        ("addresses", "address_id"),
        ("buildings", "building_id"),
        ("premises", "premises_id"),
        ("units", "unit_id"),
    ):
        rows = collections[collection_name]
        index = {str(row[id_field]): row for row in rows}
        if len(index) != len(rows):
            raise ValueError(f"Duplicate {id_field} in BP04 {collection_name}")
        indexes[collection_name] = index

    records = allocation.get("records")
    if allocation.get("candidate_count") != EXPECTED_ROWS or not isinstance(records, list) or len(records) != EXPECTED_ROWS:
        raise ValueError("BP03 allocation must contain exactly 9,000 rows")

    seen = {key: set() for key in ("allocation_ref", "candidate_ref", "unit_id")}
    for row in records:
        for key in seen:
            value = row.get(key)
            if not isinstance(value, str) or not value or value in seen[key]:
                raise ValueError(f"Missing or duplicate {key}: {value!r}")
            seen[key].add(value)

        prop = indexes["properties"].get(row.get("property_id"))
        address = indexes["addresses"].get(row.get("bp04_address_id"))
        building = indexes["buildings"].get(row.get("building_id"))
        premises = indexes["premises"].get(row.get("premises_id"))
        unit = indexes["units"].get(row.get("unit_id"))
        if any(item is None for item in (prop, address, building, premises, unit)):
            raise ValueError(f"{row['allocation_ref']}: one or more BP04 identities are missing")
        if prop.get("source_candidate_parcel_id") != row.get("source_candidate_parcel_id"):
            raise ValueError(f"{row['allocation_ref']}: property/parcel candidate mismatch")
        if address.get("property_id") != row.get("property_id"):
            raise ValueError(f"{row['allocation_ref']}: address/property mismatch")
        if address.get("source_ref") != row.get("bp04_address_source_ref"):
            raise ValueError(f"{row['allocation_ref']}: address source-reference mismatch")
        if address.get("source_ref") != f"SW-GEO-V1:{row['source_candidate_parcel_id']}":
            raise ValueError(f"{row['allocation_ref']}: address/parcel provenance mismatch")
        if building.get("property_id") != row.get("property_id"):
            raise ValueError(f"{row['allocation_ref']}: building/property mismatch")
        if premises.get("property_id") != row.get("property_id") or premises.get("building_id") != row.get("building_id"):
            raise ValueError(f"{row['allocation_ref']}: premises hierarchy mismatch")
        if unit.get("property_id") != row.get("property_id") or unit.get("building_id") != row.get("building_id") or unit.get("premises_id") != row.get("premises_id"):
            raise ValueError(f"{row['allocation_ref']}: unit hierarchy mismatch")
        if row.get("bp02_parcel_source_id") != stable_id("SWP", row["source_candidate_parcel_id"]):
            raise ValueError(f"{row['allocation_ref']}: BP02 parcel identity mismatch")
        if row.get("bp02_address_source_id") != stable_id("SWA", row["bp04_address_id"]):
            raise ValueError(f"{row['allocation_ref']}: BP02 address identity mismatch")
        if row.get("residence_record_created") is not False or row.get("household_record_created") is not False:
            raise ValueError(f"{row['allocation_ref']}: source allocation must remain non-materialising")

    if allocation.get("person_records_created") != 0 or allocation.get("residence_records_created") != 0 or allocation.get("household_records_created") != 0:
        raise ValueError("Candidate allocation unexpectedly claims canonical person/residence/household creation")

    return {
        "status": "PASS",
        "bp04_dataset": "SW-PROPERTY-WORLD-V1",
        "bp04_archive_sha256": world_sha,
        "bp03_allocation_manifest_sha256": supplied_manifest_sha,
        "allocation_rows": len(records),
        "unique_people_candidates": len(seen["candidate_ref"]),
        "unique_dwelling_units": len(seen["unit_id"]),
        "property_sites_indexed": len(indexes["properties"]),
        "addresses_indexed": len(indexes["addresses"]),
        "buildings_indexed": len(indexes["buildings"]),
        "premises_indexed": len(indexes["premises"]),
        "units_indexed": len(indexes["units"]),
        "source_database_writes": 0,
        "people_created": 0,
        "residences_created": 0,
        "households_created": 0,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--property-world", type=Path, required=True)
    parser.add_argument("--allocation", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(reconcile(args.property_world, args.allocation), indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
