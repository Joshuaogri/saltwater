"""Disposable PostgreSQL integration for BP24 over the real BP38 canonical store.

Validates durable canonical versions and restart retrieval against PostgreSQL, not an in-memory substitute; this verifies the live PostgreSQL adapter in a disposable database. This test is only enabled against a disposable PostgreSQL service.
"""
import os
import unittest
from uuid import uuid4

import psycopg

from runtime.bp24_forensic_store import PostgresBP24ForensicStore
from runtime.bp38_record_store import PostgresRecordStore
from runtime.bp24_forensic_examination import correct_report
from tests.pkg001.test_bp24_forensic_store import full_examination


@unittest.skipUnless(os.environ.get("BP24_POSTGRES_INTEGRATION") == "1",
                     "requires the isolated BP24 disposable PostgreSQL workflow")
class BP24PostgresIntegrationTests(unittest.TestCase):
    def test_save_restore_append_only_correction_and_list(self):
        dsn = os.environ["DATABASE_URL"]
        actor = "player:bp24-postgres-integration"

        def connect():
            return psycopg.connect(dsn)

        records = PostgresRecordStore(connect, lambda *_: True)
        store = PostgresBP24ForensicStore(records)
        exam = full_examination()
        examination_id = "FX-PG-" + uuid4().hex
        from dataclasses import replace
        exam = replace(exam, examination_id=examination_id)

        store.save_examination(exam, actor_ref=actor)
        restored = store.get_examination(examination_id, actor_ref=actor)
        self.assertEqual(restored, exam)

        store.save_examination(exam, actor_ref=actor)
        reference = store._reference(examination_id)
        with connect() as conn:
            count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record "
                "WHERE owner_domain='forensics' AND record_type='examination.record' "
                "AND references_json ? %s",
                (reference,),
            ).fetchone()[0]
        self.assertEqual(count, 1, "identical save must be idempotent")

        corrected = correct_report(
            exam, report_id="R-1", correction_id="RC-PG-2",
            corrected_text="PostgreSQL-backed clarification.",
            reason="Disposable integration correction",
            source_ref="bp24:postgres-integration-source",
            actor_ref="player", tick=10, event_id="FX-PG:correction:10",
        )
        corrected = replace(corrected, examination_id=examination_id)
        store.save_examination(corrected, actor_ref=actor)
        self.assertEqual(store.get_examination(examination_id, actor_ref=actor), corrected)
        self.assertEqual(len(store.list_examinations(actor_ref=actor)), 1)

        with connect() as conn:
            versions = conn.execute(
                "SELECT version FROM sw_core.canonical_record "
                "WHERE owner_domain='forensics' AND record_type='examination.record' "
                "AND references_json ? %s ORDER BY version",
                (reference,),
            ).fetchall()
            events = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event e "
                "JOIN sw_core.canonical_record r USING(record_id) "
                "WHERE r.owner_domain='forensics' AND r.record_type='examination.record' "
                "AND r.references_json ? %s",
                (reference,),
            ).fetchone()[0]
        self.assertEqual([row[0] for row in versions], [1, 2])
        self.assertEqual(events, 2)


if __name__ == "__main__":
    unittest.main()
