"""Gameplay-facing, in-memory lookup layer for the compressed BP04 source archives.

The compressed archives remain the sole static-world source of truth. This
module builds small process-local indexes for identity and navigation, consumes
canonical BP-02 gameplay parcel/address IDs and access locators, and does not
create or persist typed property/business rows.
"""
from __future__ import annotations

import hashlib
import re
from typing import Any, Iterable

from runtime.bp04_archive_reader import load_dataset

WORLD = "SW-PROPERTY-WORLD-V1"
BUSINESSES = "SW-BUSINESS-REGISTRY-V1"
BUSINESS_OPERATIONS = "SW-BUSINESS-OPERATIONS-V1"

# Collection -> entity type -> stable identity field -> fields retained in the
# process-local lookup index. Full source archives remain untouched.
COLLECTIONS = {
    WORLD: {
        "properties": ("property", "property_id", (
            "property_id", "address_id", "bp02_parcel_id", "bp02_address_id", "source_candidate_parcel_id",
            "source_district_id", "source_neighbourhood_id", "primary_use",
            "site_state", "canonical_status", "building_ids", "provenance", "recorded_at", "effective_from",
        )),
        "addresses": ("address", "address_id", (
            "address_id", "bp02_address_id", "bp02_parcel_id", "property_id", "address_label", "street_number",
            "street_name", "road_id", "postcode", "district_id", "district_name",
            "neighbourhood_id", "neighbourhood_name", "building_ids",
            "address_type", "source_ref", "recorded_at", "effective_from", "uncertainty",
        )),
        "buildings": ("building", "building_id", (
            "building_id", "property_id", "address_id", "building_number",
            "building_form", "building_use", "building_configuration",
            "storeys_above", "construction_year", "building_condition",
            "premises_ids", "access_point_ids",
        )),
        "premises": ("premises", "premises_id", (
            "premises_id", "property_id", "building_id", "address_id",
            "floor_name", "primary_function", "unit_ids",
        )),
        "units": ("unit", "unit_id", (
            "unit_id", "property_id", "building_id", "premises_id", "address_id",
            "unit_locator", "unit_class", "primary_use", "occupancy_state",
            "operator_business_id",
        )),
        "access_points": ("access_point", "access_point_id", (
            "access_point_id", "bp02_access_point_id", "bp02_locator_status",
            "bp02_coordinate_reference", "point_m", "effective_from_tick",
            "effective_to_tick", "canonical_status", "point_status",
            "property_id", "building_id", "premises_id", "unit_id", "access_type", "access_modes",
        )),
    },
    BUSINESS_OPERATIONS: {
        "daily_schedules": ("business_schedule", "business_schedule_id", (
            "business_schedule_id", "business_id", "establishment_id", "day_of_week",
            "day_number", "operating_status", "is_open_to_customers",
            "customer_open_time", "customer_close_time", "service_window",
            "staff_shift_pattern", "delivery_window_start", "delivery_window_end",
            "emergency_contact_route", "valid_from_tick", "valid_to_tick", "source_generator",
        )),
    },
    BUSINESSES: {
        "businesses": ("business", "business_id", (
            "business_id", "registered_name", "trading_name", "sector",
            "primary_activity", "legal_form", "business_size", "employee_band",
            "status", "parent_business_id", "primary_establishment_id", "provenance", "recorded_at", "effective_from",
            "registered_address_id",
        )),
        "establishments": ("establishment", "establishment_id", (
            "establishment_id", "business_id", "establishment_name",
            "establishment_type", "property_id", "building_id", "premises_id",
            "unit_id", "address_id", "district_id", "neighbourhood_id",
            "floor_level", "unit_locator", "operating_status", "customer_access",
            "delivery_access",
        )),
    },
    "SW-PROPERTY-TENURE-V1": {
        "occupancies": ("occupancy", "occupancy_id", (
            "occupancy_id", "property_id", "building_id", "premises_id", "unit_id",
            "occupant_type", "occupant_business_id", "establishment_id", "agreement_id",
            "occupancy_status", "effective_from_year", "effective_to_year",
            "population_person_ids", "source_basis",
        )),
    },
    "SW-PROPERTY-SECURITY-ACCESS-V1": {
        "doors": ("security_door", "door_id", (
            "door_id", "access_point_id", "property_id", "building_id", "door_role",
            "door_type", "door_state", "route_id",
        )),
        "locks": ("security_lock", "lock_id", (
            "lock_id", "door_id", "access_point_id", "property_id", "building_id",
            "lock_type", "security_grade", "outside_entry_control", "inside_egress",
            "fail_state", "monitoring_state", "lock_state",
        )),
        "access_zones": ("access_zone", "access_zone_id", (
            "access_zone_id", "property_id", "building_id", "premises_id", "unit_id",
            "zone_type", "security_level", "zone_state", "parent_zone_id",
        )),
        "access_groups": ("access_group", "access_group_id", (
            "access_group_id", "group_type", "property_id", "building_id", "premises_id",
            "unit_id", "business_id", "occupancy_id", "group_status",
            "member_person_ids", "credential_issue_mode",
        )),
        "organisation_access_assignments": ("access_assignment", "access_assignment_id", (
            "access_assignment_id", "access_group_id", "business_id", "occupancy_id",
            "permission_set_id", "assignment_basis", "assignment_status",
            "person_credentials_created",
        )),
    },
    "SW-BUILDING-SERVICES-V1": {
        "utility_connections": ("utility_connection", "utility_connection_id", (
            "utility_connection_id", "property_id", "primary_building_id", "utility_type",
            "provider_organisation_id", "connection_point_type", "connection_capacity_band",
            "supply_redundancy", "connection_state", "is_live_game_connection",
            "effective_from_tick",
        )),
        "building_systems": ("building_system", "building_system_id", (
            "building_system_id", "property_id", "building_id", "system_type",
            "system_status", "condition", "capacity_band", "redundancy_profile",
            "control_mode", "inspection_cycle_days", "last_inspection_year",
            "next_inspection_due_tick", "provider_organisation_id", "effective_from_tick",
        )),
        "equipment_assets": ("equipment_asset", "equipment_id", (
            "equipment_id", "building_system_id", "property_id", "building_id",
            "equipment_type", "equipment_reference", "condition", "operational_state",
            "maintenance_class", "replacement_priority",
        )),
        "meters": ("meter", "meter_id", (
            "meter_id", "utility_account_id", "utility_connection_id", "property_id",
            "building_id", "unit_id", "utility_type", "meter_role", "meter_type",
            "serial_reference", "read_frequency", "meter_state", "reading_value",
            "effective_from_tick",
        )),
        "business_utility_responsibilities": ("utility_responsibility", "service_responsibility_id", (
            "service_responsibility_id", "property_id", "building_id", "premises_id",
            "unit_id", "occupancy_id", "occupant_business_id", "utility_scope",
            "responsibility_profile", "metering_basis",
        )),
    },
    "SW-PROPERTY-FACILITIES-OPERATIONS-V1": {
        "facilities_contracts": ("facility_contract", "facilities_contract_id", (
            "facilities_contract_id", "property_id", "service_type", "service_scope",
            "managing_organisation_id", "service_provider_organisation_id",
            "contract_state", "activation_profile", "service_frequency", "service_window",
            "effective_from_tick", "financial_terms", "performance_actuals",
        )),
        "service_schedules": ("service_schedule", "service_schedule_id", (
            "service_schedule_id", "property_id", "building_id", "premises_id",
            "service_type", "service_frequency", "next_due_tick", "schedule_state",
            "service_contract_id",
        )),
        "service_zones": ("service_zone", "service_zone_id", (
            "service_zone_id", "property_id", "building_id", "premises_id",
            "service_type", "scope", "access_constraints", "zone_state",
        )),
        "service_level_agreements": ("service_level_agreement", "sla_id", (
            "sla_id", "facilities_contract_id", "service_type", "target_frequency",
            "response_priority", "performance_measure", "target_state",
            "missed_service_escalation", "critical_failure_escalation",
        )),
    },
}

