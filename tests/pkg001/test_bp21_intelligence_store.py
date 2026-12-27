import unittest

from runtime.bp21_intelligence import (
    Hypothesis, receive_item, evaluate_item, create_product, disseminate,
)
from runtime.bp21_intelligence_store import PostgresBP21IntelligenceStore
from runtime.bp38_record_store import InMemoryRecordStore


class BP21DurableStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP21IntelligenceStore(self.records)

    def test_reports_products_and_disseminations_restore_from_canonical_records(self):
        actor = "player:test-player"
        item = receive_item(
            item_id="report-1", source_ref="source:report-1",
            source_type="NPC_REPORT", origin_ref="claim:origin-1",
            information="A fictional report", handling="RESTRICTED",
            actor_ref="player", tick=1, event_id="report-1:received",
        )
        item = evaluate_item(
            item, evaluation_id="evaluation-1",
            dimension="SOURCE_RELIABILITY", grade="C",
            framework="SIM-1", caveat="Limited prior history",
            actor_ref="player", tick=2, event_id="report-1:evaluation:2",
        )
        self.store.save_item(item, actor_ref=actor)
        restored_item = self.store.get_item("report-1", actor_ref=actor)
        self.assertEqual(restored_item, item)

        product = create_product(
            product_id="product-1", title="Situation note",
            scope="Fictional case area", cutoff_tick=2,
            item_refs=("report-1",),
            hypotheses=(Hypothesis("h1", "May be accurate", "LOW", "Uncorroborated"),),
            gaps="No independent source", limitations="Single source",
            actor_ref="player", tick=3, event_id="product-1:created",
        )
        self.store.save_product(product, actor_ref=actor)
        self.assertEqual(self.store.get_product("product-1", actor_ref=actor), product)

        receipt = disseminate(
            product, dissemination_id="delivery-1",
            recipient_ref="unit:investigations", purpose="operational_awareness",
            restrictions="Retain uncertainty", actor_ref="player", tick=4,
        )
        self.store.save_dissemination(receipt, actor_ref=actor)
        restored = PostgresBP21IntelligenceStore(self.records)
        self.assertEqual(restored.list_items(actor_ref=actor), (item,))
        self.assertEqual(restored.list_products(actor_ref=actor), (product,))
        self.assertEqual(restored.list_disseminations(actor_ref=actor), (receipt,))

    def test_empty_store_lists_no_items_products_or_disseminations(self):
        self.assertEqual(self.store.list_items(actor_ref="player:test-player"), ())
        self.assertEqual(self.store.list_products(actor_ref="player:test-player"), ())
        self.assertEqual(self.store.list_disseminations(actor_ref="player:test-player"), ())
        self.assertEqual(self.store.list_items(actor_ref="player:test-player"), ())

    def test_missing_report_lookup_returns_none(self):
        self.assertIsNone(self.store.get_item("missing-report", actor_ref="player:test-player"))
        self.assertEqual(self.store.list_items(actor_ref="player:test-player"), ())

    def test_report_is_not_visible_to_an_unrelated_actor(self):
        item = receive_item(
            item_id="private-report", source_ref="source:private-report",
            source_type="NPC_REPORT", information="Private report",
            actor_ref="player:owner", tick=1, event_id="private-report:received",
        )
        self.store.save_item(item, actor_ref="player:owner")
        self.assertIsNone(self.store.get_item("private-report", actor_ref="player:other"))
        self.assertEqual(self.store.list_items(actor_ref="player:other"), ())
        self.assertEqual(self.store.get_item("private-report", actor_ref="player:owner"), item)
        self.assertEqual(self.store.get_item("private-report", actor_ref="player:owner").source_ref, "source:private-report")
        self.assertEqual(self.store.get_item("private-report", actor_ref="player:owner").source_type, "NPC_REPORT")

    def test_replaying_identical_report_save_is_idempotent(self):
        actor = "player:test-player"
        item = receive_item(
            item_id="report-replay", source_ref="source:report-replay",
            source_type="NPC_REPORT", information="Stable report",
            actor_ref="player", tick=1, event_id="report-replay:received",
        )
        self.store.save_item(item, actor_ref=actor)
        self.store.save_item(item, actor_ref=actor)
        reference = self.store._reference("report", "report-replay")
        records = self.records.find_by_reference(reference)
        self.assertEqual(len(records), 1)
        self.assertEqual(len(self.store.list_items(actor_ref=actor)), 1)
        history = self.records.get_history(records[0].record_id)
        self.assertEqual([record.version for record in history], [1])
        self.assertEqual(self.store.get_item("report-replay", actor_ref=actor), item)

    def test_report_correction_preserves_canonical_version_history(self):
        actor = "player:test-player"
        first = receive_item(
            item_id="report-2", source_ref="source:report-2",
            source_type="NPC_REPORT", information="Initial report",
            actor_ref="player", tick=1, event_id="report-2:received",
        )
        self.store.save_item(first, actor_ref=actor)
        revised = evaluate_item(
            first, evaluation_id="evaluation-2",
            dimension="INFORMATION_CREDIBILITY", grade="UNKNOWN",
            framework="SIM-1", caveat="Not independently verified",
            actor_ref="player", tick=2, event_id="report-2:evaluation:2",
        )
        self.store.save_item(revised, actor_ref=actor)
        reference = self.store._reference("report", "report-2")
        records = self.records.find_by_reference(reference)
        self.assertEqual(len(records), 1)
        history = self.records.get_history(records[0].supersedes_record_id or records[0].record_id)
        self.assertEqual([record.version for record in history], [1, 2])
        self.assertEqual(self.store.get_item("report-2", actor_ref=actor), revised)

    def test_product_can_recover_the_exact_report_version_after_a_correction(self):
        actor = "player:test-player"
        original = receive_item(
            item_id="versioned-report", source_ref="source:versioned-report",
            source_type="NPC_REPORT", information="Original report",
            actor_ref="player", tick=1, event_id="versioned-report:received",
        )
        self.store.save_item(original, actor_ref=actor)
        exact_ref = self.store.item_version_ref("versioned-report", actor_ref=actor)
        corrected = evaluate_item(
            original, evaluation_id="evaluation-versioned",
            dimension="INFORMATION_CREDIBILITY", grade="UNKNOWN",
            framework="SIM-1", caveat="Still unverified",
            actor_ref="player", tick=2, event_id="versioned-report:evaluation:2",
        )
        self.store.save_item(corrected, actor_ref=actor)
        pinned = self.store.get_item_version(exact_ref, actor_ref=actor)
        self.assertEqual(pinned.information, "Original report")
        self.assertEqual(self.store.get_item("versioned-report", actor_ref=actor), corrected)

    def test_unknown_or_tampered_record_identity_fails_closed(self):
        actor = "player:test-player"
        with self.assertRaises(Exception):
            self.store.save_item({"item_id": "bad"}, actor_ref=actor)


if __name__ == "__main__":
    unittest.main()
