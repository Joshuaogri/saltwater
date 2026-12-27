import unittest

from runtime.bp22_crime_scenes import (
    create_scene, set_scene_state, record_access, add_search_area,
    update_search_area, add_scene_note, link_recovery_request,
    add_scene_boundary, record_scene_hazard, record_search_activity,
    record_scene_handover,
)
from runtime.bp22_crime_scene_store import (
    BP22StoreError, PostgresBP22CrimeSceneStore, validate_bp22_checkpoint_records,
)
from runtime.bp38_record_store import InMemoryRecordStore


class _FakeCursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.statements = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.statements.append((sql, params))

    def fetchone(self):
        return self.rows.pop(0)


class _FakeConnection:
    def __init__(self, rows):
        self.cursor_value = _FakeCursor(rows)
        self.closed = False

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self.cursor_value

    def close(self):
        self.closed = True


class BP22CrimeSceneStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP22CrimeSceneStore(self.records)
        self.actor = "player:bp22-store-test"

    def scene(self):
        scene = create_scene(
            scene_id="SC-STORE-1", scene_type="ROOM",
            location_ref="bp04:premises-1",
            authority_ref="bp30:authority-1",
            purpose="Examine a reported incident location",
            actor_ref="player", tick=10, event_id="SC-STORE-1:created",
            case_refs=("case:CASE-1",), incident_refs=("bp12:incident-1",),
        )
        scene = set_scene_state(
            scene, state="DESIGNATED", actor_ref="player", tick=11,
            event_id="SC-STORE-1:designated", reason="Authority confirmed",
        )
        scene = set_scene_state(
            scene, state="ASSESSED", actor_ref="player", tick=12,
            event_id="SC-STORE-1:assessed", reason="Initial assessment complete",
        )
        return set_scene_state(
            scene, state="CONTROLLED", actor_ref="player", tick=13,
            event_id="SC-STORE-1:controlled", reason="Scene control established",
        )

    def test_scene_round_trip_restores_all_nested_records(self):
        scene = self.scene()
        scene = record_access(
            scene, access_id="ACCESS-1", person_ref="person:PERSON-1",
            role="FIRST_RESPONDER", action="ENTER",
            purpose="Initial response", zone_ref="bp04:zone-1",
            actor_ref="player", tick=14, event_id="SC-STORE-1:access-1",
            uncertainty="Arrival time approximate",
        )
        scene = add_search_area(
            scene, area_id="AREA-1", description="North room",
            actor_ref="player", tick=15, event_id="SC-STORE-1:area-1",
            limitations="Furniture obstructs part of area",
        )
        scene = update_search_area(
            scene, area_id="AREA-1", state="PARTIAL",
            limitations="One section remains inaccessible",
            actor_ref="player", tick=16, event_id="SC-STORE-1:area-partial",
            reason="Incomplete coverage",
        )
        scene = add_scene_note(
            scene, note_id="NOTE-1", description="Visible mark recorded",
            source_ref="bp20:observation-1", certainty="Direct observation",
            limitation="Origin unknown", actor_ref="player", tick=17,
            event_id="SC-STORE-1:note-1",
        )
        scene = link_recovery_request(
            scene, recovery_ref="bp23:recovery-1", actor_ref="player",
            tick=18, event_id="SC-STORE-1:recovery-1",
            reason="Refer possible recovered item",
        )

        self.store.save_scene(scene, actor_ref=self.actor)
        restored = self.store.get_scene(scene.scene_id, actor_ref=self.actor)
        self.assertEqual(restored, scene)
        self.assertEqual(restored.access_log[0].uncertainty, "Arrival time approximate")
        self.assertEqual(restored.search_areas[0].status, "PARTIAL")
        self.assertEqual(restored.notes[0].source_ref, "bp20:observation-1")
        self.assertEqual(restored.recovery_refs, ("bp23:recovery-1",))

    def test_extended_boundary_hazard_search_recovery_and_handover_round_trip(self):
        scene = self.scene()
        scene = add_scene_boundary(
            scene, boundary_id="BND-1", description="North edge",
            access_point_refs=("bp04:access-point-1",), confidence="UNCERTAIN",
            limitation="Exact edge not surveyed", actor_ref="player", tick=14,
            event_id="SC-STORE-1:boundary",
        )
        scene = record_scene_hazard(
            scene, hazard_id="HZ-1", category="CONTAMINATION",
            description="Potential cross-contamination risk", severity="HIGH",
            controls="Restricted access and clean-zone procedure",
            escalation_ref="bp30:decision-1", limitations="Source not confirmed",
            actor_ref="player", tick=15, event_id="SC-STORE-1:hazard",
        )
        scene = add_search_area(
            scene, area_id="AREA-1", description="North room",
            actor_ref="player", tick=16, event_id="SC-STORE-1:area",
            limitations="Furniture obstructs part of area",
        )
        scene = record_search_activity(
            scene, activity_id="SEARCH-1", area_id="AREA-1",
            method="Visual examination", person_refs=("person:PERSON-1",),
            observations="No obvious damage observed", limitations="Low-light conditions",
            actor_ref="player", tick=17, event_id="SC-STORE-1:search",
        )
        scene = link_recovery_request(
            scene, recovery_ref="bp23:recovery-1", source_ref="bp20:observation-1",
            collector_ref="person:PERSON-1", context="Located during search",
            limitations="Condition not assessed", actor_ref="player",
            tick=18, event_id="SC-STORE-1:recovery-detail", reason="BP23 handover",
        )
        scene = record_scene_handover(
            scene, to_actor_ref="npc-director:scene-manager",
            scope="Scene examination", reason="Shift handover",
            actor_ref="player", tick=19, event_id="SC-STORE-1:handover",
        )
        self.store.save_scene(scene, actor_ref=self.actor)
        restored = self.store.get_scene(scene.scene_id, actor_ref=self.actor)
        self.assertEqual(restored, scene)
        self.assertEqual(restored.boundaries[0].confidence, "UNCERTAIN")
        self.assertEqual(restored.hazards[0].severity, "HIGH")
        self.assertEqual(restored.search_activities[0].person_refs, ("person:PERSON-1",))
        self.assertEqual(restored.recovery_links[0].collector_ref, "person:PERSON-1")
        self.assertEqual(restored.events[-1].kind, "SCENE_HANDED_OVER")

    def test_updates_append_bp38_versions_without_overwriting_history(self):
        scene = self.scene()
        self.store.save_scene(scene, actor_ref=self.actor)
        original = self.records.find_by_reference(
            self.store._reference(scene.scene_id), actor_ref=self.actor
        )[0]
        updated = set_scene_state(
            scene, state="EXAMINATION", actor_ref="player", tick=14,
            event_id="SC-STORE-1:examination", reason="Examination started",
        )
        self.store.save_scene(updated, actor_ref=self.actor)
        latest = self.store.get_scene(scene.scene_id, actor_ref=self.actor)
        history = self.records.get_history(original.record_id)
        self.assertEqual(latest.status, "EXAMINATION")
        self.assertEqual(len(history), 2)
        self.assertEqual(history[0].payload()["status"], "CONTROLLED")
        self.assertEqual(history[1].payload()["status"], "EXAMINATION")

    def test_identical_save_is_idempotent_and_list_restores_only_current_scenes(self):
        scene = self.scene()
        self.store.save_scene(scene, actor_ref=self.actor)
        self.store.save_scene(scene, actor_ref=self.actor)
        rows = self.store.list_scenes(actor_ref=self.actor)
        self.assertEqual(rows, (scene,))
        record = self.records.find_by_reference(
            self.store._reference(scene.scene_id), actor_ref=self.actor
        )[0]
        self.assertEqual(len(self.records._records), 1)
        self.assertEqual(len(self.records._events), 1)

    def test_bp39_checkpoint_owner_validator_matches_bp22_records_and_history(self):
        conn = _FakeConnection([
            (2, "bp22-digest"),
            (2, "bp22-digest", 0, 0, 0),
        ])
        report = validate_bp22_checkpoint_records(
            lambda: conn, {"checkpoint_id": "checkpoint-bp22-1"}
        )
        self.assertEqual(report["status"], "pass")
        self.assertTrue(report["checkpoint_digest_matches"])
        self.assertEqual(report["records_without_matching_event"], 0)
        self.assertTrue(conn.closed)
        self.assertEqual(
            conn.cursor_value.statements[0][1],
            ("checkpoint-bp22-1", "investigations", "crime_scene.record"),
        )

    def test_bp39_checkpoint_owner_validator_fails_closed_on_digest_or_history_drift(self):
        conn = _FakeConnection([
            (2, "checkpoint-digest"),
            (2, "different-current-digest", 0, 1, 0),
        ])
        report = validate_bp22_checkpoint_records(
            lambda: conn, {"checkpoint_id": "checkpoint-bp22-2"}
        )
        self.assertEqual(report["status"], "fail")
        self.assertFalse(report["checkpoint_digest_matches"])
        self.assertEqual(report["records_with_non_single_event_history"], 1)

    def test_store_rejects_non_scene_and_wrong_identity(self):
        with self.assertRaises(BP22StoreError):
            self.store.save_scene({"scene_id": "bad"}, actor_ref=self.actor)
        self.store.save_scene(self.scene(), actor_ref=self.actor)
        self.assertIsNotNone(self.store.get_scene("SC-STORE-1", actor_ref=self.actor))


if __name__ == "__main__":
    unittest.main()
