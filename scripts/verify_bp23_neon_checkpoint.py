#!/usr/bin/env python3
"""Read-only BP23 production checkpoint and owner-manifest verification."""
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

from runtime.bp23_evidence_store import validate_bp23_checkpoint_records
from runtime.bp22_crime_scene_store import validate_bp22_checkpoint_records
from runtime.recovery import PostgresRecoveryStore


SOURCE = {
    "source_environment": "production",
    "source_project": "saltwater",
    "source_branch": "main",
    "source_database": "neondb",
    "actor_ref": "system:bp23-neon-acceptance",
    "approval_ref": "APPROVED:BP23-NEON-END-TO-END-VALIDATION",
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
        return psycopg.connect(dsn, options="-c role=sw_runtime_owner")

    def connect_admin():
        return psycopg.connect(dsn)

    with connect_admin() as conn:
        conn.execute("SET TRANSACTION READ ONLY")
        row = conn.execute(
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
              )
            """
        ).fetchone()
        permissions = conn.execute(
            """
            SELECT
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
              has_table_privilege('sw_game_command','sw_core.canonical_record','SELECT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record','INSERT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record','UPDATE'),
              has_table_privilege('sw_game_command','sw_core.canonical_record','DELETE'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','SELECT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','INSERT'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','UPDATE'),
              has_table_privilege('sw_game_command','sw_core.canonical_record_event','DELETE'),
              has_table_privilege('sw_game_command','sw_auth.permission_grant','SELECT')
            FROM sw_auth.permission_grant
            """
        ).fetchone()
    if row is None:
        raise SystemExit("No tagged production BP23 acceptance checkpoint exists")
    if ledgers != (15, 13, 1, True):
        raise SystemExit(f"BP23 production migration ledgers/contracts are incomplete: {ledgers}")
    if permissions != (51, 8, 1, True, True, False, False, True, True, False, False, False):
        raise SystemExit(f"BP23 production permission inventory or append-only ACL is invalid: {permissions}")

    checkpoint_id = UUID(row[0])
    store = PostgresRecoveryStore(connect)
    checkpoint = store.validate_checkpoint(checkpoint_id)
    domain_manifest = store.validate_domain_record_manifest(checkpoint_id)
    bp22_owner = validate_bp22_checkpoint_records(connect, checkpoint)
    bp23_owner = validate_bp23_checkpoint_records(connect, checkpoint)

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
    if bp22_owner.get("status") != "pass":
        raise SystemExit("BP22 owner checkpoint validation failed: " + json.dumps(bp22_owner, sort_keys=True))
    if bp23_owner.get("status") != "pass":
        raise SystemExit("BP23 owner checkpoint validation failed: " + json.dumps(bp23_owner, sort_keys=True))

    result = {
        "result": "PASS",
        "checkpoint_id": str(checkpoint_id),
        "checkpoint_created_at": row[1].isoformat(),
        "checkpoint_validation_state": row[2],
        "world_tick": row[3],
        "schema_watermark": row[4],
        "production_ledgers": {
            "global": ledgers[0], "BP42": ledgers[1], "BP39": ledgers[2],
            "BP23_contract_installed": ledgers[3],
        },
        "bp42_permissions": {
            "bp23_scoped_grants": permissions[0],
            "bp38_canonical_record_grants": permissions[1],
            "evidence_gameplay_grants": permissions[2],
            "canonical_record_select": permissions[3],
            "canonical_record_insert": permissions[4],
            "canonical_record_update": permissions[5],
            "canonical_record_delete": permissions[6],
            "canonical_event_select": permissions[7],
            "canonical_event_insert": permissions[8],
            "canonical_event_update": permissions[9],
            "canonical_event_delete": permissions[10],
            "game_command_permission_catalogue_select": permissions[11],
        },
        "bp39_required_gates": {name: gates[name]["status"] for name in REQUIRED_BP39_GATES},
        "bp39_business_minimum_gate": gates.get("business_minimum", {}).get("status"),
        "bp39_overall_valid": checkpoint.get("valid"),
        "bp38_domain_record_manifest": domain_manifest,
        "bp22_owner_gate": bp22_owner,
        "bp23_owner_gate": bp23_owner,
        "scope_note": (
            "The BP39 business_minimum gate is reported separately; it belongs to "
            "the wider BP04 business-registry acceptance, not BP23 exhibit ownership."
        ),
        "read_only": True,
    }
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