ALIASES = {
    "property": "property", "property_id": "property",
    "parcel": "property", "parcel_id": "property", "parcel_design_id": "property",
    "bp02_parcel_id": "property", "canonical_parcel_id": "property",
    "address": "address", "address_id": "address", "address_design_id": "address",
    "bp02_address_id": "address", "canonical_address_id": "address",
    "building": "building", "building_id": "building",
    "premises": "premises", "premises_id": "premises",
    "unit": "unit", "unit_id": "unit",
    "access_point": "access_point", "access_point_id": "access_point",
    "business": "business", "business_id": "business",
    "business_schedule": "business_schedule", "business_schedule_id": "business_schedule",
    "establishment": "establishment", "establishment_id": "establishment",
    "occupancy": "occupancy", "occupancy_id": "occupancy",
    "security_door": "security_door", "door_id": "security_door",
    "security_lock": "security_lock", "lock_id": "security_lock",
    "access_zone": "access_zone", "access_zone_id": "access_zone",
    "access_group": "access_group", "access_group_id": "access_group",
    "access_assignment": "access_assignment", "access_assignment_id": "access_assignment",
    "utility_connection": "utility_connection", "utility_connection_id": "utility_connection",
    "building_system": "building_system", "building_system_id": "building_system",
    "equipment_asset": "equipment_asset", "equipment_id": "equipment_asset",
    "meter": "meter", "meter_id": "meter",
    "utility_responsibility": "utility_responsibility", "service_responsibility_id": "utility_responsibility",
    "facility_contract": "facility_contract", "facilities_contract_id": "facility_contract",
    "service_schedule": "service_schedule", "service_schedule_id": "service_schedule",
    "service_zone": "service_zone", "service_zone_id": "service_zone",
    "service_level_agreement": "service_level_agreement", "sla_id": "service_level_agreement",
}

SEARCH_FIELDS = {
    "address": ("address_id", "bp02_address_id", "address_design_id", "address_label", "street_name", "postcode",
                "district_name", "neighbourhood_name"),
    "business": ("business_id", "registered_name", "trading_name",
                 "sector", "primary_activity"),
    "property": ("property_id", "bp02_parcel_id", "parcel_design_id", "source_candidate_parcel_id",
                 "primary_use", "source_district_id", "source_neighbourhood_id"),
}
SEARCH_ID_FIELDS = {"address": "address_id", "business": "business_id", "property": "property_id"}


