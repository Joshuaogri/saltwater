"""Disposable PostgreSQL round-trip for BP27 durable legal referrals."""
import os
import unittest
from uuid import uuid4

import psycopg

from runtime.bp27_legal_processes import (
    create_referral, submit_referral, decide_referral,
    add_disclosure_reference, file_with_court,
)
from runtime.bp27_legal_store import PostgresBP27LegalStore
from runtime.bp38_record_store import PostgresRecordStore


@unittest.skipUnless(os.environ.get("BP27_POSTGRES_INTEGRATION") == "1",
                     "requires isolated BP27 disposable PostgreSQL workflow")
class BP27PostgresIntegrationTests(unittest.TestCase):
    def test_legal_referral_restart_round_trip_and_bp28_filing_reference(self):
        dsn = os.environ["DATABASE_URL"]
        actor = "player:bp27-postgres-integration"

        def connect():
            return psycopg.connect(dsn)

        records = PostgresRecordStore(connect, lambda *_: True)
        store = PostgresBP27LegalStore(records)
        referral_id = "LR-PG-" + uuid4().hex
        record = create_referral(
            referral_id=referral_id, case_ref="CASE-PG-1",
            person_ref="PERSON-PG-1", offence_ref="OFFENCE-PG-1",
            source_refs=("BP15:CASE-SOURCE:V1",), actor_ref="player",
            tick=1, event_id=referral_id + ":created",
            reason="Disposable PostgreSQL legal referral",
        )
        store.save(record, actor_ref=actor)
        record = submit_referral(
            record, actor_ref="player", tick=2,
            event_id=referral_id + ":submitted", reason="Submit to legal review",
        )
        store.save(record, actor_ref=actor)
        record = decide_referral(
            record, decision="CHARGE", decision_ref="DEC-PG-1",
            charge_ref="CHG-PG-1", actor_ref="npc-director:legal-officer",
            tick=3, event_id=referral_id + ":decision",
            reason="NPC legal officer authorises charge",
        )
        store.save(record, actor_ref=actor)
        record = add_disclosure_reference(
            record, source_ref="BP24:REPORT-PG:V2",
            actor_ref="npc-director:disclosure-clerk", tick=4,
            event_id=referral_id + ":disclosure", reason="Exact source version",
        )
        store.save(record, actor_ref=actor)
        record = file_with_court(
            record, court_ref="BP28:COURT-PG", filing_ref="FILING-PG",
            actor_ref="npc-director:prosecutor", tick=5,
            event_id=referral_id + ":filed", reason="Transmit authorised charge",
        )
        store.save(record, actor_ref=actor)

        restored = store.get(referral_id, actor_ref=actor)
        self.assertEqual(restored, record)
        self.assertEqual(restored.filing_ref, "FILING-PG")
        self.assertEqual(store.list(actor_ref=actor), (record,))
        reference = store.reference(referral_id)
        with connect() as conn:
            versions = conn.execute(
                "SELECT version FROM sw_core.canonical_record "
                "WHERE owner_domain='legal' AND record_type='legal.referral' "
                "AND references_json ? %s ORDER BY version", (reference,),
            ).fetchall()
            events = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event e "
                "JOIN sw_core.canonical_record r USING(record_id) "
                "WHERE r.owner_domain='legal' AND r.record_type='legal.referral' "
                "AND r.references_json ? %s", (reference,),
            ).fetchone()[0]
            filing = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record "
                "WHERE owner_domain='legal' AND record_type='legal.referral' "
                "AND references_json ? 'bp27:legal-filing:FILING-PG'",
            ).fetchone()[0]
        self.assertEqual([row[0] for row in versions], [1, 2, 3, 4, 5])
        self.assertEqual(events, 5)
        self.assertEqual(filing, 1)


if __name__ == "__main__":
    unittest.main()
