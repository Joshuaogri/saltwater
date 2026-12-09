"""BP38 real PostgreSQL adapter integration tests; disposable database only."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp38_record_store import PostgresRecordStore, RecordStoreError


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP38PostgresRecordStoreIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.store = PostgresRecordStore(lambda: psycopg.connect(os.environ["DATABASE_URL"]))
        self.key = f"bp38:create:{uuid4().hex}"
        self.source = f"source:bp18-{uuid4().hex}"
        self.case_ref = f"case:CASE-{uuid4().hex[:12].upper()}"

    def create(self, key=None, payload=None):
        return self.store.create_record(
            owner_domain="investigations", record_type="suspect.role", schema_version=1,
            payload=payload or {"role": "person_of_interest", "status": "unresolved"},
            references=[self.case_ref], source_ref=self.source,
            actor_ref="npc-director:investigations", recorded_tick=100,
            idempotency_key=key or self.key,
        )

    def test_create_replay_and_conflicting_idempotency_key(self):
        first = self.create()
        replay = self.create()
        self.assertEqual(first.record_id, replay.record_id)
        with self.assertRaisesRegex(RecordStoreError, "conflicts"):
            self.create(payload={"role": "different"})
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            count = conn.execute("SELECT count(*) FROM sw_core.canonical_record WHERE idempotency_key=%s", (self.key,)).fetchone()[0]
            events = conn.execute("SELECT count(*) FROM sw_core.canonical_record_event WHERE idempotency_key=%s", (self.key,)).fetchone()[0]
        self.assertEqual(count, 1)
        self.assertEqual(events, 1)

    def test_correction_is_append_only_and_replay_safe(self):
        original = self.create()
        kwargs = dict(
            payload={"role": "suspect", "status": "identified"},
            source_ref=f"source:correction-{uuid4().hex}", actor_ref="player",
            recorded_tick=101, reason="Source review corrected the role classification",
            idempotency_key=f"bp38:correct:{uuid4().hex}",
        )
        corrected = self.store.correct_record(original.record_id, **kwargs)
        replay = self.store.correct_record(original.record_id, **kwargs)
        self.assertEqual(corrected.record_id, replay.record_id)
        self.assertEqual(corrected.version, 2)
        self.assertEqual(corrected.supersedes_record_id, original.record_id)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute(
                "SELECT version,record_id,supersedes_record_id FROM sw_core.canonical_record "
                "WHERE record_id=%s OR supersedes_record_id=%s ORDER BY version",
                (original.record_id, original.record_id),
            ).fetchall()
            events = conn.execute(
                "SELECT event_type FROM sw_core.canonical_record_event "
                "WHERE record_id IN (%s,%s) ORDER BY recorded_tick,event_id",
                (original.record_id, corrected.record_id),
            ).fetchall()
        self.assertEqual([row[0] for row in rows], [1, 2])
        self.assertEqual(rows[1][2], original.record_id)
        self.assertEqual([row[0] for row in events], ["RECORD_CREATED", "RECORD_CORRECTED"])

    def test_creation_key_cannot_be_reused_for_correction(self):
        original = self.create()
        with self.assertRaisesRegex(RecordStoreError, "existing record event"):
            self.store.correct_record(
                original.record_id, payload={"role": "suspect"},
                source_ref=f"source:collision-{uuid4().hex}", actor_ref="player",
                recorded_tick=102, reason="Must not reuse creation key",
                idempotency_key=self.key,
            )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            count = conn.execute("SELECT count(*) FROM sw_core.canonical_record WHERE idempotency_key=%s", (self.key,)).fetchone()[0]
        self.assertEqual(count, 1)

    def test_conflicting_correction_key_is_rejected_without_extra_version(self):
        original = self.create()
        key = f"bp38:correction-conflict:{uuid4().hex}"
        first = dict(
            payload={"role": "suspect", "status": "reviewed"},
            source_ref=f"source:first-{uuid4().hex}", actor_ref="player",
            recorded_tick=103, reason="Initial correction", idempotency_key=key,
        )
        corrected = self.store.correct_record(original.record_id, **first)
        conflicting = dict(first)
        conflicting["payload"] = {"role": "suspect", "status": "different"}
        with self.assertRaisesRegex(RecordStoreError, "conflicts"):
            self.store.correct_record(original.record_id, **conflicting)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record WHERE record_id=%s OR supersedes_record_id=%s",
                (original.record_id, original.record_id),
            ).fetchone()[0]
        self.assertEqual(count, 2)
        self.assertEqual(corrected.version, 2)

    def test_database_rejects_update_and_delete_of_history(self):
        record = self.create()
        for statement in (
            "UPDATE sw_core.canonical_record SET recorded_tick=recorded_tick WHERE record_id=%s",
            "DELETE FROM sw_core.canonical_record WHERE record_id=%s",
        ):
            with self.subTest(statement=statement):
                with self.assertRaises(psycopg.Error):
                    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
                        conn.execute(statement, (record.record_id,))


if __name__ == "__main__":
    unittest.main()
