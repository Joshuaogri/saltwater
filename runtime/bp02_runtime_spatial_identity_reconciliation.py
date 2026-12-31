"""Runtime-only reconciliation of missing BP02 SW-GEO-V1 spatial identities.

This is deliberately not the operational geography importer: it does not import
or rewrite release records, roads, parcels, addresses, access points, or hashes.
It creates only absent sw_geo.entity rows and their immutable version-1 rows,
using stable source IDs and names from the approved portable identity map.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

import psycopg

from runtime.geography_identity_reconciliation import validate_identity_map

ROOT = Path(__file__).resolve().parents[1]
GEO_PATH = ROOT / "data/geography/saltwater-geography-v1.json"
MAP_PATH = ROOT / "data/geography/saltwater-geography-v1-identity-map.json"
EXPECTED_RELEASE = "SW-BP02-OPERATIONAL-GEOGRAPHY-V1"
ACTOR = "system:bp02-runtime-spatial-identity-reconciliation"
REASON = "Restore missing SW-GEO-V1 source identities only; preserve runtime-local surrogates"

OWNER_RELATIONS = {
    "DISTRICT": ("bp02_district", None),
    "NEIGHBOURHOOD": ("bp02_neighbourhood", None),
    "LANDMARK": ("bp02_feature", "landmark"),
    "ROUTE": ("bp02_route", None),
    "GEO_ZONE": ("bp02_feature", ("terrain_feature", "harbour_water", "constructed_water")),
    "ROAD": ("bp02_road", None),
}


def load_specs() -> list[dict]:
    geography = json.loads(GEO_PATH.read_text(encoding="utf-8"))
    identity_map = json.loads(MAP_PATH.read_text(encoding="utf-8"))
    validate_identity_map(geography, identity_map)
    if identity_map.get("source_dataset_status") != "APPROVED_FOR_OPERATIONAL_USE":
        raise ValueError("SW-GEO-V1 source dataset is not approved for operational use")
    if identity_map.get("counts", {}).get("non_root_entries") != 100:
        raise ValueError("Expected exactly 100 non-root SW-GEO-V1 identity entries")
    specs = []
    for root in identity_map["root_entities"]:
        specs.append({
            "entity_code": root["entity_code"], "kind": root["entity_kind"],
            "name": root["display_name"], "parent_code": None,
            "source_ref": None,
            "root": True, "entity_type": "ROOT",
        })
    for entry in identity_map["entries"]:
        specs.append({
            "entity_code": entry["entity_code"], "kind": entry["entity_kind"],
            "name": entry["display_name"], "parent_code": entry["parent_entity_code"],
            "source_ref": entry["source_ref"], "root": False,
            "entity_type": entry["entity_type"],
        })
    if len(specs) != 102 or len({s["entity_code"] for s in specs}) != 102:
        raise ValueError("Expected 102 unique root and operational geography identities")
    return specs


def _assert_runtime_state(conn) -> tuple:
    row = conn.execute("""
        SELECT state, player_present, bootstrap_open, world_tick, last_event_id
        FROM sw_runtime.state WHERE singleton=1
    """).fetchone()
    if row is None or row[:4] != (2, True, False, 68):
        raise PermissionError("Runtime identity repair requires the audited tick-68 live-player state")
    return row


def _source_exists(conn, spec: dict) -> bool:
    if spec["root"]:
        return True
    relation, feature_type = OWNER_RELATIONS[spec["entity_type"]]
    if feature_type is None:
        sql = f"SELECT EXISTS(SELECT 1 FROM sw_geo.{relation} WHERE source_id=%s)"
        params = (spec["entity_code"],)
    elif isinstance(feature_type, tuple):
        sql = f"SELECT EXISTS(SELECT 1 FROM sw_geo.{relation} WHERE source_id=%s AND entity_type=ANY(%s))"
        params = (spec["entity_code"], list(feature_type))
    else:
        sql = f"SELECT EXISTS(SELECT 1 FROM sw_geo.{relation} WHERE source_id=%s AND entity_type=%s)"
        params = (spec["entity_code"], feature_type)
    return conn.execute(sql, params).fetchone()[0]


def reconcile(conn, expected_database: str, allow_game_runtime_lineage: bool) -> dict:
    actual = conn.execute("SELECT current_database()").fetchone()[0]
    if actual != expected_database:
        raise ValueError(f"Database mismatch: expected {expected_database!r}, connected to {actual!r}")
    if not allow_game_runtime_lineage:
        raise PermissionError("Runtime identity reconciliation requires explicit game-runtime authorization")
    runtime_state = _assert_runtime_state(conn)
    if not conn.execute("SELECT to_regrole('sw_geo_owner') IS NOT NULL").fetchone()[0]:
        raise RuntimeError("BP02 geography owner role is absent")
    if not conn.execute("SELECT pg_has_role(current_user,'sw_geo_owner','SET')").fetchone()[0]:
        raise PermissionError("Current database role cannot SET ROLE sw_geo_owner")

    conn.execute("SET ROLE sw_geo_owner")
    specs = load_specs()
    release = conn.execute("""
        SELECT source_dataset, gameplay_release_accepted, production_seed_approved,
               package_sha256, source_hashes, record_counts, imported_at
        FROM sw_geo.bp02_release WHERE release_id=%s
    """, (EXPECTED_RELEASE,)).fetchone()
    if release is None or release[0] != "SW-GEO-V1" or release[1] is not True:
        raise RuntimeError("Accepted BP02 V1 gameplay geography release is absent")
    # Preserve the pre-existing authority value verbatim. This identity-only repair
    # neither grants nor revokes production-seed authority and never rewrites release metadata.

    missing_before = []
    for spec in specs:
        if not _source_exists(conn, spec):
            raise ValueError(f"Stable source record is absent: {spec['entity_type']}:{spec['entity_code']}")
        entity = conn.execute(
            "SELECT spatial_id,kind FROM sw_geo.entity WHERE entity_code=%s",
            (spec["entity_code"],),
        ).fetchone()
        if entity is None:
            if spec["root"]:
                raise RuntimeError(f"Required sovereign/city root identity is absent: {spec['entity_code']}")
            missing_before.append(spec["entity_code"])
        elif entity[1] != spec["kind"]:
            raise ValueError(f"Spatial entity kind conflicts with canonical source map: {spec['entity_code']}")

    if len(missing_before) > 26:
        raise RuntimeError(f"Unexpectedly large identity gap ({len(missing_before)}); expected at most 26")
    missing_set = set(missing_before)

    # Keep all writes in one transaction. Existing identities and versions are
    # checked, never updated or renumbered.
    with conn.transaction():
        conn.execute(
            "SELECT set_config('sw_names.actor_ref',%s,true)", (ACTOR,)
        )
        conn.execute(
            "SELECT set_config('sw_names.reason',%s,true)", (REASON,)
        )
        conn.execute("SELECT set_config('sw_names.generation_batch_id','',true)")

        for spec in specs:
            if spec["entity_code"] in missing_set:
                conn.execute(
                    "INSERT INTO sw_geo.entity(entity_code,kind) VALUES (%s,%s)",
                    (spec["entity_code"], spec["kind"]),
                )

        ids = {}
        for spec in specs:
            row = conn.execute(
                "SELECT spatial_id,kind FROM sw_geo.entity WHERE entity_code=%s",
                (spec["entity_code"],),
            ).fetchone()
            if row is None or row[1] != spec["kind"]:
                raise ValueError(f"Spatial identity failed to materialise: {spec['entity_code']}")
            ids[spec["entity_code"]] = row[0]

        ordered = [s for s in specs if s["root"]]
        ordered += [s for s in specs if not s["root"] and s["entity_type"] != "NEIGHBOURHOOD"]
        ordered += [s for s in specs if not s["root"] and s["entity_type"] == "NEIGHBOURHOOD"]
        inserted_versions = 0
        for spec in ordered:
            spatial_id = ids[spec["entity_code"]]
            parent_id = ids.get(spec["parent_code"]) if spec["parent_code"] else None
            versions = conn.execute(
                """SELECT version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
                   FROM sw_geo.version WHERE spatial_id=%s ORDER BY version_no""",
                (spatial_id,),
            ).fetchall()
            expected_v1 = (1, 0, parent_id, spec["name"], True, spec["source_ref"], 1)
            if versions:
                if spec["root"]:
                    root_version = versions[0]
                    if (root_version[0], root_version[1], root_version[2], root_version[3], root_version[4], root_version[6]) != (1, 0, None, spec["name"], True, 1) or not root_version[5]:
                        raise ValueError(f"Existing sovereign/city root version conflicts with canonical root: {spec['entity_code']}")
                elif versions[0] != expected_v1:
                    raise ValueError(f"Existing immutable version conflicts with source map: {spec['entity_code']}")
                continue
            conn.execute(
                """INSERT INTO sw_geo.version
                   (spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code)
                   VALUES (%s,1,0,%s,%s,true,%s,1)""",
                (spatial_id, parent_id, spec["name"], spec["source_ref"]),
            )
            inserted_versions += 1

        # Verify every root and source identity after the name-registry triggers run.
        for spec in specs:
            spatial_id, kind = conn.execute(
                "SELECT spatial_id,kind FROM sw_geo.entity WHERE entity_code=%s",
                (spec["entity_code"],),
            ).fetchone()
            parent_id = ids.get(spec["parent_code"]) if spec["parent_code"] else None
            version = conn.execute(
                """SELECT version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
                   FROM sw_geo.version WHERE spatial_id=%s AND version_no=1""",
                (spatial_id,),
            ).fetchone()
            if spec["root"]:
                valid_version = bool(version and version[0] == 1 and version[1] == 0
                    and version[2] is None and version[3] == spec["name"]
                    and version[4] is True and version[5] and version[6] == 1)
            else:
                valid_version = version == (1, 0, parent_id, spec["name"], True, spec["source_ref"], 1)
            if kind != spec["kind"] or not valid_version:
                raise ValueError(f"Post-write identity verification failed: {spec['entity_code']}")
        if len(ids) != 102:
            raise ValueError("Expected 102 total root and non-root spatial identities")

    release_after = conn.execute("""
        SELECT source_dataset, gameplay_release_accepted, production_seed_approved,
               package_sha256, source_hashes, record_counts, imported_at
        FROM sw_geo.bp02_release WHERE release_id=%s
    """, (EXPECTED_RELEASE,)).fetchone()
    if release_after != release:
        raise RuntimeError("BP02 release metadata or authority changed during identity-only reconciliation")

    return {
        "status": "reconciled" if missing_before else "already_complete",
        "source_identity_count": 100,
        "root_identity_count": 2,
        "missing_before": len(missing_before),
        "missing_source_ids": missing_before,
        "inserted_entity_rows": len(missing_before),
        "inserted_version_rows": inserted_versions,
        "spatial_ids_are_runtime_local": True,
        "release_metadata_changed": False,
        "production_seed_approved_preserved": release[2],
        "runtime_state_preserved": runtime_state,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--allow-game-runtime-lineage", action="store_true")
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    args = parser.parse_args()
    specs = load_specs()
    if not args.apply:
        print(json.dumps({"status": "dry_run_no_database_write", "identity_count": len(specs)}, indent=2))
        return
    if not args.database_url:
        parser.error("--apply requires DATABASE_URL")
    with psycopg.connect(args.database_url, autocommit=True) as conn:
        result = reconcile(conn, args.expected_database, args.allow_game_runtime_lineage)
    print(json.dumps(result, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
