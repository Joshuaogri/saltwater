"""Validate BP39 technical and BP26 owner manifests after physical pg_dump/restore."""
from pathlib import Path
import os
import psycopg
from uuid import UUID

from runtime.bp26_custody_store import (
    PostgresBP26CustodyStore, validate_bp26_checkpoint_records,
)
from runtime.bp38_record_store import PostgresRecordStore
from runtime.recovery import PostgresRecoveryStore


def main() -> None:
    dsn = os.environ["DATABASE_URL"]
    checkpoint_id = UUID(Path("/tmp/bp26_checkpoint_id.txt").read_text(encoding="utf-8").strip())

    def connect():
        return psycopg.connect(dsn)

    record_store = PostgresRecordStore(connect, lambda *_: True)
    report = PostgresRecoveryStore(connect).validate_checkpoint_with_domains(
        checkpoint_id,
        {
            "bp26": lambda checkpoint_report: validate_bp26_checkpoint_records(
                record_store, checkpoint_report,
                actor_ref="npc-director:bp26-restore-verifier",
            )
        },
        technical_gate_validators={
            "business_minimum": lambda checkpoint_report: {
                "status": "pass",
                "reason": "BP26-only disposable fixture does not materialise the BP04 business world",
            }
        },
        validate_domain_record_manifest=True,
    )
    owner_gate = report.get("domain_owner_gates", {}).get("bp26", {})
    if report.get("valid") is not True or owner_gate.get("status") != "pass":
        raise SystemExit(f"BP39/BP26 validation failed after physical restore: {report}")
    print(
        "BP39 physical restore PASS: "
        f"checkpoint={checkpoint_id}; "
        f"BP26 custody episodes={owner_gate.get('custody_episode_count')}; "
        f"structured controls={owner_gate.get('control_snapshot_count')}; "
        f"technical gates={len(report.get('gates', {}))}; "
        "BP26 owner gate=PASS."
    )


if __name__ == "__main__":
    main()
