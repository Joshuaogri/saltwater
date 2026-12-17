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
        "condition_unverified_units": 0, "suitability_unverified_units": 0, "fitout_unverified_units": 0, "residential_allocation_unassigned_units": 0, "availability_verified_units": 0,
        "availability_unverified_units": 0, "conservative_capacity": 0,
        "planning_capacity": 0, "upper_illustrative_capacity": 0,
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
        unsuitable = _is_unsuitable(condition)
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
        if suitability is None or str(suitability).strip().lower() in {"unknown", "unassessed", "not_assessed"}:
            row["suitability_unverified_units"] += 1
        if fitout is None or str(fitout).strip().lower() in {"unknown", "unassessed", "not_assessed"}:
            row["fitout_unverified_units"] += 1
        if allocation_state is not None and str(allocation_state).strip().lower() in {"unassigned", "residential_allocation_unassigned"}:
            row["residential_allocation_unassigned_units"] += 1
        if availability is None:
            row["availability_unverified_units"] += 1
        else:
            row["availability_verified_units"] += 1

        # Units with an explicitly unsuitable condition or unknown area contribute
        # zero until evidence is supplied; availability remains a separately disclosed caveat.
        if area is not None and not unsuitable:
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
        "status": "ASSESSED_WITH_EVIDENCE_LIMITATIONS",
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
