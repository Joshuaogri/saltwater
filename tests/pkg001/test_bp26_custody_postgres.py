"""Disposable PostgreSQL restart integration for BP26 custody episodes and owner validation and physical restore."""
import os
import unittest
from uuid import uuid4

import psycopg

from runtime.bp26_custody_detention import receive_handover, record_welfare_check, record_control
from runtime.bp26_custody_store import validate_bp26_checkpoint_records
from runtime.bp26_custody_store import PostgresBP26CustodyStore
from runtime.bp38_record_store import PostgresRecordStore


@unittest.skipUnless(os.environ.get("BP26_POSTGRES_INTEGRATION") == "1",
                     "requires isolated BP26 disposable PostgreSQL workflow")
class BP26PostgresIntegrationTests(unittest.TestCase):
    def test_restart_restore_and_version_history(self):
        dsn=os.environ["DATABASE_URL"]
        actor="player:bp26-postgres-integration"
        def connect():
            return psycopg.connect(dsn)
        suffix=uuid4().hex
        custody_id=f"CU-{suffix}"
        first=PostgresBP26CustodyStore(PostgresRecordStore(connect,lambda *_: True))
        record=receive_handover(
            custody_id=custody_id,case_ref="CASE-PG",arrest_ref="AR-PG",
            person_ref="PERSON-PG",facility_ref="FAC-PG",cell_ref="CELL-PG",
            receiving_npc_ref="npc-director:booking-officer",arrest_status="COMPLETED",
            actor_ref="npc-director:receiving-officer",tick=1,
            event_id=f"{custody_id}:received")
        first.save(record,actor_ref=actor)
        record=record_welfare_check(
            record,check_id=f"WC-{suffix}",status="COMPLETED",
            actor_ref="npc-director:detention-officer",tick=2,
            event_id=f"{custody_id}:check",note="Routine welfare check")
        record = record_control(
            record, control_kind="CLOCK", payload={"start_tick": 1},
            actor_ref="npc-director:detention-officer", tick=2,
            event_id=f"{custody_id}:clock",
        )
        first.save(record,actor_ref=actor)
        restored=PostgresBP26CustodyStore(PostgresRecordStore(connect,lambda *_: True))
        self.assertEqual(restored.get(custody_id,actor_ref=actor),record)
        self.assertEqual(len(restored.list(actor_ref=actor)),1)
        with connect() as conn:
            row=conn.execute("""
              SELECT count(*),max(version) FROM sw_core.canonical_record
              WHERE owner_domain='custody' AND record_type='custody.episode'
                AND references_json ? %s
            """,(first._reference(custody_id),)).fetchone()
        self.assertEqual(row,(2,2))
        owner_gate = validate_bp26_checkpoint_records(
            PostgresRecordStore(connect,lambda *_: True),
            {"gates":{"domain_record_manifest":{"status":"pass"}}},
            actor_ref=actor,
        )
        self.assertEqual(owner_gate["status"], "pass", owner_gate)
        self.assertEqual(owner_gate["custody_episode_count"], 1)
        self.assertEqual(owner_gate["control_snapshot_count"], 1)


if __name__ == "__main__":
    unittest.main()
