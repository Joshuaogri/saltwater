"""Capture a BP39 checkpoint for the BP26-only disposable backup/restore acceptance.

This helper only connects to the workflow-provided disposable PostgreSQL DSN.\nThe BP37 pgcrypto dependency and BP35 owner handoff are prepared only in that disposable service.
"""
from pathlib import Path
import os
import psycopg

from runtime.recovery import CheckpointSource, PostgresRecoveryStore


def main() -> None:
    dsn = os.environ["DATABASE_URL"]

    def connect():
        return psycopg.connect(dsn)

    source = CheckpointSource(
        environment="disposable",
        project="saltwater",
        branch="bp26-bp39-owner-restore",
        database="saltwater_bp26_test",
        actor_ref="npc-director:bp39-bp26-test",
        approval_ref="BP26-BP39-DISPOSABLE-RESTORE",
    )
    checkpoint_id = PostgresRecoveryStore(connect).capture_checkpoint(source)
    Path("/tmp/bp26_checkpoint_id.txt").write_text(str(checkpoint_id), encoding="utf-8")
    print(f"Captured BP39 checkpoint {checkpoint_id} for BP26 disposable restore.")


if __name__ == "__main__":
    main()