def _bigrams(value: str) -> set[str]:
    return {value[index:index + 2] for index in range(len(value) - 1)}



def _stable_design_id(prefix: str, source_id: str) -> str:
    digest = hashlib.sha256(str(source_id).encode("utf-8")).hexdigest()[:16].upper()
    return f"{prefix}-{digest}"


def _normalise(value: Any) -> str:
    return re.sub(r"[^a-z0-9]+", " ", str(value or "").casefold()).strip()


def _record_provenance(
    source_row: dict, dataset_id: str, collection_name: str, canon_status: str | None
) -> dict:
    """Expose source lineage, assertion kind and explicit uncertainty without guessing."""
    evidence_class = source_row.get("evidence_class")
    if evidence_class == "source_documented":
        origin_class = "documented_source"
    elif evidence_class == "gameplay_action":
        origin_class = "gameplay_event"
    elif evidence_class == "generated_fictional_canon" or canon_status == "CANONICAL_FICTIONAL_GAME_WORLD":
        origin_class = "generated_fictional_canon"
    else:
        origin_class = "source_archive_record"

    keys = set(source_row)
    claim_fields = {"claim_status", "claim_basis", "claim_causation", "dispute_status", "dispute_ref"}
    if keys & claim_fields:
        assertion_class = "claim_or_dispute"
    elif any("estimate" in key for key in keys):
        assertion_class = "estimate"
    elif source_row.get("actual_state_source") == "not_observed":
        assertion_class = "unobserved_state"
    elif any(key.startswith("observed_") or key.startswith("observation_") for key in keys):
        assertion_class = "observation"
    elif "summary" in collection_name.casefold():
        assertion_class = "derived_summary"
    else:
        assertion_class = "canonical_record"

    uncertainty_fields = (
        "confidence", "confidence_code", "date_precision", "historical_date_known",
        "claim_status", "dispute_status", "actual_state_source",
        "observation_status", "estimate_confidence",
    )
    uncertainty = {
        field: source_row[field]
        for field in uncertainty_fields
        if field in source_row
    }
    return {
        "origin_class": origin_class,
        "assertion_class": assertion_class,
        "source_dataset": dataset_id,
        "source_collection": collection_name,
        "source_ref": source_row.get("source_ref"),
        "source_basis": source_row.get("source_basis"),
        "evidence_class": evidence_class,
        "uncertainty": uncertainty,
        "classification_rule": "explicit_fields_only_no_historical_fact_inference",
    }


def _rows(document: dict, collection_name: str) -> Iterable[dict]:
    collection = document.get("tables", {}).get(collection_name)
    if collection is None:
        raise KeyError(f"BP04 collection not found: {collection_name}")
    columns = collection.get("columns")
    values = collection.get("rows")
    if not isinstance(columns, list) or not isinstance(values, list):
        raise ValueError(f"Malformed BP04 collection: {collection_name}")
    for number, values_row in enumerate(values):
        if not isinstance(values_row, list) or len(values_row) != len(columns):
            raise ValueError(f"Malformed BP04 row {collection_name}[{number}]")
        yield dict(zip(columns, values_row))


