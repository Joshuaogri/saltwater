"""Read-only BP03 capacity assessment for the exact 9,000 selected dwelling units.

This is a planning estimate, not proof of actual occupancy, household composition,
habitability certification, or infrastructure capacity. Missing evidence is reported,
never silently imputed. No database connection or write is performed.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
from collections import defaultdict
from pathlib import Path
from typing import Any

from runtime.opening_resident_dwelling_allocation import (
    PROPERTY_PATH, build_opening_resident_dwelling_allocation, _columnar_rows,
)

EXPECTED = 9000
# Gross/net floor area thresholds are explicit planning assumptions, not legal standards.
SQM_PER_PERSON = {"conservative": 30.0, "planning": 25.0, "upper_illustrative": 20.0}
FLOOR_AREA_FIELDS = (
    "floor_area_m2", "floor_area_sqm", "floor_area", "net_floor_area_sqm",
    "gross_floor_area_sqm", "area_sqm", "area_m2", "floor_area_square_metres",
)
CONDITION_FIELDS = ("unit_condition", "condition_status", "condition", "building_condition", "premises_condition")
AVAILABILITY_FIELDS = ("availability_status", "occupancy_status", "letting_status", "unit_status")
SUITABILITY_FIELDS = ("suitability_state", "occupancy_suitability")
FITOUT_FIELDS = ("fitout_state", "fitout_standard")
ALLOCATION_STATE_FIELDS = ("occupancy_state",)


def _first_value(rows: list[dict[str, Any]], fields: tuple[str, ...]) -> Any:
    for row in rows:
        for field in fields:
            value = row.get(field)
            if value is not None and value != "":
                return value
    return None


def _number(value: Any) -> float | None:
    if isinstance(value, bool) or value is None:
        return None
    try:
        result = float(str(value).replace(",", "").strip())
    except (TypeError, ValueError):
        return None
    if result <= 0:
        return None
    return result


def _is_unsuitable(condition: Any) -> bool:
    if condition is None:
        return False
    value = str(condition).strip().lower().replace("-", "_").replace(" ", "_")
    return value in {"unsuitable", "uninhabitable", "condemned", "unsafe", "derelict", "demolished", "not_habitable"}


def _load_index(document: dict, table: str, key: str) -> dict[str, dict]:
    return {str(row[key]): row for row in _columnar_rows(document, table) if row.get(key) is not None}


def assess(property_document: dict, allocation: dict) -> dict[str, Any]:
    records = allocation.get("records", [])
    if allocation.get("candidate_count") != EXPECTED or len(records) != EXPECTED:
        raise ValueError("BP03 assessment requires exactly 9,000 selected dwelling units")
    if len({str(r.get("unit_id")) for r in records}) != EXPECTED:
        raise ValueError("selected BP03 dwelling units are not unique")

    properties = _load_index(property_document, "properties", "property_id")
    buildings = _load_index(property_document, "buildings", "building_id")
    premises = _load_index(property_document, "premises", "premises_id")
    units = _load_index(property_document, "units", "unit_id")

    groups: dict[str, dict] = defaultdict(lambda: {
        "selected_units": 0, "floor_area_verified_units": 0,
        "missing_floor_area_units": 0, "unsuitable_condition_units": 0,
        "condition_unverified_units": 0, "residential_allocation_unassigned_units": 0,
        "availability_available_units": 0, "availability_occupied_units": 0,
        "availability_reserved_units": 0, "availability_under_maintenance_units": 0,
        "availability_not_available_units": 0, "availability_unverified_units": 0,
        "suitability_suitable_units": 0, "suitability_restricted_units": 0,
        "suitability_unsuitable_units": 0, "suitability_not_assessed_units": 0,
        "suitability_unverified_units": 0,
        "fitout_complete_units": 0, "fitout_partial_units": 0,
        "fitout_incomplete_units": 0, "fitout_not_assessed_units": 0,
        "fitout_unverified_units": 0,
        "readiness_qualified_units": 0, "readiness_not_qualified_units": 0,
        "readiness_provenance_verified_units": 0, "readiness_provenance_unverified_units": 0,
        "readiness_capacity_eligible_units": 0,
        "conservative_capacity": 0, "planning_capacity": 0,
        "upper_illustrative_capacity": 0,
    })
    totals = dict(groups["__totals__"])
    groups.pop("__totals__")

    for selected in records:
        unit_id = str(selected["unit_id"])
        unit = units.get(unit_id)
        if unit is None:
            raise ValueError(f"selected unit {unit_id} is absent from BP04 property source")
        prop = properties.get(str(selected["property_id"]), {})
        building = buildings.get(str(selected["building_id"]), {})
        premise = premises.get(str(selected["premises_id"]), {})
        evidence_rows = [unit, premise, building, prop]
        area = _number(_first_value(evidence_rows, FLOOR_AREA_FIELDS))
        condition = _first_value(evidence_rows, CONDITION_FIELDS)
        availability = _first_value(evidence_rows, AVAILABILITY_FIELDS)
        suitability = _first_value(evidence_rows, SUITABILITY_FIELDS)
        fitout = _first_value(evidence_rows, FITOUT_FIELDS)
        allocation_state = _first_value(evidence_rows, ALLOCATION_STATE_FIELDS)
        readiness_class = _first_value(evidence_rows, ("readiness_evidence_class",))
        readiness_ref = _first_value(evidence_rows, ("readiness_source_ref",))
        readiness_tick = _first_value(evidence_rows, ("readiness_effective_from_tick",))
        availability_value = str(availability).strip().lower() if availability is not None else None
        suitability_value = str(suitability).strip().lower() if suitability is not None else None
        fitout_value = str(fitout).strip().lower() if fitout is not None else None
        unsuitable = _is_unsuitable(condition)
        provenance_verified = (
            readiness_class == "generated_fictional_canon"
            and readiness_ref == f"SW-PROPERTY-WORLD-GENERATOR-001:{unit_id}:readiness-v1"
            and readiness_tick == 0
        )
        availability_ready = availability_value == "available"
        suitability_ready = suitability_value == "suitable"
        fitout_ready = fitout_value == "complete"
        readiness_qualified = availability_ready and suitability_ready and fitout_ready
        capacity_eligible = readiness_qualified and provenance_verified and area is not None and not unsuitable
        neighbourhood = str(selected["neighbourhood_id"])
        row = groups[neighbourhood]
        row["selected_units"] += 1
        if area is None:
            row["missing_floor_area_units"] += 1
        else:
            row["floor_area_verified_units"] += 1
        if condition is None:
            row["condition_unverified_units"] += 1
        elif unsuitable:
            row["unsuitable_condition_units"] += 1
        if allocation_state is not None and str(allocation_state).strip().lower() in {"unassigned", "residential_allocation_unassigned"}:
            row["residential_allocation_unassigned_units"] += 1

        availability_key = {
            "available": "availability_available_units",
            "occupied": "availability_occupied_units",
            "reserved": "availability_reserved_units",
            "under_maintenance": "availability_under_maintenance_units",
            "not_available": "availability_not_available_units",
        }.get(availability_value)
        if availability_key:
            row[availability_key] += 1
        else:
            row["availability_unverified_units"] += 1

        suitability_key = {
            "suitable": "suitability_suitable_units",
            "restricted": "suitability_restricted_units",
            "unsuitable": "suitability_unsuitable_units",
            "not_assessed": "suitability_not_assessed_units",
        }.get(suitability_value)
        if suitability_key:
            row[suitability_key] += 1
        else:
            row["suitability_unverified_units"] += 1

        fitout_key = {
            "complete": "fitout_complete_units",
            "partial": "fitout_partial_units",
            "incomplete": "fitout_incomplete_units",
            "not_assessed": "fitout_not_assessed_units",
        }.get(fitout_value)
        if fitout_key:
            row[fitout_key] += 1
        else:
            row["fitout_unverified_units"] += 1

        if readiness_qualified:
            row["readiness_qualified_units"] += 1
        else:
            row["readiness_not_qualified_units"] += 1
        if provenance_verified:
            row["readiness_provenance_verified_units"] += 1
        else:
            row["readiness_provenance_unverified_units"] += 1

        # Only units passing all readiness gates, generated-canon provenance,
        # area verification and the condition gate contribute to capacity.
        if capacity_eligible:
            row["readiness_capacity_eligible_units"] += 1
            for scenario, sqm_per_person in SQM_PER_PERSON.items():
                row[scenario + "_capacity"] += int(area // sqm_per_person)

    neighbourhood_rows = []
    for neighbourhood in sorted(groups):
        row = groups[neighbourhood]
        neighbourhood_rows.append({"neighbourhood_id": neighbourhood, **row})
        for key, value in row.items():
            totals[key] = totals.get(key, 0) + value

    raw_property = PROPERTY_PATH.read_bytes() if PROPERTY_PATH.exists() else b""
    result = {
        "schema": "saltwater-bp03-occupancy-capacity-assessment/1.0",
        "status": (
            "READINESS_QUALIFIED"
            if totals["readiness_qualified_units"] == EXPECTED
            and totals["readiness_provenance_verified_units"] == EXPECTED
            else "READINESS_SHORTFALL"
        ),
        "selected_unit_count": EXPECTED,
        "neighbourhood_count": len(neighbourhood_rows),
        "scenario_method": {
            "conservative": "sum(floor_area_sqm // 30) for selected units with verified area and no explicit unsuitable condition",
            "planning": "sum(floor_area_sqm // 25) for selected units with verified area and no explicit unsuitable condition",
            "upper_illustrative": "sum(floor_area_sqm // 20) for selected units with verified area and no explicit unsuitable condition",
            "assumptions": "Area-based illustrative planning scenarios only; thresholds are not statutory standards or verified household occupancy limits.",
        },
        "totals": totals,
        "neighbourhoods": neighbourhood_rows,
        "limitations": {
            "missing_floor_area_units": totals["missing_floor_area_units"],
            "unsuitable_condition_units": totals["unsuitable_condition_units"],
            "condition_unverified_units": totals["condition_unverified_units"],
            "suitability_unverified_units": totals["suitability_unverified_units"],
            "fitout_unverified_units": totals["fitout_unverified_units"],
            "residential_allocation_unassigned_units": totals["residential_allocation_unassigned_units"],
            "availability_unverified_units": totals["availability_unverified_units"],
            "readiness_qualified_units": totals["readiness_qualified_units"],
            "readiness_shortfall_units": EXPECTED - totals["readiness_qualified_units"],
            "readiness_provenance_unverified_units": totals["readiness_provenance_unverified_units"],
            "readiness_capacity_eligible_units": totals["readiness_capacity_eligible_units"],
            "capacity_excludes_units_failing_readiness_or_provenance": True,
            "actual_habitability": "UNVERIFIED",
            "actual_household_composition": "UNVERIFIED",
            "actual_occupancy": "UNVERIFIED",
            "infrastructure_capacity": "UNVERIFIED",
            "availability_is_not_assumed_from_active_canonical_status": True,
        },
        "source": {
            "property_world_dataset_id": property_document.get("metadata", {}).get("dataset_id", "SW-PROPERTY-WORLD-V1"),
            "property_world_sha256": hashlib.sha256(raw_property).hexdigest() if raw_property else None,
            "allocation_manifest_sha256": allocation.get("manifest_sha256"),
        },
        "database_write_performed": False,
        "neon_write_performed": False,
    }
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    allocation = build_opening_resident_dwelling_allocation()
    document = json.loads(gzip.decompress(PROPERTY_PATH.read_bytes()))
    result = assess(document, allocation)
    rendered = json.dumps(result, indent=2, sort_keys=True)
    print(rendered)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(rendered + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
