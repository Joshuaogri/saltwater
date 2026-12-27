import unittest
from dataclasses import FrozenInstanceError
from runtime.bp21_intelligence import (
    IntelligenceError, Hypothesis, receive_item, evaluate_item, link_item,
    change_item_state, correct_item, create_product, disseminate, secure_disseminate
)


class BP21IntelligenceTests(unittest.TestCase):
    def item(self):
        return receive_item(item_id="intel-1", source_ref="source-alias-1",
            source_type="NPC_REPORT", information="A fictional report was received",
            actor_ref="npc-director:handler-1", tick=1, event_id="e1",
            handling="RESTRICTED", origin_ref="claim-origin-1")

    def product(self):
        return create_product(product_id="product-1", title="Situation summary",
            scope="Case area and stated period", cutoff_tick=3,
            item_refs=("intel-1",),
            hypotheses=(Hypothesis("h1", "The report may be accurate", "LOW",
                                  "No independent corroboration"),
                        Hypothesis("h2", "The report may be mistaken", "MODERATE",
                                   "Alternative explanation remains open")),
            gaps="No independent account", limitations="Single-source information",
            actor_ref="player", tick=4, event_id="p1")

    def test_anonymous_source_requires_bp21_owner_namespace(self):
        with self.assertRaises(IntelligenceError):
            receive_item(item_id="anonymous-1", source_ref="source-alias-1",
                source_type="ANONYMOUS", information="Anonymous report",
                actor_ref="player", tick=1, event_id="anonymous-invalid")

    def test_receipt_preserves_source_origin_and_handling(self):
        item = self.item()
        self.assertEqual((item.source_ref, item.origin_ref, item.handling),
                         ("source-alias-1", "claim-origin-1", "RESTRICTED"))

    def test_intake_preserves_source_limitations_and_rejects_hidden_truth(self):
        item = receive_item(
            item_id="limited-1", source_ref="source:limited-1",
            source_type="NPC_REPORT", information="Report",
            source_limitations="Single observer; poor visibility",
            actor_ref="player", tick=1, event_id="limited-1:received",
        )
        self.assertEqual(item.source_limitations, "Single observer; poor visibility")
        with self.assertRaises(IntelligenceError):
            receive_item(
                item_id="hidden-1", source_ref="hidden_truth/case/1",
                source_type="NPC_REPORT", information="Hidden",
                actor_ref="player", tick=1, event_id="hidden-1:received",
            )
        with self.assertRaises(IntelligenceError):
            receive_item(
                item_id="hidden-origin-1", source_ref="source:ordinary",
                source_type="NPC_REPORT", origin_ref="bp14:hidden-truth:case-1",
                information="Hidden origin", actor_ref="player", tick=1,
                event_id="hidden-origin-1:received",
            )

    def test_product_pins_source_versions_and_marks_duplicate_origin_claims(self):
        product = create_product(
            product_id="pinned-1", title="Pinned report", scope="test scope",
            cutoff_tick=3, item_refs=("i1", "i2"),
            hypotheses=(Hypothesis("h1", "Alternative", "LOW", "Unverified"),),
            gaps="No independent source", limitations="Limited",
            actor_ref="player", tick=4, event_id="pinned-1:created",
            source_versions=("record-1:1", "record-2:2"),
            source_origin_refs=("claim:origin-1", "claim:origin-1"),
        )
        self.assertEqual(product.source_versions, ("record-1:1", "record-2:2"))
        self.assertEqual(product.duplicate_origin_refs, ("claim:origin-1",))
        with self.assertRaises(IntelligenceError):
            create_product(
                product_id="pinned-2", title="Bad pin", scope="test scope",
                cutoff_tick=3, item_refs=("i1", "i2"),
                hypotheses=(Hypothesis("h1", "Alternative", "LOW", "Unverified"),),
                gaps="No independent source", limitations="Limited",
                actor_ref="player", tick=4, event_id="pinned-2:created",
                source_versions=("record-1:1",),
            )

    def test_dissemination_records_authority_scope_and_delivery_result(self):
        record = disseminate(
            self.product(), dissemination_id="delivery-meta-1",
            recipient_ref="unit-ref-1", purpose="operational_awareness",
            restrictions="Restricted", actor_ref="player", tick=5,
            authority_ref="authority:bp21-1", scope="Case 1; operational awareness",
            delivery_result="DELIVERED",
        )
        self.assertEqual(record.authority_ref, "authority:bp21-1")
        self.assertEqual(record.scope, "Case 1; operational awareness")
        self.assertEqual(record.delivery_result, "DELIVERED")

    def test_report_correction_appends_a_reasoned_event(self):
        item = receive_item(
            item_id="corrected-1", source_ref="source:corrected-1",
            source_type="NPC_REPORT", information="Original wording",
            source_limitations="One witness", actor_ref="player",
            tick=1, event_id="corrected-1:received",
        )
        corrected = correct_item(
            item, information="Corrected wording",
            source_limitations="One witness; wording corrected",
            reason="Clarified an inaccurate phrase",
            actor_ref="player", tick=2, event_id="corrected-1:correction:2",
        )
        self.assertEqual(item.information, "Original wording")
        self.assertEqual(corrected.information, "Corrected wording")
        self.assertEqual(corrected.events[-1].kind, "ITEM_CORRECTED")
        self.assertEqual(corrected.events[-1].detail, "Clarified an inaccurate phrase")

    def test_source_and_content_evaluations_are_separate(self):
        item = evaluate_item(self.item(), evaluation_id="ev1",
            dimension="SOURCE_RELIABILITY", grade="C", framework="GAME-1",
            caveat="Limited prior history", actor_ref="player", tick=2, event_id="e2")
        item = evaluate_item(item, evaluation_id="ev2",
            dimension="INFORMATION_CREDIBILITY", grade="UNKNOWN",
            framework="GAME-1", caveat="Not independently checked",
            actor_ref="player", tick=3, event_id="e3")
        self.assertNotEqual(item.evaluations[0].dimension, item.evaluations[1].dimension)

    def test_invalid_combined_evaluation_rejected(self):
        with self.assertRaises(IntelligenceError):
            evaluate_item(self.item(), evaluation_id="ev1", dimension="OVERALL",
                grade="A", framework="GAME-1", caveat="x",
                actor_ref="player", tick=2, event_id="e2")

    def test_links_are_reference_only_and_unique(self):
        item = link_item(self.item(), source_ref="bp20:observation-1",
            actor_ref="player", tick=2, event_id="e2", reason="Related observation")
        self.assertEqual(item.linked_refs, ("bp20:observation-1",))
        with self.assertRaises(IntelligenceError):
            link_item(item, source_ref="bp20:observation-1",
                actor_ref="player", tick=3, event_id="e3", reason="Duplicate")

    def test_supersede_and_withdraw_preserve_old_version(self):
        original = self.item()
        newer = change_item_state(original, state="SUPERSEDED", actor_ref="player",
            tick=2, event_id="e2", reason="Newer report received")
        self.assertEqual(original.state, "CURRENT")
        self.assertEqual(newer.state, "SUPERSEDED")
        with self.assertRaises(IntelligenceError):
            change_item_state(newer, state="WITHDRAWN", actor_ref="player",
                tick=3, event_id="e3", reason="Cannot change twice")

    def test_product_preserves_alternative_explanations_and_caveats(self):
        product = self.product()
        self.assertEqual(len(product.hypotheses), 2)
        self.assertTrue(all(h.caveats for h in product.hypotheses))
        self.assertEqual(product.item_refs, ("intel-1",))

    def test_product_requires_sources_and_hypothesis(self):
        with self.assertRaises(IntelligenceError):
            create_product(product_id="p", title="x", scope="x", cutoff_tick=0,
                item_refs=(), hypotheses=(Hypothesis("h", "x", "LOW", "c"),),
                gaps="x", limitations="x", actor_ref="player", tick=0, event_id="e")
        with self.assertRaises(IntelligenceError):
            create_product(product_id="p", title="x", scope="x", cutoff_tick=0,
                item_refs=("i",), hypotheses=(), gaps="x", limitations="x",
                actor_ref="player", tick=0, event_id="e")

    def test_dissemination_requires_recipient_purpose_and_restrictions(self):
        d = disseminate(self.product(), dissemination_id="d1",
            recipient_ref="unit-ref-1", purpose="Fictional operational awareness",
            restrictions="Do not treat as established fact", actor_ref="player", tick=5)
        self.assertEqual(d.product_id, "product-1")
        with self.assertRaises(IntelligenceError):
            disseminate(self.product(), dissemination_id="d2", recipient_ref="",
                purpose="x", restrictions="x", actor_ref="player", tick=5)

    def test_secure_dissemination_requires_product_source_and_recipient_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "intelligence.disseminate",
                      "intelligence:product-1", "operational_awareness"),
            GameGrant(GameActorKind.PLAYER, "read", "source:intel-1",
                      "operational_awareness:source"),
            GameGrant(GameActorKind.PLAYER, "intelligence.receive",
                      "recipient:unit-ref-1", "operational_awareness"),
        ), InMemoryGameAccessAudit(), "bp21-dissemination-1")
        item = secure_disseminate(
            policy, self.product(), dissemination_id="secure-d1",
            recipient_ref="unit-ref-1", purpose="operational_awareness",
            restrictions="Restricted; retain uncertainty",
            actor_ref="player", tick=5,
        )
        self.assertEqual(item.recipient_ref, "unit-ref-1")
        self.assertEqual(item.purpose, "operational_awareness")

    def test_secure_dissemination_fails_closed_without_recipient_or_source_authority(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        no_recipient = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "intelligence.disseminate",
                      "intelligence:product-1", "operational_awareness"),
            GameGrant(GameActorKind.PLAYER, "read", "source:intel-1",
                      "operational_awareness:source"),
        ), InMemoryGameAccessAudit(), "bp21-no-recipient")
        with self.assertRaises(PermissionError):
            secure_disseminate(
                no_recipient, self.product(), dissemination_id="secure-d2",
                recipient_ref="unit-ref-1", purpose="operational_awareness",
                restrictions="Restricted", actor_ref="player", tick=5,
            )
        no_source = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "intelligence.disseminate",
                      "intelligence:product-1", "operational_awareness"),
            GameGrant(GameActorKind.PLAYER, "intelligence.receive",
                      "recipient:unit-ref-1", "operational_awareness"),
        ), InMemoryGameAccessAudit(), "bp21-no-source")
        with self.assertRaises(PermissionError):
            secure_disseminate(
                no_source, self.product(), dissemination_id="secure-d3",
                recipient_ref="unit-ref-1", purpose="operational_awareness",
                restrictions="Restricted", actor_ref="player", tick=5,
            )

    def test_actor_and_immutable_record(self):
        item = self.item()
        with self.assertRaises(FrozenInstanceError):
            item.state = "WITHDRAWN"
        with self.assertRaises(PermissionError):
            receive_item(item_id="i", source_ref="s", source_type="x",
                information="x", actor_ref="unknown", tick=1, event_id="e")


if __name__ == "__main__":
    unittest.main()
