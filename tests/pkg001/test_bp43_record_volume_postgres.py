"""Disposable PostgreSQL record-volume acceptance for BP43 scale testing."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp38_record_store import PostgresRecordStore, RecordStoreError


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP43RecordVolumePostgresTests(unittest.TestCase):
    def test_1000_canonical_records_and_events_are_created_listed_and_replay_safe(self):
        prefix = uuid4().hex
        actor = "npc-director:bp43-record-scale"
        store = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor_ref, action, resource, purpose: True,
        )
        record_type = f"qa.scale.{prefix}"
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            conn.execute(
                """
                INSERT INTO sw_core.record_schema_contract(
                    owner_domain,record_type,schema_version,owning_blueprint,
                    required_payload_fields,required_any_fields,sensitivity,
                    max_payload_bytes,source_required,contract_note
                )
                VALUES ('bp43',%s,1,'BP-43','["sequence","category"]'::jsonb,
                        '[]'::jsonb,'ordinary',4096,true,
                        'BP43 disposable 1,000-record volume acceptance')
                """,
                (record_type,),
            )
        records = []
        for index in range(1000):
            records.append(store.create_record(
                owner_domain="bp43",
                record_type=record_type,
                schema_version=1,
                payload={"sequence": index, "category": "scale_acceptance"},
                references=[f"case:BP43-SCALE-{prefix}-{index:04d}"],
                source_ref=f"source:BP43-SCALE-{prefix}-{index:04d}",
                actor_ref=actor,
                authorization_actor_ref=actor,
                recorded_tick=1000 + index,
                idempotency_key=f"bp43:record-scale:{prefix}:{index:04d}",
            ))

        self.assertEqual(len(records), 1000)
        self.assertEqual(len({record.record_id for record in records}), 1000)
        listed = store.list_records("bp43", record_type, actor_ref=actor)
        self.assertEqual(len(listed), 1000)
        found = store.find_by_reference(
            f"case:BP43-SCALE-{prefix}-0500", actor_ref=actor,
        )
        self.assertEqual(len(found), 1)
        self.assertEqual(found[0].record_id, records[500].record_id)

        replay = store.create_record(
            owner_domain="investigations",
            record_type=record_type,
            schema_version=1,
            payload={"sequence": 500, "category": "scale_acceptance"},
            references=[f"case:BP43-SCALE-{prefix}-0500"],
            source_ref=f"source:BP43-SCALE-{prefix}-0500",
            actor_ref=actor,
            authorization_actor_ref=actor,
            recorded_tick=1500,
            idempotency_key=f"bp43:record-scale:{prefix}:0500",
        )
        self.assertEqual(replay.record_id, records[500].record_id)
        with self.assertRaises(RecordStoreError):
            store.create_record(
                owner_domain="investigations",
                record_type=record_type,
                schema_version=1,
                payload={"sequence": 500, "category": "conflicting_replay"},
                references=[f"case:BP43-SCALE-{prefix}-0500"],
                source_ref=f"source:BP43-SCALE-{prefix}-0500",
                actor_ref=actor,
                authorization_actor_ref=actor,
                recorded_tick=1500,
                idempotency_key=f"bp43:record-scale:{prefix}:0500",
            )

        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            record_count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record WHERE owner_domain='bp43' AND idempotency_key LIKE %s",
                (f"bp43:record-scale:{prefix}:%",),
            ).fetchone()[0]
            event_count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event e JOIN sw_core.canonical_record r ON r.record_id=e.record_id WHERE r.owner_domain='bp43' AND e.idempotency_key LIKE %s",
                (f"bp43:record-scale:{prefix}:%",),
            ).fetchone()[0]
        self.assertEqual(record_count, 1000)
        self.assertEqual(event_count, 1000)


if __name__ == "__main__":
    unittest.main()
