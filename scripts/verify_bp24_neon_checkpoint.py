#!/usr/bin/env python3
"""BP24 production checkpoint and owner-manifest verification; only BP39 validation state is updated."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path
from uuid import UUID

import psycopg

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from runtime.bp22_crime_scene_store import validate_bp22_checkpoint_records
from runtime.bp23_evidence_store import validate_bp23_checkpoint_records
from runtime.bp24_forensic_store import validate_bp24_checkpoint_records
from runtime.recovery import PostgresRecoveryStore


SOURCE = {
    "source_environment": "production",
    "source_project": "saltwater",
    "source_branch": "main",
    "source_database": "neondb",
    "actor_ref": "system:bp24-neon-acceptance",
    "approval_ref": "APPROVED:BP24-NEON-END-TO-END-VALIDATION",
}
REQUIRED_BP39_GATES = (
    "schema_watermark", "runtime_and_tick", "event_watermark", "event_work",
    "temporal_configuration", "population_cap", "manifest_identity",
    "structural_integrity", "append_only_history", "permission_hidden_truth",
    "player_absence_freeze", "evidence_identity",
)


def main() -> int:
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")

    def connect():
        # Authenticate with the Neon owner, set a writable session, then assume
        # the restricted runtime role. BP39's validation function updates only
        # checkpoint validation_state; domain records remain read-only.
        conn = psycopg.connect(dsn, autocommit=True)
        try:
            conn.execute("SET default_transaction_read_only=off")
            conn.execute("SET ROLE sw_runtime_owner")
            conn.autocommit = False
            return conn
        except Exception:
            conn.close()
            raise

    def connect_admin():
        return psycopg.connect(dsn, options="-c default_transaction_read_only=on")

    with connect_admin() as conn:
        conn.execute("SET TRANSACTION READ ONLY")
        checkpoint_row = conn.execute(
            """
            SELECT checkpoint_id::text,created_at,validation_state,world_tick,schema_watermark
            FROM sw_runtime.checkpoint_manifest
            WHERE source_environment=%(source_environment)s
              AND source_project=%(source_project)s
              AND source_branch=%(source_branch)s
              AND source_database=%(source_database)s
              AND actor_ref=%(actor_ref)s
              AND approval_ref=%(approval_ref)s
            ORDER BY created_at DESC
            LIMIT 1
            """,
            SOURCE,
        ).fetchone()
        ledgers = conn.execute(
            """
            SELECT
              (SELECT max(version) FROM sw_core.schema_migration),
              (SELECT max(version) FROM sw_auth.bp42_schema_migration),
              (SELECT max(version) FROM sw_runtime.bp39_schema_migration),
              EXISTS(
                SELECT 1 FROM sw_core.record_schema_contract
                WHERE owner_domain='evidence' AND record_type='exhibit.record'
                  AND schema_version=1 AND owning_blueprint='BP-23'
              ),
              EXISTS(
                SELECT 1 FROM sw_core.record_schema_contract
                WHERE owner_domain='forensics' AND record_type='examination.record'
                  AND schema_version=1 AND owning_blueprint='BP-24'
                  AND sensitivity='restricted' AND max_payload_bytes=65536
                  AND source_required
              )
            """
        ).fetchone()
        permissions = conn.execute(
            """
            SELECT
              count(*) FILTER (
                WHERE purpose LIKE 'bp24_forensics:%'
                  AND principal_kind='player' AND effect='allow'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
              ),
              count(*) FILTER (
                WHERE purpose LIKE 'canonical_record_%'
                  AND principal_kind='player' AND effect='allow'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
                  AND (
                    resource_pattern='record-set:forensics:examination.record'
                    OR resource_pattern LIKE 'record:forensics:examination.record:%'
                    OR resource_pattern='reference:bp24:examination:*'
                    OR resource_pattern='source:bp24:examination:*'
                  )
              ),
              count(*) FILTER (
                WHERE action='player.command.forensics' AND purpose='gameplay'
                  AND resource_pattern='player:*'
                  AND principal_kind='player' AND effect='allow'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
              ),
              count(*) FILTER (
                WHERE purpose LIKE 'bp23_evidence:%'
                  AND principal_kind='player' AND effect='allow'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
              ),
              count(*) FILTER (
                WHERE purpose LIKE 'canonical_record_%'
                  AND principal_kind='player' AND effect='allow'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
                  AND (
                    resource_pattern='record-set:evidence:exhibit.record'
                    OR resource_pattern LIKE 'record:evidence:exhibit.record:%'
                    OR resource_pattern='reference:bp23:exhibit:*'
                    OR resource_pattern='source:bp23:exhibit:*'
                  )
              ),
              count(*) FILTER (
                WHERE action='player.command.evidence' AND purpose='gameplay'
                  AND resource_pattern='player:*'
                  AND principal_kind='player' AND effect='allow'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
              ),
              count(*) FILTER (
                WHERE principal_kind='player' AND effect='allow'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
              ),
              count(*) FILTER (
                WHERE principal_kind='player' AND effect='allow'
                  AND purpose='gameplay'
                  AND policy_version='BP42-PLAYER-BASELINE-V1' AND revoked_at IS NULL
              ),
              count(*) FILTER (
                WHERE purpose LIKE 'bp24_forensics:%'
                  AND (resource_pattern ILIKE '%hidden_truth%' OR resource_pattern ILIKE '%hidden-truth%')
                  AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
              ),
              count(*) FILTER (
                WHERE action='forensic.read_field' AND purpose='forensic_review'
                  AND resource_pattern='forensic:*/field/*'
                  AND principal_kind='player' AND effect='allow' AND revoked_at IS NULL
              ),
              has_table_privilege('sw_game_command','sw_core.canonical_record','SELECT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record','INSERT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record','UPDATE'),
              has_table_privilege('sw_game_command','sw_core.canonical_record','DELETE'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','SELECT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','INSERT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','UPDATE'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','DELETE'),
              has_table_privilege('sw_game_command','sw_auth.permission_grant','SELECT'),
              (SELECT count(*) FROM sw_core.canonical_record
               WHERE owner_domain='forensics' AND record_type='examination.record')
            FROM sw_auth.permission_grant
            """
        ).fetchone()

    if checkpoint_row is None:
        raise SystemExit("No tagged production BP24 acceptance checkpoint exists")
    if ledgers != (16, 14, 1, True, True):
        raise SystemExit(f"BP24 production migration ledgers/contracts are incomplete: {ledgers}")
    expected_permissions = (
        49, 8, 1, 51, 8, 1, 217, 18, 0, 1,
        True, True, False, False, True, True, False, False, False, 0,
    )
    if permissions != expected_permissions:
        raise SystemExit(
            "BP24 production permission inventory, hidden-truth boundary, "
            f"record inventory or append-only ACL is invalid: {permissions}"
        )

    checkpoint_id = UUID(checkpoint_row[0])
    store = PostgresRecoveryStore(connect)
    checkpoint = store.validate_checkpoint(checkpoint_id)
    domain_manifest = store.validate_domain_record_manifest(checkpoint_id)
    bp22_owner = validate_bp22_checkpoint_records(connect, checkpoint)
    bp23_owner = validate_bp23_checkpoint_records(connect, checkpoint)
    bp24_owner = validate_bp24_checkpoint_records(connect, checkpoint)

    gates = checkpoint.get("gates", {})
    failed_required = {
        name: gates.get(name, {}).get("status")
        for name in REQUIRED_BP39_GATES
        if gates.get(name, {}).get("status") != "pass"
    }
    if failed_required:
        raise SystemExit("BP39 required checkpoint gates failed: " + json.dumps(failed_required, sort_keys=True))
    if domain_manifest.get("status") != "pass":
        raise SystemExit("BP38 domain-record manifest failed: " + json.dumps(domain_manifest, sort_keys=True))
    for owner, report in (("BP22", bp22_owner), ("BP23", bp23_owner), ("BP24", bp24_owner)):
        if report.get("status") != "pass":
            raise SystemExit(f"{owner} owner checkpoint validation failed: " + json.dumps(report, sort_keys=True))

    restore_report = store.validate_checkpoint_with_domains(
        checkpoint_id,
        domain_validators={
            "BP22": lambda report: validate_bp22_checkpoint_records(connect, report),
            "BP23": lambda report: validate_bp23_checkpoint_records(connect, report),
            "BP24": lambda report: validate_bp24_checkpoint_records(connect, report),
        },
        validate_domain_record_manifest=True,
    )
    owner_gates = restore_report.get("domain_owner_gates", {})
    failed_owner_gates = {
        owner: result.get("status")
        for owner, result in owner_gates.items()
        if result.get("status") != "pass"
    }
    if failed_owner_gates:
        raise SystemExit("BP39 restore owner validation failed: " + json.dumps(failed_owner_gates, sort_keys=True))
    if restore_report.get("gates", {}).get("domain_record_manifest", {}).get("status") != "pass":
        raise SystemExit("BP39 restore BP38 manifest validation failed")

    result = {
        "result": "PASS",
        "checkpoint_id": str(checkpoint_id),
        "checkpoint_created_at": checkpoint_row[1].isoformat(),
        "checkpoint_validation_state": checkpoint_row[2],
        "world_tick": checkpoint_row[3],
        "schema_watermark": checkpoint_row[4],
        "production_ledgers": {
            "global": ledgers[0], "BP42": ledgers[1], "BP39": ledgers[2],
            "BP23_contract_installed": ledgers[3],
            "BP24_contract_installed": ledgers[4],
        },
        "bp42_permissions": {
            "bp24_scoped_grants": permissions[0],
            "bp24_bp38_canonical_record_grants": permissions[1],
            "forensics_gameplay_grants": permissions[2],
            "bp23_scoped_grants": permissions[3],
            "bp23_bp38_canonical_record_grants": permissions[4],
            "evidence_gameplay_grants": permissions[5],
            "active_player_allow_grants": permissions[6],
            "gameplay_grants": permissions[7],
            "bp24_hidden_truth_grants": permissions[8],
            "forensic_field_read_grants": permissions[9],
            "canonical_record_select": permissions[10],
            "canonical_record_insert": permissions[11],
            "canonical_record_update": permissions[12],
            "canonical_record_delete": permissions[13],
            "canonical_event_select": permissions[14],
            "canonical_event_insert": permissions[15],
            "canonical_event_update": permissions[16],
            "canonical_event_delete": permissions[17],
            "game_command_permission_catalogue_select": permissions[18],
        },
        "bp24_examination_records": permissions[19],
        "bp39_required_gates": {name: gates[name]["status"] for name in REQUIRED_BP39_GATES},
        "bp39_business_minimum_gate": gates.get("business_minimum", {}).get("status"),
        "bp39_overall_valid": checkpoint.get("valid"),
        "bp38_domain_record_manifest": domain_manifest,
        "bp22_owner_gate": bp22_owner,
        "bp23_owner_gate": bp23_owner,
        "bp24_owner_gate": bp24_owner,
        "bp39_restore_owner_gates": owner_gates,
        "scope_note": (
            "BP24 forensic examination records are installed without importing fictional "
            "exhibits or examinations. BP39 business_minimum remains a separate BP04 "
            "business-registry gate."
        ),
        "read_only_domain_records": True,
        "bp39_validation_state_updated": True,
    }
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
