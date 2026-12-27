import unittest
from dataclasses import FrozenInstanceError
from runtime.bp22_crime_scenes import (
    SceneError, create_scene, set_scene_state, record_access, add_search_area,
    update_search_area, add_scene_note, link_recovery_request,
    add_scene_boundary, update_scene_boundary, record_scene_hazard,
    update_scene_hazard, record_search_activity, record_scene_handover,
    make_source_version_reader, prepare_scene_output, BP22AccessError
)


class BP22CrimeSceneTests(unittest.TestCase):
    def scene(self):
        return create_scene(scene_id="scene-1", scene_type="ROOM",
            location_ref="bp04:premises-1", authority_ref="game-authority-1",
            purpose="Examine a reported incident location", actor_ref="player",
            tick=1, event_id="e1", case_refs=("case-1",), incident_refs=("incident-1",))

    def controlled(self):
        s = self.scene()
        for state, n in [("DESIGNATED", 2), ("ASSESSED", 3), ("CONTROLLED", 4)]:
            s = set_scene_state(s, state=state, actor_ref="npc-director:scene-manager",
                tick=n, event_id=f"e{n}", reason="Game scene progression")
        return s

    def test_scene_links_canonical_refs_without_copying(self):
        s = self.scene()
        self.assertEqual(s.location_ref, "bp04:premises-1")
        self.assertEqual(s.case_refs, ("case-1",))
        self.assertEqual(s.incident_refs, ("incident-1",))

    def test_bp22_source_version_reader_fingerprints_owned_scene_record(self):
        scene = self.scene()
        reader = make_source_version_reader(
            lambda scene_id: scene if scene_id == scene.scene_id else None)
        first = reader("BP22:SCENE-scene-1")
        self.assertTrue(first.startswith("BP22-SHA256:"))
        self.assertEqual(first, reader("BP22:SCENE-scene-1"))
        self.assertIsNone(reader("BP22:SCENE-missing"))
        self.assertIsNone(reader("BP23:SCENE-scene-1"))
        updated = set_scene_state(scene, state="DESIGNATED",
            actor_ref="npc-director:scene-manager", tick=2,
            event_id="e2", reason="Scene designated")
        updated_reader = make_source_version_reader(
            lambda scene_id: updated if scene_id == updated.scene_id else None)
        self.assertNotEqual(first, updated_reader("BP22:SCENE-scene-1"))

    def test_scene_output_requires_bp42_record_source_and_field_permissions(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        scene = self.scene()
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "scene:scene-1", "scene_review"),
            GameGrant(GameActorKind.PLAYER, "read", "source:bp04:premises-1", "scene_review:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:game-authority-1", "scene_review:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:case-1", "scene_review:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:incident-1", "scene_review:source"),
            GameGrant(GameActorKind.PLAYER, "read_field",
                      "scene:scene-1/field/location_ref", "scene_review"),
        ), InMemoryGameAccessAudit(), "bp22-output-test")
        visible = prepare_scene_output(
            policy, actor_ref="player", scene=scene, action="read",
            purpose="scene_review", fields=("location_ref",),
        )
        self.assertEqual(visible, {"location_ref": "bp04:premises-1"})
        with self.assertRaises(BP22AccessError):
            prepare_scene_output(
                policy, actor_ref="player", scene=scene, action="export",
                purpose="scene_review", fields=("location_ref",),
            )

    def test_scene_requires_authority_and_valid_actor(self):
        with self.assertRaises(SceneError):
            create_scene(scene_id="s", scene_type="x", location_ref="l",
                authority_ref="", purpose="p", actor_ref="player", tick=0, event_id="e")
        with self.assertRaises(PermissionError):
            create_scene(scene_id="s", scene_type="x", location_ref="l",
                authority_ref="a", purpose="p", actor_ref="stranger", tick=0, event_id="e")

    def test_lifecycle_release_and_reopen(self):
        s = self.controlled()
        released = set_scene_state(s, state="RELEASED", actor_ref="player",
            tick=5, event_id="e5", reason="Examination ended")
        reopened = set_scene_state(released, state="REOPENED", actor_ref="player",
            tick=6, event_id="e6", reason="New relevant information")
        self.assertEqual(s.status, "CONTROLLED")
        self.assertEqual(reopened.status, "REOPENED")

    def test_access_log_records_entries_exits_and_uncertainty(self):
        s = record_access(self.controlled(), access_id="a1", person_ref="person-1",
            role="FIRST_RESPONDER", action="ENTER", purpose="Initial response",
            zone_ref="zone-1", actor_ref="player", tick=5, event_id="e5")
        s = record_access(s, access_id="a2", person_ref="person-1",
            role="FIRST_RESPONDER", action="EXIT", purpose="Leave scene",
            zone_ref="zone-1", actor_ref="player", tick=6, event_id="e6")
        self.assertEqual([a.action for a in s.access_log], ["ENTER", "EXIT"])

    def test_access_log_never_fabricated_after_scene_closed(self):
        s = self.controlled()
        s = set_scene_state(s, state="RELEASED", actor_ref="player",
            tick=5, event_id="e5", reason="Release")
        s = set_scene_state(s, state="CLOSED", actor_ref="player",
            tick=6, event_id="e6", reason="Close")
        with self.assertRaises(SceneError):
            record_access(s, access_id="a", person_ref="p", role="x",
                action="ENTER", purpose="x", zone_ref="z", actor_ref="player",
                tick=7, event_id="e7")

    def test_search_area_partial_status_preserves_limitations(self):
        s = add_search_area(self.controlled(), area_id="area-1",
            description="North room section", actor_ref="player", tick=5,
            event_id="e5", limitations="Furniture obstructs part of area")
        s = update_search_area(s, area_id="area-1", state="PARTIAL",
            limitations="One section remains inaccessible", actor_ref="player",
            tick=6, event_id="e6", reason="Incomplete coverage")
        self.assertEqual(s.search_areas[0].status, "PARTIAL")
        self.assertIn("inaccessible", s.search_areas[0].limitations)

    def test_completed_search_area_cannot_be_rewritten(self):
        s = add_search_area(self.controlled(), area_id="area-1",
            description="Area", actor_ref="player", tick=5, event_id="e5")
        s = update_search_area(s, area_id="area-1", state="IN_PROGRESS",
            limitations="No known issue", actor_ref="player", tick=6,
            event_id="e6", reason="Start")
        s = update_search_area(s, area_id="area-1", state="COMPLETED",
            limitations="Scope completed", actor_ref="player", tick=7,
            event_id="e7", reason="Finished")
        with self.assertRaises(SceneError):
            update_search_area(s, area_id="area-1", state="PARTIAL",
                limitations="Correction", actor_ref="player", tick=8,
                event_id="e8", reason="Invalid rewrite")

    def test_scene_notes_keep_certainty_and_limitations(self):
        s = add_scene_note(self.controlled(), note_id="n1",
            description="A visible mark was noted", actor_ref="player",
            tick=5, event_id="e5", certainty="Direct observation",
            limitation="Origin unknown", source_ref="bp20:observation-1")
        self.assertEqual(s.notes[0].limitation, "Origin unknown")
        self.assertEqual(s.notes[0].source_ref, "bp20:observation-1")

    def test_recovery_links_bp23_without_owning_exhibits(self):
        s = link_recovery_request(self.controlled(), recovery_ref="bp23:recovery-1",
            actor_ref="player", tick=5, event_id="e5", reason="Refer possible item")
        self.assertEqual(s.recovery_refs, ("bp23:recovery-1",))

    def test_boundaries_are_versioned_and_uncertainty_is_explicit(self):
        s = add_scene_boundary(
            self.controlled(), boundary_id="BND-1", description="North edge",
            access_point_refs=("bp04:access-point-1",), confidence="UNCERTAIN",
            limitation="Exact edge not surveyed", actor_ref="player", tick=5,
            event_id="e5",
        )
        s = update_scene_boundary(
            s, boundary_id="BND-1", status="REVISED", confidence="ESTIMATED",
            limitation="Revised from the available property plan", actor_ref="player",
            tick=6, event_id="e6", reason="Boundary reviewed",
        )
        self.assertEqual(s.boundaries[0].status, "REVISED")
        self.assertEqual(s.boundaries[0].confidence, "ESTIMATED")
        self.assertIn("property plan", s.boundaries[0].limitation)

    def test_hazards_and_contamination_controls_are_recorded_and_escalated(self):
        s = record_scene_hazard(
            self.controlled(), hazard_id="HZ-1", category="CONTAMINATION",
            description="Potential cross-contamination risk", severity="HIGH",
            controls="Restricted access and clean-zone procedure",
            escalation_ref="bp30:decision-1", limitations="Source of risk not confirmed",
            actor_ref="player", tick=5, event_id="e5",
        )
        s = update_scene_hazard(
            s, hazard_id="HZ-1", status="ESCALATED",
            controls="Specialist review requested",
            limitations="Risk remains until review", actor_ref="player",
            tick=6, event_id="e6", reason="Specialist review required",
        )
        self.assertEqual(s.hazards[0].status, "ESCALATED")
        self.assertEqual(s.hazards[0].severity, "HIGH")
        self.assertEqual(s.hazards[0].escalation_ref, "bp30:decision-1")

    def test_search_activity_records_method_people_observations_and_limits(self):
        s = add_search_area(
            self.controlled(), area_id="area-1", description="North room",
            actor_ref="player", tick=5, event_id="e5",
            limitations="Furniture obstructs part of area",
        )
        s = record_search_activity(
            s, activity_id="SEARCH-1", area_id="area-1",
            method="Visual examination", person_refs=("person:PERSON-1",),
            observations="No obvious damage observed",
            limitations="Low-light conditions", actor_ref="player", tick=6,
            event_id="e6",
        )
        activity = s.search_activities[0]
        self.assertEqual(activity.method, "Visual examination")
        self.assertEqual(activity.person_refs, ("person:PERSON-1",))
        self.assertEqual(activity.observations, "No obvious damage observed")
        self.assertEqual(activity.limitations, "Low-light conditions")

    def test_recovery_link_keeps_source_collector_context_and_handover(self):
        s = link_recovery_request(
            self.controlled(), recovery_ref="bp23:recovery-1",
            source_ref="bp20:observation-1", collector_ref="person:PERSON-1",
            context="Item located during the recorded search",
            limitations="Condition not yet assessed", actor_ref="player",
            tick=5, event_id="e5", reason="Transfer to BP23",
        )
        s = record_scene_handover(
            s, to_actor_ref="npc-director:scene-manager", scope="Scene examination",
            reason="Next shift assumes scene control", actor_ref="player",
            tick=6, event_id="e6",
        )
        self.assertEqual(s.recovery_links[0].source_ref, "bp20:observation-1")
        self.assertEqual(s.recovery_links[0].collector_ref, "person:PERSON-1")
        self.assertIn("recorded search", s.recovery_links[0].context)
        self.assertEqual(s.events[-1].kind, "SCENE_HANDED_OVER")
        self.assertIn("npc-director:scene-manager", s.events[-1].detail)

    def test_immutable_history_and_unique_event_ids(self):
        s = self.scene()
        with self.assertRaises(FrozenInstanceError):
            s.status = "CLOSED"
        with self.assertRaises(SceneError):
            set_scene_state(s, state="DESIGNATED", actor_ref="player",
                tick=2, event_id="e1", reason="Duplicate event")


if __name__ == "__main__":
    unittest.main()
