"""BP38 compact canonical-record contract tests; no database required."""
import unittest
from uuid import uuid4

from runtime.bp38_record_store import CanonicalRecord, InMemoryRecordStore, PostgresRecordStore, RecordStoreError


class BP38RecordStoreTests(unittest.TestCase):
    def setUp(self):
        self.store = InMemoryRecordStore()

    def create(self, **overrides):
        values = dict(
            owner_domain="police",
            record_type="incident.note",
            schema_version=1,
            payload={"text": "Caller reports a disturbance", "certainty": "claimed"},
            references=["case:CASE-1", "incident:INC-1"],
            source_ref="source:call-1",
            actor_ref="npc-director:dispatch",
            recorded_tick=10,
            idempotency_key="note:create:1",
        )
        values.update(overrides)
        return self.store.create_record(**values)

    def test_create_record_and_typed_references(self):
        record = self.create()
        self.assertEqual(record.version, 1)
        self.assertEqual(record.payload()["text"], "Caller reports a disturbance")
        self.assertEqual(record.references, ("case:CASE-1", "incident:INC-1"))

    def test_idempotent_create_returns_same_record(self):
        first = self.create()
        second = self.create()
        self.assertEqual(first.record_id, second.record_id)

    def test_idempotency_key_cannot_change_record_content(self):
        self.create()
        with self.assertRaisesRegex(RecordStoreError, "conflicts"):
            self.create(payload={"text": "different"})

    def test_correction_appends_version_and_preserves_original(self):
        original = self.create()
        corrected = self.store.correct_record(
            original.record_id,
            payload={"text": "Caller reports a disturbance near the station"},
            source_ref="source:call-correction-1",
            actor_ref="player",
            recorded_tick=12,
            reason="Corrected location wording from source review",
            idempotency_key="note:correct:1",
        )
        self.assertEqual(corrected.version, 2)
        self.assertEqual(corrected.supersedes_record_id, original.record_id)
        self.assertEqual(self.store.get_record(original.record_id).record_id, corrected.record_id)
        self.assertEqual(self.store.get_record(original.record_id, latest=False).payload(), original.payload())

    def test_correction_replay_is_idempotent(self):
        original = self.create()
        kwargs = dict(
            payload={"text": "corrected"},
            source_ref="source:correction-1",
            actor_ref="player",
            recorded_tick=11,
            reason="Correction",
            idempotency_key="correction:replay:1",
        )
        first = self.store.correct_record(original.record_id, **kwargs)
        second = self.store.correct_record(original.record_id, **kwargs)
        self.assertEqual(first.record_id, second.record_id)

    def test_correction_by_latest_version_keeps_one_canonical_chain(self):
        original = self.create()
        second = self.store.correct_record(
            original.record_id, payload={"text": "version two"},
            source_ref="source:correction-two", actor_ref="player",
            recorded_tick=11, reason="second version",
            idempotency_key="correction:chain:2",
        )
        third_kwargs = dict(
            payload={"text": "version three"},
            source_ref="source:correction-three", actor_ref="player",
            recorded_tick=12, reason="third version",
            idempotency_key="correction:chain:3",
        )
        third = self.store.correct_record(second.record_id, **third_kwargs)
        self.assertEqual(
            self.store.get_record(original.record_id).record_id, third.record_id
        )
        self.assertEqual(
            [item.version for item in self.store.get_history(original.record_id)],
            [1, 2, 3],
        )
        self.assertEqual(
            self.store.correct_record(second.record_id, **third_kwargs).record_id,
            third.record_id,
        )

    def test_correction_replay_rejects_changed_provenance_metadata(self):
        original = self.create()
        base = dict(
            payload={"text": "corrected"},
            source_ref="source:correction-1",
            actor_ref="player",
            recorded_tick=11,
            reason="Correction",
            idempotency_key="correction:strict-replay",
        )
        first = self.store.correct_record(original.record_id, **base)
        self.assertEqual(
            self.store.correct_record(original.record_id, **base).record_id,
            first.record_id,
        )
        changes = [
            {"source_ref": "source:other"},
            {"actor_ref": "npc-director:reviewer"},
            {"recorded_tick": 12},
            {"reason": "Different reason"},
        ]
        for change in changes:
            with self.subTest(change=change):
                conflicting = dict(base)
                conflicting.update(change)
                with self.assertRaisesRegex(RecordStoreError, "conflicts"):
                    self.store.correct_record(original.record_id, **conflicting)

    def test_correction_replay_rejects_changed_references(self):
        original = self.create()
        base = dict(
            payload={"text": "corrected"},
            source_ref="source:correction-refs",
            actor_ref="player",
            recorded_tick=11,
            reason="Correction",
            idempotency_key="correction:strict-refs",
        )
        first = self.store.correct_record(original.record_id, **base)
        self.assertEqual(
            self.store.correct_record(original.record_id, **base).record_id,
            first.record_id,
        )
        with self.assertRaisesRegex(RecordStoreError, "conflicts"):
            self.store.correct_record(
                original.record_id, **{**base, "references": ["case:OTHER"]}
            )

    def test_rejects_empty_npc_director_actor_reference(self):
        with self.assertRaisesRegex(RecordStoreError, "actor"):
            self.create(actor_ref="npc-director:")

    def test_correction_requires_existing_record_and_monotonic_tick(self):
        import uuid
        with self.assertRaisesRegex(RecordStoreError, "does not exist"):
            self.store.correct_record(
                uuid.uuid4(), payload={}, source_ref="source:x", actor_ref="player",
                recorded_tick=1, reason="x", idempotency_key="x",
            )
        record = self.create()
        with self.assertRaisesRegex(RecordStoreError, "cannot precede"):
            self.store.correct_record(
                record.record_id, payload={}, source_ref="source:y", actor_ref="player",
                recorded_tick=9, reason="x", idempotency_key="y",
            )

    def test_rejects_untyped_refs_and_duplicate_refs(self):
        with self.assertRaisesRegex(RecordStoreError, "typed namespace"):
            self.create(references=["CASE-1"])
        with self.assertRaisesRegex(RecordStoreError, "duplicate"):
            self.create(references=["case:1", "case:1"])

    def test_rejects_invalid_actor_and_non_json_payload(self):
        with self.assertRaisesRegex(RecordStoreError, "actor"):
            self.create(actor_ref="officer:42")
        with self.assertRaisesRegex(RecordStoreError, "JSON-compatible"):
            self.create(payload={"bad": object()})

    def test_record_payload_is_defensively_copied(self):
        record = self.create()
        returned = record.payload()
        returned["text"] = "mutated outside"
        self.assertEqual(self.store.get_record(record.record_id).payload()["text"],
                         "Caller reports a disturbance")

    def test_history_and_reference_lookup(self):
        record = self.create()
        self.store.correct_record(
            record.record_id, payload={"text": "corrected"},
            source_ref="source:correction", actor_ref="player", recorded_tick=11,
            reason="clarification", idempotency_key="history:correction",
        )
        history = self.store.get_history(record.record_id)
        self.assertEqual([item.version for item in history], [1, 2])
        self.assertEqual(len(self.store.events_for(record.record_id)), 2)
        self.assertEqual(len(self.store.find_by_reference("case:CASE-1")), 1)

    def test_payload_size_and_schema_version_are_bounded(self):
        with self.assertRaisesRegex(RecordStoreError, "64 KiB"):
            self.create(payload={"text": "x" * 70000})
        with self.assertRaisesRegex(RecordStoreError, "positive integer"):
            self.create(schema_version=0)


    def test_postgres_adapter_requires_explicit_connection_factory(self):
        with self.assertRaises(RecordStoreError):
            PostgresRecordStore(None, authorize=lambda *args: True)

    def test_postgres_adapter_requires_trusted_bp42_authorizer(self):
        with self.assertRaisesRegex(RecordStoreError, "BP42 authorizer"):
            PostgresRecordStore(lambda: None, authorize=None)

    def test_postgres_read_rechecks_record_source_and_projects_fields_and_references(self):
        from uuid import uuid4
        calls = []

        def authorize(actor, action, resource, purpose):
            calls.append((actor, action, resource, purpose))
            if resource.endswith("/field/secret"):
                return False
            if resource == "reference:person:private":
                return False
            return True

        store = PostgresRecordStore(lambda: None, authorize=authorize)
        record = CanonicalRecord(
            uuid4(), "investigations", "suspect.role", 1, 1,
            '{"name":"Witness A","secret":"protected"}',
            ("case:CASE-1", "person:private"), "source:bp18-1",
            "npc-director:investigations", 10, "record:test",
        )
        visible = store._require_read("player:1", record)
        self.assertEqual(visible.payload(), {"name": "Witness A"})
        self.assertEqual(visible.references, ("case:CASE-1",))
        self.assertIn(("player:1", "read", "source:bp18-1",
                       "canonical_record_source"), calls)
        scoped = f"record:{record.owner_domain}:{record.record_type}:{record.record_id}"
        self.assertIn(("player:1", "read", scoped,
                       "canonical_record_read"), calls)
        self.assertIn(("player:1", "read_field",
                       f"{scoped}/field/secret",
                       "canonical_record_field"), calls)

    def test_postgres_read_scopes_record_permission_to_owner_and_type(self):
        calls = []
        store = PostgresRecordStore(
            lambda: None,
            authorize=lambda actor, action, resource, purpose: (
                calls.append((actor, action, resource, purpose)) or True
            ),
        )
        record = CanonicalRecord(
            uuid4(), "police_personnel", "personnel.file", 1, 1,
            '{"application":{"decision_status":"pending"}}', ("academy-hr-queue:pending",),
            "source:recruitment", "player:1", 1, "application:1",
        )
        store._require_read("npc-director:main", record)
        self.assertIn((
            "npc-director:main", "read",
            f"record:police_personnel:personnel.file:{record.record_id}/academy-queue/pending",
            "canonical_record_read",
        ), calls)

    def test_postgres_create_requires_action_source_and_reference_grants_before_connecting(self):
        calls = []
        store = PostgresRecordStore(
            lambda: calls.append("connected"),
            authorize=lambda actor, action, resource, purpose: action != "create",
        )
        with self.assertRaisesRegex(RecordStoreError, "write access denied"):
            store.create_record(
                owner_domain="investigations", record_type="suspect.role",
                schema_version=1, payload={"role": "witness"},
                references=["case:CASE-1"], source_ref="source:bp18-1",
                actor_ref="npc-director:investigations",
                authorization_actor_ref="player:1", recorded_tick=1,
                idempotency_key="bp38:denied:create",
            )
        self.assertEqual(calls, [])

    def test_postgres_create_denies_unreadable_linked_reference_before_connecting(self):
        calls = []
        def authorize(actor, action, resource, purpose):
            return resource != "reference:case:CASE-1"
        store = PostgresRecordStore(lambda: calls.append("connected"), authorize=authorize)
        with self.assertRaisesRegex(RecordStoreError, "reference access denied"):
            store.create_record(
                owner_domain="investigations", record_type="suspect.role",
                schema_version=1, payload={"role": "witness"},
                references=["case:CASE-1"], source_ref="source:bp18-1",
                actor_ref="npc-director:investigations",
                authorization_actor_ref="player:1", recorded_tick=1,
                idempotency_key="bp38:denied:reference",
            )
        self.assertEqual(calls, [])

    def test_postgres_correction_denies_unreadable_existing_reference_before_connecting(self):
        calls = []
        def authorize(actor, action, resource, purpose):
            return resource != "reference:case:CASE-1"
        store = PostgresRecordStore(lambda: calls.append("connected"), authorize=authorize)
        with self.assertRaisesRegex(RecordStoreError, "reference access denied"):
            store.correct_record(
                uuid4(), payload={"role": "updated"},
                references=["case:CASE-1"], source_ref="source:bp18-2",
                actor_ref="player", authorization_actor_ref="player:1",
                recorded_tick=2, reason="correct", idempotency_key="bp38:deny:correct",
            )
        self.assertEqual(calls, [])

    def test_postgres_read_fails_when_source_permission_is_revoked(self):
        from uuid import uuid4
        def authorize(actor, action, resource, purpose):
            return resource != "source:bp18-2"
        store = PostgresRecordStore(lambda: None, authorize=authorize)
        record = CanonicalRecord(
            uuid4(), "investigations", "suspect.role", 1, 1,
            '{"name":"Witness B"}', (), "source:bp18-2",
            "npc-director:investigations", 10, "record:test-2",
        )
        with self.assertRaisesRegex(RecordStoreError, "source access denied"):
            store._require_read("player:1", record)

    def test_postgres_list_denial_happens_before_database_access(self):
        calls = []
        store = PostgresRecordStore(
            lambda: calls.append("connected"),
            authorize=lambda actor, action, resource, purpose: False,
        )
        with self.assertRaisesRegex(RecordStoreError, "access denied"):
            store.list_records("investigations", "suspect.role", actor_ref="player:1")
        self.assertEqual(calls, [])

    def test_postgres_adapter_rejects_invalid_input_before_connecting(self):
        calls = []
        store = PostgresRecordStore(lambda: calls.append("connected"), authorize=lambda *args: True)
        with self.assertRaises(RecordStoreError):
            store.create_record(
                owner_domain="investigations", record_type="suspect.role",
                schema_version=1, payload={"role_id": "sr-1"},
                references=["case:CASE-1"], source_ref="source:bp18-1",
                actor_ref="invalid-actor", authorization_actor_ref="player:1", recorded_tick=1,
                idempotency_key="bp18:create:1",
            )
        self.assertEqual(calls, [])


    def test_postgres_correction_rejects_invalid_record_id_before_connecting(self):
        calls = []
        store = PostgresRecordStore(lambda: calls.append("connected"), authorize=lambda *args: True)
        with self.assertRaises(RecordStoreError):
            store.correct_record(
                "not-a-uuid", payload={"text": "corrected"},
                source_ref="source:correction", actor_ref="player", authorization_actor_ref="player:1",
                recorded_tick=11, reason="correction",
                idempotency_key="bp18:correction:1",
            )
        self.assertEqual(calls, [])

    def test_postgres_correction_rejects_invalid_actor_before_connecting(self):
        calls = []
        store = PostgresRecordStore(lambda: calls.append("connected"), authorize=lambda *args: True)
        with self.assertRaises(RecordStoreError):
            store.correct_record(
                __import__("uuid").uuid4(), payload={"text": "corrected"},
                source_ref="source:correction", actor_ref="officer:7", authorization_actor_ref="player:1",
                recorded_tick=11, reason="correction",
                idempotency_key="bp18:correction:2",
            )
        self.assertEqual(calls, [])

if __name__ == "__main__":
    unittest.main()
