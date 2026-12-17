"""Validate the complete BP03-to-BP04-to-BP02 opening resident address crosswalk.

This is a read-only check. It regenerates the deterministic BP04 allocation from
its source archive and compares every allocation with the accepted BP02 package.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
from pathlib import Path
from typing import Any

from runtime.opening_resident_dwelling_allocation import build_opening_resident_dwelling_allocation

EXPECTED = 9000
RELEASE_ID = "SW-BP02-OPERATIONAL-GEOGRAPHY-V1"


def stable_id(prefix: str, source_id: str) -> str:
    digest = hashlib.sha256(source_id.encode("utf-8")).hexdigest()[:16].upper()
    return f"{prefix}-{digest}"


def _source_id(row: dict[str, Any], key: str) -> str:
    value = row.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"BP02 {key} is missing or malformed")
    return value


def validate_crosswalk(package_path: Path) -> dict[str, Any]:
    allocation = build_opening_resident_dwelling_allocation()
    compressed = package_path.read_bytes()
    package = json.loads(gzip.decompress(compressed))
    if package.get("release_id") != RELEASE_ID:
        raise ValueError("BP02 package release identity does not match the accepted release")
    if package.get("gameplay_release_accepted") is not True:
        raise ValueError("BP02 package is not accepted for gameplay")
    if package.get("database_write_performed") is not False or package.get("neon_write_performed") is not False:
        raise ValueError("BP02 package must be a source-only artifact")
    if allocation.get("candidate_count") != EXPECTED or len(allocation.get("records", [])) != EXPECTED:
        raise ValueError("BP03 allocation does not contain exactly 9,000 candidates")
    if allocation.get("production_seed_authorized") is not False:
        raise ValueError("BP03 candidate source authority flag has changed unexpectedly")
    source_hash = allocation["source_datasets"]["property_world"]["compressed_sha256"]
    if package.get("source_hashes", {}).get("property_world_sha256") != source_hash:
        raise ValueError("BP02 and BP04 packages do not refer to the same property-world source")

    canonical = package.get("canonical_geography", {})
    parcels = {
        _source_id(row, "parcel_id"): row
        for row in canonical.get("parcels", [])
    }
    addresses = {
        _source_id(row, "address_id"): row
        for row in canonical.get("addresses", [])
    }
    if len(parcels) != len(canonical.get("parcels", [])):
        raise ValueError("BP02 parcel source IDs are not unique")
    if len(addresses) != len(canonical.get("addresses", [])):
        raise ValueError("BP02 address source IDs are not unique")

    seen_allocations: set[str] = set()
    seen_candidates: set[str] = set()
    seen_units: set[str] = set()
    distinct_addresses: set[str] = set()
    distinct_parcels: set[str] = set()
    for row in allocation["records"]:
        for field, seen in (
            ("allocation_ref", seen_allocations),
            ("candidate_ref", seen_candidates),
            ("unit_id", seen_units),
        ):
            value = row.get(field)
            if not isinstance(value, str) or not value or value in seen:
                raise ValueError(f"BP03 {field} is missing or duplicated: {value!r}")
            seen.add(value)

        expected_address = stable_id("SWA", row["bp04_address_id"])
        expected_parcel = stable_id("SWP", row["source_candidate_parcel_id"])
        if row["bp02_address_source_id"] != expected_address:
            raise ValueError(f"{row['allocation_ref']}: BP03 address hash does not match BP04 address")
        if row["bp02_parcel_source_id"] != expected_parcel:
            raise ValueError(f"{row['allocation_ref']}: BP03 parcel hash does not match BP04 parcel")
        if row["bp04_address_source_ref"] != f"SW-GEO-V1:{row['source_candidate_parcel_id']}":
            raise ValueError(f"{row['allocation_ref']}: BP04 address provenance does not match parcel")

        address = addresses.get(expected_address)
        parcel = parcels.get(expected_parcel)
        if address is None:
            raise ValueError(f"{row['allocation_ref']}: BP02 address {expected_address} is absent")
        if parcel is None:
            raise ValueError(f"{row['allocation_ref']}: BP02 parcel {expected_parcel} is absent")
        if address.get("operational_status") != "ACTIVE_IN_GAME":
            raise ValueError(f"{row['allocation_ref']}: BP02 address is not active")
        if parcel.get("operational_status") != "ACTIVE_IN_GAME":
            raise ValueError(f"{row['allocation_ref']}: BP02 parcel is not active")
        if address.get("parcel_id") != expected_parcel:
            raise ValueError(f"{row['allocation_ref']}: BP02 address points to a different parcel")
        distinct_addresses.add(expected_address)
        distinct_parcels.add(expected_parcel)

    if (len(seen_allocations), len(seen_candidates), len(seen_units)) != (EXPECTED, EXPECTED, EXPECTED):
        raise ValueError("BP03 allocation uniqueness/count reconciliation failed")
    address_parcel_pairs = "\\n".join(
        f"{address_id}|{addresses[address_id]['parcel_id']}"
        for address_id in sorted(addresses)
    )
    parcel_ids = "\\n".join(sorted(parcels))
    return {
        "status": "PASS",
        "release_id": RELEASE_ID,
        "allocation_count": len(seen_allocations),
        "distinct_bp04_dwelling_units": len(seen_units),
        "distinct_bp02_addresses": len(distinct_addresses),
        "distinct_bp02_parcels": len(distinct_parcels),
        "bp02_address_records": len(addresses),
        "bp02_parcel_records": len(parcels),
        "bp04_property_world_sha256": source_hash,
        "allocation_manifest_sha256": allocation["manifest_sha256"],
        "bp02_package_sha256": hashlib.sha256(compressed).hexdigest(),
        "bp02_address_parcel_map_sha256": hashlib.sha256(address_parcel_pairs.encode("utf-8")).hexdigest(),
        "bp02_parcel_id_set_sha256": hashlib.sha256(parcel_ids.encode("utf-8")).hexdigest(),
        "database_write_performed": False,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bp02-package", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(validate_crosswalk(args.bp02_package), indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
