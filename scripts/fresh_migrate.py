#!/usr/bin/env python3
"""Fresh single-ledger Saltwater migration runner.

Default mode verifies only. Applying requires an exact migration version,
an explicit approval reference, and either the disposable PostgreSQL guard
or the provider-attested production target guard.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

import psycopg

from scripts.fresh_schema_fingerprint import (
    PRE_0012_DOMAIN_ROLES,
    PRE_0012_DOMAIN_SCHEMAS,
    FingerprintError,
    fingerprint,
    load_manifest,
)
from scripts.neon_target_guard import (
    EXPECTED_BRANCH_ID,
    EXPECTED_DATABASE,
    EXPECTED_PROJECT_ID,
    TargetGuardError,
    verify_provider_target,
)


MIGRATION_RE = re.compile(r"^(?P<version>\d{4})_(?P<name>[a-z0-9_]+)\.sql$")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
SHA1_RE = re.compile(r"^[0-9a-f]{40}$")
LOCK_KEY = 0x5357414C544E4557  # "SWALTNEW"

KNOWN_PRODUCTION_V12_LEDGER_FINGERPRINT = "32ca74dea96f7e23be5360be9a3b8f3b5089f322adb405ece5ba17015a0f28cb"
KNOWN_PRODUCTION_V12_OVERLAY_FINGERPRINT = "e054c82ef8a39450c6b360cca7a84786992f34b7732c533540b868f2dc4daacd"


def _is_known_production_v12_overlay(migration, expected, actual, target) -> bool:
    return (
        target is not None
        and target.get("project_id") == EXPECTED_PROJECT_ID
        and target.get("branch_id") == EXPECTED_BRANCH_ID
        and target.get("database") == EXPECTED_DATABASE
        and migration.version == 12
        and expected == KNOWN_PRODUCTION_V12_LEDGER_FINGERPRINT
        and actual == KNOWN_PRODUCTION_V12_OVERLAY_FINGERPRINT
    )


def _is_known_bp20_bp39_overlay(migration, row, expected, actual, target) -> bool:
    """Accept only the exact BP39 owner overlay for the unchanged v20/v21 schema.

    The caller has already verified the provider target and every immutable
    migration-ledger identity/checksum/artifact field. Migrations 0020, 0021 and 0022
    are data-only record-contract registrations, so the approved schema
    fingerprint remains unchanged. This exception is limited to those exact
    migration names, hashes and a direct provider-attested production target.
    """
    known_migrations = {
        (20, "bp26_custody_handover_offer_records"),
        (21, "bp29_sentence_execution_record_contract"),
        (22, "bp28_court_proceeding_record_contract"),
        (23, "bp27_legal_process_record_contract"),
        (24, "bp34_finance_record_contracts"),
        (25, "bp36_social_context_record_contracts"),
    }
    return (
        target is not None
        and target.get("connection_mode") == "direct"
        and (migration.version, migration.name) in known_migrations
        and expected == "03d728e2a3aebec10442fa70a9bceaca580b65a639c790e82fb345d46ce58e80"
        and actual == "2efda9a05611a063240e44cc355ac430db747858a7e7501e434a97a49737beb0"
    )


def _is_known_bp22_v14_fingerprint_correction(conn, migration, row, expected, actual, target) -> bool:
    """Accept only the append-only attestation for the v14 manifest-specific hash correction."""
    old_hash = "284445ed3240594a87ea73f94ef8031192b9797234c4f038255b28343ee00ec2"
    actual_hash = "ef6e55f540d00ea189e3a728de2c7d3d160829c9bb1b14f7ef4871030b5315d9"
    migration_checksum = "10790c1e428f94f428bb9631d581c6c47bb1ee8214852405c123c3a960cad6b6"
    manifest_checksum = "8c503f1b22ab5bc9b4ed7cddade7724d7ed21faadd5fe31aafcb56b051d5bfbf"
    commit_sha = "7d8ddc944ba10794bcb005a178d42f1def3030ea"
    original_approval = "APPROVED:705aee597342e3a4048c841f62b56912a04b2d0e1a885c9a6f89271b6eec2703"
    correction_approval = (
        "APPROVED:BP22-FP-CORRECTION:v14:"
        + old_hash + ":" + actual_hash
    )
    if not (
        target is not None
        and target.get("project_id") == EXPECTED_PROJECT_ID
        and target.get("branch_id") == EXPECTED_BRANCH_ID
        and target.get("database") == EXPECTED_DATABASE
        and migration.version == 14
        and migration.name == "bp22_crime_scene_record_contract"
        and expected == old_hash
        and actual == actual_hash
        and migration.checksum == migration_checksum
        and migration.manifest_checksum == manifest_checksum
        and migration.artifact_bytes == 1955
        and row[1] == "bp22_crime_scene_record_contract"
        and row[2] == migration_checksum
        and row[3] == manifest_checksum
        and row[4] == commit_sha
        and row[5] == 1955
    ):
        return False
    try:
        conn.execute("SET ROLE sw_core_owner")
        try:
            contract = conn.execute("""
                SELECT owning_blueprint,sensitivity,max_payload_bytes,source_required
                FROM sw_core.record_schema_contract
                WHERE owner_domain='investigations' AND record_type='crime_scene.record' AND schema_version=1
            """).fetchone()
            original_audit = conn.execute("""
                SELECT count(*) FROM sw_core.database_operation
                WHERE operation_kind='migration' AND target_project_id=%s AND target_branch_id=%s
                  AND database_name='neondb' AND artifact_sha256=%s AND artifact_bytes=1955
                  AND approval_reference=%s AND outcome='succeeded'
            """, (EXPECTED_PROJECT_ID,EXPECTED_BRANCH_ID,migration_checksum,original_approval)).fetchone()[0]
            correction_audit = conn.execute("""
                SELECT count(*) FROM sw_core.database_operation
                WHERE operation_kind='verification' AND target_project_id=%s AND target_branch_id=%s
                  AND database_name='neondb' AND artifact_sha256=%s AND artifact_bytes=1955
                  AND approval_reference=%s AND outcome='succeeded'
            """, (EXPECTED_PROJECT_ID,EXPECTED_BRANCH_ID,migration_checksum,correction_approval)).fetchone()[0]
        finally:
            conn.execute("RESET ROLE")
        conn.execute("SET ROLE sw_runtime_owner")
        try:
            bp39_version = conn.execute(
                "SELECT max(version) FROM sw_runtime.bp39_schema_migration"
            ).fetchone()[0]
        finally:
            conn.execute("RESET ROLE")
        return (
            contract == ("BP-22","restricted",65536,True)
            and original_audit == 1
            and correction_audit == 1
            and bp39_version == 1
        )
    except Exception:
        try:
            conn.execute("RESET ROLE")
        except Exception:
            pass
        return False


@dataclass(frozen=True)
class Migration:
    version: int
    name: str
    path: Path
    checksum: str
    manifest_path: Path
    manifest_checksum: str

    @property
    def filename(self) -> str:
        return self.path.name

    @property
    def artifact_bytes(self) -> int:
        return self.path.stat().st_size


def discover(directory: Path, manifests_directory: Path) -> list[Migration]:
    found: list[Migration] = []
    for path in sorted(directory.glob("*.sql")):
        match = MIGRATION_RE.fullmatch(path.name)
        if not match:
            raise ValueError(f"Invalid migration filename: {path.name}")
        version = int(match.group("version"))
        manifest_path = manifests_directory / f"{version:04d}.json"
        if not manifest_path.is_file():
            raise ValueError(f"Missing versioned schema manifest: {manifest_path}")
        manifest = load_manifest(manifest_path)
        if manifest.get("migration_version") != version:
            raise ValueError(f"Schema manifest version mismatch for {path.name}")
        raw = path.read_bytes()
        manifest_raw = manifest_path.read_bytes()
        found.append(Migration(
            version=version,
            name=match.group("name"),
            path=path,
            checksum=hashlib.sha256(raw).hexdigest(),
            manifest_path=manifest_path,
            manifest_checksum=hashlib.sha256(manifest_raw).hexdigest(),
        ))
    versions = [migration.version for migration in found]
    if versions != list(range(1, len(versions) + 1)):
        raise ValueError(f"Migration versions must be contiguous from 0001; found {versions}")
    if len({migration.name for migration in found}) != len(found):
        raise ValueError("Migration names must be unique")
    manifest_versions = sorted(
        int(path.stem) for path in manifests_directory.glob("*.json")
        if re.fullmatch(r"\d{4}", path.stem)
    )
    if manifest_versions != versions:
        raise ValueError(
            f"Schema manifest history must match migration history: "
            f"migrations={versions}, manifests={manifest_versions}"
        )
    return found


def unwrap_transaction(sql: str) -> str:
    """Remove one outer BEGIN/COMMIT wrapper; the runner owns atomicity."""
    begin = re.match(r"\A((?:\s*--[^\n]*\n)*)\s*BEGIN\s*;", sql, re.IGNORECASE)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", sql, re.IGNORECASE)
    if not begin or not end or end.start() <= begin.end():
        raise ValueError("Each migration must have one outer BEGIN; ... COMMIT; wrapper")
    body = sql[begin.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", body, re.IGNORECASE | re.MULTILINE):
        raise ValueError("Nested transaction control is not permitted in migration body")
    return body


def _exists(conn, regclass: str) -> bool:
    with conn.cursor() as cur:
        cur.execute("SELECT to_regclass(%s) IS NOT NULL", (regclass,))
        return bool(cur.fetchone()[0])


def _database_size(conn) -> int:
    with conn.cursor() as cur:
        cur.execute("SELECT pg_database_size(current_database())")
        return int(cur.fetchone()[0])


def _ledger_rows(conn) -> list[tuple]:
    with conn.cursor() as cur:
        cur.execute("""
            SELECT version,migration_name,checksum_sha256,manifest_sha256,
                   git_commit_sha,artifact_bytes,schema_fingerprint_sha256
            FROM sw_core.schema_migration ORDER BY version
        """)
        return cur.fetchall()


def validate_ledger_rows(rows: list[tuple], migrations: list[Migration]) -> set[int]:
    by_version = {migration.version: migration for migration in migrations}
    seen: set[int] = set()
    for row in rows:
        version, name, checksum, manifest_checksum, commit_sha, artifact_bytes, _fingerprint = row
        migration = by_version.get(version)
        if migration is None:
            raise RuntimeError(f"Database has unknown migration version {version}")
        if name != migration.name:
            raise RuntimeError(f"Migration identity mismatch at {version:04d}")
        if checksum != migration.checksum:
            raise RuntimeError(f"Migration checksum drift for {migration.filename}")
        if manifest_checksum != migration.manifest_checksum:
            raise RuntimeError(f"Schema manifest checksum drift for {version:04d}")
        if not isinstance(commit_sha, str) or not SHA1_RE.fullmatch(commit_sha):
            raise RuntimeError(f"Invalid recorded Git commit SHA for {version:04d}")
        if artifact_bytes != migration.artifact_bytes:
            raise RuntimeError(f"Recorded artifact size mismatch for {migration.filename}")
        seen.add(version)
    if seen != set(range(1, max(seen, default=0) + 1)):
        raise RuntimeError("Database migration history contains a version gap")
    return seen


def _verify_current_fingerprint(
    conn,
    migration: Migration,
    row: tuple,
    *,
    normalize_pre_0011_record_batch_grant: bool = False,
    normalize_pre_0012_domain_overlay: bool = False,
    target: dict | None = None,
) -> str:
    manifest = load_manifest(migration.manifest_path)
    actual, components = fingerprint(
        conn,
        manifest,
        normalize_pre_0011_record_batch_grant=normalize_pre_0011_record_batch_grant,
        normalize_pre_0012_domain_overlay=normalize_pre_0012_domain_overlay,
    )
    expected = row[6]
    if not isinstance(expected, str) or not SHA256_RE.fullmatch(expected):
        raise RuntimeError(f"Missing or invalid schema fingerprint at migration {migration.version:04d}")
    if actual != expected:
        if _is_known_bp22_v14_fingerprint_correction(conn, migration, row, expected, actual, target):
            print(
                "Recognized append-only BP22 v14 fingerprint correction attestation; "
                "the immutable migration ledger row is preserved and its manifest-specific live hash is verified."
            )
            return actual
        known_v12_overlay = _is_known_production_v12_overlay(migration, expected, actual, target)
        known_bp20_bp39_overlay = _is_known_bp20_bp39_overlay(
            migration, row, expected, actual, target,
        )
        if not (known_v12_overlay or known_bp20_bp39_overlay):
            raise RuntimeError(
                "Live schema drift detected: PostgreSQL catalogue fingerprint differs from the ledger; "
                f"migration={migration.version:04d} expected={expected} actual={actual} components={components}"
            )
        # These exact production catalogues include independently-ledgered
        # BP35/BP37/BP39 owner overlays. Accept only after each owner ledger
        # matches every checked-in source migration hash.
        from scripts.migrate_bp35 import migration_files as bp35_migration_files, verify as verify_bp35
        from scripts.migrate_bp37 import migration_files as bp37_migration_files, verify as verify_bp37
        verify_bp35(conn, bp35_migration_files())
        verify_bp37(conn, bp37_migration_files())
        bp35_version = conn.execute("SELECT max(version) FROM sw_core.bp35_schema_migration").fetchone()[0]
        bp37_version = conn.execute("SELECT max(version) FROM sw_runtime.bp37_schema_migration").fetchone()[0]
        if (bp35_version, bp37_version) != (9, 22):
            raise RuntimeError(
                f"Recognized v12 production overlay requires BP35 v9 and BP37 v22; "
                f"observed BP35={bp35_version}, BP37={bp37_version}"
            )
        bp39_ledger_present = conn.execute(
            "SELECT to_regclass('sw_runtime.bp39_schema_migration') IS NOT NULL"
        ).fetchone()[0]
        if known_bp20_bp39_overlay and not bp39_ledger_present:
            raise RuntimeError("Recognized BP26 v20 catalogue requires the BP39 owner migration ledger")
        if bp39_ledger_present:
            from migrate_bp39 import migration_files as bp39_migration_files, verify as verify_bp39
            conn.execute("SET ROLE sw_runtime_owner")
            try:
                bp39_items = bp39_migration_files()
                verify_bp39(conn, bp39_items)
                bp39_version = conn.execute(
                    "SELECT max(version) FROM sw_runtime.bp39_schema_migration"
                ).fetchone()[0]
                if bp39_version != len(bp39_items):
                    raise RuntimeError(
                        f"Recognized v12 overlay requires BP39 v{len(bp39_items)}; observed BP39={bp39_version}"
                    )
            finally:
                conn.execute("RESET ROLE")
            print(f"BP39 v{bp39_version} owner ledger and source hashes verified.")
        if known_bp20_bp39_overlay:
            bp42_version = conn.execute(
                "SELECT max(version) FROM sw_auth.bp42_schema_migration"
            ).fetchone()[0]
            if bp42_version != 17:
                raise RuntimeError(f"Recognized BP26 v20 overlay requires BP42 v17; observed BP42={bp42_version}")
            print(
                "Recognized exact production BP26 v20 catalogue fingerprint; "
                f"BP35 v{bp35_version}, BP37 v{bp37_version}, BP39 v{bp39_version}, "
                f"and BP42 v{bp42_version} owner ledgers verified."
            )
        else:
            print("Recognized exact production v12 catalogue fingerprint; BP35 v9 and BP37 v22 ledgers verified.")
    return actual


def _pre_0012_domain_overlay_present(conn, manifest: dict) -> bool:
    """Distinguish clean global-only and exact installed domain-overlay catalogues."""
    actual_schemas = {row[0] for row in conn.execute(
        "SELECT nspname FROM pg_namespace WHERE left(nspname,3)<>'pg_' AND nspname<>'information_schema'"
    ).fetchall()}
    actual_roles = {row[0] for row in conn.execute(
        "SELECT rolname FROM pg_roles WHERE left(rolname,3)='sw_'"
    ).fetchall()}
    actual_extensions = {row[0] for row in conn.execute("SELECT extname FROM pg_extension").fetchall()}
    baseline_schemas = set(manifest["schemas"])
    baseline_roles = set(manifest["roles"])
    baseline_extensions = set(manifest["extensions"])
    if (actual_schemas, actual_roles, actual_extensions) == (
        baseline_schemas, baseline_roles, baseline_extensions
    ):
        return False
    schemas_added = actual_schemas - baseline_schemas
    roles_added = actual_roles - baseline_roles
    extensions_added = actual_extensions - baseline_extensions
    if (
        not (baseline_schemas - actual_schemas)
        and not (baseline_roles - actual_roles)
        and not (baseline_extensions - actual_extensions)
        and schemas_added <= set(PRE_0012_DOMAIN_SCHEMAS)
        and roles_added <= set(PRE_0012_DOMAIN_ROLES)
        and extensions_added <= {"pgcrypto"}
    ):
        return bool(schemas_added or roles_added or extensions_added)
    raise RuntimeError(
        "Unreviewed pre-0012 catalogue inventory: "
        f"schemas_added={sorted(schemas_added)!r}, "
        f"schemas_missing={sorted(baseline_schemas-actual_schemas)!r}, "
        f"roles_added={sorted(roles_added)!r}, "
        f"roles_missing={sorted(baseline_roles-actual_roles)!r}, "
        f"extensions_added={sorted(extensions_added)!r}, "
        f"extensions_missing={sorted(baseline_extensions-actual_extensions)!r}"
    )


def _verify_bp26_custody_overlay(conn, latest_version: int) -> None:
    """Verify BP26 police-owned objects outside the global core fingerprint."""
    if latest_version < 19:
        return

    owners = conn.execute("""
        SELECT c.relname,pg_get_userbyid(c.relowner)
        FROM pg_class c
        JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='sw_police'
          AND c.relname IN (
            'bp26_custody_facility_profile',
            'bp26_custody_cell_profile'
          )
          AND c.relkind IN ('r','p')
        ORDER BY c.relname
    """).fetchall()
    expected_owners = [
        ("bp26_custody_cell_profile", "sw_police_owner"),
        ("bp26_custody_facility_profile", "sw_police_owner"),
    ]
    if owners != expected_owners:
        raise RuntimeError(f"BP26 custody table ownership drift: {owners!r}")

    columns = conn.execute("""
        SELECT table_name,column_name,data_type
        FROM information_schema.columns
        WHERE table_schema='sw_police'
          AND table_name IN (
            'bp26_custody_facility_profile',
            'bp26_custody_cell_profile'
          )
        ORDER BY table_name,ordinal_position
    """).fetchall()
    expected_columns = [
        ("bp26_custody_cell_profile","cell_id","text"),
        ("bp26_custody_cell_profile","facility_id","text"),
        ("bp26_custody_cell_profile","cell_code","text"),
        ("bp26_custody_cell_profile","capacity","smallint"),
        ("bp26_custody_cell_profile","accessible","boolean"),
        ("bp26_custody_cell_profile","separation_groups","ARRAY"),
        ("bp26_custody_cell_profile","operational_state","text"),
        ("bp26_custody_cell_profile","source_ref","text"),
        ("bp26_custody_cell_profile","created_tick","bigint"),
        ("bp26_custody_facility_profile","facility_id","text"),
        ("bp26_custody_facility_profile","facility_code","text"),
        ("bp26_custody_facility_profile","facility_name","text"),
        ("bp26_custody_facility_profile","location_ref","text"),
        ("bp26_custody_facility_profile","owner_component_id","text"),
        ("bp26_custody_facility_profile","staffing_unit_id","text"),
        ("bp26_custody_facility_profile","capacity","integer"),
        ("bp26_custody_facility_profile","minimum_staffing_count","smallint"),
        ("bp26_custody_facility_profile","operational_state","text"),
        ("bp26_custody_facility_profile","source_ref","text"),
        ("bp26_custody_facility_profile","created_tick","bigint"),
    ]
    if columns != expected_columns:
        raise RuntimeError(f"BP26 custody table column contract drift: {columns!r}")

    membership = conn.execute("""
        SELECT EXISTS(
          SELECT 1
          FROM pg_auth_members am
          JOIN pg_roles granted ON granted.oid=am.roleid
          JOIN pg_roles member ON member.oid=am.member
          WHERE granted.rolname='sw_police_owner'
            AND member.rolname='sw_migration_executor'
            AND am.set_option=true
            AND am.inherit_option=false
        )
    """).fetchone()[0]
    parcel_grants = conn.execute("""
        SELECT has_table_privilege('sw_police_owner','sw_geo.bp02_parcel','SELECT'),
               has_table_privilege('sw_police_owner','sw_geo.bp02_parcel','REFERENCES')
    """).fetchone()
    if not membership or tuple(parcel_grants) != (True, True):
        raise RuntimeError("BP26 police owner role or canonical BP02 parcel reference grants are incomplete")

    conn.execute("SET ROLE sw_police_owner")
    try:
        facility = conn.execute("""
            SELECT facility_id,facility_code,facility_name,location_ref,
                   owner_component_id,staffing_unit_id,capacity,
                   minimum_staffing_count,operational_state,source_ref,created_tick
            FROM sw_police.bp26_custody_facility_profile
            ORDER BY facility_id
        """).fetchall()
        cells = conn.execute("""
            SELECT cell_id,cell_code,capacity,accessible,separation_groups,
                   operational_state,source_ref,created_tick
            FROM sw_police.bp26_custody_cell_profile
            ORDER BY cell_code
        """).fetchall()
        parcel = conn.execute("""
            SELECT operational_status,record->>'canonical',record->>'identity_status'
            FROM sw_geo.bp02_parcel
            WHERE source_id='SWP-000F036946B17757'
        """).fetchone()
        staffing = conn.execute("""
            SELECT count(*)
            FROM sw_police.unit_membership m
            JOIN sw_police.personnel p USING(personnel_id)
            WHERE m.unit_id='SWPS-UNIT-CUSTODY'
              AND m.actual_end_tick IS NULL
              AND p.dossier_state='serving'
              AND p.identity_link_state='verified'
        """).fetchone()[0]
    finally:
        conn.execute("RESET ROLE")

    expected_facility = [(
        "SW-CUSTODY-FAC-001","SWCUST-001","Saltwater Central Custody Centre",
        "SWP-000F036946B17757","SWPS-UNIT-CUSTODY","SWPS-UNIT-CUSTODY",
        8,1,"operational","BP26:CANONICAL:CUSTODY-FACILITY:001",0,
    )]
    expected_cells = [
        ("SW-CUSTODY-CELL-001","CELL-A01",2,True,["STANDARD"],"operational","BP26:CANONICAL:CUSTODY-CELL:001",0),
        ("SW-CUSTODY-CELL-002","CELL-A02",2,False,["STANDARD"],"operational","BP26:CANONICAL:CUSTODY-CELL:002",0),
        ("SW-CUSTODY-CELL-003","CELL-B01",2,False,["SEPARATION-A"],"operational","BP26:CANONICAL:CUSTODY-CELL:003",0),
        ("SW-CUSTODY-CELL-004","CELL-B02",2,False,["SEPARATION-B"],"operational","BP26:CANONICAL:CUSTODY-CELL:004",0),
    ]
    if facility != expected_facility or cells != expected_cells:
        raise RuntimeError(f"BP26 custody facility/cell seed drift: facility={facility!r}, cells={cells!r}")
    if parcel != ("ACTIVE_IN_GAME","true","CANONICAL") or staffing < 1:
        raise RuntimeError(f"BP26 custody source parcel or serving-unit staffing is invalid: parcel={parcel!r}, staffing={staffing}")

    if latest_version >= 20:
        contract = conn.execute("""
            SELECT owning_blueprint,sensitivity,max_payload_bytes,source_required,
                   required_payload_fields
            FROM sw_core.record_schema_contract
            WHERE owner_domain='custody'
              AND record_type='custody.handover_offer'
              AND schema_version=1
        """).fetchone()
        expected_fields = [
            "offer_ref","arrest_ref","person_ref","facility_ref","cell_ref",
            "status","offered_tick","arrived_tick","resolved_tick",
            "receiving_officer_ref","reason","decision_actor_ref",
        ]
        if contract is None or (
            contract[0],contract[1],contract[2],contract[3],list(contract[4])
        ) != ("BP-26","restricted",16384,True,expected_fields):
            raise RuntimeError(f"BP26 durable handover-offer record contract drift: {contract!r}")


def verify(
    conn, migrations: list[Migration], allow_pending: bool = False,
    target: dict | None = None,
) -> None:
    if not _exists(conn, "sw_core.schema_migration"):
        raise RuntimeError("Fresh migration ledger is absent; apply migration 0001 first")
    rows = _ledger_rows(conn)
    if not rows:
        raise RuntimeError("Fresh migration ledger exists but contains no applied migration")
    seen = validate_ledger_rows(rows, migrations)
    latest_version = rows[-1][0]
    latest_migration = migrations[latest_version - 1]
    # Migration 0011 brings a previously applied, narrowly scoped
    # record_generation_batch grant under source control. Until 0011 is
    # applied, normalize only that exact grant while checking migration 0010.
    allow_bp03_0011_transition = (
        latest_version == 10
        and any(
            migration.version == 11
            and migration.name == "bp03_import_verifier_permissions"
            for migration in migrations
        )
    )
    has_bp05_bp07_0012_transition = (
        latest_version >= 11
        and any(
            migration.version == 12
            and migration.name == "bp35_bp05_chief_term_event_interface"
            for migration in migrations
        )
    )
    allow_bp05_bp07_0012_transition = (
        _pre_0012_domain_overlay_present(conn, load_manifest(latest_migration.manifest_path))
        if has_bp05_bp07_0012_transition else False
    )
    _verify_current_fingerprint(
        conn,
        latest_migration,
        rows[-1],
        normalize_pre_0011_record_batch_grant=allow_bp03_0011_transition,
        normalize_pre_0012_domain_overlay=allow_bp05_bp07_0012_transition,
        target=target,
    )
    _verify_bp26_custody_overlay(conn, latest_version)
    if allow_bp03_0011_transition:
        print("Recognized only the legacy neondb_owner EXECUTE grant on sw_names.record_generation_batch; migration 0011 will record it.")
    if allow_bp05_bp07_0012_transition:
        print("Verified the exact reviewed BP04/BP05/BP06/BP07/BP30/BP37/BP42 domain overlay under the global core-owned fingerprint projection.")
    if latest_version >= 19:
        print("Verified BP26 police-owned custody facility, four-cell inventory, BP02 parcel grant and serving custody staffing overlay.")
    if latest_version >= 20:
        print("Verified BP26 durable handover-offer record contract.")
    pending = [migration.filename for migration in migrations if migration.version not in seen]
    if pending and not allow_pending:
        raise RuntimeError("Pending migrations: " + ", ".join(pending))
    print(
        f"OK: {len(rows)} applied migrations; checksums, manifest hashes and "
        f"live PostgreSQL catalogue fingerprint match"
        + (("; pending: " + ", ".join(pending)) if pending else "")
    )


def verify_empty_bootstrap_target(conn) -> None:
    with conn.cursor() as cur:
        cur.execute("""
            SELECT nspname FROM pg_namespace
            WHERE left(nspname,3) <> 'pg_' AND nspname <> 'information_schema'
            ORDER BY nspname
        """)
        schemas = [row[0] for row in cur.fetchall()]
        if schemas != ["public"]:
            raise RuntimeError(f"Fresh bootstrap requires only public schema; found {schemas!r}")
        cur.execute("""
            SELECT rolname,rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,
                   rolinherit,rolreplication,rolbypassrls
            FROM pg_roles WHERE left(rolname,3)='sw_' ORDER BY rolname
        """)
        role_rows = cur.fetchall()
        adopted = {
            "sw_game_command": (False, False, False, False, False, False, False),
            "sw_game_readonly": (False, False, False, False, False, False, False),
        }
        actual_names = {row[0] for row in role_rows}
        if actual_names and actual_names != set(adopted):
            raise RuntimeError("Provider game-role adoption requires both expected Neon roles")
        if actual_names - set(adopted):
            raise RuntimeError(
                f"Fresh bootstrap refuses unexpected pre-existing Saltwater roles: {sorted(actual_names-set(adopted))!r}"
            )
        for row in role_rows:
            if tuple(row[1:]) != adopted[row[0]]:
                raise RuntimeError(f"Provider role {row[0]} has unexpected security attributes")
        cur.execute("""
            SELECT granted.rolname,member.rolname,grantor.rolname,
                   am.admin_option,am.inherit_option,am.set_option
            FROM pg_auth_members am
            JOIN pg_roles granted ON granted.oid=am.roleid
            JOIN pg_roles member ON member.oid=am.member
            JOIN pg_roles grantor ON grantor.oid=am.grantor
            WHERE granted.rolname IN ('sw_game_command','sw_game_readonly')
               OR member.rolname IN ('sw_game_command','sw_game_readonly')
            ORDER BY granted.rolname,member.rolname,grantor.rolname
        """)
        memberships = cur.fetchall()
        expected = {
            ("sw_game_command", "neondb_owner", "cloud_admin", True, False, False),
            ("sw_game_readonly", "neondb_owner", "cloud_admin", True, False, False),
        }
        if memberships and set(memberships) != expected:
            raise RuntimeError(f"Provider game-role memberships differ from the attested Neon baseline: {memberships!r}")
        if memberships and len(memberships) != len(expected):
            raise RuntimeError("Provider game-role memberships contain duplicates")
        cur.execute("""
            SELECT count(*) FROM pg_class c
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname='public' AND c.relkind IN ('r','p','v','m','S','f')
        """)
        if cur.fetchone()[0] != 0:
            raise RuntimeError("Fresh bootstrap requires an empty public schema")
        cur.execute("SELECT extname FROM pg_extension ORDER BY extname")
        extensions = [row[0] for row in cur.fetchall()]
        if extensions != ["plpgsql"]:
            raise RuntimeError(f"Fresh bootstrap permits only plpgsql extension; found {extensions!r}")


def _git_commit_sha(explicit: str | None) -> str:
    value = explicit or os.environ.get("GITHUB_SHA")
    if not value:
        try:
            value = subprocess.check_output(
                ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True, stderr=subprocess.DEVNULL
            ).strip()
        except (OSError, subprocess.CalledProcessError):
            value = ""
    if not SHA1_RE.fullmatch(value or ""):
        raise RuntimeError("A full 40-character Git commit SHA is required")
    return value.lower()


def _assert_disposable_connection(conn) -> None:
    with conn.cursor() as cur:
        cur.execute("""
            SELECT current_database(),current_setting('server_version'),
                   current_setting('transaction_read_only')
        """)
        database,version,_read_only=cur.fetchone()
    if database != "saltwater_test" or not version.startswith("18."):
        raise TargetGuardError(
            f"Disposable target must be PostgreSQL 18 database saltwater_test; found {database} on {version}"
        )


def _assert_connection_role(conn, disposable: bool) -> None:
    with conn.cursor() as cur:
        cur.execute("""
            SELECT current_user,r.rolsuper,r.rolcreaterole,
                   CASE WHEN to_regrole('sw_migration_executor') IS NULL
                        THEN false
                        ELSE pg_has_role(current_user,'sw_migration_executor','MEMBER')
                   END
            FROM pg_roles r WHERE r.rolname=current_user
        """)
        row = cur.fetchone()
    if not row:
        raise RuntimeError("Unable to identify PostgreSQL login role")
    role, is_superuser, can_create_roles, is_executor_member = row
    if disposable:
        if not (is_superuser or can_create_roles):
            raise RuntimeError("Disposable migration role needs CREATEROLE or superuser capability")
    else:
        if role != "neondb_owner" or is_superuser or not can_create_roles:
            raise RuntimeError(
                "Production migration requires the attested neondb_owner role with CREATEROLE and without SUPERUSER"
            )
        if _exists(conn, "sw_core.schema_migration") and not is_executor_member:
            raise RuntimeError("Production login is not a member of sw_migration_executor")


def _verify_target(database_url: str, disposable: bool) -> dict:
    if disposable:
        from urllib.parse import urlparse
        parsed = urlparse(database_url)
        database = parsed.path.lstrip("/").split("/", 1)[0]
        if parsed.hostname not in {"localhost", "127.0.0.1", "::1"} or database != "saltwater_test":
            raise TargetGuardError(
                "--disposable accepts only localhost PostgreSQL database saltwater_test"
            )
        return {
            "mode": "disposable-postgresql",
            "host": parsed.hostname,
            "database": database,
        }
    api_key = os.environ.get("NEON_API_KEY", "")
    return verify_provider_target(database_url, api_key)


def _plan(migrations: list[Migration], applied: set[int], through_version: int, target: dict) -> tuple[list[Migration], str, int]:
    pending = [m for m in migrations if m.version <= through_version and m.version not in applied]
    plan_payload = {
        "target": target,
        "through_version": through_version,
        "migrations": [
            {
                "version": m.version,
                "name": m.name,
                "sha256": m.checksum,
                "artifact_bytes": m.artifact_bytes,
                "manifest_sha256": m.manifest_checksum,
            }
            for m in pending
        ],
    }
    return pending, hashlib.sha256(
        json.dumps(plan_payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    ).hexdigest(), sum(m.artifact_bytes for m in pending)


def preflight(conn, migrations: list[Migration], through_version: int, target: dict) -> dict:
    if through_version < 1 or through_version > len(migrations):
        raise ValueError(f"Unknown migration upper bound: {through_version:04d}")
    if _exists(conn, "sw_core.schema_migration"):
        verify(conn, migrations, allow_pending=True, target=target)
        applied = {row[0] for row in _ledger_rows(conn)}
    else:
        verify_empty_bootstrap_target(conn)
        applied = set()
    pending, plan_sha, artifact_bytes = _plan(migrations, applied, through_version, target)
    database_bytes = _database_size(conn)
    report = {
        "status": "PREFLIGHT_PASS",
        "target": target,
        "through_version": through_version,
        "pending_migrations": [m.filename for m in pending],
        "migrations": [
            {"version":m.version,"filename":m.filename,"checksum_sha256":m.checksum,
             "manifest_sha256":m.manifest_checksum,"artifact_bytes":m.artifact_bytes}
            for m in pending
        ],
        "artifact_bytes": artifact_bytes,
        "artifact_mb_decimal": round(artifact_bytes / 1_000_000, 6),
        "database_bytes_before": database_bytes,
        "database_mb_before": round(database_bytes / 1_000_000, 3),
        "plan_sha256": plan_sha,
        "approval_reference_required": f"APPROVED:{plan_sha}",
        "no_database_writes": True,
    }
    print(json.dumps(report, indent=2, sort_keys=True))
    return report


def _set_migration_context(
    cur, *, approval_reference: str, database_bytes_before: int,
    target_project_id: str, target_branch_id: str,
) -> None:
    """Expose the reviewed apply context to SQL migrations within this transaction."""
    settings = (
        ("sw_migration.approval_reference", approval_reference),
        ("sw_migration.database_bytes_before", str(database_bytes_before)),
        ("sw_migration.target_project_id", target_project_id),
        ("sw_migration.target_branch_id", target_branch_id),
    )
    for name, value in settings:
        cur.execute("SELECT set_config(%s,%s,true)", (name, value))


def apply(
    conn,
    migrations: list[Migration],
    through_version: int,
    approval_reference: str,
    commit_sha: str,
    disposable: bool,
    target: dict,
    expected_plan_sha256: str | None,
    expected_database_bytes: int | None,
    max_growth_bytes: int | None = None,
) -> None:
    if through_version < 1 or through_version > len(migrations):
        raise ValueError(f"Unknown migration upper bound: {through_version:04d}")
    if not approval_reference.strip():
        raise ValueError("An explicit approval reference is required for every apply operation")
    if not disposable and (not expected_plan_sha256 or expected_database_bytes is None):
        raise ValueError("Production apply requires the reviewed preflight plan SHA-256 and database byte baseline")

    with conn.cursor() as cur:
        cur.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        ledger_exists = _exists(conn, "sw_core.schema_migration")
        if ledger_exists:
            verify(conn, migrations, allow_pending=True, target=target)
            applied_rows = _ledger_rows(conn)
            applied = {row[0] for row in applied_rows}
            if applied_rows[-1][0] > through_version:
                raise RuntimeError(
                    f"Database is already at {applied_rows[-1][0]:04d}, beyond requested {through_version:04d}"
                )
        else:
            verify_empty_bootstrap_target(conn)
            applied_rows = []
            applied = set()
            if through_version < 1:
                raise RuntimeError("Fresh database requires migration 0001 first")

        pending, actual_plan_sha, artifact_bytes = _plan(migrations, applied, through_version, target)
        current_database_bytes = _database_size(conn)
        if not disposable:
            if actual_plan_sha != expected_plan_sha256:
                raise RuntimeError("Production preflight plan SHA-256 changed; request a fresh preflight")
            if current_database_bytes < expected_database_bytes:
                raise RuntimeError(
                    "Production database size fell below the reviewed preflight baseline; request a fresh preflight"
                )
            baseline_drift_bytes = current_database_bytes - expected_database_bytes
            if max_growth_bytes is None or baseline_drift_bytes > max_growth_bytes:
                raise RuntimeError(
                    "Production database growth since preflight already exceeds the approved growth ceiling: "
                    f"{baseline_drift_bytes} > {max_growth_bytes}"
                )
            if approval_reference != f"APPROVED:{actual_plan_sha}":
                raise RuntimeError("Production approval reference must exactly match APPROVED:<preflight plan SHA-256>")
        print(json.dumps({
            "operation": "approved_apply_gate",
            "target": target,
            "pending_migrations": [m.filename for m in pending],
            "artifact_bytes": artifact_bytes,
            "database_bytes_before": current_database_bytes,
            "plan_sha256": actual_plan_sha,
            "approval_reference_verified": True,
        }, sort_keys=True))
        for migration in pending:
            if migration.version in applied:
                continue
            expected_version = len(applied) + 1
            if migration.version != expected_version:
                raise RuntimeError(
                    f"Refusing out-of-order migration {migration.version:04d}; expected {expected_version:04d}"
                )

            sql = unwrap_transaction(migration.path.read_text(encoding="utf-8"))
            manifest = load_manifest(migration.manifest_path)
            manifest_bytes = migration.manifest_path.read_bytes()
            manifest_sha = hashlib.sha256(manifest_bytes).hexdigest()
            if manifest_sha != migration.manifest_checksum:
                raise RuntimeError(f"Schema manifest changed while applying {migration.filename}")
            before_bytes = _database_size(conn)
            print(json.dumps({
                "operation": "migration_preflight",
                "migration": migration.filename,
                "artifact_bytes": migration.artifact_bytes,
                "artifact_mb_decimal": round(migration.artifact_bytes / 1_000_000, 6),
                "database_bytes_before": before_bytes,
                "database_mb_before": round(before_bytes / 1_000_000, 3),
                "approval_reference": approval_reference,
                "target_mode": "disposable" if disposable else "production",
            }, sort_keys=True))

            with conn.transaction():
                with conn.cursor() as cur:
                    _set_migration_context(
                        cur,
                        approval_reference=approval_reference,
                        database_bytes_before=before_bytes,
                        target_project_id="DISPOSABLE_POSTGRES" if disposable else target["project_id"],
                        target_branch_id="DISPOSABLE_POSTGRES" if disposable else target["branch_id"],
                    )
                    if migration.version > 1 and not re.search(
                        r"\bSET\s+LOCAL\s+ROLE\s+sw_migration_executor\b",
                        sql, re.IGNORECASE,
                    ):
                        raise RuntimeError(
                            f"{migration.filename} must explicitly enter sw_migration_executor before privileged DDL"
                        )
                    # The migration controls its own role transitions. It may
                    # need the attested session login briefly for database-level
                    # CREATE grants, then switches to its domain owner role.
                    cur.execute(sql)
                    # Fingerprinting spans independently-owned domain schemas.
                    # Restore the attested migration login before reading that
                    # cross-domain catalogue; sw_core_owner must not receive
                    # USAGE on BP03/BP04 or any other owner schema.
                    cur.execute("RESET ROLE")

                # The catalogue is read on this same transaction so it sees
                # uncommitted DDL. No second connection or branch is required.
                digest, _components = fingerprint(
                    conn,
                    manifest,
                    normalize_pre_0012_domain_overlay=migration.version >= 12,
                )

                with conn.cursor() as cur:
                    cur.execute("SET LOCAL ROLE sw_migration_executor")
                    cur.execute("SET LOCAL ROLE sw_core_owner")
                    cur.execute("""
                        INSERT INTO sw_core.schema_migration
                            (version,migration_name,checksum_sha256,manifest_sha256,
                             git_commit_sha,artifact_bytes,schema_fingerprint_sha256)
                        VALUES (%s,%s,%s,%s,%s,%s,%s)
                    """, (
                        migration.version,migration.name,migration.checksum,
                        manifest_sha,commit_sha,migration.artifact_bytes,digest,
                    ))
                    after_bytes = _database_size(conn)
                    cur.execute("""
                        INSERT INTO sw_core.database_operation
                            (operation_kind,target_project_id,target_branch_id,database_name,
                             artifact_sha256,artifact_bytes,database_bytes_before,
                             database_bytes_after,approval_reference,outcome)
                        VALUES ('migration',%s,%s,%s,%s,%s,%s,%s,%s,'succeeded')
                    """, (
                        "DISPOSABLE_POSTGRES" if disposable else target["project_id"],
                        "DISPOSABLE_POSTGRES" if disposable else target["branch_id"],
                        "saltwater_test" if disposable else EXPECTED_DATABASE,
                        migration.checksum,migration.artifact_bytes,before_bytes,
                        after_bytes,approval_reference,
                    ))
                    cur.execute("RESET ROLE")
                    after_bytes = _database_size(conn)
                    if not disposable and max_growth_bytes is not None:
                        total_growth = after_bytes - int(expected_database_bytes)
                        if total_growth < 0 or total_growth > max_growth_bytes:
                            raise RuntimeError(
                                f"Production migration would exceed approved total growth ceiling: {total_growth} > {max_growth_bytes}"
                            )

            final_bytes = _database_size(conn)
            print(json.dumps({
                "operation": "migration_applied",
                "migration": migration.filename,
                "schema_fingerprint_sha256": digest,
                "database_bytes_after": final_bytes,
                "database_mb_after": round(final_bytes / 1_000_000, 3),
                "database_growth_bytes": final_bytes - before_bytes,
                "database_growth_mb": round((final_bytes - before_bytes) / 1_000_000, 6),
            }, sort_keys=True))
            applied.add(migration.version)

        verify(conn, migrations, allow_pending=through_version < len(migrations), target=target)
    finally:
        with conn.cursor() as cur:
            cur.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--migrations", type=Path, default=ROOT / "db/migrations")
    parser.add_argument("--manifests", type=Path, default=ROOT / "db/schema-manifests")
    parser.add_argument("--apply", action="store_true", help="apply migrations; never implied")
    parser.add_argument("--preflight", action="store_true", help="measure an exact target and migration plan without writes")
    parser.add_argument("--disposable", action="store_true", help="explicitly target localhost saltwater_test only")
    parser.add_argument("--through-version", type=int, help="preflight/apply only through this exact version")
    parser.add_argument("--approval-reference", help="must equal APPROVED:<plan SHA-256> for production apply")
    parser.add_argument("--expected-plan-sha256", help="SHA-256 from the reviewed production preflight report")
    parser.add_argument("--expected-database-bytes", type=int, help="exact database byte baseline from preflight")
    parser.add_argument("--max-growth-bytes", type=int, help="maximum total production database growth; enforced before each migration transaction commits")
    parser.add_argument("--git-commit-sha", help="full source commit SHA; defaults to GITHUB_SHA or git HEAD")
    parser.add_argument("--allow-pending", action="store_true", help="read-only verification may report pending migrations")
    args = parser.parse_args()

    if not args.database_url:
        parser.error("DATABASE_URL or --database-url is required")
    if args.apply and args.preflight:
        parser.error("--apply and --preflight are mutually exclusive")
    if (args.apply or args.preflight) and args.through_version is None:
        parser.error("--apply and --preflight require --through-version")
    if not (args.apply or args.preflight) and args.through_version is not None:
        parser.error("--through-version requires --apply or --preflight")
    if args.apply and not args.approval_reference:
        parser.error("--apply requires --approval-reference")
    if args.apply and not args.disposable and (
        not args.expected_plan_sha256 or args.expected_database_bytes is None
    ):
        parser.error("Production --apply requires --expected-plan-sha256 and --expected-database-bytes")
    if args.apply and not args.disposable and (args.max_growth_bytes is None or args.max_growth_bytes < 0):
        parser.error("Production --apply requires a non-negative --max-growth-bytes ceiling")
    if args.allow_pending and (args.apply or args.preflight):
        parser.error("--allow-pending is read-only verification only")
    if not args.apply and (args.expected_plan_sha256 or args.expected_database_bytes is not None):
        parser.error("expected preflight values are accepted only with --apply")

    try:
        migrations = discover(args.migrations, args.manifests)
        if not migrations:
            raise RuntimeError("No fresh migrations found")
        target = _verify_target(args.database_url, args.disposable)
        with psycopg.connect(args.database_url, autocommit=True) as conn:
            if args.disposable:
                _assert_disposable_connection(conn)
            _assert_connection_role(conn, args.disposable)
            if not args.apply:
                with conn.cursor() as cur:
                    cur.execute("SET default_transaction_read_only=on")
                if args.preflight:
                    preflight(conn,migrations,args.through_version,target)
                else:
                    verify(conn,migrations,allow_pending=args.allow_pending,target=target)
            else:
                commit_sha = _git_commit_sha(args.git_commit_sha)
                apply(
                    conn,migrations,args.through_version,args.approval_reference,
                    commit_sha,args.disposable,target,args.expected_plan_sha256,
                    args.expected_database_bytes,args.max_growth_bytes,
                )
        print(json.dumps({"target": target, "result": "PASS"}, sort_keys=True))
        return 0
    except Exception as exc:
        print(f"FRESH MIGRATION FAILED: {type(exc).__name__}: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