class BP04Lookup:
    """Build a read-only process-local index from the two core BP04 datasets.

    Construction reads each archive once, verifies its SHA-256 through the
    archive reader, and retains only identity/navigation fields. Recreate the
    instance after a new release is activated; do not use it as a write model.
    """

    def __init__(self, conn, *, connection_factory=None):
        if connection_factory is not None and not callable(connection_factory):
            raise TypeError("connection_factory must be callable")
        self._connection_factory = connection_factory
        self._by_id: dict[str, dict[str, dict]] = {
            kind: {} for kind in set(ALIASES.values())
        }
        self._search_rows: dict[str, list[dict]] = {
            "address": [], "business": [], "property": []
        }
        self._businesses_by_property: dict[str, list[str]] = {}
        self._establishments_by_business: dict[str, list[dict]] = {}
        self._business_schedules_by_business: dict[str, list[dict]] = {}
        self._business_staffing_profiles_cache: tuple[dict, ...] | None = None
        self._buildings_by_property: dict[str, list[dict]] = {}
        self._addresses_by_property: dict[str, dict] = {}
        self._source_counts: dict[str, int] = {}
        self._design_id_to_source: dict[str, dict[str, str]] = {"property": {}, "address": {}}
        self._by_property: dict[tuple[str, str], list[dict]] = {}

        for dataset_id, collections in COLLECTIONS.items():
            try:
                document = load_dataset(conn, dataset_id)
            except KeyError:
                # The world and business registries are the minimum viable lookup
                # source. Additional operational archives are optional for older
                # test fixtures and deployments; when present, they are indexed
                # without changing the core lookup contract.
                if dataset_id in {WORLD, BUSINESSES}:
                    raise
                for collection_name in collections:
                    self._source_counts[f"{dataset_id}.{collection_name}"] = 0
                continue
            for collection_name, (kind, id_field, retained_fields) in collections.items():
                count = 0
                for source_row in _rows(document, collection_name):
                    identity = source_row.get(id_field)
                    if not identity:
                        raise ValueError(
                            f"Missing {id_field} in {dataset_id}.{collection_name}"
                        )
                    key = str(identity)
                    if key in self._by_id[kind]:
                        raise ValueError(f"Duplicate {kind} identity: {key}")
                    record = {field: source_row.get(field) for field in retained_fields}
                    record["record_type"] = kind
                    record["provenance"] = _record_provenance(
                        source_row, dataset_id, collection_name,
                        document.get("canon_status") or document.get("metadata", {}).get("canon_status"),
                    )
                    if kind == "property":
                        candidate_id = record.get("source_candidate_parcel_id")
                        if not candidate_id:
                            raise ValueError(f"Property {key} has no parcel candidate identity")
                        design_id = record.get("bp02_parcel_id") or _stable_design_id("SWP", candidate_id)
                        is_canonical = bool(record.get("bp02_parcel_id"))
                        record.update({
                            "parcel_id": design_id,
                            "parcel_design_id": design_id,
                            "parcel_identity_status": "CANONICAL_GAMEPLAY_IDENTITY" if is_canonical else "STABLE_DESIGN_IDENTITY",
                            "parcel_operational_status": "ACTIVE_IN_GAME" if is_canonical else "NOT_APPROVED_FOR_OPERATIONAL_SEED",
                        })
                    elif kind == "address":
                        design_id = record.get("bp02_address_id") or _stable_design_id("SWA", key)
                        is_canonical = bool(record.get("bp02_address_id"))
                        record.update({
                            "bp02_address_id": design_id,
                            "address_design_id": design_id,
                            "address_identity_status": "CANONICAL_GAMEPLAY_IDENTITY" if is_canonical else "STABLE_DESIGN_IDENTITY",
                            "address_operational_status": "ACTIVE_IN_GAME" if is_canonical else "NOT_APPROVED_FOR_OPERATIONAL_SEED",
                        })
                    else:
                        design_id = None
                    if design_id:
                        aliases = self._design_id_to_source[kind]
                        if design_id in aliases:
                            raise ValueError(f"Duplicate {kind} design identity: {design_id}")
                        aliases[design_id] = key
                    self._by_id[kind][key] = record
                    count += 1
                self._source_counts[f"{dataset_id}.{collection_name}"] = count

        # Cross-register property index: every returned record remains sourced
        # from its original compressed archive; this is a read-only process-local
        # projection for police gameplay enquiries.
        for kind, records in self._by_id.items():
            for record in records.values():
                property_id = record.get("property_id")
                if property_id:
                    self._by_property.setdefault((kind, str(property_id)), []).append(record)

        self._search_rows["address"] = list(self._by_id["address"].values())
        self._search_rows["property"] = list(self._by_id["property"].values())
        self._search_rows["business"] = list(self._by_id["business"].values())

        # Build a compact bigram inverted index once. Search remains substring-
        # compatible, but no longer normalises and scans all 10k business rows
        # for every player query.
        self._search_haystacks: dict[str, dict[str, tuple[str, dict]]] = {}
        self._search_ngrams: dict[str, dict[str, set[str]]] = {}
        for kind, records in self._search_rows.items():
            id_field = SEARCH_ID_FIELDS[kind]
            haystacks: dict[str, tuple[str, dict]] = {}
            postings: dict[str, set[str]] = {}
            for record in records:
                key = str(record[id_field])
                haystack = " ".join(_normalise(record.get(field)) for field in SEARCH_FIELDS[kind])
                haystacks[key] = (haystack, record)
                for gram in _bigrams(haystack):
                    postings.setdefault(gram, set()).add(key)
            self._search_haystacks[kind] = haystacks
            self._search_ngrams[kind] = postings

        for address in self._by_id["address"].values():
            property_id = address.get("property_id")
            if property_id:
                if property_id in self._addresses_by_property:
                    raise ValueError(f"Multiple primary address records for property {property_id}")
                self._addresses_by_property[property_id] = address

        for building in self._by_id["building"].values():
            self._buildings_by_property.setdefault(building.get("property_id"), []).append(building)

        for establishment in self._by_id["establishment"].values():
            business_id = establishment.get("business_id")
            property_id = establishment.get("property_id")
            if business_id:
                self._establishments_by_business.setdefault(business_id, []).append(establishment)
            if property_id and business_id:
                self._businesses_by_property.setdefault(property_id, []).append(business_id)

        # Fail closed on dangling core identity links instead of returning
        # misleading partial details to gameplay callers.
        for property_id, prop in self._by_id["property"].items():
            address_id = prop.get("address_id")
            if address_id and address_id not in self._by_id["address"]:
                raise ValueError(f"Property {property_id} references missing address {address_id}")
        for address in self._by_id["address"].values():
            if address.get("property_id") not in self._by_id["property"]:
                raise ValueError(f"Address {address['address_id']} references missing property")
        for building in self._by_id["building"].values():
            property_id = building.get("property_id")
            if property_id not in self._by_id["property"]:
                raise ValueError(f"Building {building['building_id']} references missing property")
            address_id = building.get("address_id")
            if address_id and address_id not in self._by_id["address"]:
                raise ValueError(f"Building {building['building_id']} references missing address")
        for premises in self._by_id["premises"].values():
            for field, kind in (("property_id", "property"), ("building_id", "building"),
                                ("address_id", "address")):
                value = premises.get(field)
                if value and value not in self._by_id[kind]:
                    raise ValueError(
                        f"Premises {premises['premises_id']} references missing {kind} {value}"
                    )
            building = self._by_id["building"].get(premises.get("building_id"))
            if building and building.get("property_id") != premises.get("property_id"):
                raise ValueError(
                    f"Premises {premises['premises_id']} property/building relationship conflicts"
                )
        for unit in self._by_id["unit"].values():
            for field, kind in (("property_id", "property"), ("building_id", "building"),
                                ("premises_id", "premises"), ("address_id", "address")):
                value = unit.get(field)
                if value and value not in self._by_id[kind]:
                    raise ValueError(
                        f"Unit {unit['unit_id']} references missing {kind} {value}"
                    )
            premises = self._by_id["premises"].get(unit.get("premises_id"))
            if premises and any(
                premises.get(field) != unit.get(field)
                for field in ("property_id", "building_id")
            ):
                raise ValueError(f"Unit {unit['unit_id']} premises hierarchy conflicts")
        for access_point in self._by_id["access_point"].values():
            for field, kind in (("property_id", "property"), ("building_id", "building"),
                                ("premises_id", "premises"), ("unit_id", "unit")):
                value = access_point.get(field)
                if value and value not in self._by_id[kind]:
                    raise ValueError(
                        f"Access point {access_point['access_point_id']} references missing {kind} {value}"
                    )
            unit = self._by_id["unit"].get(access_point.get("unit_id"))
            if unit and any(
                unit.get(field) != access_point.get(field)
                for field in ("property_id", "building_id", "premises_id")
            ):
                raise ValueError(
                    f"Access point {access_point['access_point_id']} unit hierarchy conflicts"
                )
        for establishment in self._by_id["establishment"].values():
            for field, kind in (
                ("business_id", "business"), ("property_id", "property"),
                ("building_id", "building"), ("premises_id", "premises"),
                ("unit_id", "unit"), ("address_id", "address"),
            ):
                value = establishment.get(field)
                if value and value not in self._by_id[kind]:
                    raise ValueError(
                        f"Establishment {establishment['establishment_id']} "
                        f"references missing {kind} {value}"
                    )

        # Operating schedules are a separate BP04 archive. They must resolve
        # to the same registered business and establishment; they are not copied
        # into typed property/business tables.
        for schedule in self._by_id["business_schedule"].values():
            business_id = schedule.get("business_id")
            establishment_id = schedule.get("establishment_id")
            business = self._by_id["business"].get(business_id)
            establishment = self._by_id["establishment"].get(establishment_id)
            if business is None or establishment is None:
                raise ValueError(
                    f"Business schedule {schedule['business_schedule_id']} has a dangling business or establishment"
                )
            if establishment.get("business_id") != business_id:
                raise ValueError(
                    f"Business schedule {schedule['business_schedule_id']} establishment belongs to another business"
                )
            self._business_schedules_by_business.setdefault(business_id, []).append(schedule)

        # Business registry links are reciprocal: a parent company, registered
        # address and declared primary establishment must resolve to the same
        # canonical source identities, not merely to arbitrary existing rows.
        primary_establishment_owners = {}
        for business in self._by_id["business"].values():
            business_id = business["business_id"]
            parent_id = business.get("parent_business_id")
            if parent_id:
                if parent_id not in self._by_id["business"]:
                    raise ValueError(
                        f"Business {business_id} references missing parent business {parent_id}"
                    )
                if parent_id == business_id:
                    raise ValueError(f"Business {business_id} cannot be its own parent")
            registered_address_id = business.get("registered_address_id")
            if registered_address_id and registered_address_id not in self._by_id["address"]:
                raise ValueError(
                    f"Business {business_id} references missing registered address "
                    f"{registered_address_id}"
                )
            primary_id = business.get("primary_establishment_id")
            if primary_id:
                primary = self._by_id["establishment"].get(primary_id)
                if primary is None:
                    raise ValueError(
                        f"Business {business_id} references missing primary establishment {primary_id}"
                    )
                if primary.get("business_id") != business_id:
                    raise ValueError(
                        f"Business {business_id} primary establishment belongs to another business"
                    )
                owner = primary_establishment_owners.setdefault(primary_id, business_id)
                if owner != business_id:
                    raise ValueError(
                        f"Primary establishment {primary_id} is assigned to multiple businesses"
                    )

        # Reject corporate-parent cycles; parent/child relationships must form
        # an acyclic ownership hierarchy even when every referenced ID exists.
        for business_id in self._by_id["business"]:
            visited = set()
            current_id = business_id
            while current_id:
                if current_id in visited:
                    raise ValueError(f"Business parent hierarchy contains a cycle at {current_id}")
                visited.add(current_id)
                current = self._by_id["business"].get(current_id)
                current_id = current.get("parent_business_id") if current else None

        for establishment in self._by_id["establishment"].values():
            establishment_id = establishment["establishment_id"]
            building = self._by_id["building"].get(establishment.get("building_id"))
            premises = self._by_id["premises"].get(establishment.get("premises_id"))
            unit = self._by_id["unit"].get(establishment.get("unit_id"))
            address = self._by_id["address"].get(establishment.get("address_id"))
            if building and establishment.get("property_id") != building.get("property_id"):
                raise ValueError(
                    f"Establishment {establishment_id} property/building relationship conflicts"
                )
            if premises and any(
                premises.get(field) != establishment.get(field)
                for field in ("property_id", "building_id")
                if premises.get(field) is not None and establishment.get(field) is not None
            ):
                raise ValueError(
                    f"Establishment {establishment_id} premises hierarchy conflicts"
                )
            if unit and any(
                unit.get(field) != establishment.get(field)
                for field in ("property_id", "building_id", "premises_id")
                if unit.get(field) is not None and establishment.get(field) is not None
            ):
                raise ValueError(
                    f"Establishment {establishment_id} unit hierarchy conflicts"
                )
            if address and establishment.get("property_id") != address.get("property_id"):
                raise ValueError(
                    f"Establishment {establishment_id} property/address relationship conflicts"
                )
            for linked, linked_address_id, label in (
                (building, building.get("address_id") if building else None, "building"),
                (premises, premises.get("address_id") if premises else None, "premises"),
                (unit, unit.get("address_id") if unit else None, "unit"),
            ):
                if linked_address_id and establishment.get("address_id") and linked_address_id != establishment.get("address_id"):
                    raise ValueError(
                        f"Establishment {establishment_id} address/{label} relationship conflicts"
                    )

    @property
    def counts(self) -> dict[str, int]:
        """Number of indexed source identities, by dataset collection."""
        return dict(self._source_counts)

    def source_summary(self) -> dict:
        """Return indexed counts explicitly marked as a derived summary."""
        return {
            "provenance": {
                "origin_class": "source_archive_metadata",
                "assertion_class": "derived_summary",
                "source_datasets": list(COLLECTIONS),
                "classification_rule": "counts_are_derived_from_indexed_source_rows",
            },
            "collection_counts": self.counts,
        }

    def get(self, entity_type: str, identifier: str) -> dict | None:
        """Return one indexed identity record, or None when it does not exist."""
        kind = ALIASES.get(entity_type)
        if kind is None:
            raise ValueError(f"Unsupported BP04 entity type: {entity_type}")
        key = str(identifier)
        key = self._design_id_to_source.get(kind, {}).get(key, key)
        record = self._by_id[kind].get(key)
        return dict(record) if record is not None else None

    def search(self, entity_type: str, query: str, limit: int = 20) -> list[dict]:
        """Case-insensitive partial search using a prebuilt bounded-result index."""
        if not isinstance(limit, int) or isinstance(limit, bool) or not 1 <= limit <= 100:
            raise ValueError("limit must be an integer from 1 to 100")
        kind = ALIASES.get(entity_type)
        if kind not in {"address", "business", "property"}:
            raise ValueError("search supports address, business or property")
        needle = _normalise(query)
        if len(needle) < 2:
            raise ValueError("search query must contain at least two characters")

        postings = self._search_ngrams[kind]
        grams = _bigrams(needle)
        candidate_sets = [postings.get(gram) for gram in grams]
        if any(candidates is None for candidates in candidate_sets):
            return []

        candidate_ids = set.intersection(*(candidates for candidates in candidate_sets))
        haystacks = self._search_haystacks[kind]
        id_field = SEARCH_ID_FIELDS[kind]
        matches = []
        for key in candidate_ids:
            haystack, record = haystacks[key]
            if needle in haystack:
                matches.append(record)
        matches.sort(key=lambda row: str(row.get(id_field)))
        return [dict(row) for row in matches[:limit]]

    def property_detail(self, property_id: str) -> dict | None:
        """Resolve a property, its primary address, buildings and operators."""
        prop = self.get("property", property_id)
        if prop is None:
            return None
        property_id = prop["property_id"]
        address_id = prop.get("address_id")
        address = self.get("address", address_id) if address_id else None
        buildings = sorted(
            (dict(row) for row in self._buildings_by_property.get(property_id, [])),
            key=lambda row: str(row.get("building_id")),
        )
        businesses = []
        for business_id in sorted(set(self._businesses_by_property.get(property_id, []))):
            business = self.get("business", business_id)
            if business:
                businesses.append(business)
        by_property = lambda kind: [
            dict(row) for row in sorted(
                self._by_property.get((kind, str(property_id)), []),
                key=lambda row: str(next((value for key, value in row.items() if key.endswith("_id") and key != "property_id"), "")),
            )
        ]
        access_group_ids = {row["access_group_id"] for row in by_property("access_group")}
        access_assignments = sorted(
            (dict(row) for row in self._by_id["access_assignment"].values()
             if row.get("access_group_id") in access_group_ids),
            key=lambda row: str(row.get("access_assignment_id")),
        )
        facility_contracts = by_property("facility_contract")
        facility_contract_ids = {row["facilities_contract_id"] for row in facility_contracts}
        service_level_agreements = sorted(
            (dict(row) for row in self._by_id["service_level_agreement"].values()
             if row.get("facilities_contract_id") in facility_contract_ids),
            key=lambda row: str(row.get("sla_id")),
        )
        return {
            "property": prop,
            "address": address,
            "buildings": buildings,
            "businesses": businesses,
            "occupancies": by_property("occupancy"),
            "access_points": by_property("access_point"),
            "security_doors": by_property("security_door"),
            "security_locks": by_property("security_lock"),
            "access_zones": by_property("access_zone"),
            "access_groups": by_property("access_group"),
            "access_assignments": access_assignments,
            "utility_connections": by_property("utility_connection"),
            "building_systems": by_property("building_system"),
            "equipment_assets": by_property("equipment_asset"),
            "meters": by_property("meter"),
            "utility_responsibilities": by_property("utility_responsibility"),
            "facility_contracts": facility_contracts,
            "service_schedules": by_property("service_schedule"),
            "service_zones": by_property("service_zone"),
            "service_level_agreements": service_level_agreements,
            "geography_binding": "bp02_canonical_gameplay_identity_bound",
            "bp02_parcel_id": prop.get("bp02_parcel_id"),
            "bp02_address_id": prop.get("bp02_address_id"),
            "operational_geography_approved": (
                prop.get("parcel_operational_status") == "ACTIVE_IN_GAME"
                and address is not None
                and address.get("address_operational_status") == "ACTIVE_IN_GAME"
            ),
        }

    def business_detail(self, business_id: str) -> dict | None:
        """Resolve a business and all establishments to their property addresses."""
        business = self.get("business", business_id)
        if business is None:
            return None
        establishments = []
        for source in sorted(
            self._establishments_by_business.get(business_id, []),
            key=lambda row: str(row.get("establishment_id")),
        ):
            row = dict(source)
            row["address"] = self.get("address", row.get("address_id")) if row.get("address_id") else None
            row["property"] = self.get("property", row.get("property_id")) if row.get("property_id") else None
            establishments.append(row)
        occupancies = sorted(
            (dict(row) for row in self._by_id["occupancy"].values()
             if row.get("occupant_business_id") == business_id),
            key=lambda row: str(row.get("occupancy_id")),
        )
        return {
            "business": business,
            "establishments": establishments,
            "occupancies": occupancies,
            "utility_responsibilities": sorted(
                (dict(row) for row in self._by_id["utility_responsibility"].values()
                 if row.get("occupant_business_id") == business_id),
                key=lambda row: str(row.get("service_responsibility_id")),
            ),
            "access_groups": sorted(
                (dict(row) for row in self._by_id["access_group"].values()
                 if row.get("business_id") == business_id),
                key=lambda row: str(row.get("access_group_id")),
            ),
        }

    def _current_business_schedules(self, business_id: str, establishment_id: str, world_tick: int) -> list[dict]:
        if not isinstance(business_id, str) or not business_id.strip():
            raise ValueError("business_id must be a non-empty string")
        if not isinstance(establishment_id, str) or not establishment_id.strip():
            raise ValueError("establishment_id must be a non-empty string")
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        business = self._by_id["business"].get(business_id)
        establishment = self._by_id["establishment"].get(establishment_id)
        if (business is None or establishment is None
            or establishment.get("establishment_id") != establishment_id
            or establishment.get("business_id") != business_id):
            raise ValueError("BP04 business/establishment reference does not resolve to the same archived owner")
        if business.get("status") != "active":
            return []
        rows = []
        for schedule in self._business_schedules_by_business.get(business_id, []):
            if schedule.get("establishment_id") != establishment_id:
                continue
            if schedule.get("operating_status") not in {"active", "open"}:
                continue
            valid_from = schedule.get("valid_from_tick")
            valid_to = schedule.get("valid_to_tick")
            if type(valid_from) is not int or valid_from > world_tick:
                continue
            if valid_to is not None and (type(valid_to) is not int or valid_to < world_tick):
                continue
            rows.append(schedule)
        return rows

    def business_operating_hours(self, business_id: str, establishment_id: str, world_tick: int) -> list[tuple]:
        """Return current BP04 customer opening hours for an archive-backed establishment."""
        return [
            (
                schedule.get("day_number"),
                schedule.get("is_open_to_customers"),
                schedule.get("customer_open_time"),
                schedule.get("customer_close_time"),
            )
            for schedule in self._current_business_schedules(business_id, establishment_id, world_tick)
        ]

    def business_staff_shift_patterns(self, business_id: str, establishment_id: str, world_tick: int) -> tuple[str, ...]:
        """Return the distinct current staff-shift patterns for one BP04 business establishment."""
        return tuple(sorted({
            pattern
            for schedule in self._current_business_schedules(business_id, establishment_id, world_tick)
            if (pattern := schedule.get("staff_shift_pattern")) not in (None, "", "none")
        }))

    def business_staffing_profiles(self, *, offset: int = 0, limit: int = 100) -> list[dict]:
        """Return a bounded page of archive-backed BP04 employers and staff patterns.

        Only active businesses with a canonical primary establishment and
        active, non-seasonal BP04 staff schedules are returned. Unknown employee
        bands and unsupported shift patterns are preserved for BP33 to reject;
        this method never invents headcounts, hours or typed business rows.
        """
        if type(offset) is not int or offset < 0:
            raise ValueError("offset must be a non-negative integer")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("limit must be an integer from 1 to 100")

        if self._business_staffing_profiles_cache is None:
            profiles = []
            for business_id, business in sorted(self._by_id["business"].items()):
                if business.get("status") != "active":
                    continue
                establishment_id = business.get("primary_establishment_id")
                if not isinstance(establishment_id, str) or not establishment_id:
                    continue
                schedules = [
                    row for row in self._business_schedules_by_business.get(business_id, [])
                    if row.get("establishment_id") == establishment_id
                    and row.get("operating_status") in {"active", "open"}
                    and row.get("valid_to_tick") is None
                    and isinstance(row.get("staff_shift_pattern"), str)
                    and row.get("staff_shift_pattern") != "none"
                ]
                patterns = tuple(sorted({row["staff_shift_pattern"] for row in schedules}))
                if not patterns:
                    continue
                profiles.append({
                    "business_id": business_id,
                    "sector": business.get("sector"),
                    "primary_activity": business.get("primary_activity"),
                    "business_status": business.get("status"),
                    "establishment_id": establishment_id,
                    "employee_band": business.get("employee_band"),
                    "staff_shift_patterns": patterns,
                    "business_provenance": dict(business.get("provenance") or {}),
                    "schedule_source_dataset": BUSINESS_OPERATIONS,
                })
            self._business_staffing_profiles_cache = tuple(profiles)
        return [dict(row) for row in self._business_staffing_profiles_cache[offset:offset + limit]]

    def business_staffing_profile_count(self) -> int:
        """Total number of archive-backed employers eligible for staffing review."""
        self.business_staffing_profiles(offset=0, limit=1)
        return len(self._business_staffing_profiles_cache or ())

    def facility_dependency_impacts(self, property_id: str) -> dict | None:
        """Read provider-event impacts for facilities attached to one property."""
        prop = self.get("property", property_id)
        if prop is None:
            return None
        if self._connection_factory is None:
            return {"property_id": prop["property_id"], "source_status": "LOOKUP_NOT_CONNECTED", "impacts": []}
        try:
            with self._connection_factory() as conn:
                view = conn.execute(
                    "SELECT to_regclass('sw_property.facility_service_dependency_impact')"
                ).fetchone()
                if not view or not view[0]:
                    return {"property_id": prop["property_id"], "source_status": "VIEW_NOT_PROVISIONED", "impacts": []}
                cursor = conn.execute(
                    """SELECT facility_id, property_id, facility_type,
                              affected_service_id, affected_service_type,
                              dependency_id, dependency_type, provider_organisation_id,
                              provider_service_ref, declared_dependency_status,
                              dependency_impact_status, impact_evidence_source,
                              provider_event_id, provider_event_type,
                              provider_event_effective_tick, provider_event_recorded_tick,
                              provider_event_source_ref, provider_event_reason
                       FROM sw_property.facility_service_dependency_impact
                       WHERE property_id=%s
                       ORDER BY facility_id, affected_service_id, dependency_id""",
                    (prop["property_id"],),
                )
                columns = [
                    item.name if hasattr(item, "name") else item[0]
                    for item in cursor.description
                ]
                rows = [dict(zip(columns, row)) for row in cursor.fetchall()]
                return {
                    "property_id": prop["property_id"],
                    "source_status": "AVAILABLE",
                    "impacts": rows,
                }
        except Exception:
            return {"property_id": prop["property_id"], "source_status": "UNAVAILABLE", "impacts": []}

    def business_staff_detail(self, business_id: str) -> dict | None:
        """Read BP33 employment and BP03 person names for one known business.

        BP33 remains the authoritative employment source; this is a read-only
        cross-division enquiry and never creates or changes people/employment.
        """
        business = self.get("business", business_id)
        if business is None:
            return None
        if self._connection_factory is None:
            return {"business_id": business_id, "source_status": "BP33_LOOKUP_NOT_CONNECTED", "staff": []}
        try:
            with self._connection_factory() as conn:
                table = conn.execute(
                    "SELECT to_regclass('sw_hr.employment')"
                ).fetchone()
                if not table or not table[0]:
                    return {"business_id": business_id, "source_status": "BP33_NOT_PROVISIONED", "staff": []}
                cursor = conn.execute(
                    """SELECT e.employment_id, e.person_id,
                              concat_ws(' ', p.given_name, p.middle_name, p.family_name) AS person_name,
                              e.role_title, e.employment_status, e.establishment_id,
                              e.effective_from_tick, e.effective_to_tick,
                              e.source_ref, e.evidence_class
                       FROM sw_hr.employment AS e
                       JOIN sw_people.person AS p ON p.person_id=e.person_id
                       WHERE e.employer_business_id=%s
                       ORDER BY e.effective_from_tick, e.employment_id""",
                    (business_id,),
                )
                columns = [
                    item.name if hasattr(item, "name") else item[0]
                    for item in cursor.description
                ]
                rows = [dict(zip(columns, row)) for row in cursor.fetchall()]
                return {
                    "business_id": business_id,
                    "source_status": "AVAILABLE",
                    "staff": rows,
                }
        except Exception:
            # A personnel archive/schema outage must not hide the underlying
            # business/property dossier or be mistaken for an empty workforce.
            return {"business_id": business_id, "source_status": "UNAVAILABLE", "staff": []}

    def address_detail(self, address_id: str) -> dict | None:
        """Resolve an address to its property and physical buildings."""
        address = self.get("address", address_id)
        if address is None:
            return None
        detail = self.property_detail(address["property_id"])
        if detail is None:
            return None
        detail["address"] = address
        return detail
