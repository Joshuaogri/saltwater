"""BP38 real PostgreSQL adapter integration tests; disposable database only."""
import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp38_record_store import PostgresRecordStore, RecordStoreError
from runtime.bp19_interviews import PostgresInterviewStore, create_interview, change_state, add_turn
from runtime.bp20_surveillance import PostgresSurveillanceStore, create_operation
from runtime.bp21_intelligence import (
    Hypothesis, receive_item, evaluate_item, correct_item, create_product, disseminate,
)
from runtime.bp21_intelligence_store import PostgresBP21IntelligenceStore


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP38PostgresRecordStoreIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.store = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor, action, resource, purpose: True,
        )
        self.key = f"bp38:create:{uuid4().hex}"
        self.source = f"source:bp18-{uuid4().hex}"
        self.case_ref = f"case:CASE-{uuid4().hex[:12].upper()}"

    def create(self, key=None, payload=None):
        return self.store.create_record(
            owner_domain="investigations", record_type="suspect.role", schema_version=1,
            payload=payload or {"role": "person_of_interest", "status": "unresolved"},
            references=[self.case_ref], source_ref=self.source,
            actor_ref="npc-director:investigations", authorization_actor_ref="npc-director:investigations", recorded_tick=100,
            idempotency_key=key or self.key,
        )

    def test_create_replay_and_conflicting_idempotency_key(self):
        first = self.create()
        replay = self.create()
        self.assertEqual(first.record_id, replay.record_id)
        with self.assertRaisesRegex(RecordStoreError, "conflicts"):
            self.create(payload={"role": "different", "status": "unresolved"})
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            count = conn.execute("SELECT count(*) FROM sw_core.canonical_record WHERE idempotency_key=%s", (self.key,)).fetchone()[0]
            events = conn.execute("SELECT count(*) FROM sw_core.canonical_record_event WHERE idempotency_key=%s", (self.key,)).fetchone()[0]
        self.assertEqual(count, 1)
        self.assertEqual(events, 1)

    def test_correction_is_append_only_and_replay_safe(self):
        original = self.create()
        kwargs = dict(
            payload={"role": "suspect", "status": "identified"},
            source_ref=f"source:correction-{uuid4().hex}", actor_ref="player", authorization_actor_ref="player:integration",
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
                source_ref=f"source:collision-{uuid4().hex}", actor_ref="player", authorization_actor_ref="player:integration",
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
            source_ref=f"source:first-{uuid4().hex}", actor_ref="player", authorization_actor_ref="player:integration",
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
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            event_id = conn.execute(
                "SELECT event_id FROM sw_core.canonical_record_event WHERE record_id=%s",
                (record.record_id,),
            ).fetchone()[0]
        guarded_writes = (
            ("UPDATE sw_core.canonical_record SET recorded_tick=recorded_tick WHERE record_id=%s", record.record_id),
            ("DELETE FROM sw_core.canonical_record WHERE record_id=%s", record.record_id),
            ("UPDATE sw_core.canonical_record_event SET recorded_tick=recorded_tick WHERE event_id=%s", event_id),
            ("DELETE FROM sw_core.canonical_record_event WHERE event_id=%s", event_id),
        )
        for statement, identity in guarded_writes:
            with self.subTest(statement=statement):
                with self.assertRaises(psycopg.Error):
                    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
                        conn.execute(statement, (identity,))


    def test_latest_record_reads_and_reference_listing(self):
        original = self.create()
        corrected = self.store.correct_record(
            original.record_id, payload={"role": "witness", "status": "reviewed"},
            source_ref=f"source:read-{uuid4().hex}", actor_ref="player", authorization_actor_ref="player:integration",
            recorded_tick=101, reason="Read-path integration test",
            idempotency_key=f"bp38:read-correct:{uuid4().hex}",
        )
        latest = self.store.get_record(original.record_id, actor_ref="player:integration")
        found = self.store.find_by_reference(self.case_ref, actor_ref="player:integration")
        listed = self.store.list_records("investigations", "suspect.role", actor_ref="player:integration")
        self.assertEqual(latest.record_id, corrected.record_id)
        self.assertIn(corrected.record_id, [item.record_id for item in found])
        self.assertIn(corrected.record_id, [item.record_id for item in listed])

    def test_concurrent_create_replay_produces_one_record_and_event(self):
        key = f"bp38:concurrent:{uuid4().hex}"
        with ThreadPoolExecutor(max_workers=4) as pool:
            records = list(pool.map(lambda _: self.create(key=key), range(4)))
        self.assertEqual(len({record.record_id for record in records}), 1)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            record_count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record WHERE idempotency_key=%s",
                (key,),
            ).fetchone()[0]
            event_count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event WHERE idempotency_key=%s",
                (key,),
            ).fetchone()[0]
        self.assertEqual(record_count, 1)
        self.assertEqual(event_count, 1)


    def test_concurrent_correction_replay_creates_one_successor(self):
        original = self.create()
        kwargs = dict(
            payload={"role": "suspect", "status": "identified"},
            source_ref=f"source:concurrent-correction-{uuid4().hex}",
            actor_ref="player", authorization_actor_ref="player:integration", recorded_tick=105,
            reason="Concurrent correction replay",
            idempotency_key=f"bp38:concurrent-correction:{uuid4().hex}",
        )
        with ThreadPoolExecutor(max_workers=4) as pool:
            records = list(pool.map(
                lambda _: self.store.correct_record(original.record_id, **kwargs),
                range(4),
            ))
        self.assertEqual(len({record.record_id for record in records}), 1)
        self.assertTrue(all(record.version == 2 for record in records))
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record "
                "WHERE record_id=%s OR supersedes_record_id=%s",
                (original.record_id, original.record_id),
            ).fetchone()[0]
        self.assertEqual(count, 2)


    def test_create_rolls_back_record_when_audit_event_insert_fails(self):
        fixture_ref = f"bp19:interview:{uuid4().hex}"
        existing = self.store.create_record(
            owner_domain="investigations", record_type="interview.session",
            schema_version=1,
            payload={
                "interview_id": f"INT-{uuid4().hex[:12]}", "case_id": "CASE-ATOMICITY",
                "participants": [], "purpose": "Atomic rollback fixture",
                "state": "PLANNED", "created_actor": "player", "created_tick": 100,
            },
            references=[fixture_ref], source_ref=fixture_ref,
            actor_ref="player", authorization_actor_ref="player:integration", recorded_tick=100,
            idempotency_key=f"bp19:atomicity-fixture:{uuid4().hex}",
        )
        blocked_key = f"bp38:atomicity:{uuid4().hex}"
        # Force the second insert (audit event) to fail after the record insert.
        # Keep the fixture outside BP18 so its owner-specific one-event invariant remains valid.
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            conn.execute(
                "INSERT INTO sw_core.canonical_record_event("
                "record_id,event_type,actor_ref,recorded_tick,reason,idempotency_key"
                ") VALUES (%s,'RECORD_CREATED','player',100,'collision fixture',%s)",
                (existing.record_id, blocked_key),
            )
        with self.assertRaises(psycopg.errors.UniqueViolation):
            self.create(key=blocked_key)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            record_count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record WHERE idempotency_key=%s",
                (blocked_key,),
            ).fetchone()[0]
            event_count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event WHERE idempotency_key=%s",
                (blocked_key,),
            ).fetchone()[0]
        self.assertEqual(record_count, 0)
        self.assertEqual(event_count, 1)



    def test_unregistered_schema_is_rejected_at_database_boundary(self):
        with self.assertRaises(psycopg.errors.RaiseException):
            self.store.create_record(
                owner_domain="investigations", record_type="unregistered.kind",
                schema_version=1, payload={"value": "x"}, references=[self.case_ref],
                source_ref=self.source, actor_ref="player", authorization_actor_ref="player:integration", recorded_tick=100,
                idempotency_key=f"bp38:unregistered:{uuid4().hex}",
            )

    def test_registered_schema_required_fields_are_enforced(self):
        with self.assertRaises(psycopg.errors.RaiseException):
            self.create(payload={"role": "witness"})

    def test_registered_schema_accepts_bp18_state_field(self):
        record = self.create(payload={"role": "SUSPECT", "state": "PROPOSED"})
        self.assertEqual(record.payload()["state"], "PROPOSED")


    def test_current_read_model_returns_only_latest_version(self):
        original = self.create()
        corrected = self.store.correct_record(
            original.record_id, payload={"role": "witness", "status": "reviewed"},
            source_ref=f"source:current:{uuid4().hex}", actor_ref="player", authorization_actor_ref="player:integration",
            recorded_tick=106, reason="Current view acceptance",
            idempotency_key=f"bp38:current:{uuid4().hex}",
        )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute(
                "SELECT record_id,version FROM sw_core.canonical_record_current "
                "WHERE record_id IN (%s,%s) OR supersedes_record_id IN (%s,%s)",
                (original.record_id, corrected.record_id, original.record_id, corrected.record_id),
            ).fetchall()
        self.assertEqual(rows, [(corrected.record_id, 2)])

    def test_transactional_outbox_and_integrity_view_match_records(self):
        record = self.create()
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            outbox = conn.execute(
                "SELECT record_id,event_type FROM sw_core.canonical_record_outbox "
                "WHERE record_id=%s", (record.record_id,),
            ).fetchall()
            integrity = conn.execute(
                "SELECT unregistered_schema_records,orphan_events,orphan_successors "
                "FROM sw_core.canonical_record_integrity"
            ).fetchone()
        self.assertEqual(outbox, [(record.record_id, "RECORD_CREATED")])
        self.assertEqual(integrity, (0, 0, 0))

    def test_unregistered_reference_namespace_is_rejected(self):
        with self.assertRaises(psycopg.errors.RaiseException):
            self.store.create_record(
                owner_domain="investigations", record_type="suspect.role",
                schema_version=1, payload={"role": "witness", "status": "open"},
                references=["unknown:target-1"], source_ref=self.source,
                actor_ref="player", authorization_actor_ref="player:integration", recorded_tick=100,
                idempotency_key=f"bp38:unknown-ref:{uuid4().hex}",
            )

    def test_reference_namespace_requiring_resolution_rejects_missing_target(self):
        with self.assertRaises(psycopg.errors.RaiseException):
            self.store.create_record(
                owner_domain="investigations", record_type="interview.session",
                schema_version=1,
                payload={
                    "interview_id": "INT-MISSING", "case_id": "CASE-1",
                    "participants": ["person:1"], "purpose": "test",
                    "state": "PLANNED", "created_actor": "player",
                    "created_tick": 100,
                },
                references=["bp19:interview:missing-target"],
                source_ref=f"source:unrelated-{uuid4().hex}", actor_ref="player", authorization_actor_ref="player:integration",
                recorded_tick=100,
                idempotency_key=f"bp38:missing-target:{uuid4().hex}",
            )


    def test_reference_namespace_owner_and_integrity_are_registered(self):
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            namespace_owner = conn.execute(
                "SELECT owning_blueprint FROM sw_core.record_reference_namespace_contract "
                "WHERE namespace='case'"
            ).fetchone()[0]
            person_owner = conn.execute(
                "SELECT owning_blueprint FROM sw_core.record_reference_namespace_contract "
                "WHERE namespace='person'"
            ).fetchone()[0]
            owner_counts = conn.execute(
                "SELECT count(*),count(DISTINCT blueprint_code),"
                "count(DISTINCT owner_namespace) FROM sw_core.blueprint_owner_registry"
            ).fetchone()
            namespace_count = conn.execute(
                "SELECT count(*) FROM sw_core.record_reference_namespace_contract "
                "WHERE namespace LIKE 'bp%'"
            ).fetchone()[0]
            integrity = conn.execute(
                "SELECT unregistered_schema_records,orphan_events,"
                "unregistered_reference_namespaces,orphan_successors "
                "FROM sw_core.canonical_record_integrity"
            ).fetchone()
        self.assertEqual(namespace_owner, "BP-15")
        self.assertEqual(person_owner, "BP-03")
        self.assertEqual(owner_counts, (44, 44, 44))
        self.assertEqual(namespace_count, 44)
        self.assertEqual(integrity, (0, 0, 0, 0))


    def test_schema_contract_registry_is_append_only(self):
        with self.assertRaises(psycopg.Error):
            with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
                conn.execute(
                    "UPDATE sw_core.record_schema_contract SET contract_note='changed' "
                    "WHERE owner_domain='investigations' AND record_type='suspect.role' "
                    "AND schema_version=1"
                )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            count = conn.execute(
                "SELECT count(*) FROM sw_core.record_schema_contract "
                "WHERE owner_domain='investigations' AND record_type='suspect.role' "
                "AND schema_version=1"
            ).fetchone()[0]
        self.assertEqual(count, 1)
        with self.assertRaises(psycopg.Error):
            with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
                conn.execute(
                    "UPDATE sw_core.blueprint_owner_registry SET owner_note='changed' "
                    "WHERE blueprint_code='BP-18'"
                )


    def test_bp20_surveillance_round_trips_through_authorized_bp38_store(self):
        operation = create_operation(
            operation_id="surv-bp38-1", case_id="CASE-42",
            investigation_id="INV-42", authority_ref="authority:surveillance",
            scope="public road", purpose="incident verification",
            actor_ref="player", tick=100, event_id="bp20-create-1",
        )
        store = PostgresSurveillanceStore(self.store)
        store.save(operation, actor_ref="player:integration")
        restored = PostgresSurveillanceStore(self.store).get(
            "surv-bp38-1", actor_ref="player:integration"
        )
        self.assertEqual(restored, operation)
        self.assertIn(
            operation,
            PostgresSurveillanceStore(self.store).list(actor_ref="player:integration"),
        )

    def test_bp21_reports_products_and_delivery_receipts_survive_postgres_restore(self):
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            installed = conn.execute(
                "SELECT count(*) FROM sw_core.record_schema_contract WHERE record_type='intelligence.report'"
            ).fetchone()[0]
        if not installed:
            self.skipTest("BP21 contract migration is installed by the BP21 acceptance workflow")
        actor = "player:bp21-integration"
        bp21 = PostgresBP21IntelligenceStore(self.store)
        item = receive_item(
            item_id=f"BP21-REPORT-{uuid4().hex[:10]}",
            source_ref=f"source:bp21-{uuid4().hex}",
            source_type="NPC_REPORT",
            origin_ref=f"claim:bp21-{uuid4().hex}",
            information="Fictional intelligence report",
            handling="RESTRICTED",
            source_limitations="One observer; visibility limited",
            actor_ref="player", tick=101, event_id=f"bp21-received-{uuid4().hex}",
        )
        bp21.save_item(item, actor_ref=actor)
        exact_source_version = bp21.item_version_ref(item.item_id, actor_ref=actor)
        corrected = correct_item(
            item, information="Corrected fictional intelligence report",
            source_limitations="One observer; visibility limited; wording corrected",
            reason="Clarified the original account without changing its source",
            actor_ref="player", tick=102, event_id=f"bp21-corrected-{uuid4().hex}",
        )
        bp21.save_item(corrected, actor_ref=actor)

        product = create_product(
            product_id=f"BP21-PRODUCT-{uuid4().hex[:10]}",
            title="Fictional situation assessment",
            scope="Test case area", cutoff_tick=101,
            item_refs=(item.item_id,),
            hypotheses=(Hypothesis("H1", "The report may be accurate", "LOW", "Single-source account"),),
            gaps="No independent source", limitations="Not verified",
            contradictions="No conflicting report supplied",
            actor_ref="player", tick=103, event_id=f"bp21-product-{uuid4().hex}",
            source_versions=(exact_source_version,),
            source_origin_refs=(item.origin_ref,),
        )
        bp21.save_product(product, actor_ref=actor)
        receipt = disseminate(
            product, dissemination_id=f"BP21-DELIVERY-{uuid4().hex[:10]}",
            recipient_ref="unit:investigations", purpose="operational_awareness",
            authority_ref="authority:bp21-test", scope="Test case area",
            restrictions="Do not treat as established fact",
            delivery_result="DELIVERED", actor_ref="player", tick=104,
        )
        bp21.save_dissemination(receipt, actor_ref=actor)

        restored = PostgresBP21IntelligenceStore(self.store)
        self.assertEqual(restored.get_item(item.item_id, actor_ref=actor), corrected)
        self.assertEqual(restored.get_item_version(exact_source_version, actor_ref=actor), item)
        self.assertEqual(restored.get_product(product.product_id, actor_ref=actor), product)
        self.assertEqual(restored.list_disseminations(actor_ref=actor), (receipt,))

    def test_bp20_surveillance_lifecycle_and_observation_history_survive_postgres_restore(self):
        from runtime.bp20_surveillance import (
            register_source, set_operation_state, record_observation,
            record_derivative,
        )
        operation = create_operation(
            operation_id=f"surv-full-{uuid4().hex[:12]}",
            case_id="CASE-BP20-INTEGRATION",
            investigation_id="INV-BP20-INTEGRATION",
            authority_ref="authority:fictional-surveillance",
            scope="defined fictional public location",
            purpose="Verify a reported fictional timeline",
            actor_ref="player", tick=300, event_id=f"create:{uuid4().hex}",
        )
        store = PostgresSurveillanceStore(self.store)
        store.save(operation, actor_ref="player:integration")

        operation = register_source(
            operation, source_id="source-fixed-1", source_type="FIXED_SOURCE",
            description="Fictional fixed source", location_ref="location:bp20-test",
            limitations="Partial field of view; no identity recognition",
            actor_ref="player", tick=301, event_id=f"source:{uuid4().hex}",
            owner_ref="npc-director:source-owner",
            effective_from_tick=301, effective_to_tick=310,
        )
        operation = set_operation_state(
            operation, state="AUTHORIZED", actor_ref="player", tick=302,
            event_id=f"authorise:{uuid4().hex}", reason="Fictional game authority recorded",
        )
        operation = set_operation_state(
            operation, state="ACTIVE", actor_ref="player", tick=303,
            event_id=f"activate:{uuid4().hex}", reason="Begin bounded game activity",
        )
        operation = record_observation(
            operation, observation_id="observation-1", source_id="source-fixed-1",
            observer_ref="npc-director:observer-1", tick=304,
            description="A vehicle crossed the visible area",
            certainty="uncertain", limitation="Partial view; registration unreadable",
            context="North entrance", method="FIXED_SOURCE",
            event_id=f"observation:{uuid4().hex}",
        )
        operation = record_derivative(
            operation, derivative_id="summary-1",
            content="One uncertain vehicle crossing was observed.",
            source_observation_ids=("observation-1",),
            actor_ref="player", tick=305,
            event_id=f"summary:{uuid4().hex}", reason="Player-created source-linked summary",
        )
        store.save(operation, actor_ref="player:integration")

        restored = PostgresSurveillanceStore(self.store).get(
            operation.operation_id, actor_ref="player:integration"
        )
        self.assertEqual(restored, operation)
        self.assertEqual(restored.sources[0].owner_ref, "npc-director:source-owner")
        self.assertEqual(restored.observations[0].limitation,
                         "Partial view; registration unreadable")
        self.assertEqual(restored.derivatives[0].source_observation_ids,
                         ("observation-1",))

        reference = PostgresSurveillanceStore._reference(operation.operation_id)
        matches = self.store.find_by_reference(reference, actor_ref="player:integration")
        self.assertEqual(len(matches), 1)
        self.assertEqual(matches[0].version, 2)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            versions = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record "
                "WHERE references_json @> %s::jsonb",
                (f'["{reference}"]',),
            ).fetchone()[0]
        self.assertEqual(versions, 2)

        denied_store = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor, action, resource, purpose: False,
        )
        with self.assertRaises(RecordStoreError):
            PostgresSurveillanceStore(denied_store).list(
                actor_ref="player:integration"
            )

    def test_bp19_interview_survives_a_new_command_store_instance(self):
        store = PostgresInterviewStore(self.store, actor_ref="player:integration")
        interview = create_interview(
            interview_id=f"int-{uuid4().hex[:12]}",
            case_id="CASE-INTEGRATION",
            participants=("person:integration-1",),
            purpose="Verify durable interview persistence",
            actor="player", tick=200, event_id=f"created:{uuid4().hex}",
        )
        store.save(interview)
        active = change_state(
            interview, state="ACTIVE", actor="player", tick=201,
            event_id=f"active:{uuid4().hex}",
        )
        store.save(active)
        active = add_turn(
            active, turn_id=f"turn:{uuid4().hex}", speaker_ref="person:integration-1",
            kind="ANSWER", content="Exact answer survives restart.", tick=202,
        )
        store.save(active)

        restored = PostgresInterviewStore(self.store, actor_ref="player:integration").get(interview.interview_id)
        self.assertEqual(restored, active)
        self.assertIn(interview.interview_id, [
            item.interview_id for item in PostgresInterviewStore(self.store, actor_ref="player:integration").list()
        ])



if __name__ == "__main__":
    unittest.main()
