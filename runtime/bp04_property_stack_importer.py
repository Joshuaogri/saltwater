"""Load the canonical Saltwater BP04 property/business stack into PostgreSQL.

The importer defaults to the disposable saltwater_test database. Production use
requires the explicit --allow-production flag and an expected database of neondb.
It imports compressed columnar JSON losslessly and verifies the release in one
transaction.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
from typing import Any

import psycopg
from psycopg.types.json import Jsonb

DATASETS = {
    "SW-PROPERTY-WORLD-V1": "data/property/saltwater-property-world-v1.json.gz",
    "SW-BUSINESS-REGISTRY-V1": "data/business/saltwater-business-registry-v1.json.gz",
    "SW-PROPERTY-TENURE-V1": "data/property/saltwater-property-tenure-v1.json.gz",
    "SW-BUILDING-SERVICES-V1": "data/property/saltwater-building-services-v1.json.gz",
    "SW-PROPERTY-MAINTENANCE-V1": "data/property/saltwater-property-maintenance-v1.json.gz",
    "SW-PROPERTY-SECURITY-ACCESS-V1": "data/property/saltwater-property-security-access-v1.json.gz",
    "SW-PROPERTY-VALUE-RISK-TAX-V1": "data/property/saltwater-property-value-risk-tax-v1.json.gz",
    "SW-BUSINESS-OPERATIONS-V1": "data/business/saltwater-business-operations-v1.json.gz",
    "SW-PROPERTY-DEVELOPMENT-CONTROL-V1": "data/property/saltwater-property-development-control-v1.json.gz",
    "SW-PROPERTY-FACILITIES-OPERATIONS-V1": "data/property/saltwater-property-facilities-operations-v1.json.gz",
    "SW-PROPERTY-INSURANCE-CLAIMS-V1": "data/property/saltwater-property-insurance-claims-v1.json.gz",
    "SW-PROPERTY-LIFECYCLE-TRANSACTIONS-V1": "data/property/saltwater-property-lifecycle-transactions-v1.json.gz",
    "SW-PROPERTY-RIGHTS-AND-BOUNDARIES-V1": "data/property/saltwater-property-rights-boundaries-v1.json.gz",
    "SW-GLOBAL-ESTATE-CAPACITY-AUDIT-V1": "data/property/saltwater-global-estate-capacity-audit-v1.json.gz",
}

def read_document(path: Path) -> tuple[dict, bytes]:
    raw = path.read_bytes()
    payload = gzip.decompress(raw) if path.suffix == ".gz" else raw
    doc = json.loads(payload)
    if doc.get("storage_format") != "textual_json_columnar_v1":
        raise ValueError(f"Unsupported dataset storage format: {path}")
    if not isinstance(doc.get("metadata"), dict) or not isinstance(doc.get("tables"), dict):
        raise ValueError(f"Malformed columnar dataset: {path}")
    return doc, raw

class SourceRows(list):
    """Expanded source rows retaining their exact source collection identity."""
    def __init__(self, collection_name: str, values=()):
        super().__init__(values)
        self.collection_name = collection_name


def source_collection_key(dataset: str, source_rows: list[dict], target_table: str) -> str:
    return f"{dataset}.{getattr(source_rows, 'collection_name', target_table)}"


def rows(doc: dict, name: str) -> list[dict]:
    table = doc["tables"].get(name)
    if table is None:
        return SourceRows(name)
    columns, values = table.get("columns"), table.get("rows")
    if not isinstance(columns, list) or not isinstance(values, list):
        raise ValueError(f"Malformed columnar collection: {name}")
    result = []
    for index, values_row in enumerate(values):
        if len(values_row) != len(columns):
            raise ValueError(f"{name}[{index}] has {len(values_row)} values for {len(columns)} columns")
        result.append(dict(zip(columns, values_row)))
    return SourceRows(name, result)

def pick(row: dict, *keys: str, default=None):
    for key in keys:
        value = row.get(key)
        if value is not None:
            return value
    return default

def text_value(value):
    if value is None:
        return None
    return str(value)

def numeric_value(value):
    if value is None or isinstance(value, (int, float)):
        return value
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def boolean_value(value):
    if value is None or isinstance(value, bool):
        return value
    if value in (0, 1):
        return bool(value)
    if isinstance(value, str):
        lowered = value.strip().lower()
        if lowered in {"true", "t", "yes", "y", "1"}:
            return True
        if lowered in {"false", "f", "no", "n", "0"}:
            return False
    raise ValueError(f"Expected boolean-compatible source value, got {value!r}")

def record(table: str, source_dataset: str, row: dict, values: dict) -> tuple:
    values["source_dataset"] = source_dataset
    values["source_record"] = Jsonb(row)
    return table, values

def build_batches(documents: dict[str, dict]) -> tuple[dict[str, list[dict]], dict[str, int]]:
    batches: dict[str, list[dict]] = {}
    counts: dict[str, int] = {}

    def add(table: str, dataset: str, source_rows: list[dict], mapper):
        counts[source_collection_key(dataset, source_rows, table)] = len(source_rows)
        batches.setdefault(table, []).extend(mapper(dataset, row) for row in source_rows)

    def mapped(ds, row, columns, booleans=()):
        result = {column: row.get(column) for column in columns}
        for column in booleans:
            result[column] = boolean_value(row.get(column))
        result["source_dataset"] = ds
        return result

    world = documents["SW-PROPERTY-WORLD-V1"]
    registry = documents["SW-BUSINESS-REGISTRY-V1"]
    tenure = documents["SW-PROPERTY-TENURE-V1"]
    services = documents["SW-BUILDING-SERVICES-V1"]
    maintenance = documents["SW-PROPERTY-MAINTENANCE-V1"]
    security = documents["SW-PROPERTY-SECURITY-ACCESS-V1"]
    value_risk = documents["SW-PROPERTY-VALUE-RISK-TAX-V1"]
    business_operations = documents["SW-BUSINESS-OPERATIONS-V1"]
    development = documents["SW-PROPERTY-DEVELOPMENT-CONTROL-V1"]

    # The tenure register is the superset: it already contains every property owner organisation plus historical owners and managers.
    add("organisation", "SW-PROPERTY-TENURE-V1", rows(tenure, "organisations"),
        lambda ds, r: {"organisation_id":r["organisation_id"],"display_name":r["display_name"],"organisation_type":r["organisation_type"],"registered_city":r.get("registered_city"),"status":r.get("status"),"source_dataset":ds})

    add("property_site", "SW-PROPERTY-WORLD-V1", rows(world, "properties"),
        lambda ds,r: {"property_id":r["property_id"],"display_name":pick(r,"display_name","property_name","name",default=r["property_id"]),"district_id":pick(r,"district_id","source_district_id"),"neighbourhood_id":pick(r,"neighbourhood_id","source_neighbourhood_id"),"address_id":r.get("address_id"),"site_area_m2":numeric_value(pick(r,"site_area_m2","area_m2","area")),"use_class":pick(r,"primary_use","use_class","property_use"),"lifecycle_status":pick(r,"canonical_status","lifecycle_status","site_state"),"source_dataset":ds})
    add("street_address", "SW-PROPERTY-WORLD-V1", rows(world, "addresses"),
        lambda ds,r: {"address_id":r["address_id"],"property_id":r["property_id"],"display_name":pick(r,"address_label","display_name"),"road_id":r.get("road_id"),"house_number":text_value(pick(r,"street_number","house_number")),"postcode":r.get("postcode"),"source_dataset":ds})
    add("building", "SW-PROPERTY-WORLD-V1", rows(world, "buildings"),
        lambda ds,r: {"building_id":r["building_id"],"property_id":r["property_id"],"display_name":pick(r,"display_name","building_name","name",default=r["building_id"]),"building_use":pick(r,"building_use","primary_use","use_class"),"storeys":pick(r,"storeys_above","storeys","floors_above"),"gross_floor_area_m2":numeric_value(pick(r,"gross_floor_area_m2","floor_area_m2","gross_internal_area_m2")),"construction_year":r.get("construction_year"),"lifecycle_status":pick(r,"canonical_status","lifecycle_status"),"source_dataset":ds})
    add("premises", "SW-PROPERTY-WORLD-V1", rows(world, "premises"),
        lambda ds,r: {"premises_id":r["premises_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"display_name":pick(r,"display_name","premises_name","name",default=r["premises_id"]),"premises_use":pick(r,"premises_use","premises_type","use_class","primary_use"),"floor_name":pick(r,"floor_name","floor_code"),"lifecycle_status":pick(r,"canonical_status","lifecycle_status"),"source_dataset":ds})
    add("unit_space", "SW-PROPERTY-WORLD-V1", rows(world, "units"),
        lambda ds,r: {"unit_id":r["unit_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"premises_id":r["premises_id"],"display_name":pick(r,"display_name","unit_name","unit_locator","name",default=r["unit_id"]),"unit_class":r.get("unit_class"),"use_class":pick(r,"use_class","primary_use","unit_use"),"floor_order":r.get("floor_order"),"floor_area_m2":numeric_value(r.get("floor_area_m2")),"lifecycle_status":pick(r,"canonical_status","lifecycle_status"),"source_dataset":ds})
    add("access_point", "SW-PROPERTY-WORLD-V1", rows(world, "access_points"),
        lambda ds,r: {"access_point_id":r["access_point_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"premises_id":r.get("premises_id"),"unit_id":r.get("unit_id"),"display_name":pick(r,"display_name","access_point_name",default=r["access_point_id"]),"access_type":r.get("access_type"),"access_modes":r.get("access_modes"),"road_link_road_id":r.get("road_link_road_id"),"source_dataset":ds})
    add("access_route", "SW-PROPERTY-WORLD-V1", rows(world, "access_routes"),
        lambda ds,r: {"route_id":r["route_id"],"access_point_id":r["access_point_id"],"road_id":r.get("road_id"),"route_type":r.get("route_type"),"access_modes":[m for m,ok in (("vehicle",r.get("vehicle_access")),("pedestrian",r.get("pedestrian_access"))) if ok],"route_status":r.get("route_state"),"source_dataset":ds})
    add("site_feature", "SW-PROPERTY-WORLD-V1", rows(world, "site_features"),
        lambda ds,r: {"site_feature_id":r["site_feature_id"],"property_id":r["property_id"],"feature_type":r.get("feature_type"),"display_name":pick(r,"display_name","design_type","subtype",default=r["site_feature_id"]),"source_dataset":ds})
    add("building_component", "SW-PROPERTY-WORLD-V1", rows(world, "building_components"),
        lambda ds,r: {"component_id":r["component_id"],"building_id":r["building_id"],"component_type":r.get("component_type"),"display_name":pick(r,"display_name","material",default=r["component_id"]),"source_dataset":ds})
    add("premises_room", "SW-PROPERTY-WORLD-V1", rows(world, "premises_rooms"),
        lambda ds,r: {"room_id":r["room_id"],"premises_id":r["premises_id"],"display_name":pick(r,"room_name","display_name","room_code",default=r["room_id"]),"room_type":r.get("room_type"),"floor_name":pick(r,"floor_name","floor_level"),"source_dataset":ds})
    add("ownership_interest", "SW-PROPERTY-WORLD-V1", rows(world, "ownership_interests"),
        lambda ds,r: {"ownership_interest_id":r["ownership_interest_id"],"property_id":r["property_id"],"owner_organisation_id":r["owner_organisation_id"],"management_model":r.get("management_model"),"interest_type":r.get("interest_type"),"source_dataset":ds})

    add("business", "SW-BUSINESS-REGISTRY-V1", rows(registry, "businesses"),
        lambda ds,r: {"business_id":r["business_id"],"display_name":pick(r,"registered_name","trading_name","display_name","business_name","name",default=r["business_id"]),"sector":pick(r,"sector","business_sector",default="unclassified"),"primary_activity":pick(r,"primary_activity","activity"),"status":r.get("status","active"),"parent_business_id":r.get("parent_business_id"),"primary_establishment_id":r.get("primary_establishment_id"),"source_dataset":ds})
    add("establishment", "SW-BUSINESS-REGISTRY-V1", rows(registry, "establishments"),
        lambda ds,r: {"establishment_id":r["establishment_id"],"business_id":r["business_id"],"property_id":r.get("property_id"),"building_id":r.get("building_id"),"premises_id":r.get("premises_id"),"unit_id":r.get("unit_id"),"display_name":pick(r,"establishment_name","display_name","name",default=r["establishment_id"]),"establishment_type":r.get("establishment_type"),"status":pick(r,"operating_status","status"),"source_dataset":ds})
    add("business_unit_link", "SW-BUSINESS-REGISTRY-V1", rows(registry, "business_unit_links"),
        lambda ds,r: {"business_unit_link_id":r["business_unit_link_id"],"business_id":r["business_id"],"establishment_id":r["establishment_id"],"unit_id":r["unit_id"],"premises_id":r["premises_id"],"valid_from_tick":r.get("valid_from_tick",0),"valid_to_tick":r.get("valid_to_tick"),"occupancy_relationship":r.get("occupancy_relationship"),"occupancy_status":r.get("occupancy_status"),"source_dataset":ds})

    add("letting_authority", "SW-PROPERTY-TENURE-V1", rows(tenure, "letting_authorities"),
        lambda ds,r: {"letting_authority_id":r["letting_authority_id"],"property_id":r["property_id"],"unit_id":r.get("unit_id"),"grantor_organisation_id":r["grantor_organisation_id"],"grantee_organisation_id":r["grantee_organisation_id"],"authority_type":r["authority_type"],"authority_status":r["authority_status"],"effective_from_year":r["effective_from_year"],"effective_to_year":r.get("effective_to_year"),"source_instrument_ref":r["source_instrument_ref"],"source_basis":r["source_basis"]})
    add("letting_authority_event", "SW-PROPERTY-TENURE-V1", rows(tenure, "letting_authority_events"),
        lambda ds,r: {"letting_authority_event_id":r["letting_authority_event_id"],"letting_authority_id":r["letting_authority_id"],"event_type":r["event_type"],"effective_year":r["effective_year"],"recorded_tick":r["recorded_tick"],"actor_ref":r["actor_ref"],"source_ref":r["source_ref"],"idempotency_key":r["idempotency_key"],"evidence_class":r["evidence_class"],"event_payload":Jsonb(r.get("event_payload",{}))})
    add("occupancy_agreement", "SW-PROPERTY-TENURE-V1", rows(tenure, "agreements"),
        lambda ds,r: {"agreement_id":r["agreement_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"premises_id":r.get("premises_id"),"unit_id":r["unit_id"],"landlord_organisation_id":r.get("landlord_organisation_id"),"tenant_business_id":r.get("tenant_business_id"),"operator_business_id":r.get("operator_business_id"),"establishment_id":r.get("establishment_id"),"agreement_type":r["agreement_type"],"commencement_year":r.get("commencement_year"),"expiry_year":r.get("expiry_year"),"agreement_status":r["agreement_status"],"letting_authority_id":r.get("letting_authority_id"),"source_dataset":ds})
    add("occupancy", "SW-PROPERTY-TENURE-V1", rows(tenure, "occupancies"),
        lambda ds,r: {"occupancy_id":r["occupancy_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"premises_id":r.get("premises_id"),"unit_id":r["unit_id"],"occupant_business_id":r.get("occupant_business_id"),"occupant_organisation_id":r.get("occupant_organisation_id"),"occupant_person_id":r.get("occupant_person_id"),"establishment_id":r.get("establishment_id"),"agreement_id":r.get("agreement_id"),"occupant_type":r["occupant_type"],"occupancy_status":r["occupancy_status"],"effective_from_year":r.get("effective_from_year"),"effective_to_year":r.get("effective_to_year"),"source_dataset":ds})
    add("third_party_occupancy_relationship", "SW-PROPERTY-TENURE-V1", rows(tenure, "third_party_occupancy_relationships"),
        lambda ds,r: {"relationship_id":r["relationship_id"],"occupancy_id":r["occupancy_id"],"property_id":r["property_id"],"unit_id":r["unit_id"],"underlying_agreement_id":r.get("underlying_agreement_id"),"property_right_id":r.get("property_right_id"),"use_type":r["use_type"],"granting_business_id":r.get("granting_business_id"),"granting_organisation_id":r.get("granting_organisation_id"),"granting_person_id":r.get("granting_person_id"),"receiving_business_id":r.get("receiving_business_id"),"receiving_organisation_id":r.get("receiving_organisation_id"),"receiving_person_id":r.get("receiving_person_id"),"permitted_purpose":r["permitted_purpose"],"access_scope":r["access_scope"],"permission_status":r["permission_status"],"relationship_status":r["relationship_status"],"decision_authority_organisation_id":r.get("decision_authority_organisation_id"),"consent_decision_ref":r.get("consent_decision_ref"),"effective_from_tick":r["effective_from_tick"],"effective_to_tick":r.get("effective_to_tick"),"recorded_tick":r["recorded_tick"],"actor_ref":r["actor_ref"],"source_ref":r["source_ref"],"evidence_class":r["evidence_class"],"idempotency_key":r["idempotency_key"]})

    # Business opening, service and delivery schedules support time-aware dispatch and scene access.
    add("business_weekly_profile", "SW-BUSINESS-OPERATIONS-V1", rows(business_operations, "weekly_profiles"),
        lambda ds,r: {"business_id":r["business_id"],"establishment_id":r["establishment_id"],"weekly_open_days":r["weekly_open_days"],"weekly_closed_days":r["weekly_closed_days"],"has_continuous_service":boolean_value(r["has_continuous_service"]),"has_appointment_service":boolean_value(r["has_appointment_service"]),"valid_from_tick":r["valid_from_tick"],"source_dataset":ds})
    add("business_daily_schedule", "SW-BUSINESS-OPERATIONS-V1", rows(business_operations, "daily_schedules"),
        lambda ds,r: {"business_schedule_id":r["business_schedule_id"],"business_id":r["business_id"],"establishment_id":r["establishment_id"],"day_of_week":r["day_of_week"],"day_number":r["day_number"],"operating_status":r["operating_status"],"is_open_to_customers":boolean_value(r["is_open_to_customers"]),"customer_open_time":r.get("customer_open_time"),"customer_close_time":r.get("customer_close_time"),"service_window":r["service_window"],"staff_shift_pattern":r["staff_shift_pattern"],"delivery_window_start":r.get("delivery_window_start"),"delivery_window_end":r.get("delivery_window_end"),"emergency_contact_route":r["emergency_contact_route"],"valid_from_tick":r["valid_from_tick"],"valid_to_tick":r.get("valid_to_tick"),"source_generator":r["source_generator"],"source_dataset":ds})

    # Existing lawful-use and building-control records support scene access, building-safety
    # context and investigations. The much larger unit-use-compliance source remains archived.
    add("site_development_plan", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "site_development_plans"),
        lambda ds,r: {"site_development_plan_id":r["site_development_plan_id"],"property_id":r["property_id"],"applicant_organisation_id":r["applicant_organisation_id"],"land_use_designation":r["land_use_designation"],"development_intensity":r["development_intensity"],"site_plan_status":r["site_plan_status"],"site_constraints":r["site_constraints"],"planning_policy_version":r["planning_policy_version"],"adoption_tick":r["adoption_tick"],"source_basis":r["source_basis"],"source_dataset":ds})
    add("planning_permission", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "planning_permissions"),
        lambda ds,r: {"planning_permission_id":r["planning_permission_id"],"site_development_plan_id":r["site_development_plan_id"],"property_id":r["property_id"],"building_id":r["building_id"],"applicant_organisation_id":r["applicant_organisation_id"],"permission_type":r["permission_type"],"development_description":r["development_description"],"approved_use_class":r["approved_use_class"],"decision":r["decision"],"decision_tick":r["decision_tick"],"decision_basis":r["decision_basis"],"conditions":r["conditions"],"permission_validity":r["permission_validity"],"historic_application_fabricated":boolean_value(r["historic_application_fabricated"]),"source_dataset":ds})
    add("building_control_case", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "building_control_cases"),
        lambda ds,r: {"building_control_case_id":r["building_control_case_id"],"property_id":r["property_id"],"building_id":r["building_id"],"planning_permission_id":r["planning_permission_id"],"applicant_organisation_id":r["applicant_organisation_id"],"principal_contractor_organisation_id":r.get("principal_contractor_organisation_id"),"control_route":r["control_route"],"case_status":r["case_status"],"design_standard_profile":r["design_standard_profile"],"fire_safety_review":r["fire_safety_review"],"structural_review":r["structural_review"],"accessibility_review":r["accessibility_review"],"utility_and_drainage_review":r["utility_and_drainage_review"],"construction_year":r.get("construction_year"),"case_basis":r["case_basis"],"inspection_history":r["inspection_history"],"source_dataset":ds})
    add("building_inspection_schedule", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "building_inspection_schedules"),
        lambda ds,r: {"building_inspection_schedule_id":r["building_inspection_schedule_id"],"property_id":r["property_id"],"building_id":r["building_id"],"building_control_case_id":r["building_control_case_id"],"inspection_type":r["inspection_type"],"inspection_interval_days":r["inspection_interval_days"],"next_due_tick":r["next_due_tick"],"inspection_status":r["inspection_status"],"priority":r["priority"],"linked_open_defects":r["linked_open_defects"],"inspection_visit_created":boolean_value(r["inspection_visit_created"]),"source_dataset":ds})
    add("completion_certificate", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "completion_certificates"),
        lambda ds,r: {"completion_certificate_id":r["completion_certificate_id"],"property_id":r["property_id"],"building_id":r["building_id"],"building_control_case_id":r["building_control_case_id"],"certificate_type":r["certificate_type"],"certificate_status":r["certificate_status"],"issue_tick":r["issue_tick"],"issue_basis":r["issue_basis"],"approved_use_class":r["approved_use_class"],"conditions":r["conditions"],"certificate_number":r["certificate_number"],"source_dataset":ds})
    add("lawful_use_certificate", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "lawful_use_certificates"),
        lambda ds,r: {"lawful_use_certificate_id":r["lawful_use_certificate_id"],"property_id":r["property_id"],"building_id":r["building_id"],"premises_id":r["premises_id"],"completion_certificate_id":r["completion_certificate_id"],"lawful_use_class":r["lawful_use_class"],"certificate_status":r["certificate_status"],"effective_tick":r["effective_tick"],"change_of_use_permission_required":boolean_value(r["change_of_use_permission_required"]),"use_conditions":r["use_conditions"],"evidence_basis":r["evidence_basis"],"source_dataset":ds})
    add("development_project", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "development_projects"),
        lambda ds,r: {"development_project_id":r["development_project_id"],"property_id":r["property_id"],"project_type":r["project_type"],"project_status":r["project_status"],"project_sponsor_organisation_id":r["project_sponsor_organisation_id"],"property_manager_organisation_id":r["property_manager_organisation_id"],"planning_permission_id":r.get("planning_permission_id"),"project_start_tick":r.get("project_start_tick"),"project_completion_tick":r.get("project_completion_tick"),"construction_activity_started":boolean_value(r["construction_activity_started"]),"financial_commitments_created":boolean_value(r["financial_commitments_created"]),"project_history_basis":r["project_history_basis"],"source_dataset":ds})
    add("development_control_rule", "SW-PROPERTY-DEVELOPMENT-CONTROL-V1", rows(development, "development_control_rules"),
        lambda ds,r: {"development_control_rule_id":r["development_control_rule_id"],"regulated_site_profile":r["regulated_site_profile"],"permitted_use_class":r["permitted_use_class"],"mandatory_assessment_topics":r["mandatory_assessment_topics"],"rule_status":r["rule_status"],"effective_tick":r["effective_tick"],"fictional_code":r["fictional_code"],"source_dataset":ds})

    # Phase 9: linked title, ownership transaction index and asset lifecycle.
    lifecycle = documents["SW-PROPERTY-LIFECYCLE-TRANSACTIONS-V1"]
    lifecycle_maps = [
      ("property_title_register","title_register",["title_register_id","property_id","current_ownership_interest_id","registered_proprietor_organisation_id","title_status","tenure_type","registration_tick","source_basis","boundary_record_id","active_dispute_count","unresolved_title_issue_count"],[]),
      ("property_interest_record","property_interests",["property_interest_record_id","property_id","ownership_interest_id","interest_holder_organisation_id","interest_type","interest_status","priority_order","source_basis"],[]),
      ("property_title_instrument","title_instruments",["title_instrument_id","property_id","title_register_id","ownership_event_id","instrument_type","transferor_organisation_id","transferee_organisation_id","effective_year","recorded_year","instrument_status","source_basis","consideration_recorded_as_band_only","payment_or_settlement_record_created"],["consideration_recorded_as_band_only","payment_or_settlement_record_created"]),
      ("property_transaction_index","property_transactions",["property_transaction_id","property_id","title_register_id","transaction_type","ownership_event_id","title_instrument_id","from_organisation_id","to_organisation_id","effective_year","recorded_year","transaction_status","consideration_band","financial_settlement_status","source_of_truth"],[]),
      ("property_lifecycle_event","property_lifecycle_events",["lifecycle_event_id","property_id","event_type","effective_year","effective_tick","event_status","title_register_id","source_record_id","historical_date_known","financial_transaction_created","narrative"],["historical_date_known","financial_transaction_created"]),
      ("building_lifecycle_event","building_lifecycle_events",["lifecycle_event_id","property_id","building_id","event_type","effective_year","effective_tick","event_status","planning_permission_id","completion_certificate_id","historical_construction_contract_created","financial_transaction_created"],["historical_construction_contract_created","financial_transaction_created"]),
      ("premises_lifecycle_event","premises_lifecycle_events",["lifecycle_event_id","property_id","building_id","premises_id","event_type","effective_tick","event_status","lawful_use_certificate_id"],[]),
      ("property_encumbrance_register","encumbrance_register",["encumbrance_register_id","property_id","title_register_id","recorded_encumbrance_count","register_state","mortgage_or_charge_status","caveat_or_lien_status","search_required_before_transaction"],["search_required_before_transaction"]),
      ("property_lifecycle_action_rule","future_lifecycle_action_rules",["lifecycle_action_type","action_domain","mandatory_linkage","runtime_creation_policy","mutates_canonical_baseline"],["mutates_canonical_baseline"])
    ]
    for target, source, columns, booleans in lifecycle_maps:
        add(target, "SW-PROPERTY-LIFECYCLE-TRANSACTIONS-V1", rows(lifecycle, source),
            lambda ds,r,cols=columns,flags=booleans: mapped(ds,r,cols,flags))

    # Phase 10: property rights, contractual rights, boundary and access evidence.
    rights = documents["SW-PROPERTY-RIGHTS-AND-BOUNDARIES-V1"]
    rights_maps = [
      ("property_rights_schedule","property_rights_schedules",["property_rights_schedule_id","property_id","title_register_id","registered_ownership_interest_id","registered_owner_organisation_id","current_contractual_right_count","historical_contractual_right_count","right_class_coverage","unverified_right_classes","schedule_status","legal_search_required_before_disposition_or_works"],["legal_search_required_before_disposition_or_works"]),
      ("contractual_rights_index","contractual_rights_index",["property_right_id","property_id","building_id","premises_id","unit_id","right_type","holder_business_id","grantor_organisation_id","managing_organisation_id","source_agreement_id","commencement_year","expiry_year","right_status","permitted_use","source_of_truth","new_legal_instrument_created"],["new_legal_instrument_created"]),
      ("boundary_evidence_register","boundary_evidence_register",["boundary_evidence_id","property_id","title_register_id","source_parcel_id","source_geometry_ref","geometry_present","evidence_class","survey_status","legal_boundary_status","coordinates_reproduced","boundary_dispute_status","adjoining_owner_consent_status","boundary_change_event_count"],["geometry_present","coordinates_reproduced"]),
      ("physical_access_evidence_register","physical_access_evidence_register",["physical_access_evidence_id","property_id","building_id","access_point_id","constructed_route_id","road_id","physical_connection_status","access_type","access_modes","legal_right_of_way_status","easement_or_wayleave_instrument_id","frontage_or_proximity_is_not_legal_access"],["frontage_or_proximity_is_not_legal_access"]),
      ("utility_wayleave_requirement","utility_wayleave_requirements",["utility_wayleave_requirement_id","property_id","utility_connection_id","utility_type","provider_organisation_id","connection_status","wayleave_or_easement_instrument_id","legal_route_right_status","operational_connection_is_not_proof_of_property_right"],["operational_connection_is_not_proof_of_property_right"]),
      ("registered_property_instrument","registered_instrument_register",["instrument_id","property_id","instrument_type","grantor_organisation_id","grantee_organisation_id","instrument_status","source_reference","evidence_summary"],[]),
      ("future_instrument_template","future_instrument_templates",["instrument_type","minimum_evidence","creation_policy","default_status"],[])
    ]
    for target, source, columns, booleans in rights_maps:
        add(target, "SW-PROPERTY-RIGHTS-AND-BOUNDARIES-V1", rows(rights, source),
            lambda ds,r,cols=columns,flags=booleans: mapped(ds,r,cols,flags))

    # Utility providers extend the canonical organisation registry; do not assume
    # every service provider was already present in the property-tenure register.
    add("organisation", "SW-BUILDING-SERVICES-V1", rows(services, "utility_providers"),
        lambda ds,r: {"organisation_id":r["organisation_id"],"display_name":r["display_name"],"organisation_type":r["organisation_type"],"registered_city":r.get("registered_city"),"status":r.get("status"),"source_dataset":ds})

    # Phase 2: typed building systems and utility/service relationships.
    add("building_system", "SW-BUILDING-SERVICES-V1", rows(services, "building_systems"),
        lambda ds,r: {"building_system_id":r["building_system_id"],"property_id":r["property_id"],"building_id":r["building_id"],"system_type":r["system_type"],"system_status":r.get("system_status"),"condition":r.get("condition"),"capacity_band":r.get("capacity_band"),"redundancy_profile":r.get("redundancy_profile"),"control_mode":r.get("control_mode"),"inspection_cycle_days":r.get("inspection_cycle_days"),"last_inspection_year":r.get("last_inspection_year"),"next_inspection_due_tick":r.get("next_inspection_due_tick"),"provider_organisation_id":r.get("provider_organisation_id"),"effective_from_tick":r.get("effective_from_tick"),"source_dataset":ds})
    add("business_utility_responsibility", "SW-BUILDING-SERVICES-V1", rows(services, "business_utility_responsibilities"),
        lambda ds,r: {"service_responsibility_id":r["service_responsibility_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"premises_id":r.get("premises_id"),"unit_id":r.get("unit_id"),"occupancy_id":r.get("occupancy_id"),"occupant_business_id":r.get("occupant_business_id"),"utility_scope":r["utility_scope"],"responsibility_profile":r.get("responsibility_profile"),"metering_basis":r.get("metering_basis"),"financial_postings_created":boolean_value(r["financial_postings_created"]),"source_dataset":ds})
    add("equipment_asset", "SW-BUILDING-SERVICES-V1", rows(services, "equipment_assets"),
        lambda ds,r: {"equipment_id":r["equipment_id"],"building_system_id":r["building_system_id"],"property_id":r["property_id"],"building_id":r["building_id"],"equipment_type":r["equipment_type"],"equipment_reference":r.get("equipment_reference"),"manufacturer_profile":r.get("manufacturer_profile"),"installation_year":r.get("installation_year"),"condition":r.get("condition"),"operational_state":r.get("operational_state"),"maintenance_class":r.get("maintenance_class"),"replacement_priority":r.get("replacement_priority"),"source_dataset":ds})
    add("meter", "SW-BUILDING-SERVICES-V1", rows(services, "meters"),
        lambda ds,r: {"meter_id":r["meter_id"],"utility_account_id":r["utility_account_id"],"utility_connection_id":r["utility_connection_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"unit_id":r.get("unit_id"),"utility_type":r["utility_type"],"meter_role":r.get("meter_role"),"meter_type":r.get("meter_type"),"serial_reference":r.get("serial_reference"),"read_frequency":r.get("read_frequency"),"meter_state":r.get("meter_state"),"reading_value":numeric_value(r.get("reading_value")),"effective_from_tick":r.get("effective_from_tick"),"source_dataset":ds})
    add("system_inspection", "SW-BUILDING-SERVICES-V1", rows(services, "system_inspections"),
        lambda ds,r: {"inspection_id":r["inspection_id"],"building_system_id":r["building_system_id"],"property_id":r["property_id"],"building_id":r["building_id"],"inspection_type":r["inspection_type"],"inspection_interval_days":r.get("inspection_interval_days"),"last_completed_year":r.get("last_completed_year"),"next_due_tick":r.get("next_due_tick"),"inspection_status":r.get("inspection_status"),"result_profile":r.get("result_profile"),"source_dataset":ds})
    add("utility_account", "SW-BUILDING-SERVICES-V1", rows(services, "utility_accounts"),
        lambda ds,r: {"utility_account_id":r["utility_account_id"],"utility_connection_id":r["utility_connection_id"],"property_id":r["property_id"],"utility_type":r["utility_type"],"provider_organisation_id":r.get("provider_organisation_id"),"account_holder_organisation_id":r.get("account_holder_organisation_id"),"property_manager_organisation_id":r.get("property_manager_organisation_id"),"account_scope":r.get("account_scope"),"billing_responsibility_profile":r.get("billing_responsibility_profile"),"metering_basis":r.get("metering_basis"),"account_status":r.get("account_status"),"financial_postings_created":boolean_value(r["financial_postings_created"]),"source_dataset":ds})
    add("utility_connection", "SW-BUILDING-SERVICES-V1", rows(services, "utility_connections"),
        lambda ds,r: {"utility_connection_id":r["utility_connection_id"],"property_id":r["property_id"],"primary_building_id":r.get("primary_building_id"),"utility_type":r["utility_type"],"provider_organisation_id":r.get("provider_organisation_id"),"connection_point_type":r.get("connection_point_type"),"connection_capacity_band":r.get("connection_capacity_band"),"supply_redundancy":r.get("supply_redundancy"),"connection_state":r.get("connection_state"),"is_live_game_connection":boolean_value(r["is_live_game_connection"]),"effective_from_tick":r.get("effective_from_tick"),"source_dataset":ds})
    add("utility_provider_profile", "SW-BUILDING-SERVICES-V1", rows(services, "utility_providers"),
        lambda ds,r: {"organisation_id":r["organisation_id"],"display_name":r["display_name"],"organisation_type":r["organisation_type"],"registered_city":r.get("registered_city"),"status":r.get("status"),"fictional_entity":boolean_value(r["fictional_entity"]),"service_area":r.get("service_area"),"source_dataset":ds})
    # Phase 3: maintenance, defects, repairs and equipment lifecycle.
    # Contractor organisations extend the canonical organisation registry.
    add("organisation", "SW-PROPERTY-MAINTENANCE-V1", rows(maintenance, "maintenance_contractors"),
        lambda ds,r: {"organisation_id":r["organisation_id"],"display_name":r["display_name"],"organisation_type":r["organisation_type"],"registered_city":None,"status":r.get("status"),"source_dataset":ds})
    maintenance_maps = [
      ("maintenance_contractor_profile","maintenance_contractors",["organisation_id","specialisms","status","fictional_entity"],["fictional_entity"]),
      ("maintenance_plan","maintenance_plans",["maintenance_plan_id","property_id","building_id","responsible_organisation_id","plan_type","plan_status","review_interval_days","risk_profile","effective_tick"],[]),
      ("maintenance_cycle","maintenance_cycles",["maintenance_cycle_id","maintenance_plan_id","property_id","building_id","cycle_type","interval_days","next_due_tick","priority"],[]),
      ("maintenance_inspection","inspections",["inspection_id","property_id","building_id","building_system_id","inspection_type","inspection_scope","interval_days","last_completed_tick","next_due_tick","inspection_status","responsible_organisation_id","result"],[]),
      ("maintenance_defect","defects",["defect_id","property_id","building_id","building_system_id","equipment_id","defect_location_type","severity","defect_category","discovery_source","discovered_tick","defect_status","operational_impact","safety_implication","root_cause_profile","repair_urgency","temporary_control","raised_work_request_id"],[]),
      ("maintenance_work_request","work_requests",["work_request_id","property_id","building_id","building_system_id","equipment_id","defect_id","request_type","priority","requested_tick","request_status","raised_by_organisation_id","responsible_organisation_id","description_code"],[]),
      ("maintenance_work_order","work_orders",["work_order_id","work_request_id","property_id","building_id","building_system_id","equipment_id","defect_id","maintenance_plan_id","work_type","priority","work_order_status","responsible_contractor_organisation_id","managing_organisation_id","required_trade","estimated_duration_hours_band","labour_costing","scheduled_tick","completion_tick","verification_required"],["verification_required"]),
      ("maintenance_work_order_line","work_order_lines",["work_order_line_id","work_order_id","line_type","asset_id","description_code","quantity_band","trade"],[]),
      ("maintenance_material_issue","material_issues",["material_issue_id","work_order_id","equipment_id","material_class","quantity_band","stock_source_profile","financial_posting_created"],["financial_posting_created"]),
      ("maintenance_event","maintenance_events",["maintenance_event_id","work_order_id","equipment_id","property_id","building_id","event_type","event_tick","event_status","verification_state"],[]),
      ("equipment_warranty","warranties",["warranty_id","equipment_id","property_id","building_id","warranty_provider_profile","start_year","end_year","warranty_state","terms_profile"],[]),
      ("equipment_replacement_forecast","replacement_forecasts",["replacement_plan_id","equipment_id","property_id","building_id","building_system_id","replacement_reason","target_year","priority","capital_approval_state","financial_commitment_created"],["financial_commitment_created"]),
      ("building_emergency_procedure","emergency_procedures",["procedure_id","property_id","building_id","procedure_scope","scenarios","first_response_organisation_id","continuity_arrangements","person_records_created"],[])
    ]
    for target, source, columns, booleans in maintenance_maps:
        add(target, "SW-PROPERTY-MAINTENANCE-V1", rows(maintenance, source),
            lambda ds,r,cols=columns,flags=booleans: mapped(ds,r,cols,flags))
    # Phase 4: physical security, key control and organisation-level access.
    add("security_door", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "doors"),
        lambda ds,r: {"door_id":r["door_id"],"access_point_id":r["access_point_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"door_role":r.get("door_role"),"door_type":r.get("door_type"),"clear_width_m":numeric_value(r.get("clear_width_m")),"opening_direction_profile":r.get("opening_direction_profile"),"fire_or_smoke_rating_profile":r.get("fire_or_smoke_rating_profile"),"egress_hardware":r.get("egress_hardware"),"door_state":r.get("door_state"),"route_id":r.get("route_id"),"maintenance_dataset":r.get("maintenance_dataset"),"source_dataset":ds})
    add("security_lock", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "locks"),
        lambda ds,r: {"lock_id":r["lock_id"],"door_id":r["door_id"],"access_point_id":r["access_point_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"lock_type":r.get("lock_type"),"security_grade":r.get("security_grade"),"outside_entry_control":r.get("outside_entry_control"),"inside_egress":r.get("inside_egress"),"fail_state":r.get("fail_state"),"monitoring_state":r.get("monitoring_state"),"lock_state":r.get("lock_state"),"source_dataset":ds})
    add("key_cylinder", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "key_cylinders"),
        lambda ds,r: {"cylinder_id":r["cylinder_id"],"lock_id":r["lock_id"],"keyway_profile":r.get("keyway_profile"),"key_control_class":r.get("key_control_class"),"master_keyed":boolean_value(r.get("master_keyed")),"key_copy_control":r.get("key_copy_control"),"source_dataset":ds})
    add("physical_key", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "physical_keys"),
        lambda ds,r: {"key_id":r["key_id"],"cylinder_id":r["cylinder_id"],"property_id":r["property_id"],"key_class":r.get("key_class"),"key_status":r.get("key_status"),"issue_to_person_id":r.get("issue_to_person_id"),"issue_to_organisation_id":r.get("issue_to_organisation_id"),"duplicate_control":r.get("duplicate_control"),"source_dataset":ds})
    add("security_device", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "security_devices"),
        lambda ds,r: {"security_device_id":r["security_device_id"],"device_type":r.get("device_type"),"access_point_id":r["access_point_id"],"door_id":r["door_id"],"lock_id":r["lock_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"device_state":r.get("device_state"),"power_backup_profile":r.get("power_backup_profile"),"network_path":r.get("network_path"),"tamper_monitoring":boolean_value(r.get("tamper_monitoring")),"source_dataset":ds})
    add("access_zone", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "access_zones"),
        lambda ds,r: {"access_zone_id":r["access_zone_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"premises_id":r.get("premises_id"),"unit_id":r.get("unit_id"),"zone_type":r["zone_type"],"security_level":r.get("security_level"),"zone_state":r.get("zone_state"),"parent_zone_id":r.get("parent_zone_id"),"source_dataset":ds})
    add("access_group", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "access_groups"),
        lambda ds,r: {"access_group_id":r["access_group_id"],"group_type":r["group_type"],"property_id":r["property_id"],"building_id":r.get("building_id"),"premises_id":r.get("premises_id"),"unit_id":r["unit_id"],"business_id":r.get("business_id"),"occupancy_id":r.get("occupancy_id"),"group_status":r.get("group_status"),"member_person_ids":r.get("member_person_ids",[]),"credential_issue_mode":r.get("credential_issue_mode"),"source_dataset":ds})
    permission_rows=rows(security,"permission_sets")
    add("permission_set", "SW-PROPERTY-SECURITY-ACCESS-V1", permission_rows,
        lambda ds,r: {"permission_set_id":r["permission_set_id"],"access_group_id":r["access_group_id"],"permission_scope":r.get("permission_scope"),"schedule_profile":r.get("schedule_profile"),"privileges":r.get("privileges",[]),"prohibited_privileges":r.get("prohibited_privileges",[]),"effective_from_tick":r.get("effective_from_tick"),"revocable":boolean_value(r.get("revocable")),"source_dataset":ds})
    grant_rows=[]
    for row in permission_rows:
        for index, zone_id in enumerate(row.get("permitted_zone_ids",[]),1):
            grant_rows.append({"grant_id":"SWPZG-"+hashlib.sha256((row["permission_set_id"]+"|"+zone_id).encode()).hexdigest()[:24].upper(),"permission_set_id":row["permission_set_id"],"access_zone_id":zone_id,"grant_order":index,"source_dataset":"SW-PROPERTY-SECURITY-ACCESS-V1"})
    batches.setdefault("permission_zone_grant",[]).extend(grant_rows)
    add("organisation_access_assignment", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "organisation_access_assignments"),
        lambda ds,r: {"access_assignment_id":r["access_assignment_id"],"access_group_id":r["access_group_id"],"business_id":r.get("business_id"),"occupancy_id":r.get("occupancy_id"),"permission_set_id":r["permission_set_id"],"assignment_basis":r.get("assignment_basis"),"assignment_status":r.get("assignment_status"),"person_credentials_created":r.get("person_credentials_created",0),"source_dataset":ds})
    add("key_cabinet", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "key_cabinets"),
        lambda ds,r: {"key_cabinet_id":r["key_cabinet_id"],"property_id":r["property_id"],"managing_organisation_id":r["managing_organisation_id"],"cabinet_type":r.get("cabinet_type"),"access_control":r.get("access_control"),"key_inventory_count":r.get("key_inventory_count"),"issue_register_required":boolean_value(r.get("issue_register_required")),"audit_interval_days":r.get("audit_interval_days"),"person_records_created":r.get("person_records_created",0),"source_dataset":ds})
    add("access_policy", "SW-PROPERTY-SECURITY-ACCESS-V1", rows(security, "access_policies"),
        lambda ds,r: {"access_policy_id":r["access_policy_id"],"access_point_id":r.get("access_point_id"),"door_id":r.get("door_id"),"property_id":r["property_id"],"building_id":r.get("building_id"),"policy_scope":r.get("policy_scope"),"schedule_profile":r.get("schedule_profile"),"emergency_override":r.get("emergency_override"),"anti_passback":r.get("anti_passback"),"tailgating_control":r.get("tailgating_control"),"visitor_management":r.get("visitor_management"),"contractor_access":r.get("contractor_access"),"lost_credential_response":r.get("lost_credential_response"),"emergency_services":r.get("emergency_services"),"source_dataset":ds})
    # Phase 5: condition, valuation, insurance exposure and property tax.
    add("organisation", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "insurer_organisations"),
        lambda ds,r: {"organisation_id":r["organisation_id"],"display_name":r["display_name"],"organisation_type":r["organisation_type"],"registered_city":None,"status":r.get("status"),"source_dataset":ds})
    add("insurer_profile", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "insurer_organisations"),
        lambda ds,r: {"organisation_id":r["organisation_id"],"display_name":r["display_name"],"organisation_type":r["organisation_type"],"status":r.get("status"),"fictional_entity":boolean_value(r.get("fictional_entity")),"source_dataset":ds})
    add("property_condition_assessment", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "condition_assessments"),
        lambda ds,r: {"condition_assessment_id":r["condition_assessment_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"assessment_scope":r.get("assessment_scope"),"condition_grade":r["condition_grade"],"observed_risk_profiles":r.get("observed_risk_profiles"),"gross_floor_area_sqm":numeric_value(r.get("gross_floor_area_sqm")),"system_count":r.get("system_count"),"open_defect_count":r.get("open_defect_count"),"critical_defect_count":r.get("critical_defect_count"),"assessment_tick":r.get("assessment_tick"),"evidence_basis":r.get("evidence_basis"),"follow_up_required":boolean_value(r.get("follow_up_required")),"source_dataset":ds})
    add("land_valuation", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "land_valuations"),
        lambda ds,r: {"land_valuation_id":r["land_valuation_id"],"property_id":r["property_id"],"valuation_basis":r.get("valuation_basis"),"land_use_profile":r.get("land_use_profile"),"site_area_sqm":numeric_value(r.get("site_area_sqm")),"rate_per_sqm_swc":r.get("rate_per_sqm_swc"),"assessed_land_value_swc":r["assessed_land_value_swc"],"valuation_tick":r.get("valuation_tick"),"valuation_status":r.get("valuation_status"),"source_dataset":ds})
    add("improvement_valuation", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "improvement_valuations"),
        lambda ds,r: {"improvement_valuation_id":r["improvement_valuation_id"],"property_id":r["property_id"],"building_id":r["building_id"],"building_use":r.get("building_use"),"gross_floor_area_sqm":numeric_value(r.get("gross_floor_area_sqm")),"construction_quality_profile":r.get("construction_quality_profile"),"replacement_value_swc":r["replacement_value_swc"],"depreciation_profile":r.get("depreciation_profile"),"valuation_tick":r.get("valuation_tick"),"source_dataset":ds})
    add("asset_valuation", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "asset_valuations"),
        lambda ds,r: {"asset_valuation_id":r["asset_valuation_id"],"property_id":r["property_id"],"building_id":r.get("building_id"),"land_valuation_id":r["land_valuation_id"],"improvement_valuation_id":r.get("improvement_valuation_id"),"valuation_purpose":r.get("valuation_purpose"),"currency":r["currency"],"assessed_value_swc":r["assessed_value_swc"],"value_band":r.get("value_band"),"valuation_method":r.get("valuation_method"),"valuation_tick":r.get("valuation_tick"),"valuation_status":r.get("valuation_status"),"source_dataset":ds})
    add("premises_valuation", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "premises_valuations"),
        lambda ds,r: {"premises_valuation_id":r["premises_valuation_id"],"property_id":r["property_id"],"building_id":r["building_id"],"premises_id":r["premises_id"],"valuation_basis":r.get("valuation_basis"),"assessed_value_swc":r["assessed_value_swc"],"value_band":r.get("value_band"),"valuation_tick":r.get("valuation_tick"),"source_dataset":ds})
    add("insurance_policy", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "insurance_policies"),
        lambda ds,r: {"insurance_policy_id":r["insurance_policy_id"],"property_id":r["property_id"],"policyholder_organisation_id":r["policyholder_organisation_id"],"insured_property_manager_organisation_id":r["insured_property_manager_organisation_id"],"insurer_organisation_id":r["insurer_organisation_id"],"policy_type":r.get("policy_type"),"policy_status":r.get("policy_status"),"effective_tick":r.get("effective_tick"),"renewal_interval_days":r.get("renewal_interval_days"),"currency":r.get("currency"),"sum_insured_swc":r["sum_insured_swc"],"deductible_band":r.get("deductible_band"),"premium_calculation":r.get("premium_calculation"),"claim_history":r.get("claim_history"),"source_dataset":ds})
    add("insurance_coverage", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "insurance_coverages"),
        lambda ds,r: {"coverage_id":r["coverage_id"],"insurance_policy_id":r["insurance_policy_id"],"coverage_type":r.get("coverage_type"),"limit_swc":r["limit_swc"],"coverage_state":r.get("coverage_state"),"source_dataset":ds})
    add("property_risk", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "property_risks"),
        lambda ds,r: {"property_risk_id":r["property_risk_id"],"property_id":r["property_id"],"insurance_policy_id":r["insurance_policy_id"],"risk_profile":r.get("risk_profile"),"risk_factors":r.get("risk_factors"),"mitigation_links":r.get("mitigation_links"),"risk_review_interval_days":r.get("risk_review_interval_days"),"review_status":r.get("review_status"),"source_dataset":ds})
    add("property_tax_assessment", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "property_tax_assessments"),
        lambda ds,r: {"property_tax_assessment_id":r["property_tax_assessment_id"],"property_id":r["property_id"],"liable_organisation_id":r["liable_organisation_id"],"tax_year":r["tax_year"],"tax_base_swc":r["tax_base_swc"],"tax_rate_basis_points":r["tax_rate_basis_points"],"assessed_annual_tax_swc":r["assessed_annual_tax_swc"],"assessment_status":r["assessment_status"],"appeal_status":r.get("appeal_status"),"assessment_tick":r.get("assessment_tick"),"currency":r["currency"],"source_dataset":ds})
    add("tax_exemption_review", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "tax_exemption_reviews"),
        lambda ds,r: {"tax_exemption_review_id":r["tax_exemption_review_id"],"property_id":r["property_id"],"review_state":r.get("review_state"),"exemption_reason":r.get("exemption_reason"),"effective_tax_year":r.get("effective_tax_year"),"source_dataset":ds})
    add("property_tax_rule", "SW-PROPERTY-VALUE-RISK-TAX-V1", rows(value_risk, "tax_rules"),
        lambda ds,r: {"tax_rule_id":r["tax_rule_id"],"tax_year":r["tax_year"],"rule_type":r.get("rule_type"),"currency":r["currency"],"collection_cycle":r.get("collection_cycle"),"billing_and_payment_authority":r.get("billing_and_payment_authority"),"effective_tick":r.get("effective_tick"),"fictional_rule":boolean_value(r.get("fictional_rule")),"source_dataset":ds})
    return batches, counts

def import_package(root: Path, dsn: str, expected_database: str = "saltwater_test", archive_only: bool = True, allow_typed_production: bool = False, expected_database_bytes: int | None = None, max_growth_bytes: int | None = None, expected_package_sha256: str | None = None) -> dict:
    with psycopg.connect(dsn) as conn:
        dbname = conn.execute("select current_database()").fetchone()[0]
        if dbname != expected_database:
            raise RuntimeError(f"Refusing non-disposable database {dbname!r}; expected {expected_database!r}")
        baseline_size_bytes = None
        if expected_database == "neondb" and not archive_only:
            if not allow_typed_production:
                raise RuntimeError("Production typed imports require the dedicated guarded BP04 workflow.")
            if expected_database_bytes is None or max_growth_bytes is None or not expected_package_sha256:
                raise RuntimeError("Production typed import requires exact database baseline, growth ceiling and package hash.")
            baseline_size_bytes = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
            if baseline_size_bytes != expected_database_bytes:
                raise RuntimeError(f"Production database size changed: expected {expected_database_bytes}, found {baseline_size_bytes}.")
            migration_state = conn.execute("SELECT count(*), max(version) FROM sw_property.bp04_schema_migration").fetchone()
            if migration_state != (39, 39):
                raise RuntimeError(f"BP04 production schema must be exactly at migration 39; found {migration_state}.")
            owner = conn.execute("""SELECT rolcanlogin, rolsuper, rolcreatedb, rolcreaterole, rolreplication,
                                           rolbypassrls, rolinherit
                                    FROM pg_roles WHERE rolname='sw_property_owner'""").fetchone()
            if owner is None or any(owner):
                raise RuntimeError("Production BP04 owner role is missing or has an unsafe role profile.")
            can_assume = conn.execute(
                "SELECT current_user='sw_property_owner' OR pg_has_role(current_user,'sw_property_owner','MEMBER')"
            ).fetchone()[0]
            if not can_assume:
                raise RuntimeError("Production connection cannot assume sw_property_owner.")
            conn.execute("SET ROLE sw_property_owner")
        documents, manifest_files, archive_payloads = {}, {}, {}
        for dataset_id, relative in DATASETS.items():
            path = root / relative
            doc, raw = read_document(path)
            if doc["metadata"].get("dataset_id") != dataset_id:
                raise ValueError(f"Dataset ID mismatch in {relative}")
            documents[dataset_id] = doc
            archive_payloads[dataset_id] = raw
            manifest_files[dataset_id] = {
                "source_path": relative, "source_sha256": hashlib.sha256(raw).hexdigest(),
                "compressed_bytes": len(raw), "uncompressed_bytes": len(gzip.decompress(raw)),
            }
        # Archive-only is the compact production storage mode: retain each original gzip
        # dataset exactly once and defer row expansion to the runtime reader.
        batches, source_counts = ({}, {}) if archive_only else build_batches(documents)
        package_sha = hashlib.sha256(json.dumps(manifest_files,sort_keys=True,separators=(",",":")).encode()).hexdigest()
        if expected_package_sha256 and package_sha != expected_package_sha256:
            raise RuntimeError(f"BP04 package hash mismatch: expected {expected_package_sha256}, found {package_sha}.")
        commit = os.environ.get("GITHUB_SHA", "local-unpinned")
        release_id = "SWREL-" + hashlib.sha256((commit + package_sha).encode()).hexdigest()[:20].upper()
        manifest = {"release_id":release_id,"source_commit":commit,"package_sha256":package_sha,"files":manifest_files,"source_collection_counts":source_counts}
        with conn.transaction():
            if baseline_size_bytes is not None:
                conn.execute("SELECT pg_advisory_xact_lock(%s)", (0x4250303454595045,))
                locked_size = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                if locked_size != baseline_size_bytes:
                    raise RuntimeError(f"Production database changed after preflight: expected {baseline_size_bytes}, found {locked_size}.")
            conn.execute("SET CONSTRAINTS ALL DEFERRED")
            conn.execute("""INSERT INTO sw_property.import_release AS current(release_id,source_commit,package_sha256,manifest)
                VALUES (%s,%s,%s,%s) ON CONFLICT(release_id) DO UPDATE SET
                source_commit=excluded.source_commit, package_sha256=excluded.package_sha256, manifest=excluded.manifest
                WHERE current.source_commit IS DISTINCT FROM excluded.source_commit
                   OR current.package_sha256 IS DISTINCT FROM excluded.package_sha256
                   OR current.manifest IS DISTINCT FROM excluded.manifest""",
                (release_id,commit,package_sha,Jsonb(manifest)))
            for dataset_id, info in manifest_files.items():
                payload = archive_payloads[dataset_id]
                conn.execute("""INSERT INTO sw_property.source_dataset_archive
                    (source_sha256,dataset_id,source_path,compressed_bytes,uncompressed_bytes,compressed_payload)
                    VALUES (%s,%s,%s,%s,%s,%s) ON CONFLICT(source_sha256) DO NOTHING""",
                    (info["source_sha256"],dataset_id,info["source_path"],info["compressed_bytes"],info["uncompressed_bytes"],payload))
                source_doc = documents[dataset_id]
                source_collections = source_doc["tables"]
                source_collection_counts = {name: len(table["rows"]) for name, table in source_collections.items()}
                mapped_collection_names = set() if archive_only else {key.split(".",1)[1] for key in source_counts if key.startswith(dataset_id+".") and key.split(".",1)[1] in source_collections}
                source_record_count = sum(source_collection_counts.values())
                loaded_record_count = sum(source_collection_counts[name] for name in mapped_collection_names)
                mapping_status = "archive_only" if not mapped_collection_names else ("fully_mapped" if len(mapped_collection_names) == len(source_collections) else "partially_mapped")
                conn.execute("""INSERT INTO sw_property.import_dataset AS current
                    (release_id,dataset_id,source_path,source_sha256,compressed_bytes,uncompressed_bytes,source_record_count,loaded_record_count,mapping_status)
                    VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)
                    ON CONFLICT(release_id,dataset_id) DO UPDATE SET source_path=excluded.source_path,
                    source_sha256=excluded.source_sha256,compressed_bytes=excluded.compressed_bytes,
                    uncompressed_bytes=excluded.uncompressed_bytes,source_record_count=excluded.source_record_count,
                    loaded_record_count=excluded.loaded_record_count,mapping_status=excluded.mapping_status
                    WHERE current.source_sha256 IS DISTINCT FROM excluded.source_sha256
                       OR current.source_path IS DISTINCT FROM excluded.source_path
                       OR current.compressed_bytes IS DISTINCT FROM excluded.compressed_bytes
                       OR current.uncompressed_bytes IS DISTINCT FROM excluded.uncompressed_bytes
                       OR current.source_record_count IS DISTINCT FROM excluded.source_record_count
                       OR current.loaded_record_count IS DISTINCT FROM excluded.loaded_record_count
                       OR current.mapping_status IS DISTINCT FROM excluded.mapping_status""",
                    (release_id,dataset_id,info["source_path"],info["source_sha256"],info["compressed_bytes"],info["uncompressed_bytes"],source_record_count,loaded_record_count,mapping_status))
                for collection_name, collection_rows in source_collection_counts.items():
                    collection_loaded = collection_rows if collection_name in mapped_collection_names else 0
                    collection_status = "mapped" if collection_name in mapped_collection_names else "archive_only"
                    conn.execute("""INSERT INTO sw_property.source_dataset_collection AS current
                        (release_id,dataset_id,collection_name,source_record_count,loaded_record_count,mapping_status)
                        VALUES (%s,%s,%s,%s,%s,%s)
                        ON CONFLICT(release_id,dataset_id,collection_name) DO UPDATE SET
                        source_record_count=excluded.source_record_count,loaded_record_count=excluded.loaded_record_count,
                        mapping_status=excluded.mapping_status
                        WHERE current.source_record_count IS DISTINCT FROM excluded.source_record_count
                           OR current.loaded_record_count IS DISTINCT FROM excluded.loaded_record_count
                           OR current.mapping_status IS DISTINCT FROM excluded.mapping_status""",
                        (release_id,dataset_id,collection_name,collection_rows,collection_loaded,collection_status))
            table_order = ["organisation","property_site","street_address","building","premises","unit_space","access_point","access_route","site_feature","building_component","premises_room","ownership_interest","business","establishment","business_unit_link","letting_authority","letting_authority_event","building_system","utility_connection","utility_provider_profile","utility_account","meter","equipment_asset","system_inspection","business_utility_responsibility","maintenance_contractor_profile","maintenance_plan","maintenance_cycle","maintenance_inspection","maintenance_defect","maintenance_work_request","maintenance_work_order","maintenance_work_order_line","maintenance_material_issue","maintenance_event","equipment_warranty","equipment_replacement_forecast","building_emergency_procedure","security_door","security_lock","key_cylinder","physical_key","security_device","access_zone","access_group","permission_set","permission_zone_grant","organisation_access_assignment","key_cabinet","access_policy","insurer_profile","property_condition_assessment","land_valuation","improvement_valuation","asset_valuation","premises_valuation","insurance_policy","insurance_coverage","property_risk","property_tax_assessment","tax_exemption_review","property_tax_rule","business_weekly_profile","business_daily_schedule","site_development_plan","planning_permission","building_control_case","building_inspection_schedule","completion_certificate","lawful_use_certificate","development_project","development_control_rule","property_title_register","occupancy_agreement","occupancy","third_party_occupancy_relationship","property_interest_record","property_title_instrument","property_transaction_index","property_lifecycle_event","building_lifecycle_event","premises_lifecycle_event","property_encumbrance_register","property_lifecycle_action_rule","property_rights_schedule","contractual_rights_index","boundary_evidence_register","physical_access_evidence_register","utility_wayleave_requirement","registered_property_instrument","future_instrument_template"]
            for table in table_order:
                entries = batches.get(table, [])
                if not entries:
                    continue
                columns = list(entries[0].keys())
                if any(list(entry.keys()) != columns for entry in entries):
                    raise ValueError(f"Inconsistent mapped columns for {table}")
                placeholders = ",".join(["%s"] * len(columns))
                col_sql = ",".join(f'"{c}"' for c in columns)
                updates = ",".join(f'"{c}"=excluded."{c}"' for c in columns if c not in {"organisation_id","property_id","address_id","building_id","premises_id","unit_id","access_point_id","route_id","site_feature_id","component_id","room_id","ownership_interest_id","business_id","establishment_id","business_unit_link_id","letting_authority_id","letting_authority_event_id","agreement_id","occupancy_id","relationship_id","building_system_id","utility_connection_id","organisation_id","utility_account_id","meter_id","equipment_id","inspection_id","service_responsibility_id","maintenance_contractor_profile_id","maintenance_plan_id","maintenance_cycle_id","inspection_id","defect_id","work_request_id","work_order_id","work_order_line_id","material_issue_id","maintenance_event_id","warranty_id","replacement_plan_id","procedure_id","door_id","lock_id","cylinder_id","key_id","security_device_id","access_zone_id","access_group_id","permission_set_id","grant_id","access_assignment_id","key_cabinet_id","access_policy_id","condition_assessment_id","land_valuation_id","improvement_valuation_id","asset_valuation_id","premises_valuation_id","insurance_policy_id","coverage_id","property_risk_id","tax_exemption_review_id","tax_rule_id","business_schedule_id","site_development_plan_id","planning_permission_id","building_control_case_id","building_inspection_schedule_id","completion_certificate_id","lawful_use_certificate_id","development_project_id","development_control_rule_id","title_register_id","property_interest_record_id","title_instrument_id","property_transaction_id","lifecycle_event_id","encumbrance_register_id","lifecycle_action_type","property_rights_schedule_id","property_right_id","boundary_evidence_id","physical_access_evidence_id","utility_wayleave_requirement_id","instrument_id","instrument_type"})
                pk = {
                    "organisation":"organisation_id","property_site":"property_id","street_address":"address_id","building":"building_id","premises":"premises_id","unit_space":"unit_id","access_point":"access_point_id","access_route":"route_id","site_feature":"site_feature_id","building_component":"component_id","premises_room":"room_id","ownership_interest":"ownership_interest_id","business":"business_id","establishment":"establishment_id","business_unit_link":"business_unit_link_id","letting_authority":"letting_authority_id","letting_authority_event":"letting_authority_event_id","occupancy_agreement":"agreement_id","occupancy":"occupancy_id","third_party_occupancy_relationship":"relationship_id","building_system":"building_system_id","utility_connection":"utility_connection_id","utility_provider_profile":"organisation_id","utility_account":"utility_account_id","meter":"meter_id","equipment_asset":"equipment_id","system_inspection":"inspection_id","business_utility_responsibility":"service_responsibility_id", "maintenance_contractor_profile":"organisation_id","maintenance_plan":"maintenance_plan_id","maintenance_cycle":"maintenance_cycle_id","maintenance_inspection":"inspection_id","maintenance_defect":"defect_id","maintenance_work_request":"work_request_id","maintenance_work_order":"work_order_id","maintenance_work_order_line":"work_order_line_id","maintenance_material_issue":"material_issue_id","maintenance_event":"maintenance_event_id","equipment_warranty":"warranty_id","equipment_replacement_forecast":"replacement_plan_id","building_emergency_procedure":"procedure_id", "security_door":"door_id","security_lock":"lock_id","key_cylinder":"cylinder_id","physical_key":"key_id","security_device":"security_device_id","access_zone":"access_zone_id","access_group":"access_group_id","permission_set":"permission_set_id","permission_zone_grant":"grant_id","organisation_access_assignment":"access_assignment_id","key_cabinet":"key_cabinet_id","access_policy":"access_policy_id", "insurer_profile":"organisation_id","property_condition_assessment":"condition_assessment_id","land_valuation":"land_valuation_id","improvement_valuation":"improvement_valuation_id","asset_valuation":"asset_valuation_id","premises_valuation":"premises_valuation_id","insurance_policy":"insurance_policy_id","insurance_coverage":"coverage_id","property_risk":"property_risk_id","property_tax_assessment":"property_tax_assessment_id","tax_exemption_review":"tax_exemption_review_id","property_tax_rule":"tax_rule_id","business_weekly_profile":"business_id","business_daily_schedule":"business_schedule_id","site_development_plan":"site_development_plan_id","planning_permission":"planning_permission_id","building_control_case":"building_control_case_id","building_inspection_schedule":"building_inspection_schedule_id","completion_certificate":"completion_certificate_id","lawful_use_certificate":"lawful_use_certificate_id","development_project":"development_project_id","development_control_rule":"development_control_rule_id","property_title_register":"title_register_id","property_interest_record":"property_interest_record_id","property_title_instrument":"title_instrument_id","property_transaction_index":"property_transaction_id","property_lifecycle_event":"lifecycle_event_id","building_lifecycle_event":"lifecycle_event_id","premises_lifecycle_event":"lifecycle_event_id","property_encumbrance_register":"encumbrance_register_id","property_lifecycle_action_rule":"lifecycle_action_type","property_rights_schedule":"property_rights_schedule_id","contractual_rights_index":"property_right_id","boundary_evidence_register":"boundary_evidence_id","physical_access_evidence_register":"physical_access_evidence_id","utility_wayleave_requirement":"utility_wayleave_requirement_id","registered_property_instrument":"instrument_id","future_instrument_template":"instrument_type"
                }[table]
                compare_current = ",".join(f'current."{column}"' for column in columns if column != pk)
                compare_excluded = ",".join(f'excluded."{column}"' for column in columns if column != pk)
                predicate = f"({compare_current}) IS DISTINCT FROM ({compare_excluded})"
                if table in {"letting_authority_event", "third_party_occupancy_relationship"}:
                    action = "DO NOTHING"
                else:
                    action = f"DO UPDATE SET {updates} WHERE {predicate}" if updates else "DO NOTHING"
                sql = f'INSERT INTO sw_property."{table}" AS current ({col_sql}) VALUES ({placeholders}) ON CONFLICT ("{pk}") {action}'
                values = [tuple(entry[c] for c in columns) for entry in entries]
                with conn.cursor() as cur:
                    cur.executemany(sql, values)
                if table == "third_party_occupancy_relationship":
                    selected_columns = ",".join(f'"{column}"' for column in columns)
                    for entry in entries:
                        stored = conn.execute(
                            f'SELECT {selected_columns} FROM sw_property."{table}" WHERE "{pk}"=%s',
                            (entry[pk],),
                        ).fetchone()
                        expected_row = tuple(
                            getattr(entry[column], "obj", entry[column]) for column in columns
                        )
                        if stored is None or tuple(stored) != expected_row:
                            raise RuntimeError(
                                f"Third-party occupancy relationship {entry[pk]} conflicts with the canonical source"
                            )
                if table == "letting_authority_event":
                    selected_columns = ",".join(f'"{column}"' for column in columns)
                    for entry in entries:
                        stored = conn.execute(
                            f'SELECT {selected_columns} FROM sw_property."{table}" WHERE "{pk}"=%s',
                            (entry[pk],),
                        ).fetchone()
                        expected_event = tuple(
                            getattr(entry[column], "obj", entry[column]) for column in columns
                        )
                        stored_event = tuple(
                            str(value) if column == "letting_authority_event_id" else value
                            for column,value in zip(columns,stored or ())
                        )
                        if stored is None or stored_event != expected_event:
                            raise RuntimeError(
                                f"Immutable letting authority event {entry[pk]} conflicts with the canonical source"
                            )

            expected = {table:len(entries) for table,entries in batches.items()}
            expected["organisation"] = len({entry["organisation_id"] for entry in batches.get("organisation", [])})
            actual = {}
            for table, count in expected.items():
                if table == "organisation":
                    # BP04 migration 0039 installs one canonical police-employer
                    # organisation outside the source archives. Exclude only
                    # that fixed system record from the source-import count.
                    actual[table] = conn.execute(
                        'SELECT count(*) FROM sw_property.organisation WHERE organisation_id<>%s',
                        ("SWPS-DEP-001",),
                    ).fetchone()[0]
                else:
                    actual[table] = conn.execute(f'SELECT count(*) FROM sw_property."{table}"').fetchone()[0]
                if actual[table] != count:
                    raise RuntimeError(f"{table}: expected {count} imported rows, database contains {actual[table]}")
            # Verify all FK relationships now, before transaction commit.
            fk_violations = conn.execute("""
                SELECT count(*) FROM (
                  SELECT u.unit_id FROM sw_property.unit_space u
                  LEFT JOIN sw_property.premises p ON p.premises_id=u.premises_id
                  LEFT JOIN sw_property.building b ON b.building_id=u.building_id
                  LEFT JOIN sw_property.property_site s ON s.property_id=u.property_id
                  WHERE p.premises_id IS NULL OR s.property_id IS NULL OR (u.building_id IS NOT NULL AND b.building_id IS NULL)
                  UNION ALL
                  SELECT e.establishment_id FROM sw_property.establishment e
                  LEFT JOIN sw_property.business b USING(business_id)
                  WHERE b.business_id IS NULL
                ) v
            """).fetchone()[0]
            if fk_violations:
                raise RuntimeError(f"Cross-reference reconciliation failed: {fk_violations} violations")
            size_bytes = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
            if baseline_size_bytes is not None and size_bytes - baseline_size_bytes > int(max_growth_bytes):
                raise RuntimeError(
                    f"BP04 typed import growth {size_bytes - baseline_size_bytes} bytes exceeds approved ceiling {max_growth_bytes}; transaction rolled back."
                )
        return {"database":dbname,"storage_mode":"compressed_archive_only" if archive_only else "typed_relational","release_id":release_id,"package_sha256":package_sha,"file_manifest":manifest_files,"source_collection_counts":source_counts,"source_records":sum(sum(len(t["rows"]) for t in d["tables"].values()) for d in documents.values()),"typed_rows_loaded":sum(actual.values()),"archive_bytes":sum(v["compressed_bytes"] for v in manifest_files.values()),"verified_table_counts":actual,"cross_reference_violations":fk_violations,"database_size_bytes":size_bytes}

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--root",type=Path,default=Path(__file__).resolve().parents[1])
    parser.add_argument("--dsn",default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database",default="saltwater_test")
    parser.add_argument("--allow-production",action="store_true",help="Explicitly permit writes to the canonical Neon database named neondb.")
    parser.add_argument("--allow-typed-production",action="store_true",help="Permit typed BP04 production import only through the guarded workflow with exact baseline, package hash and growth ceiling.")
    parser.add_argument("--expected-database-bytes",type=int)
    parser.add_argument("--max-growth-bytes",type=int)
    parser.add_argument("--expected-package-sha256")
    storage = parser.add_mutually_exclusive_group()
    storage.add_argument("--archive-only",dest="archive_only",action="store_true",default=True,help="Store compressed datasets and provenance only (default and only permitted production mode).")
    storage.add_argument("--typed-relational",dest="archive_only",action="store_false",help="Legacy disposable benchmark only: materialise mapped rows into relational tables.")
    args=parser.parse_args()
    if not args.dsn:
        parser.error("Set DATABASE_URL to the target PostgreSQL connection.")
    if args.expected_database == "neondb" and not args.allow_production:
        parser.error("Production import refused: pass --allow-production explicitly after the production release gate.")
    if args.expected_database == "neondb" and not args.archive_only:
        if not args.allow_typed_production or not args.allow_production:
            parser.error("Production typed imports are restricted to the guarded BP04 production workflow.")
        if args.expected_database_bytes is None or args.max_growth_bytes is None or args.max_growth_bytes <= 0:
            parser.error("Guarded production typed import requires a positive exact database baseline and growth ceiling.")
        if args.max_growth_bytes > 2147483648:
            parser.error("Production typed import growth ceiling may not exceed 2 GiB.")
        if args.expected_package_sha256 != "2c61a10214bd721fdbd2dfc7c4a470b535573f5d24d631ca3ddbfac543ce7b8f":
            parser.error("Production typed import package hash is not the reviewed BP04 release.")
    elif args.allow_typed_production:
        parser.error("--allow-typed-production is valid only for typed import into production neondb.")
    if args.allow_production and args.expected_database != "neondb":
        parser.error("--allow-production is valid only with --expected-database neondb.")
    print(json.dumps(import_package(
        args.root, args.dsn, args.expected_database, args.archive_only,
        args.allow_typed_production, args.expected_database_bytes,
        args.max_growth_bytes, args.expected_package_sha256
    ),indent=2,sort_keys=True))

if __name__=="__main__":
    main()