#!/usr/bin/env python3
"""Deterministic explicit-manifest PostgreSQL fingerprint, usable inside a migration transaction."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from pathlib import Path
from typing import Any

import psycopg


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_MANIFEST = ROOT / "db/schema-manifests/0001.json"


class FingerprintError(RuntimeError):
    pass


# Reviewed pre-0012 production overlay. These are the only domain-owned
# additions allowed while validating the global v11 fingerprint. They are
# removed from the v11 projection only after their exact inventory/ACLs pass.
PRE_0012_DOMAIN_SCHEMAS = {
    "sw_auth": ("sw_auth_owner", {"sw_auth_owner=UC/sw_auth_owner", "sw_game_readonly=U/sw_auth_owner", "sw_game_command=U/sw_auth_owner", "sw_police_career_owner=U/sw_auth_owner", "sw_police_owner=U/sw_auth_owner"}),
    "sw_governance": ("sw_governance_owner", {"sw_governance_owner=UC/sw_governance_owner", "sw_game_command=U/sw_governance_owner", "sw_runtime_owner=U/sw_governance_owner", "sw_police_career_owner=U/sw_governance_owner"}),
    "sw_police": ("sw_police_owner", {"sw_police_owner=UC/sw_police_owner", "sw_police_personnel_owner=UC/sw_police_owner", "sw_game_command=U/sw_police_owner", "sw_police_career_owner=UC/sw_police_owner", "sw_runtime_owner=U/sw_police_owner"}),
    "sw_property": ("sw_property_owner", {"sw_property_owner=UC/sw_property_owner", "sw_game_readonly=U/sw_property_owner", "sw_game_command=U/sw_property_owner", "sw_schema_verifier=U/sw_property_owner", "sw_names_owner=U/sw_property_owner"}),
}
# BP42's HR consumer grant was added after global migration 0012. It is
# checked exactly, then removed only from the v11/v12 global projection.
PRE_0012_DOMAIN_SCHEMA_ACL_REMOVALS = {
    "sw_auth": {"sw_hr_owner=U/sw_auth_owner"},
}
PRE_0012_DOMAIN_ROLES = frozenset({
    "sw_auth_owner", "sw_governance_owner", "sw_hr_owner",
    "sw_police_career_owner", "sw_police_owner", "sw_police_personnel_owner",
    "sw_property_owner", "sw_training_owner",
})
PRE_0012_EXTRA_MEMBERSHIPS = [{
    "granted_role": "sw_property_owner", "member": "sw_migration_executor",
    "admin_option": False, "inherit_option": False, "set_option": True,
}]
PRE_0012_ACL_REMOVALS = {
    "database": {
        "neondb": {"sw_property_owner=C/neondb_owner"},
    },
    "schemas": {
        "sw_core": {"sw_police_personnel_owner=U/sw_core_owner", "sw_hr_owner=U/sw_core_owner", "sw_police_career_owner=U/sw_core_owner"},
        "sw_people": {"sw_auth_owner=U/sw_people_owner", "sw_police_personnel_owner=U/sw_people_owner"},
        "sw_runtime": {"sw_police_owner=U/sw_runtime_owner", "sw_police_personnel_owner=U/sw_runtime_owner", "sw_training_owner=U/sw_runtime_owner", "sw_hr_owner=U/sw_runtime_owner", "sw_police_career_owner=U/sw_runtime_owner"},
    },
    "relations": {
        ("sw_people", "person"): {"sw_police_personnel_owner=rx/sw_people_owner", "sw_auth_owner=x/sw_people_owner"},
        ("sw_people", "population_state"): {"sw_police_personnel_owner=r/sw_people_owner"},
        ("sw_runtime", "state"): {"sw_police_owner=r/sw_runtime_owner", "sw_police_personnel_owner=r/sw_runtime_owner", "sw_training_owner=r/sw_runtime_owner", "sw_hr_owner=r/sw_runtime_owner", "sw_police_career_owner=r/sw_runtime_owner"},
        ("sw_runtime", "temporal_configuration"): {"sw_police_owner=x/sw_runtime_owner"},
        ("sw_core", "simulation_event_event_id_seq"): {"sw_runtime_owner=rU/sw_core_owner", "sw_police_personnel_owner=rU/sw_core_owner", "sw_hr_owner=rU/sw_core_owner", "sw_police_career_owner=rU/sw_core_owner"},
        ("sw_core", "event_type"): {"sw_police_personnel_owner=ar/sw_core_owner", "sw_hr_owner=ar/sw_core_owner", "sw_police_career_owner=r/sw_core_owner"},
        ("sw_core", "event_type_event_type_id_seq"): {"sw_police_personnel_owner=rU/sw_core_owner", "sw_hr_owner=rU/sw_core_owner", "sw_police_owner=rU/sw_core_owner", "sw_core_owner=rwU/sw_core_owner"},
        ("sw_core", "simulation_event"): {"sw_police_personnel_owner=a/sw_core_owner", "sw_hr_owner=arx/sw_core_owner", "sw_police_career_owner=arx/sw_core_owner"},
    },
    "columns": {
        ("sw_runtime", "state", "singleton"): {"sw_police_owner=w/sw_runtime_owner", "sw_police_personnel_owner=w/sw_runtime_owner", "sw_hr_owner=w/sw_runtime_owner", "sw_police_career_owner=w/sw_runtime_owner"},
        ("sw_runtime", "state", "last_event_id"): {"sw_police_owner=w/sw_runtime_owner", "sw_hr_owner=w/sw_runtime_owner", "sw_police_career_owner=w/sw_runtime_owner"},
        ("sw_core", "simulation_event", "event_id"): {"sw_runtime_owner=r/sw_core_owner", "sw_police_personnel_owner=rx/sw_core_owner"},
    },
}


def _acl_entries(value: str, context: str) -> list[str]:
    if not isinstance(value, str) or not value.startswith("{") or not value.endswith("}"):
        raise FingerprintError(f"Malformed ACL while reconciling reviewed v11 overlay: {context}")
    return value[1:-1].split(",") if value[1:-1] else []


def _strip_acl_entries(value: str, removals: set[str], context: str) -> str:
    entries = _acl_entries(value, context)
    for entry in sorted(removals):
        if entries.count(entry) != 1:
            raise FingerprintError(f"Expected exactly one reviewed ACL entry {entry!r} on {context}")
        entries.remove(entry)
    return "{" + ",".join(entries) + "}" if entries else ""




BP37_DOMAIN_TABLES = frozenset({
    "bp37_schema_migration",
    "temporal_configuration",
    "active_temporal_configuration",
    "temporal_configuration_activation",
})
BP37_DOMAIN_ROUTINES = {
    ("reject_temporal_configuration_mutation", ""): "{sw_runtime_owner=X/sw_runtime_owner}",
    ("guard_active_temporal_configuration", ""): "{sw_runtime_owner=X/sw_runtime_owner}",
    ("register_temporal_configuration", "p_configuration_id text, p_configuration_version integer, p_payload jsonb, p_actor_ref text, p_approval_ref text, p_source_ref text"): "{sw_runtime_owner=X/sw_runtime_owner,sw_game_command=X/sw_runtime_owner}",
    ("activate_temporal_configuration", "p_configuration_id text, p_configuration_version integer, p_expected_world_tick bigint, p_idempotency_key text, p_actor_ref text, p_approval_ref text"): "{sw_runtime_owner=X/sw_runtime_owner,sw_game_command=X/sw_runtime_owner}",
    ("get_active_temporal_configuration", ""): "{sw_runtime_owner=X/sw_runtime_owner,sw_game_command=X/sw_runtime_owner,sw_game_readonly=X/sw_runtime_owner}",
    ("world_date_at_tick", "p_tick bigint"): "{sw_runtime_owner=X/sw_runtime_owner,sw_game_command=X/sw_runtime_owner,sw_game_readonly=X/sw_runtime_owner,sw_police_owner=X/sw_runtime_owner}",
    ("anniversary_tick", "p_utc_tick bigint, p_years integer"): "{sw_runtime_owner=X/sw_runtime_owner,sw_police_owner=X/sw_runtime_owner}",
}


BP01_BP03_OWNER_LEDGER_TABLES = {
    "sw_names": frozenset({"bp01_schema_migration"}),
    "sw_people": frozenset({"bp03_schema_migration"}),
}


def _exclude_bp01_bp03_owner_ledgers(catalogue: dict[str, Any]) -> dict[str, Any]:
    table_refs = {
        (schema, table)
        for schema, tables in BP01_BP03_OWNER_LEDGER_TABLES.items()
        for table in tables
    }
    table_ref_names = {f"{schema}.{table}" for schema, table in table_refs}
    sequence_refs = {
        (row[0], row[1]) for row in catalogue["sequences"]
        if (row[0], row[9]) in table_ref_names
    }
    sequence_names = {name for _, name in sequence_refs}
    index_names = {
        row[2] for row in catalogue["indexes"]
        if (row[0], row[1]) in table_refs
    }
    excluded_relations = {table for _, table in table_refs} | sequence_names | index_names
    catalogue["relations"] = [
        row for row in catalogue["relations"]
        if not ((row[0], row[1]) in table_refs or (row[0] in BP01_BP03_OWNER_LEDGER_TABLES and row[1] in excluded_relations))
    ]
    catalogue["columns"] = [
        row for row in catalogue["columns"]
        if not ((row[0], row[1]) in table_refs or (row[0] in BP01_BP03_OWNER_LEDGER_TABLES and row[1] in excluded_relations))
    ]
    for group in ("constraints", "indexes", "triggers", "policies", "rules", "partitioned_tables"):
        catalogue[group] = [row for row in catalogue[group] if (row[0], row[1]) not in table_refs]
    catalogue["sequences"] = [
        row for row in catalogue["sequences"]
        if (row[0], row[1]) not in sequence_refs
    ]
    excluded_types = {
        (schema, name)
        for schema, table in table_refs
        for name in (table, "_" + table)
    }
    catalogue["types"] = [row for row in catalogue["types"] if (row[0], row[1]) not in excluded_types]
    catalogue["enum_labels"] = [row for row in catalogue["enum_labels"] if (row[0], row[1]) not in excluded_types]
    catalogue["partitions"] = [
        row for row in catalogue["partitions"]
        if (row[0], row[1]) not in table_refs and (row[2], row[3]) not in table_refs
    ]
    catalogue["publication_tables"] = [
        row for row in catalogue["publication_tables"]
        if not any(str(row[1]).strip('"') in {f"{schema}.{table}", f'"{schema}"."{table}"'} for schema, table in table_refs)
    ]
    return catalogue


def _exclude_bp35_owner_ledger(conn, catalogue: dict[str, Any]) -> dict[str, Any]:
    """Exclude only the exact BP35 owner ledger created after global migration 0012."""
    table = ("sw_core", "bp35_schema_migration")
    relations = [row for row in catalogue["relations"] if tuple(row[:2]) == table]
    if len(relations) != 1:
        raise FingerprintError(f"BP35 owner-ledger relation inventory mismatch: {len(relations)}")
    relation = relations[0]
    if (relation[2], relation[3], relation[4], relation[5], relation[6],
        relation[7], relation[8], relation[9], relation[10], relation[11],
        relation[12], relation[13], relation[14]) != (
        "r", "p", "sw_core_owner", "", "", False, False, False, True,
        "d", "", "", ""
    ):
        raise FingerprintError("BP35 owner-ledger relation owner/ACL/storage contract mismatch")

    columns = [row for row in catalogue["columns"] if tuple(row[:2]) == table]
    expected_columns = [
        (1, "version", "integer", True, "", "", "", ""),
        (2, "migration_name", "text", True, "default", "", "", ""),
        (3, "checksum_sha256", "character(64)", True, "default", "", "", ""),
        (4, "applied_at", "timestamp with time zone", True, "", "", "", ""),
    ]
    actual_columns = [
        (row[2], row[3], row[4], row[5], row[6], row[7], row[8], row[11])
        for row in columns
    ]
    if actual_columns != expected_columns:
        raise FingerprintError(f"BP35 owner-ledger column contract mismatch: {actual_columns!r}")

    constraints = [row for row in catalogue["constraints"] if tuple(row[:2]) == table]
    expected_constraints = {
        ("bp35_schema_migration_pkey", "p", "PRIMARY KEY (version)"),
        ("bp35_schema_migration_migration_name_key", "u", "UNIQUE (migration_name)"),
        ("bp35_schema_migration_version_check", "c", "CHECK (version > 0)"),
        ("bp35_schema_migration_checksum_sha256_check", "c", "CHECK (checksum_sha256 ~ '^[0-9a-f]{64}    tables = BP37_DOMAIN_TABLES
    sequence_names = {
        row[1] for row in catalogue["sequences"]
        if row[0] == "sw_runtime" and row[9] == "sw_runtime.temporal_configuration_activation"
    }
    index_names = {
        row[2] for row in catalogue["indexes"]
        if row[0] == "sw_runtime" and row[1] in tables
    }
    excluded_relations = tables | sequence_names | index_names
    catalogue["relations"] = [
        row for row in catalogue["relations"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_relations)
    ]
    catalogue["columns"] = [
        row for row in catalogue["columns"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_relations)
    ]
    for group in ("constraints", "indexes", "triggers", "policies", "rules", "partitioned_tables"):
        catalogue[group] = [
            row for row in catalogue[group]
            if not (row[0] == "sw_runtime" and row[1] in tables)
        ]
    catalogue["sequences"] = [
        row for row in catalogue["sequences"]
        if not (row[0] == "sw_runtime" and (row[1] in tables or row[1] in sequence_names
             or row[9] == "sw_runtime.temporal_configuration_activation"))
    ]
    excluded_types = tables | frozenset("_" + name for name in tables)
    catalogue["types"] = [
        row for row in catalogue["types"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_types)
    ]
    catalogue["enum_labels"] = [
        row for row in catalogue["enum_labels"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_types)
    ]
    catalogue["partitions"] = [
        row for row in catalogue["partitions"]
        if not ((row[0] == "sw_runtime" and row[1] in tables)
                or (row[2] == "sw_runtime" and row[3] in tables))
    ]
    catalogue["publication_tables"] = [
        row for row in catalogue["publication_tables"]
        if not any(str(row[1]).strip('"') in {f"sw_runtime.{name}", f'"sw_runtime"."{name}"'} for name in tables)
    ]

    kept_routines = []
    found = {key: 0 for key in BP37_DOMAIN_ROUTINES}
    for row in catalogue["routines"]:
        key = (row[1], row[2]) if row[0] == "sw_runtime" else None
        if key in BP37_DOMAIN_ROUTINES:
            if row[11] != "sw_runtime_owner" or row[12] != BP37_DOMAIN_ROUTINES[key]:
                raise FingerprintError(f"BP37 domain routine owner/ACL drift: {key!r}")
            found[key] += 1
            continue
        kept_routines.append(row)
    if any(count != 1 for count in found.values()):
        raise FingerprintError(f"BP37 temporal routine inventory mismatch: {found!r}")
    catalogue["routines"] = kept_routines
    return catalogue


def _strip_acl_privilege(value: str, grantee: str, grantor: str, privilege: str, context: str) -> str:
    entries = _acl_entries(value, context)
    prefix = grantee + "="
    suffix = "/" + grantor
    matches = [i for i, entry in enumerate(entries) if entry.startswith(prefix) and entry.endswith(suffix)]
    if len(matches) != 1:
        raise FingerprintError(f"Expected exactly one ACL item for {grantee} on {context}")
    index = matches[0]
    token = entries[index]
    privileges = token[len(prefix):-len(suffix)]
    if privileges.count(privilege) != 1:
        raise FingerprintError(f"Expected exactly one {privilege} privilege for {grantee} on {context}")
    remaining = privileges.replace(privilege, "", 1)
    entries[index] = f"{grantee}={remaining}{suffix}"
    return "{" + ",".join(entries) + "}"


def _normalise_pre_0012_acl_overlay(
    catalogue: dict[str, Any], baseline_roles: set[str], *, only_groups: set[str] | None = None
) -> None:
    selected = only_groups or {"database", "schemas", "relations", "columns", "types", "routines", "default_privileges", "languages"}
    if "database" in selected:
        for row in catalogue["database"]:
            removals = PRE_0012_ACL_REMOVALS["database"].get(row[0])
            if removals:
                row[7] = _strip_acl_entries(row[7], removals, f"database {row[0]}")
    if "schemas" in selected:
        for row in catalogue["schemas"]:
            removals = PRE_0012_ACL_REMOVALS["schemas"].get(row[0])
            if removals:
                row[2] = _strip_acl_entries(row[2], removals, f"schema {row[0]}")
    if "relations" in selected:
        for row in catalogue["relations"]:
            removals = PRE_0012_ACL_REMOVALS["relations"].get((row[0], row[1]))
            if removals:
                row[5] = _strip_acl_entries(row[5], removals, f"relation {row[0]}.{row[1]}")
            if (row[0], row[1]) == ("sw_core", "event_type"):
                row[5] = _strip_acl_privilege(row[5], "sw_police_owner", "sw_core_owner", "a", "relation sw_core.event_type")
            if (row[0], row[1]) == ("sw_core", "simulation_event"):
                row[5] = _strip_acl_privilege(row[5], "sw_police_owner", "sw_core_owner", "r", "relation sw_core.simulation_event")
                row[5] = _strip_acl_privilege(row[5], "sw_police_owner", "sw_core_owner", "x", "relation sw_core.simulation_event")
                row[5] = _strip_acl_privilege(row[5], "sw_runtime_owner", "sw_core_owner", "a", "relation sw_core.simulation_event")
    if "columns" in selected:
        for row in catalogue["columns"]:
            removals = PRE_0012_ACL_REMOVALS["columns"].get((row[0], row[1], row[3]))
            if removals:
                row[11] = _strip_acl_entries(row[11], removals, f"column {row[0]}.{row[1]}.{row[3]}")

    if only_groups is not None:
        return
    # Any unlisted grant to a domain role on a v11-owned object remains visible
    # and therefore fails this gate instead of being silently normalised.
    acl_fields = {
        "database": (7,), "schemas": (2,), "relations": (5,), "columns": (11,),
        "types": (11,), "routines": (12,), "default_privileges": (3,), "languages": (6,),
    }
    extra_domain_roles = PRE_0012_DOMAIN_ROLES - baseline_roles
    for group, indexes in acl_fields.items():
        for row in catalogue.get(group, []):
            if group == "routines" and row[0] == "sw_runtime" and (row[1], row[2]) in BP37_DOMAIN_ROUTINES:
                # BP37 routines are separately checked against their exact owner/ACL contract
                # and removed from the global projection below.
                continue
            for index in indexes:
                acl = row[index] if index < len(row) else ""
                if isinstance(acl, str) and any(role in acl for role in extra_domain_roles):
                    raise FingerprintError(f"Unreviewed pre-0012 domain-role ACL remains in {group}: {row[:3]!r}")


def _validate_pre_0012_domain_overlay(conn, manifest, actual_schemas, actual_roles, memberships, extensions):
    baseline_schemas = set(manifest["schemas"])
    baseline_roles = set(manifest["roles"])
    if set(actual_schemas) != baseline_schemas | set(PRE_0012_DOMAIN_SCHEMAS):
        raise FingerprintError("Pre-0012 schema overlay differs from the reviewed four-schema allowlist")
    extra_schema_rows = _rows(conn, """
        SELECT n.nspname,pg_get_userbyid(n.nspowner),COALESCE(n.nspacl::text,'{}')
        FROM pg_namespace n WHERE n.nspname=ANY(%s) ORDER BY n.nspname
    """, (list(PRE_0012_DOMAIN_SCHEMAS),))
    for name, owner, acl in extra_schema_rows:
        expected_owner, expected_acl = PRE_0012_DOMAIN_SCHEMAS[name]
        entries = _acl_entries(acl, f"extra schema {name}")
        for removal in sorted(PRE_0012_DOMAIN_SCHEMA_ACL_REMOVALS.get(name, set())):
            if entries.count(removal) != 1:
                raise FingerprintError(f"Expected exactly one reviewed domain-schema ACL entry {removal!r} on {name}")
            entries.remove(removal)
        if owner != expected_owner or set(entries) != expected_acl:
            raise FingerprintError(f"Pre-0012 schema owner/ACL drift for {name}")

    extra_roles = [row for row in actual_roles if row[0] not in baseline_roles]
    expected_extra_roles = PRE_0012_DOMAIN_ROLES - baseline_roles
    if {row[0] for row in extra_roles} != expected_extra_roles:
        raise FingerprintError("Pre-0012 role overlay differs from the reviewed domain-role allowlist")
    for row in extra_roles:
        if tuple(row[1:]) != (False, False, False, False, False, False, False):
            raise FingerprintError(f"Pre-0012 domain role has unexpected attributes: {row[0]}")

    extra_memberships = [m for m in memberships if m["granted_role"] not in baseline_roles or m["member"] not in baseline_roles]
    if extra_memberships != PRE_0012_EXTRA_MEMBERSHIPS:
        raise FingerprintError(f"Pre-0012 role-membership overlay mismatch: {extra_memberships!r}")

    extension_names = [row[0] for row in extensions]
    if set(extension_names) != set(manifest["extensions"]) | {"pgcrypto"}:
        raise FingerprintError("Pre-0012 extension overlay differs from the reviewed pgcrypto addition")
    pgcrypto = next((row for row in extensions if row[0] == "pgcrypto"), None)
    database_owner = _rows(conn, "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname=current_database()")[0][0]
    if pgcrypto is None or (pgcrypto[1], pgcrypto[2], pgcrypto[3]) != ("1.4", "public", database_owner):
        raise FingerprintError("Pre-0012 pgcrypto extension version, schema or owner is unexpected")
    website_role = _rows(conn, """
        SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolinherit,
               rolreplication,rolbypassrls,rolconnlimit,rolvaliduntil
        FROM pg_roles WHERE rolname='saltwater_website_reader'
    """)
    if website_role != [[True, False, False, False, False, False, False, -1, None]]:
        raise FingerprintError("The external Saltwater website reader role is absent or has unexpected attributes")
    website_memberships = _rows(conn, """
        SELECT granted.rolname,member.rolname,am.admin_option,am.inherit_option,am.set_option
        FROM pg_auth_members am
        JOIN pg_roles granted ON granted.oid=am.roleid
        JOIN pg_roles member ON member.oid=am.member
        WHERE granted.rolname='saltwater_website_reader' OR member.rolname='saltwater_website_reader'
        ORDER BY 1,2,3,4,5
    """)
    if website_memberships != [["saltwater_website_reader", "neondb_owner", True, False, False]]:
        raise FingerprintError(f"External website reader role membership drift: {website_memberships!r}")

    pgcrypto_routines = _rows(conn, """
        SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
        FROM pg_depend d
        JOIN pg_extension e ON d.refclassid='pg_extension'::regclass AND d.refobjid=e.oid
        JOIN pg_proc p ON d.classid='pg_proc'::regclass AND d.objid=p.oid
        JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE e.extname='pgcrypto' AND d.deptype='e'
        ORDER BY 1,2,3
    """)
    if len(pgcrypto_routines) != 37:
        raise FingerprintError(f"Unexpected pgcrypto extension member count: {len(pgcrypto_routines)}")
    return {(row[0], row[1], row[2]) for row in pgcrypto_routines}




BP01_BASELINE_ASSERT_ENTITY_EXISTS_DEFINITION = """CREATE OR REPLACE FUNCTION sw_names.assert_entity_exists(p_entity_type text, p_entity_id bigint, p_entity_ref text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_names'
AS $function$
DECLARE v_connected boolean;
BEGIN
 SELECT connected INTO v_connected FROM sw_names.entity_type_contract
 WHERE entity_type=p_entity_type FOR SHARE;
 IF NOT FOUND OR NOT v_connected THEN
  RAISE EXCEPTION 'SW-UNS owner % is not connected to its approved domain table',p_entity_type USING ERRCODE='55000';
 END IF;
 CASE p_entity_type
  WHEN 'GEOGRAPHY' THEN PERFORM 1 FROM sw_geo.entity WHERE spatial_id=p_entity_id FOR UPDATE;
  WHEN 'PERSON' THEN PERFORM 1 FROM sw_people.person WHERE person_id=p_entity_id;
  WHEN 'BUSINESS' THEN PERFORM 1 FROM sw_property.business WHERE business_id=p_entity_ref FOR UPDATE;
  WHEN 'PROPERTY' THEN PERFORM 1 FROM sw_property.property WHERE property_id=p_entity_ref FOR UPDATE;
  WHEN 'BUILDING' THEN PERFORM 1 FROM sw_property.building WHERE building_id=p_entity_ref FOR UPDATE;
  WHEN 'PREMISES' THEN PERFORM 1 FROM sw_property.premises WHERE premises_id=p_entity_ref FOR UPDATE;
  WHEN 'ORGANISATION' THEN PERFORM 1 FROM sw_property.organisation WHERE organisation_id=p_entity_ref FOR UPDATE;
  ELSE RAISE EXCEPTION 'unsupported SW-UNS entity type %',p_entity_type USING ERRCODE='22023';
 END CASE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'SW-UNS owner entity does not exist: type %, numeric ID %, text ID %',p_entity_type,p_entity_id,p_entity_ref
   USING ERRCODE='23503';
 END IF;
END
$function$
"""


def _normalise_sw_uns_domain_adapters(catalogue: dict[str, Any]) -> None:
    geography = ("sw_geo", "assert_sw_uns_geography_exists", "p_spatial_id bigint")
    person = ("sw_people", "assert_sw_uns_person_exists", "p_person_id bigint")
    bp01 = ("sw_names", "assert_entity_exists", "p_entity_type text, p_entity_id bigint, p_entity_ref text")
    found = {geography: 0, person: 0, bp01: 0}
    kept = []
    for row in catalogue["routines"]:
        key = (row[0], row[1], row[2])
        if key == geography:
            if row[11] != "sw_geo_owner" or row[12] != "{sw_geo_owner=X/sw_geo_owner,sw_names_owner=X/sw_geo_owner}":
                raise FingerprintError("BP02 geography verifier owner/ACL differs from its reviewed adapter contract")
            found[geography] += 1
            continue
        if key == person:
            if row[11] != "sw_people_owner" or row[12] != "{sw_people_owner=X/sw_people_owner,sw_names_owner=X/sw_people_owner}":
                raise FingerprintError("BP03 person verifier owner/ACL differs from its reviewed adapter contract")
            found[person] += 1
            continue
        if key == bp01:
            if row[11] != "sw_names_owner" or row[12] != "{sw_names_owner=X/sw_names_owner}":
                raise FingerprintError("BP01 SW-UNS adapter owner/ACL differs from its global baseline contract")
            row[13] = BP01_BASELINE_ASSERT_ENTITY_EXISTS_DEFINITION
            found[bp01] += 1
        kept.append(row)
    if found != {geography: 1, person: 1, bp01: 1}:
        raise FingerprintError(f"Expected exactly one BP01/BP02/BP03 SW-UNS adapter set, found {found!r}")
    catalogue["routines"] = kept


def load_manifest(path: Path = DEFAULT_MANIFEST) -> dict[str, Any]:
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise FingerprintError(f"Cannot load schema manifest: {exc}") from exc
    if not isinstance(manifest, dict):
        raise FingerprintError("Schema manifest must be an object")
    if manifest.get("manifest_version") != 1:
        raise FingerprintError("Unsupported schema manifest version")
    required = {"manifest_version", "migration_version", "schemas", "roles", "role_memberships", "extensions", "pg_catalog_collations"}
    if not required.issubset(manifest):
        raise FingerprintError("Schema manifest is missing required fields")
    if manifest["schemas"] != sorted(set(manifest["schemas"])):
        raise FingerprintError("Manifest schemas must be unique and sorted")
    if not isinstance(manifest["roles"], dict):
        raise FingerprintError("Manifest roles must be an object")
    memberships = manifest.get("role_memberships")
    if not isinstance(memberships, list):
        raise FingerprintError("Manifest role_memberships must be a list")
    for membership in memberships:
        if not isinstance(membership, dict) or not {
            "granted_role", "member", "admin_option", "inherit_option", "set_option"
        }.issubset(membership):
            raise FingerprintError("Manifest role membership entry is malformed")
        if membership["granted_role"] not in manifest["roles"] or membership["member"] not in manifest["roles"]:
            raise FingerprintError("Manifest role membership references an undeclared role")
        if not all(isinstance(membership[key], bool) for key in ("admin_option", "inherit_option", "set_option")):
            raise FingerprintError("Manifest role membership options must be booleans")
    if not isinstance(manifest["extensions"], list) or manifest["extensions"] != sorted(set(manifest["extensions"])):
        raise FingerprintError("Manifest extensions must be unique and sorted")
    catalog_collations = manifest["pg_catalog_collations"]
    if (
        not isinstance(catalog_collations, list)
        or catalog_collations != sorted(set(catalog_collations))
        or not all(isinstance(value, str) and value for value in catalog_collations)
    ):
        raise FingerprintError("Manifest pg_catalog_collations must be unique, sorted and non-empty")
    return manifest


def canonical_json(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), default=str)


def sha256_json(value: Any) -> str:
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def _rows(conn, sql: str, params: tuple = ()) -> list[list[Any]]:
    with conn.cursor() as cur:
        cur.execute(sql, params)
        return [list(row) for row in cur.fetchall()]


def collect_catalogue(
    conn, manifest: dict[str, Any], *, allow_pre_0012_domain_overlay: bool = False,
    normalize_pre_0012_acl_overlay: bool = True,
) -> dict[str, Any]:
    schemas = manifest["schemas"]
    roles = sorted(manifest["roles"])

    actual_schemas = [
        row[0] for row in _rows(conn, """
            SELECT nspname
            FROM pg_namespace
            WHERE left(nspname,3) <> 'pg_'
              AND nspname <> 'information_schema'
            ORDER BY nspname
        """)
    ]
    if not allow_pre_0012_domain_overlay and actual_schemas != schemas:
        raise FingerprintError(
            f"Schema manifest mismatch: expected {schemas!r}, found {actual_schemas!r}"
        )
    if allow_pre_0012_domain_overlay and set(actual_schemas) != set(schemas) | set(PRE_0012_DOMAIN_SCHEMAS):
        raise FingerprintError("Pre-0012 schema overlay differs from the reviewed allowlist")

    actual_roles = _rows(conn, """
        SELECT rolname,rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,
               rolinherit,rolreplication,rolbypassrls
        FROM pg_roles
        WHERE left(rolname,3)='sw_'
        ORDER BY rolname
    """)
    all_actual_roles = actual_roles
    if not allow_pre_0012_domain_overlay and [row[0] for row in actual_roles] != roles:
        raise FingerprintError(
            f"Role manifest mismatch: expected {roles!r}, "
            f"found {[row[0] for row in actual_roles]!r}"
        )
    if allow_pre_0012_domain_overlay and {row[0] for row in actual_roles} != set(roles) | PRE_0012_DOMAIN_ROLES:
        raise FingerprintError("Pre-0012 role overlay differs from the reviewed allowlist")
    actual_roles = [row for row in all_actual_roles if row[0] in roles]
    role_rows = []
    for row in actual_roles:
        current = {
            "name": row[0], "login": row[1], "superuser": row[2],
            "createdb": row[3], "createrole": row[4], "inherit": row[5],
            "replication": row[6], "bypassrls": row[7],
        }
        expected = manifest["roles"][row[0]]
        for key, value in expected.items():
            if current.get(key) != value:
                raise FingerprintError(
                    f"Role attribute mismatch for {row[0]}.{key}: "
                    f"expected {value!r}, found {current.get(key)!r}"
                )
        role_rows.append(current)

    role_memberships = _rows(conn, """
        SELECT granted.rolname,member.rolname,
               am.admin_option,am.inherit_option,am.set_option
        FROM pg_auth_members am
        JOIN pg_roles granted ON granted.oid=am.roleid
        JOIN pg_roles member ON member.oid=am.member
        WHERE left(granted.rolname,3)='sw_'
          AND left(member.rolname,3)='sw_'
        ORDER BY granted.rolname,member.rolname,
                 am.admin_option,am.inherit_option,am.set_option
    """)
    actual_memberships = [
        {
            "granted_role": row[0], "member": row[1],
            "admin_option": row[2], "inherit_option": row[3],
            "set_option": row[4],
        }
        for row in role_memberships
    ]
    expected_memberships = sorted(
        manifest["role_memberships"],
        key=lambda x: (x["granted_role"], x["member"]),
    )
    if allow_pre_0012_domain_overlay:
        extra_memberships = [m for m in actual_memberships if m["granted_role"] not in roles or m["member"] not in roles]
        if extra_memberships != PRE_0012_EXTRA_MEMBERSHIPS:
            raise FingerprintError(f"Pre-0012 role-membership overlay mismatch: {extra_memberships!r}")
        actual_memberships = [m for m in actual_memberships if m["granted_role"] in roles and m["member"] in roles]
    if actual_memberships != expected_memberships:
        raise FingerprintError(
            f"Role membership mismatch: expected {expected_memberships!r}, "
            f"found {actual_memberships!r}"
        )

    extensions = _rows(conn, """
        SELECT e.extname,e.extversion,n.nspname,pg_get_userbyid(e.extowner),
               COALESCE(e.extconfig::text,''),COALESCE(e.extcondition::text,'')
        FROM pg_extension e
        JOIN pg_namespace n ON n.oid=e.extnamespace
        ORDER BY e.extname
    """)
    actual_extensions = [row[0] for row in extensions]
    if allow_pre_0012_domain_overlay:
        if set(actual_extensions) != set(manifest["extensions"]) | {"pgcrypto"}:
            raise FingerprintError("Pre-0012 extension overlay differs from the reviewed allowlist")
    elif actual_extensions != manifest["extensions"]:
        raise FingerprintError(
            f"Extension manifest mismatch: expected {manifest['extensions']!r}, "
            f"found {actual_extensions!r}"
        )

    pgcrypto_routine_keys = set()
    if allow_pre_0012_domain_overlay:
        pgcrypto_routine_keys = _validate_pre_0012_domain_overlay(
            conn, manifest, actual_schemas, all_actual_roles, actual_memberships + PRE_0012_EXTRA_MEMBERSHIPS, extensions
        )
        extensions = [row for row in extensions if row[0] in manifest["extensions"]]

    extension_membership = _rows(conn, """
        SELECT e.extname,pg_describe_object(d.classid,d.objid,d.objsubid),d.deptype
        FROM pg_depend d
        JOIN pg_extension e
          ON d.refclassid='pg_extension'::regclass AND d.refobjid=e.oid
        WHERE d.deptype='e'
        ORDER BY e.extname,2
    """)

    if allow_pre_0012_domain_overlay:
        extension_membership = [row for row in extension_membership if row[0] in manifest["extensions"]]

    catalogue = {
        "extension_membership": extension_membership,
        "database": _rows(conn, """
            SELECT d.datname,pg_get_userbyid(d.datdba),d.encoding,
                   d.datlocale,d.datlocprovider,d.daticurules,
                   d.datcollversion,COALESCE(d.datacl::text,''),
                   current_setting('server_version_num')
            FROM pg_database d WHERE d.datname=current_database()
        """),
        "schemas": _rows(conn, """
            SELECT n.nspname,pg_get_userbyid(n.nspowner),COALESCE(n.nspacl::text,'')
            FROM pg_namespace n WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname
        """, (schemas,)),
        "relations": _rows(conn, """
            SELECT n.nspname,c.relname,c.relkind,c.relpersistence,
                   pg_get_userbyid(c.relowner),COALESCE(c.relacl::text,''),
                   COALESCE(c.reloptions::text,''),c.relrowsecurity,
                   c.relforcerowsecurity,c.relispartition,c.relispopulated,c.relreplident,
                   COALESCE(pg_get_expr(c.relpartbound,c.oid),''),
                   COALESCE((SELECT spcname FROM pg_tablespace WHERE oid=c.reltablespace),''),
                   COALESCE(pg_get_partkeydef(c.oid),''),
                   COALESCE(pg_get_viewdef(c.oid,true),'')
            FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s) AND c.relkind IN ('r','p','v','m','S','f')
            ORDER BY n.nspname,c.relname
        """, (schemas,)),
        "columns": _rows(conn, """
            SELECT n.nspname,c.relname,a.attnum,a.attname,
                   pg_catalog.format_type(a.atttypid,a.atttypmod),
                   a.attnotnull,COALESCE(pg_get_expr(d.adbin,d.adrelid),''),
                   a.attidentity,a.attgenerated,a.attstorage,a.attcompression,
                   COALESCE(a.attacl::text,''),COALESCE(coll.collname,'')
            FROM pg_attribute a
            JOIN pg_class c ON c.oid=a.attrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
            LEFT JOIN pg_collation coll ON coll.oid=a.attcollation
            WHERE n.nspname=ANY(%s) AND a.attnum>0 AND NOT a.attisdropped
            ORDER BY n.nspname,c.relname,a.attnum
        """, (schemas,)),
        "constraints": _rows(conn, """
            SELECT n.nspname,c.relname,con.conname,con.contype,
                   con.convalidated,con.condeferrable,con.condeferred,con.conenforced,
                   con.conislocal,con.coninhcount,con.connoinherit,con.conperiod,
                   con.confupdtype,con.confdeltype,con.confmatchtype,
                   CASE WHEN con.conindid=0 THEN '' ELSE con.conindid::regclass::text END,
                   pg_get_constraintdef(con.oid,true)
            FROM pg_constraint con
            JOIN pg_class c ON c.oid=con.conrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.relname,con.conname
        """, (schemas,)),
        "indexes": _rows(conn, """
            SELECT n.nspname,t.relname,i.relname,am.amname,
                   x.indisunique,x.indisprimary,x.indisvalid,x.indisready,
                   x.indnullsnotdistinct,x.indisexclusion,x.indimmediate,x.indisclustered,
                   x.indisreplident,x.indkey::text,x.indcollation::text,x.indclass::text,
                   x.indoption::text,COALESCE(x.indexprs::text,''),COALESCE(x.indpred::text,''),
                   COALESCE(i.reloptions::text,''),pg_get_indexdef(i.oid)
            FROM pg_index x
            JOIN pg_class t ON t.oid=x.indrelid
            JOIN pg_class i ON i.oid=x.indexrelid
            JOIN pg_namespace n ON n.oid=t.relnamespace
            JOIN pg_am am ON am.oid=i.relam
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,t.relname,i.relname
        """, (schemas,)),
        "sequences": _rows(conn, """
            SELECT n.nspname,c.relname,s.seqtypid::regtype::text,
                   s.seqstart,s.seqincrement,s.seqmax,s.seqmin,s.seqcache,s.seqcycle,
                   COALESCE(dep.refobjid::regclass::text,''),
                   COALESCE(dep.refobjsubid,0)
            FROM pg_sequence s
            JOIN pg_class c ON c.oid=s.seqrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            LEFT JOIN pg_depend dep
              ON dep.classid='pg_class'::regclass AND dep.objid=c.oid
             AND dep.refclassid='pg_class'::regclass AND dep.deptype IN ('a','i')
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.relname
        """, (schemas,)),
        "types": _rows(conn, """
            SELECT n.nspname,t.typname,t.typtype,t.typcategory,t.typisdefined,
                   t.typlen,t.typbyval,t.typnotnull,COALESCE(t.typdefaultbin::text,''),COALESCE(t.typdefault,''),
                   pg_get_userbyid(t.typowner),
                   COALESCE(t.typacl::text,''),
                   COALESCE(t.typcollation::regcollation::text,''),
                   COALESCE(t.typbasetype::regtype::text,''),
                   COALESCE(t.typelem::regtype::text,''),
                   COALESCE(t.typrelid::regclass::text,'')
            FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,t.typname
        """, (schemas,)),
        "enum_labels": _rows(conn, """
            SELECT n.nspname,t.typname,e.enumsortorder,e.enumlabel
            FROM pg_enum e
            JOIN pg_type t ON t.oid=e.enumtypid
            JOIN pg_namespace n ON n.oid=t.typnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,t.typname,e.enumsortorder
        """, (schemas,)),
        "routines": _rows(conn, """
            SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),
                   p.prokind,p.prorettype::regtype::text,l.lanname,
                   p.provolatile,p.proisstrict,p.prosecdef,p.proleakproof,
                   p.proconfig,pg_get_userbyid(p.proowner),
                   COALESCE(p.proacl::text,''),
                   pg_get_functiondef(p.oid)
            FROM pg_proc p
            JOIN pg_namespace n ON n.oid=p.pronamespace
            JOIN pg_language l ON l.oid=p.prolang
            WHERE n.nspname=ANY(%s) AND p.prokind IN ('f','p')
            ORDER BY n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
        """, (schemas,)),
        "aggregates": _rows(conn, """
            SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),
                   a.aggkind,a.aggnumdirectargs,a.aggtransfn::regproc::text,
                   a.aggfinalfn::regproc::text,a.aggcombinefn::regproc::text,
                   a.aggserialfn::regproc::text,a.aggdeserialfn::regproc::text,
                   a.aggmtransfn::regproc::text,a.aggminvtransfn::regproc::text,
                   a.aggmfinalfn::regproc::text,a.aggfinalextra,a.aggmfinalextra,
                   a.aggfinalmodify,a.aggmfinalmodify,a.aggsortop::regoperator::text,
                   a.aggtranstype::regtype::text,a.aggtransspace,
                   a.aggmtranstype::regtype::text,a.aggmtransspace,
                   COALESCE(a.agginitval,''),COALESCE(a.aggminitval,'')
            FROM pg_aggregate a
            JOIN pg_proc p ON p.oid=a.aggfnoid
            JOIN pg_namespace n ON n.oid=p.pronamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
        """, (schemas,)),
        "casts": _rows(conn, """
            SELECT s.nspname,src.typname,t.nspname,dst.typname,
                   c.castcontext,c.castmethod,c.castfunc::regproc::text
            FROM pg_cast c
            JOIN pg_type src ON src.oid=c.castsource
            JOIN pg_namespace s ON s.oid=src.typnamespace
            JOIN pg_type dst ON dst.oid=c.casttarget
            JOIN pg_namespace t ON t.oid=dst.typnamespace
            WHERE s.nspname=ANY(%s) OR t.nspname=ANY(%s)
            ORDER BY s.nspname,src.typname,t.nspname,dst.typname
        """, (schemas, schemas)),
        "partitions": _rows(conn, """
            SELECT child_ns.nspname,child.relname,parent_ns.nspname,parent.relname,
                   inh.inhseqno,inh.inhdetachpending
            FROM pg_inherits inh
            JOIN pg_class child ON child.oid=inh.inhrelid
            JOIN pg_namespace child_ns ON child_ns.oid=child.relnamespace
            JOIN pg_class parent ON parent.oid=inh.inhparent
            JOIN pg_namespace parent_ns ON parent_ns.oid=parent.relnamespace
            WHERE child_ns.nspname=ANY(%s) OR parent_ns.nspname=ANY(%s)
            ORDER BY child_ns.nspname,child.relname,inh.inhseqno
        """, (schemas, schemas)),
        "partitioned_tables": _rows(conn, """
            SELECT n.nspname,c.relname,p.partstrat,p.partnatts,p.partdefid,
                   p.partattrs::text,p.partclass::text,p.partcollation::text,
                   COALESCE(p.partexprs::text,'')
            FROM pg_partitioned_table p
            JOIN pg_class c ON c.oid=p.partrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.relname
        """, (schemas,)),
        "text_search_config_map": _rows(conn, """
            SELECT n.nspname,c.cfgname,m.maptokentype,m.mapseqno,d.dictname
            FROM pg_ts_config_map m
            JOIN pg_ts_config c ON c.oid=m.mapcfg
            JOIN pg_namespace n ON n.oid=c.cfgnamespace
            JOIN pg_ts_dict d ON d.oid=m.mapdict
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.cfgname,m.maptokentype,m.mapseqno
        """, (schemas,)),
        "conversions": _rows(conn, """
            SELECT n.nspname,c.conname,pg_get_userbyid(c.conowner),
                   c.conforencoding,c.contoencoding,c.conproc::regproc::text,c.condefault
            FROM pg_conversion c
            JOIN pg_namespace n ON n.oid=c.connamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.conname
        """, (schemas,)),
        "triggers": _rows(conn, """
            SELECT n.nspname,c.relname,t.tgname,t.tgenabled,
                   pg_get_triggerdef(t.oid,true)
            FROM pg_trigger t
            JOIN pg_class c ON c.oid=t.tgrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s) AND NOT t.tgisinternal
            ORDER BY n.nspname,c.relname,t.tgname
        """, (schemas,)),
        "policies": _rows(conn, """
            SELECT schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check
            FROM pg_policies WHERE schemaname=ANY(%s)
            ORDER BY schemaname,tablename,policyname
        """, (schemas,)),
        "rules": _rows(conn, """
            SELECT n.nspname,c.relname,r.rulename,pg_get_ruledef(r.oid,true)
            FROM pg_rewrite r
            JOIN pg_class c ON c.oid=r.ev_class
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s) AND r.rulename <> '_RETURN'
            ORDER BY n.nspname,c.relname,r.rulename
        """, (schemas,)),
        "collations": _rows(conn, """
            SELECT n.nspname,c.collname,c.collprovider,c.collisdeterministic,
                   c.collencoding,c.colllocale,c.collicurules,
                   c.collversion,pg_collation_actual_version(c.oid),
                   pg_get_userbyid(c.collowner)
            FROM pg_collation c
            JOIN pg_namespace n ON n.oid=c.collnamespace
            WHERE n.nspname=ANY(%s)
               OR (n.nspname='pg_catalog' AND c.collname=ANY(%s))
            ORDER BY n.nspname,c.collname
        """, (schemas,manifest["pg_catalog_collations"])),
        "operator_classes": _rows(conn, """
            SELECT n.nspname,o.opcname,am.amname,o.opcdefault,
                   o.opcintype::regtype::text,pg_get_userbyid(o.opcowner),
                   f.opfname
            FROM pg_opclass o
            JOIN pg_namespace n ON n.oid=o.opcnamespace
            JOIN pg_am am ON am.oid=o.opcmethod
            JOIN pg_opfamily f ON f.oid=o.opcfamily
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,o.opcname
        """, (schemas,)),
        "operator_families": _rows(conn, """
            SELECT n.nspname,f.opfname,am.amname,pg_get_userbyid(f.opfowner)
            FROM pg_opfamily f
            JOIN pg_namespace n ON n.oid=f.opfnamespace
            JOIN pg_am am ON am.oid=f.opfmethod
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,f.opfname
        """, (schemas,)),
        "operator_family_operators": _rows(conn, """
            SELECT n.nspname,f.opfname,am.amname,
                   amop.amoplefttype::regtype::text,amop.amoprighttype::regtype::text,
                   amop.amopstrategy,amop.amoppurpose,amop.amopopr::regoperator::text,
                   COALESCE(sort_family.opfname,'')
            FROM pg_amop amop
            JOIN pg_opfamily f ON f.oid=amop.amopfamily
            JOIN pg_namespace n ON n.oid=f.opfnamespace
            JOIN pg_am am ON am.oid=amop.amopmethod
            LEFT JOIN pg_opfamily sort_family ON sort_family.oid=amop.amopsortfamily
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,f.opfname,amop.amopstrategy,
                     amop.amoplefttype,amop.amoprighttype
        """, (schemas,)),
        "operator_family_procedures": _rows(conn, """
            SELECT n.nspname,f.opfname,am.amname,
                   amproc.amproclefttype::regtype::text,
                   amproc.amprocrighttype::regtype::text,
                   amproc.amprocnum,amproc.amproc::regproc::text
            FROM pg_amproc amproc
            JOIN pg_opfamily f ON f.oid=amproc.amprocfamily
            JOIN pg_namespace n ON n.oid=f.opfnamespace
            JOIN pg_am am ON am.oid=f.opfmethod
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,f.opfname,amproc.amprocnum,
                     amproc.amproclefttype,amproc.amprocrighttype
        """, (schemas,)),
        "operators": _rows(conn, """
            SELECT n.nspname,o.oprname,o.oprkind,
                   o.oprleft::regtype::text,o.oprright::regtype::text,
                   o.oprresult::regtype::text,o.oprcode::regproc::text,
                   o.oprcom::regoperator::text,o.oprnegate::regoperator::text,
                   o.oprrest::regproc::text,o.oprjoin::regproc::text,
                   o.oprcanmerge,o.oprcanhash,pg_get_userbyid(o.oprowner)
            FROM pg_operator o
            JOIN pg_namespace n ON n.oid=o.oprnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,o.oprname,o.oprleft,o.oprright
        """, (schemas,)),
        "text_search_configurations": _rows(conn, """
            SELECT n.nspname,c.cfgname,pg_get_userbyid(c.cfgowner),
                   p.prsname
            FROM pg_ts_config c
            JOIN pg_namespace n ON n.oid=c.cfgnamespace
            JOIN pg_ts_parser p ON p.oid=c.cfgparser
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.cfgname
        """, (schemas,)),
        "text_search_dictionaries": _rows(conn, """
            SELECT n.nspname,d.dictname,pg_get_userbyid(d.dictowner),
                   t.tmplname,d.dictinitoption
            FROM pg_ts_dict d
            JOIN pg_namespace n ON n.oid=d.dictnamespace
            JOIN pg_ts_template t ON t.oid=d.dicttemplate
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,d.dictname
        """, (schemas,)),
        "default_privileges": _rows(conn, """
            SELECT pg_get_userbyid(d.defaclrole),n.nspname,d.defaclobjtype,
                   COALESCE(d.defaclacl::text,'')
            FROM pg_default_acl d
            LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
            WHERE d.defaclnamespace=0 OR n.nspname=ANY(%s)
            ORDER BY 1,2,3
        """, (schemas,)),
        "database_role_settings": _rows(conn, """
            SELECT r.rolname,s.setconfig
            FROM pg_db_role_setting s
            LEFT JOIN pg_roles r ON r.oid=s.setrole
            WHERE s.setdatabase=(SELECT oid FROM pg_database WHERE datname=current_database())
              AND (s.setrole=0 OR r.rolname=ANY(%s))
            ORDER BY r.rolname NULLS FIRST
        """, (roles,)),
        "publications": _rows(conn, """
            SELECT pubname,pg_get_userbyid(pubowner),puballtables,pubinsert,pubupdate,
                   pubdelete,pubtruncate,pubviaroot,pubgencols
            FROM pg_publication ORDER BY pubname
        """),
        "publication_schemas": _rows(conn, """
            SELECT p.pubname,n.nspname
            FROM pg_publication_namespace pn
            JOIN pg_publication p ON p.oid=pn.pnpubid
            JOIN pg_namespace n ON n.oid=pn.pnnspid
            ORDER BY p.pubname,n.nspname
        """),
        "publication_tables": _rows(conn, """
            SELECT p.pubname,c.oid::regclass::text,pr.prqual::text,pr.prattrs::text
            FROM pg_publication_rel pr
            JOIN pg_publication p ON p.oid=pr.prpubid
            JOIN pg_class c ON c.oid=pr.prrelid
            ORDER BY p.pubname,c.oid::regclass::text
        """),
        "languages": _rows(conn, """
            SELECT lanname,lanispl,lanpltrusted,lanplcallfoid::regproc::text,
                   lanvalidator::regproc::text,pg_get_userbyid(lanowner),
                   COALESCE(lanacl::text,'')
            FROM pg_language ORDER BY lanname
        """),
        "event_triggers": _rows(conn, """
            SELECT evtname,evtevent,evtenabled,evttags,evtfoid::regproc::text,
                   pg_get_userbyid(evtowner)
            FROM pg_event_trigger ORDER BY evtname
        """),
    }
    catalogue["role_attributes"] = role_rows
    catalogue["role_memberships"] = actual_memberships
    catalogue["extensions"] = extensions
    if allow_pre_0012_domain_overlay:
        catalogue["routines"] = [
            row for row in catalogue["routines"]
            if (row[0], row[1], row[2]) not in pgcrypto_routine_keys
        ]
        if normalize_pre_0012_acl_overlay:
            _normalise_pre_0012_acl_overlay(catalogue, set(roles))
        _normalise_sw_uns_domain_adapters(catalogue)
    return catalogue


# BP02 operational geography has its own append-only domain migration ledger
# (sw_geo.bp02_schema_migration). These objects were added after global migration
# 0004 and must not be mistaken for drift in the global migration fingerprint.
# The 0004-owned sw_geo foundation tables bp02_parcel and bp02_address remain included.
BP02_DOMAIN_TABLES = frozenset({
    "bp02_schema_migration",
    "bp02_release",
    "bp02_district",
    "bp02_neighbourhood",
    "bp02_feature",
    "bp02_road",
    "bp02_node",
    "bp02_segment",
    "bp02_route",
    "bp02_route_node",
    "bp02_route_segment",
    "bp02_access_point",
    "bp02_bridge_connector",
})


def exclude_bp02_domain_objects(catalogue: dict[str, Any]) -> dict[str, Any]:
    """Remove only BP02-domain-owned objects from the global schema fingerprint."""
    tables = BP02_DOMAIN_TABLES
    index_names = {
        row[2] for row in catalogue["indexes"]
        if row[0] == "sw_geo" and row[1] in tables
    }
    catalogue["relations"] = [
        row for row in catalogue["relations"]
        if not (row[0] == "sw_geo" and (row[1] in tables or row[1] in index_names))
    ]
    catalogue["columns"] = [
        row for row in catalogue["columns"]
        if not (row[0] == "sw_geo" and (row[1] in tables or row[1] in index_names))
    ]
    catalogue["constraints"] = [
        row for row in catalogue["constraints"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["indexes"] = [
        row for row in catalogue["indexes"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["sequences"] = [
        row for row in catalogue["sequences"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    excluded_types = tables | frozenset("_" + name for name in tables)
    catalogue["types"] = [
        row for row in catalogue["types"]
        if not (row[0] == "sw_geo" and row[1] in excluded_types)
    ]
    catalogue["enum_labels"] = [
        row for row in catalogue["enum_labels"]
        if not (row[0] == "sw_geo" and row[1] in excluded_types)
    ]
    catalogue["triggers"] = [
        row for row in catalogue["triggers"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["policies"] = [
        row for row in catalogue["policies"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["rules"] = [
        row for row in catalogue["rules"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["partitions"] = [
        row for row in catalogue["partitions"]
        if not (
            (row[0] == "sw_geo" and row[1] in tables)
            or (row[2] == "sw_geo" and row[3] in tables)
        )
    ]
    catalogue["partitioned_tables"] = [
        row for row in catalogue["partitioned_tables"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["publication_tables"] = [
        row for row in catalogue["publication_tables"]
        if not any(
            str(row[1]).strip('"') in {f"sw_geo.{name}", f'"sw_geo"."{name}"'}
            for name in tables
        )
    ]
    return catalogue


def fingerprint(
    conn,
    manifest: dict[str, Any],
    *,
    normalize_pre_0011_record_batch_grant: bool = False,
    normalize_pre_0012_domain_overlay: bool = False,
) -> tuple[str, dict[str, Any]]:
    catalogue = exclude_bp02_domain_objects(collect_catalogue(
        conn, manifest, allow_pre_0012_domain_overlay=normalize_pre_0012_domain_overlay
    ))
    if normalize_pre_0012_domain_overlay:
        catalogue = _exclude_bp01_bp03_owner_ledgers(catalogue)
        catalogue = _exclude_bp35_owner_ledger(conn, catalogue)
        catalogue = _exclude_bp37_domain_objects(catalogue)
    legacy_grant_normalized = False
    if normalize_pre_0011_record_batch_grant:
        # A prior guarded BP03 repair granted this one function directly in
        # production before it was represented by a migration. Normalize only
        # that exact grant while verifying migration 0010; migration 0011
        # records it in source control and the normal fingerprint resumes.
        for row in catalogue["routines"]:
            if row[0] == "sw_names" and row[1] == "record_generation_batch":
                acl = row[12] or ""
                if isinstance(acl, str) and acl.startswith("{") and acl.endswith("}"):
                    entries = acl[1:-1].split(",")
                    if "neondb_owner=X/sw_names_owner" in entries:
                        entries.remove("neondb_owner=X/sw_names_owner")
                        row[12] = "{" + ",".join(entries) + "}"
                        legacy_grant_normalized = True
                break
    payload = {
        "manifest_version": manifest["manifest_version"],
        "manifest": manifest,
        "catalogue": catalogue,
    }
    digest = sha256_json(payload)
    components = {
        "schema_count": len(catalogue["schemas"]),
        "relation_count": len(catalogue["relations"]),
        "column_count": len(catalogue["columns"]),
        "routine_count": len(catalogue["routines"]),
        "role_count": len(catalogue["role_attributes"]),
        "extension_count": len(catalogue["extensions"]),
        "catalogue_groups": len(catalogue),
        "catalogue_group_counts": {
            name: len(value) if isinstance(value, (list, tuple, dict, set)) else 1
            for name, value in sorted(catalogue.items())
        },
        "catalogue_group_sha256": {
            name: sha256_json(value)
            for name, value in sorted(catalogue.items())
        },
    }
    if normalize_pre_0011_record_batch_grant:
        components["legacy_pre_0011_record_generation_batch_grant_normalized"] = legacy_grant_normalized
    return digest, components


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    args = parser.parse_args()
    if not args.database_url:
        parser.error("DATABASE_URL is required")
    try:
        manifest = load_manifest(args.manifest)
        with psycopg.connect(args.database_url, autocommit=True) as conn:
            with conn.cursor() as cur:
                cur.execute("SET default_transaction_read_only=on")
            digest, components = fingerprint(conn, manifest)
        print(json.dumps({"sha256": digest, "components": components}, indent=2, sort_keys=True))
        return 0
    except Exception as exc:
        print(f"FINGERPRINT FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
::text)"),
        ("bp35_schema_migration_version_not_null", "n", "NOT NULL version"),
        ("bp35_schema_migration_migration_name_not_null", "n", "NOT NULL migration_name"),
        ("bp35_schema_migration_checksum_sha256_not_null", "n", "NOT NULL checksum_sha256"),
        ("bp35_schema_migration_applied_at_not_null", "n", "NOT NULL applied_at"),
    }
    actual_constraints = {(row[2], row[3], row[16]) for row in constraints}
    if len(constraints) != 8 or actual_constraints != expected_constraints:
        raise FingerprintError(f"BP35 owner-ledger constraint contract mismatch: {actual_constraints!r}")
    if any(not row[4] or row[5] or row[6] or not row[7] or not row[8]
           or row[9] != 0 or row[11] or row[12] != " " or row[13] != " " or row[14] != " "
           for row in constraints):
        raise FingerprintError("BP35 owner-ledger constraint enforcement attributes differ")

    indexes = [row for row in catalogue["indexes"] if tuple(row[:2]) == table]
    expected_indexes = {
        ("bp35_schema_migration_pkey",
         "CREATE UNIQUE INDEX bp35_schema_migration_pkey ON sw_core.bp35_schema_migration USING btree (version)"),
        ("bp35_schema_migration_migration_name_key",
         "CREATE UNIQUE INDEX bp35_schema_migration_migration_name_key ON sw_core.bp35_schema_migration USING btree (migration_name)"),
    }
    actual_indexes = {(row[2], row[20]) for row in indexes}
    if len(indexes) != 2 or actual_indexes != expected_indexes:
        raise FingerprintError(f"BP35 owner-ledger index contract mismatch: {actual_indexes!r}")
    if any(not row[4] or row[5] and row[2] != "bp35_schema_migration_pkey"
           or not row[6] or not row[7] or row[8] or row[9] or not row[10]
           for row in indexes):
        raise FingerprintError("BP35 owner-ledger index enforcement attributes differ")

    for group in ("triggers", "policies", "rules", "partitioned_tables"):
        if any(tuple(row[:2]) == table for row in catalogue[group]):
            raise FingerprintError(f"Unexpected BP35 owner-ledger {group} detected")
    if any(row[0] == "sw_core" and row[9] == "sw_core.bp35_schema_migration"
           for row in catalogue["sequences"]):
        raise FingerprintError("Unexpected BP35 owner-ledger sequence detected")

    catalogue["relations"] = [row for row in catalogue["relations"] if tuple(row[:2]) != table]
    catalogue["columns"] = [row for row in catalogue["columns"] if tuple(row[:2]) != table]
    for group in ("constraints", "indexes", "triggers", "policies", "rules", "partitioned_tables"):
        catalogue[group] = [row for row in catalogue[group] if tuple(row[:2]) != table]
    catalogue["types"] = [
        row for row in catalogue["types"]
        if not (row[0] == "sw_core" and row[1] in {"bp35_schema_migration", "_bp35_schema_migration"})
    ]
    catalogue["enum_labels"] = [
        row for row in catalogue["enum_labels"]
        if not (row[0] == "sw_core" and row[1] in {"bp35_schema_migration", "_bp35_schema_migration"})
    ]
    catalogue["publication_tables"] = [
        row for row in catalogue["publication_tables"]
        if str(row[1]).strip('"') not in {"sw_core.bp35_schema_migration", '"sw_core"."bp35_schema_migration"'}
    ]
    return catalogue


def _exclude_bp37_domain_objects(catalogue: dict[str, Any]) -> dict[str, Any]:
    tables = BP37_DOMAIN_TABLES
    sequence_names = {
        row[1] for row in catalogue["sequences"]
        if row[0] == "sw_runtime" and row[9] == "sw_runtime.temporal_configuration_activation"
    }
    index_names = {
        row[2] for row in catalogue["indexes"]
        if row[0] == "sw_runtime" and row[1] in tables
    }
    excluded_relations = tables | sequence_names | index_names
    catalogue["relations"] = [
        row for row in catalogue["relations"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_relations)
    ]
    catalogue["columns"] = [
        row for row in catalogue["columns"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_relations)
    ]
    for group in ("constraints", "indexes", "triggers", "policies", "rules", "partitioned_tables"):
        catalogue[group] = [
            row for row in catalogue[group]
            if not (row[0] == "sw_runtime" and row[1] in tables)
        ]
    catalogue["sequences"] = [
        row for row in catalogue["sequences"]
        if not (row[0] == "sw_runtime" and (row[1] in tables or row[1] in sequence_names
             or row[9] == "sw_runtime.temporal_configuration_activation"))
    ]
    excluded_types = tables | frozenset("_" + name for name in tables)
    catalogue["types"] = [
        row for row in catalogue["types"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_types)
    ]
    catalogue["enum_labels"] = [
        row for row in catalogue["enum_labels"]
        if not (row[0] == "sw_runtime" and row[1] in excluded_types)
    ]
    catalogue["partitions"] = [
        row for row in catalogue["partitions"]
        if not ((row[0] == "sw_runtime" and row[1] in tables)
                or (row[2] == "sw_runtime" and row[3] in tables))
    ]
    catalogue["publication_tables"] = [
        row for row in catalogue["publication_tables"]
        if not any(str(row[1]).strip('"') in {f"sw_runtime.{name}", f'"sw_runtime"."{name}"'} for name in tables)
    ]

    kept_routines = []
    found = {key: 0 for key in BP37_DOMAIN_ROUTINES}
    for row in catalogue["routines"]:
        key = (row[1], row[2]) if row[0] == "sw_runtime" else None
        if key in BP37_DOMAIN_ROUTINES:
            if row[11] != "sw_runtime_owner" or row[12] != BP37_DOMAIN_ROUTINES[key]:
                raise FingerprintError(f"BP37 domain routine owner/ACL drift: {key!r}")
            found[key] += 1
            continue
        kept_routines.append(row)
    if any(count != 1 for count in found.values()):
        raise FingerprintError(f"BP37 temporal routine inventory mismatch: {found!r}")
    catalogue["routines"] = kept_routines
    return catalogue


def _strip_acl_privilege(value: str, grantee: str, grantor: str, privilege: str, context: str) -> str:
    entries = _acl_entries(value, context)
    prefix = grantee + "="
    suffix = "/" + grantor
    matches = [i for i, entry in enumerate(entries) if entry.startswith(prefix) and entry.endswith(suffix)]
    if len(matches) != 1:
        raise FingerprintError(f"Expected exactly one ACL item for {grantee} on {context}")
    index = matches[0]
    token = entries[index]
    privileges = token[len(prefix):-len(suffix)]
    if privileges.count(privilege) != 1:
        raise FingerprintError(f"Expected exactly one {privilege} privilege for {grantee} on {context}")
    remaining = privileges.replace(privilege, "", 1)
    entries[index] = f"{grantee}={remaining}{suffix}"
    return "{" + ",".join(entries) + "}"


def _normalise_pre_0012_acl_overlay(
    catalogue: dict[str, Any], baseline_roles: set[str], *, only_groups: set[str] | None = None
) -> None:
    selected = only_groups or {"database", "schemas", "relations", "columns", "types", "routines", "default_privileges", "languages"}
    if "database" in selected:
        for row in catalogue["database"]:
            removals = PRE_0012_ACL_REMOVALS["database"].get(row[0])
            if removals:
                row[7] = _strip_acl_entries(row[7], removals, f"database {row[0]}")
    if "schemas" in selected:
        for row in catalogue["schemas"]:
            removals = PRE_0012_ACL_REMOVALS["schemas"].get(row[0])
            if removals:
                row[2] = _strip_acl_entries(row[2], removals, f"schema {row[0]}")
    if "relations" in selected:
        for row in catalogue["relations"]:
            removals = PRE_0012_ACL_REMOVALS["relations"].get((row[0], row[1]))
            if removals:
                row[5] = _strip_acl_entries(row[5], removals, f"relation {row[0]}.{row[1]}")
            if (row[0], row[1]) == ("sw_core", "event_type"):
                row[5] = _strip_acl_privilege(row[5], "sw_police_owner", "sw_core_owner", "a", "relation sw_core.event_type")
            if (row[0], row[1]) == ("sw_core", "simulation_event"):
                row[5] = _strip_acl_privilege(row[5], "sw_police_owner", "sw_core_owner", "r", "relation sw_core.simulation_event")
                row[5] = _strip_acl_privilege(row[5], "sw_police_owner", "sw_core_owner", "x", "relation sw_core.simulation_event")
                row[5] = _strip_acl_privilege(row[5], "sw_runtime_owner", "sw_core_owner", "a", "relation sw_core.simulation_event")
    if "columns" in selected:
        for row in catalogue["columns"]:
            removals = PRE_0012_ACL_REMOVALS["columns"].get((row[0], row[1], row[3]))
            if removals:
                row[11] = _strip_acl_entries(row[11], removals, f"column {row[0]}.{row[1]}.{row[3]}")

    if only_groups is not None:
        return
    # Any unlisted grant to a domain role on a v11-owned object remains visible
    # and therefore fails this gate instead of being silently normalised.
    acl_fields = {
        "database": (7,), "schemas": (2,), "relations": (5,), "columns": (11,),
        "types": (11,), "routines": (12,), "default_privileges": (3,), "languages": (6,),
    }
    extra_domain_roles = PRE_0012_DOMAIN_ROLES - baseline_roles
    for group, indexes in acl_fields.items():
        for row in catalogue.get(group, []):
            if group == "routines" and row[0] == "sw_runtime" and (row[1], row[2]) in BP37_DOMAIN_ROUTINES:
                # BP37 routines are separately checked against their exact owner/ACL contract
                # and removed from the global projection below.
                continue
            for index in indexes:
                acl = row[index] if index < len(row) else ""
                if isinstance(acl, str) and any(role in acl for role in extra_domain_roles):
                    raise FingerprintError(f"Unreviewed pre-0012 domain-role ACL remains in {group}: {row[:3]!r}")


def _validate_pre_0012_domain_overlay(conn, manifest, actual_schemas, actual_roles, memberships, extensions):
    baseline_schemas = set(manifest["schemas"])
    baseline_roles = set(manifest["roles"])
    if set(actual_schemas) != baseline_schemas | set(PRE_0012_DOMAIN_SCHEMAS):
        raise FingerprintError("Pre-0012 schema overlay differs from the reviewed four-schema allowlist")
    extra_schema_rows = _rows(conn, """
        SELECT n.nspname,pg_get_userbyid(n.nspowner),COALESCE(n.nspacl::text,'{}')
        FROM pg_namespace n WHERE n.nspname=ANY(%s) ORDER BY n.nspname
    """, (list(PRE_0012_DOMAIN_SCHEMAS),))
    for name, owner, acl in extra_schema_rows:
        expected_owner, expected_acl = PRE_0012_DOMAIN_SCHEMAS[name]
        entries = _acl_entries(acl, f"extra schema {name}")
        for removal in sorted(PRE_0012_DOMAIN_SCHEMA_ACL_REMOVALS.get(name, set())):
            if entries.count(removal) != 1:
                raise FingerprintError(f"Expected exactly one reviewed domain-schema ACL entry {removal!r} on {name}")
            entries.remove(removal)
        if owner != expected_owner or set(entries) != expected_acl:
            raise FingerprintError(f"Pre-0012 schema owner/ACL drift for {name}")

    extra_roles = [row for row in actual_roles if row[0] not in baseline_roles]
    expected_extra_roles = PRE_0012_DOMAIN_ROLES - baseline_roles
    if {row[0] for row in extra_roles} != expected_extra_roles:
        raise FingerprintError("Pre-0012 role overlay differs from the reviewed domain-role allowlist")
    for row in extra_roles:
        if tuple(row[1:]) != (False, False, False, False, False, False, False):
            raise FingerprintError(f"Pre-0012 domain role has unexpected attributes: {row[0]}")

    extra_memberships = [m for m in memberships if m["granted_role"] not in baseline_roles or m["member"] not in baseline_roles]
    if extra_memberships != PRE_0012_EXTRA_MEMBERSHIPS:
        raise FingerprintError(f"Pre-0012 role-membership overlay mismatch: {extra_memberships!r}")

    extension_names = [row[0] for row in extensions]
    if set(extension_names) != set(manifest["extensions"]) | {"pgcrypto"}:
        raise FingerprintError("Pre-0012 extension overlay differs from the reviewed pgcrypto addition")
    pgcrypto = next((row for row in extensions if row[0] == "pgcrypto"), None)
    database_owner = _rows(conn, "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname=current_database()")[0][0]
    if pgcrypto is None or (pgcrypto[1], pgcrypto[2], pgcrypto[3]) != ("1.4", "public", database_owner):
        raise FingerprintError("Pre-0012 pgcrypto extension version, schema or owner is unexpected")
    website_role = _rows(conn, """
        SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolinherit,
               rolreplication,rolbypassrls,rolconnlimit,rolvaliduntil
        FROM pg_roles WHERE rolname='saltwater_website_reader'
    """)
    if website_role != [[True, False, False, False, False, False, False, -1, None]]:
        raise FingerprintError("The external Saltwater website reader role is absent or has unexpected attributes")
    website_memberships = _rows(conn, """
        SELECT granted.rolname,member.rolname,am.admin_option,am.inherit_option,am.set_option
        FROM pg_auth_members am
        JOIN pg_roles granted ON granted.oid=am.roleid
        JOIN pg_roles member ON member.oid=am.member
        WHERE granted.rolname='saltwater_website_reader' OR member.rolname='saltwater_website_reader'
        ORDER BY 1,2,3,4,5
    """)
    if website_memberships != [["saltwater_website_reader", "neondb_owner", True, False, False]]:
        raise FingerprintError(f"External website reader role membership drift: {website_memberships!r}")

    pgcrypto_routines = _rows(conn, """
        SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
        FROM pg_depend d
        JOIN pg_extension e ON d.refclassid='pg_extension'::regclass AND d.refobjid=e.oid
        JOIN pg_proc p ON d.classid='pg_proc'::regclass AND d.objid=p.oid
        JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE e.extname='pgcrypto' AND d.deptype='e'
        ORDER BY 1,2,3
    """)
    if len(pgcrypto_routines) != 37:
        raise FingerprintError(f"Unexpected pgcrypto extension member count: {len(pgcrypto_routines)}")
    return {(row[0], row[1], row[2]) for row in pgcrypto_routines}




BP01_BASELINE_ASSERT_ENTITY_EXISTS_DEFINITION = """CREATE OR REPLACE FUNCTION sw_names.assert_entity_exists(p_entity_type text, p_entity_id bigint, p_entity_ref text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_names'
AS $function$
DECLARE v_connected boolean;
BEGIN
 SELECT connected INTO v_connected FROM sw_names.entity_type_contract
 WHERE entity_type=p_entity_type FOR SHARE;
 IF NOT FOUND OR NOT v_connected THEN
  RAISE EXCEPTION 'SW-UNS owner % is not connected to its approved domain table',p_entity_type USING ERRCODE='55000';
 END IF;
 CASE p_entity_type
  WHEN 'GEOGRAPHY' THEN PERFORM 1 FROM sw_geo.entity WHERE spatial_id=p_entity_id FOR UPDATE;
  WHEN 'PERSON' THEN PERFORM 1 FROM sw_people.person WHERE person_id=p_entity_id;
  WHEN 'BUSINESS' THEN PERFORM 1 FROM sw_property.business WHERE business_id=p_entity_ref FOR UPDATE;
  WHEN 'PROPERTY' THEN PERFORM 1 FROM sw_property.property WHERE property_id=p_entity_ref FOR UPDATE;
  WHEN 'BUILDING' THEN PERFORM 1 FROM sw_property.building WHERE building_id=p_entity_ref FOR UPDATE;
  WHEN 'PREMISES' THEN PERFORM 1 FROM sw_property.premises WHERE premises_id=p_entity_ref FOR UPDATE;
  WHEN 'ORGANISATION' THEN PERFORM 1 FROM sw_property.organisation WHERE organisation_id=p_entity_ref FOR UPDATE;
  ELSE RAISE EXCEPTION 'unsupported SW-UNS entity type %',p_entity_type USING ERRCODE='22023';
 END CASE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'SW-UNS owner entity does not exist: type %, numeric ID %, text ID %',p_entity_type,p_entity_id,p_entity_ref
   USING ERRCODE='23503';
 END IF;
END
$function$
"""


def _normalise_sw_uns_domain_adapters(catalogue: dict[str, Any]) -> None:
    geography = ("sw_geo", "assert_sw_uns_geography_exists", "p_spatial_id bigint")
    person = ("sw_people", "assert_sw_uns_person_exists", "p_person_id bigint")
    bp01 = ("sw_names", "assert_entity_exists", "p_entity_type text, p_entity_id bigint, p_entity_ref text")
    found = {geography: 0, person: 0, bp01: 0}
    kept = []
    for row in catalogue["routines"]:
        key = (row[0], row[1], row[2])
        if key == geography:
            if row[11] != "sw_geo_owner" or row[12] != "{sw_geo_owner=X/sw_geo_owner,sw_names_owner=X/sw_geo_owner}":
                raise FingerprintError("BP02 geography verifier owner/ACL differs from its reviewed adapter contract")
            found[geography] += 1
            continue
        if key == person:
            if row[11] != "sw_people_owner" or row[12] != "{sw_people_owner=X/sw_people_owner,sw_names_owner=X/sw_people_owner}":
                raise FingerprintError("BP03 person verifier owner/ACL differs from its reviewed adapter contract")
            found[person] += 1
            continue
        if key == bp01:
            if row[11] != "sw_names_owner" or row[12] != "{sw_names_owner=X/sw_names_owner}":
                raise FingerprintError("BP01 SW-UNS adapter owner/ACL differs from its global baseline contract")
            row[13] = BP01_BASELINE_ASSERT_ENTITY_EXISTS_DEFINITION
            found[bp01] += 1
        kept.append(row)
    if found != {geography: 1, person: 1, bp01: 1}:
        raise FingerprintError(f"Expected exactly one BP01/BP02/BP03 SW-UNS adapter set, found {found!r}")
    catalogue["routines"] = kept


def load_manifest(path: Path = DEFAULT_MANIFEST) -> dict[str, Any]:
    try:
        manifest = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise FingerprintError(f"Cannot load schema manifest: {exc}") from exc
    if not isinstance(manifest, dict):
        raise FingerprintError("Schema manifest must be an object")
    if manifest.get("manifest_version") != 1:
        raise FingerprintError("Unsupported schema manifest version")
    required = {"manifest_version", "migration_version", "schemas", "roles", "role_memberships", "extensions", "pg_catalog_collations"}
    if not required.issubset(manifest):
        raise FingerprintError("Schema manifest is missing required fields")
    if manifest["schemas"] != sorted(set(manifest["schemas"])):
        raise FingerprintError("Manifest schemas must be unique and sorted")
    if not isinstance(manifest["roles"], dict):
        raise FingerprintError("Manifest roles must be an object")
    memberships = manifest.get("role_memberships")
    if not isinstance(memberships, list):
        raise FingerprintError("Manifest role_memberships must be a list")
    for membership in memberships:
        if not isinstance(membership, dict) or not {
            "granted_role", "member", "admin_option", "inherit_option", "set_option"
        }.issubset(membership):
            raise FingerprintError("Manifest role membership entry is malformed")
        if membership["granted_role"] not in manifest["roles"] or membership["member"] not in manifest["roles"]:
            raise FingerprintError("Manifest role membership references an undeclared role")
        if not all(isinstance(membership[key], bool) for key in ("admin_option", "inherit_option", "set_option")):
            raise FingerprintError("Manifest role membership options must be booleans")
    if not isinstance(manifest["extensions"], list) or manifest["extensions"] != sorted(set(manifest["extensions"])):
        raise FingerprintError("Manifest extensions must be unique and sorted")
    catalog_collations = manifest["pg_catalog_collations"]
    if (
        not isinstance(catalog_collations, list)
        or catalog_collations != sorted(set(catalog_collations))
        or not all(isinstance(value, str) and value for value in catalog_collations)
    ):
        raise FingerprintError("Manifest pg_catalog_collations must be unique, sorted and non-empty")
    return manifest


def canonical_json(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), default=str)


def sha256_json(value: Any) -> str:
    return hashlib.sha256(canonical_json(value).encode("utf-8")).hexdigest()


def _rows(conn, sql: str, params: tuple = ()) -> list[list[Any]]:
    with conn.cursor() as cur:
        cur.execute(sql, params)
        return [list(row) for row in cur.fetchall()]


def collect_catalogue(
    conn, manifest: dict[str, Any], *, allow_pre_0012_domain_overlay: bool = False,
    normalize_pre_0012_acl_overlay: bool = True,
) -> dict[str, Any]:
    schemas = manifest["schemas"]
    roles = sorted(manifest["roles"])

    actual_schemas = [
        row[0] for row in _rows(conn, """
            SELECT nspname
            FROM pg_namespace
            WHERE left(nspname,3) <> 'pg_'
              AND nspname <> 'information_schema'
            ORDER BY nspname
        """)
    ]
    if not allow_pre_0012_domain_overlay and actual_schemas != schemas:
        raise FingerprintError(
            f"Schema manifest mismatch: expected {schemas!r}, found {actual_schemas!r}"
        )
    if allow_pre_0012_domain_overlay and set(actual_schemas) != set(schemas) | set(PRE_0012_DOMAIN_SCHEMAS):
        raise FingerprintError("Pre-0012 schema overlay differs from the reviewed allowlist")

    actual_roles = _rows(conn, """
        SELECT rolname,rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,
               rolinherit,rolreplication,rolbypassrls
        FROM pg_roles
        WHERE left(rolname,3)='sw_'
        ORDER BY rolname
    """)
    all_actual_roles = actual_roles
    if not allow_pre_0012_domain_overlay and [row[0] for row in actual_roles] != roles:
        raise FingerprintError(
            f"Role manifest mismatch: expected {roles!r}, "
            f"found {[row[0] for row in actual_roles]!r}"
        )
    if allow_pre_0012_domain_overlay and {row[0] for row in actual_roles} != set(roles) | PRE_0012_DOMAIN_ROLES:
        raise FingerprintError("Pre-0012 role overlay differs from the reviewed allowlist")
    actual_roles = [row for row in all_actual_roles if row[0] in roles]
    role_rows = []
    for row in actual_roles:
        current = {
            "name": row[0], "login": row[1], "superuser": row[2],
            "createdb": row[3], "createrole": row[4], "inherit": row[5],
            "replication": row[6], "bypassrls": row[7],
        }
        expected = manifest["roles"][row[0]]
        for key, value in expected.items():
            if current.get(key) != value:
                raise FingerprintError(
                    f"Role attribute mismatch for {row[0]}.{key}: "
                    f"expected {value!r}, found {current.get(key)!r}"
                )
        role_rows.append(current)

    role_memberships = _rows(conn, """
        SELECT granted.rolname,member.rolname,
               am.admin_option,am.inherit_option,am.set_option
        FROM pg_auth_members am
        JOIN pg_roles granted ON granted.oid=am.roleid
        JOIN pg_roles member ON member.oid=am.member
        WHERE left(granted.rolname,3)='sw_'
          AND left(member.rolname,3)='sw_'
        ORDER BY granted.rolname,member.rolname,
                 am.admin_option,am.inherit_option,am.set_option
    """)
    actual_memberships = [
        {
            "granted_role": row[0], "member": row[1],
            "admin_option": row[2], "inherit_option": row[3],
            "set_option": row[4],
        }
        for row in role_memberships
    ]
    expected_memberships = sorted(
        manifest["role_memberships"],
        key=lambda x: (x["granted_role"], x["member"]),
    )
    if allow_pre_0012_domain_overlay:
        extra_memberships = [m for m in actual_memberships if m["granted_role"] not in roles or m["member"] not in roles]
        if extra_memberships != PRE_0012_EXTRA_MEMBERSHIPS:
            raise FingerprintError(f"Pre-0012 role-membership overlay mismatch: {extra_memberships!r}")
        actual_memberships = [m for m in actual_memberships if m["granted_role"] in roles and m["member"] in roles]
    if actual_memberships != expected_memberships:
        raise FingerprintError(
            f"Role membership mismatch: expected {expected_memberships!r}, "
            f"found {actual_memberships!r}"
        )

    extensions = _rows(conn, """
        SELECT e.extname,e.extversion,n.nspname,pg_get_userbyid(e.extowner),
               COALESCE(e.extconfig::text,''),COALESCE(e.extcondition::text,'')
        FROM pg_extension e
        JOIN pg_namespace n ON n.oid=e.extnamespace
        ORDER BY e.extname
    """)
    actual_extensions = [row[0] for row in extensions]
    if allow_pre_0012_domain_overlay:
        if set(actual_extensions) != set(manifest["extensions"]) | {"pgcrypto"}:
            raise FingerprintError("Pre-0012 extension overlay differs from the reviewed allowlist")
    elif actual_extensions != manifest["extensions"]:
        raise FingerprintError(
            f"Extension manifest mismatch: expected {manifest['extensions']!r}, "
            f"found {actual_extensions!r}"
        )

    pgcrypto_routine_keys = set()
    if allow_pre_0012_domain_overlay:
        pgcrypto_routine_keys = _validate_pre_0012_domain_overlay(
            conn, manifest, actual_schemas, all_actual_roles, actual_memberships + PRE_0012_EXTRA_MEMBERSHIPS, extensions
        )
        extensions = [row for row in extensions if row[0] in manifest["extensions"]]

    extension_membership = _rows(conn, """
        SELECT e.extname,pg_describe_object(d.classid,d.objid,d.objsubid),d.deptype
        FROM pg_depend d
        JOIN pg_extension e
          ON d.refclassid='pg_extension'::regclass AND d.refobjid=e.oid
        WHERE d.deptype='e'
        ORDER BY e.extname,2
    """)

    if allow_pre_0012_domain_overlay:
        extension_membership = [row for row in extension_membership if row[0] in manifest["extensions"]]

    catalogue = {
        "extension_membership": extension_membership,
        "database": _rows(conn, """
            SELECT d.datname,pg_get_userbyid(d.datdba),d.encoding,
                   d.datlocale,d.datlocprovider,d.daticurules,
                   d.datcollversion,COALESCE(d.datacl::text,''),
                   current_setting('server_version_num')
            FROM pg_database d WHERE d.datname=current_database()
        """),
        "schemas": _rows(conn, """
            SELECT n.nspname,pg_get_userbyid(n.nspowner),COALESCE(n.nspacl::text,'')
            FROM pg_namespace n WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname
        """, (schemas,)),
        "relations": _rows(conn, """
            SELECT n.nspname,c.relname,c.relkind,c.relpersistence,
                   pg_get_userbyid(c.relowner),COALESCE(c.relacl::text,''),
                   COALESCE(c.reloptions::text,''),c.relrowsecurity,
                   c.relforcerowsecurity,c.relispartition,c.relispopulated,c.relreplident,
                   COALESCE(pg_get_expr(c.relpartbound,c.oid),''),
                   COALESCE((SELECT spcname FROM pg_tablespace WHERE oid=c.reltablespace),''),
                   COALESCE(pg_get_partkeydef(c.oid),''),
                   COALESCE(pg_get_viewdef(c.oid,true),'')
            FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s) AND c.relkind IN ('r','p','v','m','S','f')
            ORDER BY n.nspname,c.relname
        """, (schemas,)),
        "columns": _rows(conn, """
            SELECT n.nspname,c.relname,a.attnum,a.attname,
                   pg_catalog.format_type(a.atttypid,a.atttypmod),
                   a.attnotnull,COALESCE(pg_get_expr(d.adbin,d.adrelid),''),
                   a.attidentity,a.attgenerated,a.attstorage,a.attcompression,
                   COALESCE(a.attacl::text,''),COALESCE(coll.collname,'')
            FROM pg_attribute a
            JOIN pg_class c ON c.oid=a.attrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            LEFT JOIN pg_attrdef d ON d.adrelid=c.oid AND d.adnum=a.attnum
            LEFT JOIN pg_collation coll ON coll.oid=a.attcollation
            WHERE n.nspname=ANY(%s) AND a.attnum>0 AND NOT a.attisdropped
            ORDER BY n.nspname,c.relname,a.attnum
        """, (schemas,)),
        "constraints": _rows(conn, """
            SELECT n.nspname,c.relname,con.conname,con.contype,
                   con.convalidated,con.condeferrable,con.condeferred,con.conenforced,
                   con.conislocal,con.coninhcount,con.connoinherit,con.conperiod,
                   con.confupdtype,con.confdeltype,con.confmatchtype,
                   CASE WHEN con.conindid=0 THEN '' ELSE con.conindid::regclass::text END,
                   pg_get_constraintdef(con.oid,true)
            FROM pg_constraint con
            JOIN pg_class c ON c.oid=con.conrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.relname,con.conname
        """, (schemas,)),
        "indexes": _rows(conn, """
            SELECT n.nspname,t.relname,i.relname,am.amname,
                   x.indisunique,x.indisprimary,x.indisvalid,x.indisready,
                   x.indnullsnotdistinct,x.indisexclusion,x.indimmediate,x.indisclustered,
                   x.indisreplident,x.indkey::text,x.indcollation::text,x.indclass::text,
                   x.indoption::text,COALESCE(x.indexprs::text,''),COALESCE(x.indpred::text,''),
                   COALESCE(i.reloptions::text,''),pg_get_indexdef(i.oid)
            FROM pg_index x
            JOIN pg_class t ON t.oid=x.indrelid
            JOIN pg_class i ON i.oid=x.indexrelid
            JOIN pg_namespace n ON n.oid=t.relnamespace
            JOIN pg_am am ON am.oid=i.relam
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,t.relname,i.relname
        """, (schemas,)),
        "sequences": _rows(conn, """
            SELECT n.nspname,c.relname,s.seqtypid::regtype::text,
                   s.seqstart,s.seqincrement,s.seqmax,s.seqmin,s.seqcache,s.seqcycle,
                   COALESCE(dep.refobjid::regclass::text,''),
                   COALESCE(dep.refobjsubid,0)
            FROM pg_sequence s
            JOIN pg_class c ON c.oid=s.seqrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            LEFT JOIN pg_depend dep
              ON dep.classid='pg_class'::regclass AND dep.objid=c.oid
             AND dep.refclassid='pg_class'::regclass AND dep.deptype IN ('a','i')
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.relname
        """, (schemas,)),
        "types": _rows(conn, """
            SELECT n.nspname,t.typname,t.typtype,t.typcategory,t.typisdefined,
                   t.typlen,t.typbyval,t.typnotnull,COALESCE(t.typdefaultbin::text,''),COALESCE(t.typdefault,''),
                   pg_get_userbyid(t.typowner),
                   COALESCE(t.typacl::text,''),
                   COALESCE(t.typcollation::regcollation::text,''),
                   COALESCE(t.typbasetype::regtype::text,''),
                   COALESCE(t.typelem::regtype::text,''),
                   COALESCE(t.typrelid::regclass::text,'')
            FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,t.typname
        """, (schemas,)),
        "enum_labels": _rows(conn, """
            SELECT n.nspname,t.typname,e.enumsortorder,e.enumlabel
            FROM pg_enum e
            JOIN pg_type t ON t.oid=e.enumtypid
            JOIN pg_namespace n ON n.oid=t.typnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,t.typname,e.enumsortorder
        """, (schemas,)),
        "routines": _rows(conn, """
            SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),
                   p.prokind,p.prorettype::regtype::text,l.lanname,
                   p.provolatile,p.proisstrict,p.prosecdef,p.proleakproof,
                   p.proconfig,pg_get_userbyid(p.proowner),
                   COALESCE(p.proacl::text,''),
                   pg_get_functiondef(p.oid)
            FROM pg_proc p
            JOIN pg_namespace n ON n.oid=p.pronamespace
            JOIN pg_language l ON l.oid=p.prolang
            WHERE n.nspname=ANY(%s) AND p.prokind IN ('f','p')
            ORDER BY n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
        """, (schemas,)),
        "aggregates": _rows(conn, """
            SELECT n.nspname,p.proname,pg_get_function_identity_arguments(p.oid),
                   a.aggkind,a.aggnumdirectargs,a.aggtransfn::regproc::text,
                   a.aggfinalfn::regproc::text,a.aggcombinefn::regproc::text,
                   a.aggserialfn::regproc::text,a.aggdeserialfn::regproc::text,
                   a.aggmtransfn::regproc::text,a.aggminvtransfn::regproc::text,
                   a.aggmfinalfn::regproc::text,a.aggfinalextra,a.aggmfinalextra,
                   a.aggfinalmodify,a.aggmfinalmodify,a.aggsortop::regoperator::text,
                   a.aggtranstype::regtype::text,a.aggtransspace,
                   a.aggmtranstype::regtype::text,a.aggmtransspace,
                   COALESCE(a.agginitval,''),COALESCE(a.aggminitval,'')
            FROM pg_aggregate a
            JOIN pg_proc p ON p.oid=a.aggfnoid
            JOIN pg_namespace n ON n.oid=p.pronamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,p.proname,pg_get_function_identity_arguments(p.oid)
        """, (schemas,)),
        "casts": _rows(conn, """
            SELECT s.nspname,src.typname,t.nspname,dst.typname,
                   c.castcontext,c.castmethod,c.castfunc::regproc::text
            FROM pg_cast c
            JOIN pg_type src ON src.oid=c.castsource
            JOIN pg_namespace s ON s.oid=src.typnamespace
            JOIN pg_type dst ON dst.oid=c.casttarget
            JOIN pg_namespace t ON t.oid=dst.typnamespace
            WHERE s.nspname=ANY(%s) OR t.nspname=ANY(%s)
            ORDER BY s.nspname,src.typname,t.nspname,dst.typname
        """, (schemas, schemas)),
        "partitions": _rows(conn, """
            SELECT child_ns.nspname,child.relname,parent_ns.nspname,parent.relname,
                   inh.inhseqno,inh.inhdetachpending
            FROM pg_inherits inh
            JOIN pg_class child ON child.oid=inh.inhrelid
            JOIN pg_namespace child_ns ON child_ns.oid=child.relnamespace
            JOIN pg_class parent ON parent.oid=inh.inhparent
            JOIN pg_namespace parent_ns ON parent_ns.oid=parent.relnamespace
            WHERE child_ns.nspname=ANY(%s) OR parent_ns.nspname=ANY(%s)
            ORDER BY child_ns.nspname,child.relname,inh.inhseqno
        """, (schemas, schemas)),
        "partitioned_tables": _rows(conn, """
            SELECT n.nspname,c.relname,p.partstrat,p.partnatts,p.partdefid,
                   p.partattrs::text,p.partclass::text,p.partcollation::text,
                   COALESCE(p.partexprs::text,'')
            FROM pg_partitioned_table p
            JOIN pg_class c ON c.oid=p.partrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.relname
        """, (schemas,)),
        "text_search_config_map": _rows(conn, """
            SELECT n.nspname,c.cfgname,m.maptokentype,m.mapseqno,d.dictname
            FROM pg_ts_config_map m
            JOIN pg_ts_config c ON c.oid=m.mapcfg
            JOIN pg_namespace n ON n.oid=c.cfgnamespace
            JOIN pg_ts_dict d ON d.oid=m.mapdict
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.cfgname,m.maptokentype,m.mapseqno
        """, (schemas,)),
        "conversions": _rows(conn, """
            SELECT n.nspname,c.conname,pg_get_userbyid(c.conowner),
                   c.conforencoding,c.contoencoding,c.conproc::regproc::text,c.condefault
            FROM pg_conversion c
            JOIN pg_namespace n ON n.oid=c.connamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.conname
        """, (schemas,)),
        "triggers": _rows(conn, """
            SELECT n.nspname,c.relname,t.tgname,t.tgenabled,
                   pg_get_triggerdef(t.oid,true)
            FROM pg_trigger t
            JOIN pg_class c ON c.oid=t.tgrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s) AND NOT t.tgisinternal
            ORDER BY n.nspname,c.relname,t.tgname
        """, (schemas,)),
        "policies": _rows(conn, """
            SELECT schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check
            FROM pg_policies WHERE schemaname=ANY(%s)
            ORDER BY schemaname,tablename,policyname
        """, (schemas,)),
        "rules": _rows(conn, """
            SELECT n.nspname,c.relname,r.rulename,pg_get_ruledef(r.oid,true)
            FROM pg_rewrite r
            JOIN pg_class c ON c.oid=r.ev_class
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname=ANY(%s) AND r.rulename <> '_RETURN'
            ORDER BY n.nspname,c.relname,r.rulename
        """, (schemas,)),
        "collations": _rows(conn, """
            SELECT n.nspname,c.collname,c.collprovider,c.collisdeterministic,
                   c.collencoding,c.colllocale,c.collicurules,
                   c.collversion,pg_collation_actual_version(c.oid),
                   pg_get_userbyid(c.collowner)
            FROM pg_collation c
            JOIN pg_namespace n ON n.oid=c.collnamespace
            WHERE n.nspname=ANY(%s)
               OR (n.nspname='pg_catalog' AND c.collname=ANY(%s))
            ORDER BY n.nspname,c.collname
        """, (schemas,manifest["pg_catalog_collations"])),
        "operator_classes": _rows(conn, """
            SELECT n.nspname,o.opcname,am.amname,o.opcdefault,
                   o.opcintype::regtype::text,pg_get_userbyid(o.opcowner),
                   f.opfname
            FROM pg_opclass o
            JOIN pg_namespace n ON n.oid=o.opcnamespace
            JOIN pg_am am ON am.oid=o.opcmethod
            JOIN pg_opfamily f ON f.oid=o.opcfamily
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,o.opcname
        """, (schemas,)),
        "operator_families": _rows(conn, """
            SELECT n.nspname,f.opfname,am.amname,pg_get_userbyid(f.opfowner)
            FROM pg_opfamily f
            JOIN pg_namespace n ON n.oid=f.opfnamespace
            JOIN pg_am am ON am.oid=f.opfmethod
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,f.opfname
        """, (schemas,)),
        "operator_family_operators": _rows(conn, """
            SELECT n.nspname,f.opfname,am.amname,
                   amop.amoplefttype::regtype::text,amop.amoprighttype::regtype::text,
                   amop.amopstrategy,amop.amoppurpose,amop.amopopr::regoperator::text,
                   COALESCE(sort_family.opfname,'')
            FROM pg_amop amop
            JOIN pg_opfamily f ON f.oid=amop.amopfamily
            JOIN pg_namespace n ON n.oid=f.opfnamespace
            JOIN pg_am am ON am.oid=amop.amopmethod
            LEFT JOIN pg_opfamily sort_family ON sort_family.oid=amop.amopsortfamily
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,f.opfname,amop.amopstrategy,
                     amop.amoplefttype,amop.amoprighttype
        """, (schemas,)),
        "operator_family_procedures": _rows(conn, """
            SELECT n.nspname,f.opfname,am.amname,
                   amproc.amproclefttype::regtype::text,
                   amproc.amprocrighttype::regtype::text,
                   amproc.amprocnum,amproc.amproc::regproc::text
            FROM pg_amproc amproc
            JOIN pg_opfamily f ON f.oid=amproc.amprocfamily
            JOIN pg_namespace n ON n.oid=f.opfnamespace
            JOIN pg_am am ON am.oid=f.opfmethod
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,f.opfname,amproc.amprocnum,
                     amproc.amproclefttype,amproc.amprocrighttype
        """, (schemas,)),
        "operators": _rows(conn, """
            SELECT n.nspname,o.oprname,o.oprkind,
                   o.oprleft::regtype::text,o.oprright::regtype::text,
                   o.oprresult::regtype::text,o.oprcode::regproc::text,
                   o.oprcom::regoperator::text,o.oprnegate::regoperator::text,
                   o.oprrest::regproc::text,o.oprjoin::regproc::text,
                   o.oprcanmerge,o.oprcanhash,pg_get_userbyid(o.oprowner)
            FROM pg_operator o
            JOIN pg_namespace n ON n.oid=o.oprnamespace
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,o.oprname,o.oprleft,o.oprright
        """, (schemas,)),
        "text_search_configurations": _rows(conn, """
            SELECT n.nspname,c.cfgname,pg_get_userbyid(c.cfgowner),
                   p.prsname
            FROM pg_ts_config c
            JOIN pg_namespace n ON n.oid=c.cfgnamespace
            JOIN pg_ts_parser p ON p.oid=c.cfgparser
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,c.cfgname
        """, (schemas,)),
        "text_search_dictionaries": _rows(conn, """
            SELECT n.nspname,d.dictname,pg_get_userbyid(d.dictowner),
                   t.tmplname,d.dictinitoption
            FROM pg_ts_dict d
            JOIN pg_namespace n ON n.oid=d.dictnamespace
            JOIN pg_ts_template t ON t.oid=d.dicttemplate
            WHERE n.nspname=ANY(%s)
            ORDER BY n.nspname,d.dictname
        """, (schemas,)),
        "default_privileges": _rows(conn, """
            SELECT pg_get_userbyid(d.defaclrole),n.nspname,d.defaclobjtype,
                   COALESCE(d.defaclacl::text,'')
            FROM pg_default_acl d
            LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
            WHERE d.defaclnamespace=0 OR n.nspname=ANY(%s)
            ORDER BY 1,2,3
        """, (schemas,)),
        "database_role_settings": _rows(conn, """
            SELECT r.rolname,s.setconfig
            FROM pg_db_role_setting s
            LEFT JOIN pg_roles r ON r.oid=s.setrole
            WHERE s.setdatabase=(SELECT oid FROM pg_database WHERE datname=current_database())
              AND (s.setrole=0 OR r.rolname=ANY(%s))
            ORDER BY r.rolname NULLS FIRST
        """, (roles,)),
        "publications": _rows(conn, """
            SELECT pubname,pg_get_userbyid(pubowner),puballtables,pubinsert,pubupdate,
                   pubdelete,pubtruncate,pubviaroot,pubgencols
            FROM pg_publication ORDER BY pubname
        """),
        "publication_schemas": _rows(conn, """
            SELECT p.pubname,n.nspname
            FROM pg_publication_namespace pn
            JOIN pg_publication p ON p.oid=pn.pnpubid
            JOIN pg_namespace n ON n.oid=pn.pnnspid
            ORDER BY p.pubname,n.nspname
        """),
        "publication_tables": _rows(conn, """
            SELECT p.pubname,c.oid::regclass::text,pr.prqual::text,pr.prattrs::text
            FROM pg_publication_rel pr
            JOIN pg_publication p ON p.oid=pr.prpubid
            JOIN pg_class c ON c.oid=pr.prrelid
            ORDER BY p.pubname,c.oid::regclass::text
        """),
        "languages": _rows(conn, """
            SELECT lanname,lanispl,lanpltrusted,lanplcallfoid::regproc::text,
                   lanvalidator::regproc::text,pg_get_userbyid(lanowner),
                   COALESCE(lanacl::text,'')
            FROM pg_language ORDER BY lanname
        """),
        "event_triggers": _rows(conn, """
            SELECT evtname,evtevent,evtenabled,evttags,evtfoid::regproc::text,
                   pg_get_userbyid(evtowner)
            FROM pg_event_trigger ORDER BY evtname
        """),
    }
    catalogue["role_attributes"] = role_rows
    catalogue["role_memberships"] = actual_memberships
    catalogue["extensions"] = extensions
    if allow_pre_0012_domain_overlay:
        catalogue["routines"] = [
            row for row in catalogue["routines"]
            if (row[0], row[1], row[2]) not in pgcrypto_routine_keys
        ]
        if normalize_pre_0012_acl_overlay:
            _normalise_pre_0012_acl_overlay(catalogue, set(roles))
        _normalise_sw_uns_domain_adapters(catalogue)
    return catalogue


# BP02 operational geography has its own append-only domain migration ledger
# (sw_geo.bp02_schema_migration). These objects were added after global migration
# 0004 and must not be mistaken for drift in the global migration fingerprint.
# The 0004-owned sw_geo foundation tables bp02_parcel and bp02_address remain included.
BP02_DOMAIN_TABLES = frozenset({
    "bp02_schema_migration",
    "bp02_release",
    "bp02_district",
    "bp02_neighbourhood",
    "bp02_feature",
    "bp02_road",
    "bp02_node",
    "bp02_segment",
    "bp02_route",
    "bp02_route_node",
    "bp02_route_segment",
    "bp02_access_point",
    "bp02_bridge_connector",
})


def exclude_bp02_domain_objects(catalogue: dict[str, Any]) -> dict[str, Any]:
    """Remove only BP02-domain-owned objects from the global schema fingerprint."""
    tables = BP02_DOMAIN_TABLES
    index_names = {
        row[2] for row in catalogue["indexes"]
        if row[0] == "sw_geo" and row[1] in tables
    }
    catalogue["relations"] = [
        row for row in catalogue["relations"]
        if not (row[0] == "sw_geo" and (row[1] in tables or row[1] in index_names))
    ]
    catalogue["columns"] = [
        row for row in catalogue["columns"]
        if not (row[0] == "sw_geo" and (row[1] in tables or row[1] in index_names))
    ]
    catalogue["constraints"] = [
        row for row in catalogue["constraints"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["indexes"] = [
        row for row in catalogue["indexes"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["sequences"] = [
        row for row in catalogue["sequences"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    excluded_types = tables | frozenset("_" + name for name in tables)
    catalogue["types"] = [
        row for row in catalogue["types"]
        if not (row[0] == "sw_geo" and row[1] in excluded_types)
    ]
    catalogue["enum_labels"] = [
        row for row in catalogue["enum_labels"]
        if not (row[0] == "sw_geo" and row[1] in excluded_types)
    ]
    catalogue["triggers"] = [
        row for row in catalogue["triggers"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["policies"] = [
        row for row in catalogue["policies"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["rules"] = [
        row for row in catalogue["rules"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["partitions"] = [
        row for row in catalogue["partitions"]
        if not (
            (row[0] == "sw_geo" and row[1] in tables)
            or (row[2] == "sw_geo" and row[3] in tables)
        )
    ]
    catalogue["partitioned_tables"] = [
        row for row in catalogue["partitioned_tables"]
        if not (row[0] == "sw_geo" and row[1] in tables)
    ]
    catalogue["publication_tables"] = [
        row for row in catalogue["publication_tables"]
        if not any(
            str(row[1]).strip('"') in {f"sw_geo.{name}", f'"sw_geo"."{name}"'}
            for name in tables
        )
    ]
    return catalogue


def fingerprint(
    conn,
    manifest: dict[str, Any],
    *,
    normalize_pre_0011_record_batch_grant: bool = False,
    normalize_pre_0012_domain_overlay: bool = False,
) -> tuple[str, dict[str, Any]]:
    catalogue = exclude_bp02_domain_objects(collect_catalogue(
        conn, manifest, allow_pre_0012_domain_overlay=normalize_pre_0012_domain_overlay
    ))
    if normalize_pre_0012_domain_overlay:
        catalogue = _exclude_bp01_bp03_owner_ledgers(catalogue)
        catalogue = _exclude_bp37_domain_objects(catalogue)
    legacy_grant_normalized = False
    if normalize_pre_0011_record_batch_grant:
        # A prior guarded BP03 repair granted this one function directly in
        # production before it was represented by a migration. Normalize only
        # that exact grant while verifying migration 0010; migration 0011
        # records it in source control and the normal fingerprint resumes.
        for row in catalogue["routines"]:
            if row[0] == "sw_names" and row[1] == "record_generation_batch":
                acl = row[12] or ""
                if isinstance(acl, str) and acl.startswith("{") and acl.endswith("}"):
                    entries = acl[1:-1].split(",")
                    if "neondb_owner=X/sw_names_owner" in entries:
                        entries.remove("neondb_owner=X/sw_names_owner")
                        row[12] = "{" + ",".join(entries) + "}"
                        legacy_grant_normalized = True
                break
    payload = {
        "manifest_version": manifest["manifest_version"],
        "manifest": manifest,
        "catalogue": catalogue,
    }
    digest = sha256_json(payload)
    components = {
        "schema_count": len(catalogue["schemas"]),
        "relation_count": len(catalogue["relations"]),
        "column_count": len(catalogue["columns"]),
        "routine_count": len(catalogue["routines"]),
        "role_count": len(catalogue["role_attributes"]),
        "extension_count": len(catalogue["extensions"]),
        "catalogue_groups": len(catalogue),
        "catalogue_group_counts": {
            name: len(value) if isinstance(value, (list, tuple, dict, set)) else 1
            for name, value in sorted(catalogue.items())
        },
        "catalogue_group_sha256": {
            name: sha256_json(value)
            for name, value in sorted(catalogue.items())
        },
    }
    if normalize_pre_0011_record_batch_grant:
        components["legacy_pre_0011_record_generation_batch_grant_normalized"] = legacy_grant_normalized
    return digest, components


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    args = parser.parse_args()
    if not args.database_url:
        parser.error("DATABASE_URL is required")
    try:
        manifest = load_manifest(args.manifest)
        with psycopg.connect(args.database_url, autocommit=True) as conn:
            with conn.cursor() as cur:
                cur.execute("SET default_transaction_read_only=on")
            digest, components = fingerprint(conn, manifest)
        print(json.dumps({"sha256": digest, "components": components}, indent=2, sort_keys=True))
        return 0
    except Exception as exc:
        print(f"FINGERPRINT FAILED: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
