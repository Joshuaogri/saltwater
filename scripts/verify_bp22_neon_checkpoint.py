#!/usr/bin/env python3
"""Verify BP22's installed Neon records against a real BP39 checkpoint.

This is a read-only owner check. It reuses the latest explicitly tagged
production checkpoint and does not create or alter gameplay records.
"""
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
from runtime.recovery import PostgresRecoveryStore


SOURCE = {
    "source_environment": "production",
    "source_project": "saltwater",
    "source_branch": "main",
    "source_database": "neondb",
    "bp22_actor_ref": "system:bp22-neon-acceptance",
    "bp22_approval_ref": "APPROVED:BP22-NEON-END-TO-END-VALIDATION",
    "bp23_actor_ref": "system:bp23-neon-acceptance",
    "bp23_approval_ref": "APPROVED:BP23-NEON-END-TO-END-VALIDATION",
}
REQUIRED_BP39_GATES = (
    "schema_watermark",
    "runtime_and_tick",
    "event_watermark",
    "event_work",
    "temporal_configuration",
    "population_cap",
    "manifest_identity",
    "structural_integrity",
    "append_only_history",
    "permission_hidden_truth",
    "player_absence_freeze",
    "evidence_identity",
)


def main() -> int:
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")

    def connect():
        # Select the BP39 owner role at connection startup, before a transaction
        # begins, so the adapter can set REPEATABLE READ as its first statement.
        return psycopg.connect(dsn, options="-c role=sw_runtime_owner")

    with connect() as conn:
        conn.execute("SET TRANSACTION READ ONLY")
        row = conn.execute(
            """
            SELECT checkpoint_id::text,created_at,validation_state,world_tick,schema_watermark
            FROM sw_runtime.checkpoint_manifest
            WHERE source_environment=%(source_environment)s
              AND source_project=%(source_project)s
              AND source_branch=%(source_branch)s
              AND source_database=%(source_database)s
              AND (
                (actor_ref=%(bp22_actor_ref)s AND approval_ref=%(bp22_approval_ref)s)
                OR (actor_ref=%(bp23_actor_ref)s AND approval_ref=%(bp23_approval_ref)s)
              )
            ORDER BY created_at DESC
            LIMIT 1
            """,
            SOURCE,
        ).fetchone()
    if row is None:
        raise SystemExit("No tagged production BP22/BP23 acceptance checkpoint exists")

    checkpoint_id = UUID(row[0])
    store = PostgresRecoveryStore(connect)
    checkpoint = store.validate_checkpoint(checkpoint_id)
    domain_manifest = store.validate_domain_record_manifest(checkpoint_id)
    owner_gate = validate_bp22_checkpoint_records(connect, checkpoint)

    gates = checkpoint.get("gates", {})
    failed_required = {
        name: gates.get(name, {}).get("status")
        for name in REQUIRED_BP39_GATES
        if gates.get(name, {}).get("status") != "pass"
    }
    if failed_required:
        raise SystemExit(
            "BP39 required checkpoint gates failed: "
            + json.dumps(failed_required, sort_keys=True)
        )
    if domain_manifest.get("status") != "pass":
        raise SystemExit("BP38 domain-record manifest did not validate: "
                         + json.dumps(domain_manifest, sort_keys=True))
    if owner_gate.get("status") != "pass":
        raise SystemExit("BP22 owner checkpoint validation failed: "
                         + json.dumps(owner_gate, sort_keys=True))

    result = {
        "result": "PASS",
        "checkpoint_id": str(checkpoint_id),
        "checkpoint_created_at": row[1].isoformat(),
        "checkpoint_validation_state": row[2],
        "world_tick": row[3],
        "schema_watermark": row[4],
        "bp39_required_gates": {name: gates[name]["status"] for name in REQUIRED_BP39_GATES},
        "bp39_business_minimum_gate": gates.get("business_minimum", {}).get("status"),
        "bp39_overall_valid": checkpoint.get("valid"),
        "bp38_domain_record_manifest": domain_manifest,
        "bp22_owner_gate": owner_gate,
        "scope_note": (
            "The BP39 business_minimum gate is reported separately; it belongs to "
            "the wider BP04 business-registry acceptance, not BP22 crime-scene ownership."
        ),
        "read_only": True,
    }
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
