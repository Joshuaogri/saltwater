"""Verify BP26 canonical custody records and owner gate after physical pg_dump/restore.

This is a disposable-only recovery acceptance helper; it never writes production data.
"""
import os
import psycopg

from runtime.bp26_custody_store import (
    PostgresBP26CustodyStore, validate_bp26_checkpoint_records,
)
from runtime.bp38_record_store import PostgresRecordStore


def main() -> None:
    dsn = os.environ["DATABASE_URL"]

    def connect():
        return psycopg.connect(dsn)

    store = PostgresRecordStore(connect, lambda *_: True)
    rows = store.list_records(
        PostgresBP26CustodyStore.OWNER_DOMAIN,
        PostgresBP26CustodyStore.RECORD_TYPE,
        actor_ref="npc-director:bp26-restore-verifier",
    )
    if not rows:
        raise SystemExit("restored database contains no BP26 custody episodes")
    gate = validate_bp26_checkpoint_records(
        store,
        {"gates": {"domain_record_manifest": {"status": "pass"}}},
        actor_ref="npc-director:bp26-restore-verifier",
    )
    if gate.get("status") != "pass" or gate.get("custody_episode_count") != len(rows):
        raise SystemExit(f"BP26 owner validation failed after restore: {gate}")
    print(
        "BP26 physical PostgreSQL restore verified: "
        f"{len(rows)} custody episode(s), "
        f"{gate.get('control_snapshot_count')} structured control snapshot(s); "
        "BP26 owner gate PASS."
    )


if __name__ == "__main__":
    main()
