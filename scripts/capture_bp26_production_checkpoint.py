#!/usr/bin/env python3
"""Capture one idempotent BP26/BP38 production domain-manifest checkpoint."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path
from uuid import UUID

import psycopg

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from runtime.recovery import CheckpointSource


def main() -> int:
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    source = CheckpointSource(
        environment="production",
        project="saltwater",
        branch="production",
        database="neondb",
        actor_ref=os.environ.get(
            "BP26_CHECKPOINT_ACTOR_REF",
            "npc-director:bp26-production-checkpoint",
        ),
        approval_ref=os.environ.get(
            "BP26_CHECKPOINT_APPROVAL_REF",
            "BP26-BP39-DOMAIN-CHECKPOINT-2026-12-28-V2",
        ),
    )
    source.validate()

    with psycopg.connect(dsn, autocommit=True) as conn:
        conn.execute("SET ROLE sw_runtime_owner")
        existing = conn.execute(
            """
            SELECT checkpoint_id
            FROM sw_runtime.checkpoint_manifest
            WHERE source_environment=%s AND source_project=%s
              AND source_branch=%s AND source_database=%s
              AND actor_ref=%s AND approval_ref=%s
            ORDER BY created_at DESC,checkpoint_id
            LIMIT 1
            """,
            (
                source.environment, source.project, source.branch,
                source.database, source.actor_ref, source.approval_ref,
            ),
        ).fetchone()
        if existing:
            checkpoint_id = existing[0]
            reused = True
        else:
            with conn.transaction():
                conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
                checkpoint_id = conn.execute(
                    """
                    SELECT sw_runtime.capture_checkpoint_manifest(%s,%s,%s,%s,%s,%s)
                    """,
                    (
                        source.environment, source.project, source.branch,
                        source.database, source.actor_ref, source.approval_ref,
                    ),
                ).fetchone()[0]
            reused = False

        with conn.transaction():
            conn.execute("SET TRANSACTION ISOLATION LEVEL REPEATABLE READ")
            capture_report = conn.execute(
                "SELECT sw_runtime.capture_domain_record_manifest(%s)",
                (checkpoint_id,),
            ).fetchone()[0]
            if isinstance(capture_report, str):
                capture_report = json.loads(capture_report)
            domain_report = conn.execute(
                "SELECT sw_runtime.validate_domain_record_manifest(%s)",
                (checkpoint_id,),
            ).fetchone()[0]
            if isinstance(domain_report, str):
                domain_report = json.loads(domain_report)
            if not isinstance(domain_report, dict) or domain_report.get("status") != "pass":
                raise RuntimeError(f"BP39 domain-record manifest did not validate: {domain_report!r}")
            technical_report = conn.execute(
                "SELECT sw_runtime.validate_checkpoint_manifest(%s)",
                (checkpoint_id,),
            ).fetchone()[0]
            if isinstance(technical_report, str):
                technical_report = json.loads(technical_report)
            if not isinstance(technical_report, dict) or technical_report.get("valid") is not True:
                raise RuntimeError(f"BP39 technical checkpoint gates did not validate: {technical_report!r}")
            group_count = conn.execute(
                "SELECT count(*) FROM sw_runtime.checkpoint_domain_record_manifest WHERE checkpoint_id=%s",
                (checkpoint_id,),
            ).fetchone()[0]
            if group_count != 16:
                raise RuntimeError(f"expected 16 registered record-type groups, found {group_count}")
            bp26_rows = conn.execute(
                """
                SELECT record_type,record_count,content_digest
                FROM sw_runtime.checkpoint_domain_record_manifest
                WHERE checkpoint_id=%s AND owner_domain='custody'
                  AND record_type IN ('custody.episode','custody.handover_offer')
                ORDER BY record_type
                """,
                (checkpoint_id,),
            ).fetchall()
            expected = [
                ("custody.episode", 0, "d41d8cd98f00b204e9800998ecf8427e"),
                ("custody.handover_offer", 0, "d41d8cd98f00b204e9800998ecf8427e"),
            ]
            if bp26_rows != expected:
                raise RuntimeError(f"BP26 checkpoint record groups differ from expected empty state: {bp26_rows!r}")
            bp28_rows = conn.execute(
                """
                SELECT record_type,record_count,content_digest
                FROM sw_runtime.checkpoint_domain_record_manifest
                WHERE checkpoint_id=%s AND owner_domain='courts'
                  AND record_type='court.proceeding'
                """,
                (checkpoint_id,),
            ).fetchall()
            bp29_rows = conn.execute(
                """
                SELECT record_type,record_count,content_digest
                FROM sw_runtime.checkpoint_domain_record_manifest
                WHERE checkpoint_id=%s AND owner_domain='corrections'
                  AND record_type='sentence.execution'
                """,
                (checkpoint_id,),
            ).fetchall()
            empty_digest = "d41d8cd98f00b204e9800998ecf8427e"
            if bp28_rows != [("court.proceeding", 0, empty_digest)]:
                raise RuntimeError(f"BP28 court checkpoint group differs from expected empty state: {bp28_rows!r}")
            if bp29_rows != [("sentence.execution", 0, empty_digest)]:
                raise RuntimeError(f"BP29 sentence checkpoint group differs from expected empty state: {bp29_rows!r}")
            meta = conn.execute(
                """
                SELECT source_environment,source_project,source_branch,source_database,
                       schema_watermark,runtime_state,player_present,world_tick,
                       population_count,business_count,validation_state,actor_ref,approval_ref
                FROM sw_runtime.checkpoint_manifest WHERE checkpoint_id=%s
                """,
                (checkpoint_id,),
            ).fetchone()
            custody_records = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record WHERE owner_domain='custody'"
            ).fetchone()[0]
            court_records = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record WHERE owner_domain='courts'"
            ).fetchone()[0]
            sentence_records = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record WHERE owner_domain='corrections'"
            ).fetchone()[0]
            if custody_records != 0 or court_records != 0 or sentence_records != 0:
                raise RuntimeError("production custody, court or sentence records appeared during the empty-state checkpoint")
            if meta is None or meta[0:4] != ("production","saltwater","production","neondb"):
                raise RuntimeError(f"checkpoint source identity mismatch: {meta!r}")
            if meta[4:10] != (22,0,False,0,9500,0) or meta[10] != "validated":
                raise RuntimeError(f"opening-world checkpoint did not validate at schema 22: {meta!r}")

    print(json.dumps({
        "status": "pass",
        "checkpoint_id": str(checkpoint_id),
        "reused_existing_checkpoint": reused,
        "capture_report": capture_report,
        "domain_manifest_report": domain_report,
        "technical_checkpoint_report": technical_report,
        "registered_record_type_groups": group_count,
        "bp26_record_groups": [
            {"record_type": row[0], "record_count": row[1], "content_digest": row[2]}
            for row in bp26_rows
        ],
        "custody_records": custody_records,
        "court_records": court_records,
        "sentence_execution_records": sentence_records,
        "checkpoint_source": {
            "environment": meta[0], "project": meta[1], "branch": meta[2],
            "database": meta[3], "schema_watermark": meta[4],
            "runtime_state": meta[5], "player_present": meta[6],
            "world_tick": meta[7], "population_count": meta[8],
            "business_count": meta[9], "validation_state": meta[10],
            "actor_ref": meta[11], "approval_ref": meta[12],
        },
        "full_bp39_technical_checkpoint_validation": "pass",
    }, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
