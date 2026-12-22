import unittest
from dataclasses import FrozenInstanceError
from runtime.bp20_surveillance import (
    SurveillanceError, create_operation, register_source, set_operation_state,
    record_observation, set_source_status, link_source_record, assess_coverage,
    record_derivative, PostgresSurveillanceStore,
    prepare_surveillance_output, BP20AccessError
)
from runtime.bp38_record_store import InMemoryRecordStore


class BP20SurveillanceTests(unittest.TestCase):
    def planned(self):
        return create_operation(operation_id="surv-1", case_id="case-1",
            investigation_id="inv-1", purpose="Clarify a reported timeline",
            authority_ref="fictional-authority-1", scope="Defined game location",
            actor_ref="npc-director:director-1", tick=1, event_id="e1")

    def with_source(self):
        return register_source(self.planned(), source_id="src-1",
            source_type="FIXED_SOURCE", description="Fictional fixed camera",
            location_ref="premises-1", limitations="Partial view; intermittent recording",
            actor_ref="player", tick=2, event_id="e2")

    def active(self):
        return set_operation_state(self.with_source(), state="ACTIVE",
            actor_ref="player", tick=3, event_id="e3", reason="Begin game activity")

    def test_surveillance_view_requires_bp42_operation_sources_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        operation = self.with_source()
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "surveillance:surv-1",
                      "surveillance_review"),
            GameGrant(GameActorKind.PLAYER, "surveillance.read_field",
                      "surveillance:surv-1/field/status", "surveillance_review"),
        ]
        for source in ("case-1", "inv-1", "fictional-authority-1", "src-1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "surveillance_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp20-output-test")
        visible = prepare_surveillance_output(
            policy, actor=actor, operation=operation, action="read",
            purpose="surveillance_review", fields=("status", "scope"),
        )
        self.assertEqual(visible, {"status": "PLANNED"})
        with self.assertRaises(BP20AccessError):
            prepare_surveillance_output(
                policy, actor=actor, operation=operation, action="export",
                purpose="surveillance_review", fields=("status",),
            )

    def test_operation_links_existing_case_investigation_and_authority(self):
        op = self.planned()
        self.assertEqual((op.case_id, op.investigation_id, op.authority_ref),
                         ("case-1", "inv-1", "fictional-authority-1"))
        self.assertEqual(op.status, "PLANNED")

    def test_required_authority_and_actor(self):
        with self.assertRaises(SurveillanceError):
            create_operation(operation_id="s", case_id="c", investigation_id="i",
                purpose="p", authority_ref="", scope="x", actor_ref="player",
                tick=0, event_id="e")
        with self.assertRaises(PermissionError):
            create_operation(operation_id="s", case_id="c", investigation_id="i",
                purpose="p", authority_ref="a", scope="x", actor_ref="unknown",
                tick=0, event_id="e")

    def test_source_registration_and_unique_ids(self):
        op = self.with_source()
        self.assertEqual(op.sources[0].limitations, "Partial view; intermittent recording")
        with self.assertRaises(SurveillanceError):
            register_source(op, source_id="src-1", source_type="PHYSICAL",
                description="x", location_ref="y", limitations="z",
                actor_ref="player", tick=3, event_id="e3")

    def test_only_active_operation_records_observation(self):
        with self.assertRaises(SurveillanceError):
            record_observation(self.with_source(), observation_id="o1",
                source_id="src-1", observer_ref="player", tick=3,
                description="A person crossed the visible area", certainty="uncertain",
                limitation="Face not visible", event_id="e3")

    def test_observation_preserves_uncertainty_and_limits(self):
        op = record_observation(self.active(), observation_id="o1",
            source_id="src-1", observer_ref="npc-director:observer-1", tick=4,
            description="A person crossed the visible area", certainty="uncertain",
            limitation="Face not visible", event_id="e4")
        self.assertEqual(op.observations[0].certainty, "uncertain")
        self.assertEqual(op.observations[0].limitation, "Face not visible")

    def test_unavailable_source_cannot_produce_observation(self):
        op = set_source_status(self.with_source(), source_id="src-1",
            status="UNAVAILABLE", actor_ref="player", tick=3, event_id="e3",
            reason="Fictional device outage")
        op = set_operation_state(op, state="ACTIVE", actor_ref="player",
                                 tick=4, event_id="e4", reason="Start")
        with self.assertRaises(SurveillanceError):
            record_observation(op, observation_id="o1", source_id="src-1",
                observer_ref="player", tick=5, description="x", certainty="unknown",
                limitation="No capture", event_id="e5")

    def test_lifecycle_and_immutable_history(self):
        op = self.active()
        done = set_operation_state(op, state="COMPLETED", actor_ref="player",
            tick=4, event_id="e4", reason="Collection ended")
        self.assertEqual(done.end_tick, 4)
        self.assertEqual(op.status, "ACTIVE")
        with self.assertRaises(SurveillanceError):
            set_operation_state(done, state="ACTIVE", actor_ref="player",
                tick=5, event_id="e5", reason="Cannot reopen")


    def test_coverage_assessment_never_treats_no_observation_as_absence(self):
        assessment = assess_coverage(self.active())
        self.assertEqual(assessment.coverage_state,
                         "COVERAGE_WITH_NO_RECORDED_OBSERVATIONS")
        self.assertIn("not evidence", assessment.conclusion)
        self.assertEqual(assessment.observation_count, 0)

    def test_unavailable_sources_report_no_coverage_not_absence(self):
        op = set_source_status(self.with_source(), source_id="src-1",
            status="UNAVAILABLE", actor_ref="player", tick=3, event_id="e3",
            reason="Fictional source outage")
        assessment = assess_coverage(op)
        self.assertEqual(assessment.coverage_state, "NO_AVAILABLE_COVERAGE")
        self.assertIn("no conclusion", assessment.conclusion.lower())
        self.assertEqual(assessment.available_source_ids, ())

    def test_external_source_link_is_reference_only_and_unique(self):
        op = link_source_record(self.planned(), source_ref="bp19:interview-1",
            actor_ref="player", tick=2, event_id="e2", reason="Related record")
        self.assertEqual(op.external_source_refs, ("bp19:interview-1",))
        with self.assertRaises(SurveillanceError):
            link_source_record(op, source_ref="bp19:interview-1",
                actor_ref="player", tick=3, event_id="e3", reason="Duplicate")

    def test_event_ids_and_history_are_append_only(self):
        op = self.planned()
        with self.assertRaises(FrozenInstanceError):
            op.status = "ACTIVE"
        with self.assertRaises(SurveillanceError):
            register_source(op, source_id="src-1", source_type="CCTV",
                description="x", location_ref="y", limitations="z",
                actor_ref="player", tick=2, event_id="e1")

    def test_source_owner_and_effective_period_are_preserved(self):
        op = register_source(self.planned(), source_id="src-period",
            source_type="FIXED_SOURCE", description="Fixed source",
            location_ref="premises-2", limitations="Narrow view",
            owner_ref="NPC:operator-1", effective_from_tick=2,
            effective_to_tick=5, actor_ref="player", tick=2, event_id="e2")
        source = op.sources[0]
        self.assertEqual(source.owner_ref, "NPC:operator-1")
        self.assertEqual((source.effective_from_tick, source.effective_to_tick), (2, 5))

    def test_observation_records_context_and_method(self):
        op = self.active()
        op = record_observation(op, observation_id="o-context",
            source_id="src-1", observer_ref="player", tick=4,
            description="A vehicle passed", certainty="uncertain",
            limitation="Partial view", context="North entrance",
            method="FIXED_SOURCE", event_id="e4")
        self.assertEqual(op.observations[0].context, "North entrance")
        self.assertEqual(op.observations[0].method, "FIXED_SOURCE")

    def test_source_effective_period_blocks_out_of_period_observation(self):
        op = register_source(self.planned(), source_id="src-period",
            source_type="FIXED_SOURCE", description="Fixed source",
            location_ref="premises-2", limitations="Narrow view",
            owner_ref="NPC:operator-1", effective_from_tick=2,
            effective_to_tick=3, actor_ref="player", tick=2, event_id="e2")
        op = set_operation_state(op, state="ACTIVE", actor_ref="player",
            tick=3, event_id="e3", reason="Start")
        with self.assertRaisesRegex(SurveillanceError, "effective period"):
            record_observation(op, observation_id="o-late", source_id="src-period",
                observer_ref="player", tick=4, description="x", certainty="uncertain",
                limitation="x", event_id="e4")

    def test_authorized_operation_can_be_activated(self):
        op = set_operation_state(self.planned(), state="AUTHORIZED",
            actor_ref="player", tick=2, event_id="e2", reason="Game approval")
        op = set_operation_state(op, state="ACTIVE", actor_ref="player",
            tick=3, event_id="e3", reason="Start")
        self.assertEqual(op.status, "ACTIVE")

    def test_derivative_links_original_observation_without_rewriting_it(self):
        op = record_observation(self.active(), observation_id="o-source",
            source_id="src-1", observer_ref="player", tick=4,
            description="A person crossed the visible area", certainty="uncertain",
            limitation="Face not visible", event_id="e4")
        original = op.observations[0]
        op = record_derivative(op, derivative_id="summary-1",
            content="One uncertain crossing was observed.",
            source_observation_ids=("o-source",), actor_ref="player",
            tick=5, event_id="e5", reason="Player summary")
        self.assertEqual(op.observations[0], original)
        self.assertEqual(op.derivatives[0].source_observation_ids, ("o-source",))

    def test_bp38_store_round_trips_operation_across_store_instances(self):
        records = InMemoryRecordStore()
        first = PostgresSurveillanceStore(records)
        operation = self.active()
        first.save(operation, actor_ref="player:primary")
        restored = PostgresSurveillanceStore(records).get("surv-1", actor_ref="player:primary")
        self.assertEqual(restored, operation)
        self.assertEqual(PostgresSurveillanceStore(records).list(actor_ref="player:primary"), (operation,))

    def test_bp38_store_preserves_source_observation_and_derivative_history(self):
        records = InMemoryRecordStore()
        store = PostgresSurveillanceStore(records)
        operation = self.active()
        operation = record_observation(operation, observation_id="persist-observation",
            source_id="src-1", observer_ref="player", tick=4,
            description="A vehicle passed", certainty="uncertain",
            limitation="Partial view", event_id="e4")
        operation = record_derivative(operation, derivative_id="persist-summary",
            content="One uncertain vehicle passage.",
            source_observation_ids=("persist-observation",), actor_ref="player",
            tick=5, event_id="e5", reason="Player summary")
        store.save(operation, actor_ref="player:primary")
        restored = PostgresSurveillanceStore(records).get("surv-1", actor_ref="player:primary")
        self.assertEqual(restored, operation)
        self.assertEqual(restored.observations[0].description, "A vehicle passed")
        self.assertEqual(restored.derivatives[0].source_observation_ids,
                         ("persist-observation",))
        history = records.get_history(records.find_by_reference(
            PostgresSurveillanceStore._reference("surv-1"))[0].record_id)
        self.assertEqual([item.version for item in history], [1])


if __name__ == "__main__":
    unittest.main()
