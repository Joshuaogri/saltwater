"""BP22 durable scene persistence acceptance against disposable PostgreSQL only."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp22_crime_scenes import (
    create_scene, set_scene_state, record_access, add_search_area,
    update_search_area, add_scene_note, link_recovery_request,
    add_scene_boundary, record_scene_hazard, record_search_activity,
    record_scene_handover,
)
from runtime.bp22_crime_scene_store import (
    PostgresBP22CrimeSceneStore, validate_bp22_checkpoint_records,
)
from runtime.recovery import CheckpointSource, PostgresRecoveryStore
from runtime.bp38_record_store import PostgresRecordStore


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP22PostgresScenePersistenceTests(unittest.TestCase):
    def setUp(self):
        self.actor = f"player:bp22-test-{uuid4().hex[:12]}"
        self.records = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor, action, resource, purpose: True,
        )
        self.store = PostgresBP22CrimeSceneStore(self.records)
        self.scene_id = f"SC-{uuid4().hex[:12].upper()}"

    def build_scene(self):
        scene = create_scene(
            scene_id=self.scene_id, scene_type="ROOM",
            location_ref="bp04:premises-test",
            authority_ref="bp30:authority-test",
            purpose="Disposable BP22 persistence acceptance",
            actor_ref="player", tick=100, event_id=f"{self.scene_id}:created",
            case_refs=(f"case:CASE-{uuid4().hex[:8].upper()}",),
            incident_refs=(f"bp12:incident-{uuid4().hex[:8]}",),
        )
        for state, tick in (("DESIGNATED", 101), ("ASSESSED", 102), ("CONTROLLED", 103)):
            scene = set_scene_state(
                scene, state=state, actor_ref="player", tick=tick,
                event_id=f"{self.scene_id}:{state}", reason=f"{state} acceptance",
            )
        return scene

    def test_scene_round_trip_and_append_only_correction_history(self):
        scene = self.build_scene()
        self.store.save_scene(scene, actor_ref=self.actor)
        self.store.save_scene(scene, actor_ref=self.actor)  # exact replay is a no-op

        scene = record_access(
            scene, access_id="ACCESS-1", person_ref="person:PERSON-TEST",
            role="FIRST_RESPONDER", action="ENTER",
            purpose="Initial response", zone_ref="bp04:zone-test",
            actor_ref="player", tick=104, event_id=f"{self.scene_id}:access",
            uncertainty="Arrival time approximate",
        )
        scene = add_search_area(
            scene, area_id="AREA-1", description="North room",
            actor_ref="player", tick=105, event_id=f"{self.scene_id}:area",
            limitations="Furniture obstructs part of area",
        )
        scene = update_search_area(
            scene, area_id="AREA-1", state="PARTIAL",
            limitations="One section remains inaccessible",
            actor_ref="player", tick=106, event_id=f"{self.scene_id}:area-partial",
            reason="Incomplete coverage",
        )
        scene = add_scene_note(
            scene, note_id="NOTE-1", description="Visible mark recorded",
            source_ref="bp20:observation-test", certainty="Direct observation",
            limitation="Origin unknown", actor_ref="player", tick=107,
            event_id=f"{self.scene_id}:note",
        )
        scene = add_scene_boundary(
            scene, boundary_id="BND-1", description="North edge",
            access_point_refs=("bp04:access-point-test",), confidence="UNCERTAIN",
            limitation="Exact edge not surveyed", actor_ref="player", tick=108,
            event_id=f"{self.scene_id}:boundary",
        )
        scene = record_scene_hazard(
            scene, hazard_id="HZ-1", category="CONTAMINATION",
            description="Potential cross-contamination", severity="HIGH",
            controls="Restricted access", escalation_ref="bp30:decision-test",
            limitations="Source not confirmed", actor_ref="player", tick=109,
            event_id=f"{self.scene_id}:hazard",
        )
        scene = record_search_activity(
            scene, activity_id="SEARCH-1", area_id="AREA-1",
            method="Visual examination", person_refs=("person:PERSON-TEST",),
            observations="No obvious damage observed", limitations="Low-light conditions",
            actor_ref="player", tick=110, event_id=f"{self.scene_id}:search",
        )
        scene = link_recovery_request(
            scene, recovery_ref="bp23:recovery-test",
            source_ref="bp20:observation-test", collector_ref="person:PERSON-TEST",
            context="Located during the recorded search",
            limitations="Condition not assessed", actor_ref="player",
            tick=111, event_id=f"{self.scene_id}:recovery",
            reason="Refer possible recovered item",
        )
        scene = record_scene_handover(
            scene, to_actor_ref="npc-director:scene-manager",
            scope="Scene examination", reason="Next shift assumes control",
            actor_ref="player", tick=112, event_id=f"{self.scene_id}:handover",
        )
        self.store.save_scene(scene, actor_ref=self.actor)

        restored = self.store.get_scene(self.scene_id, actor_ref=self.actor)
        self.assertEqual(restored, scene)
        self.assertEqual(restored.access_log[0].uncertainty, "Arrival time approximate")
        self.assertEqual(restored.search_areas[0].status, "PARTIAL")
        self.assertEqual(restored.notes[0].source_ref, "bp20:observation-test")
        self.assertEqual(restored.recovery_refs, ("bp23:recovery-test",))
        self.assertEqual(restored.boundaries[0].confidence, "UNCERTAIN")
        self.assertEqual(restored.hazards[0].status, "OPEN")
        self.assertEqual(restored.search_activities[0].method, "Visual examination")
        self.assertEqual(restored.recovery_links[0].collector_ref, "person:PERSON-TEST")
        self.assertEqual(restored.events[-1].kind, "SCENE_HANDED_OVER")

        reference = self.store._reference(self.scene_id)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute("""
                SELECT record_id,version,supersedes_record_id
                FROM sw_core.canonical_record
                WHERE references_json @> %s::jsonb
                ORDER BY version
            """, (psycopg.types.json.Jsonb([reference]),)).fetchall()
            event_count = conn.execute("""
                SELECT count(*)
                FROM sw_core.canonical_record_event e
                JOIN sw_core.canonical_record r ON r.record_id=e.record_id
                WHERE r.references_json @> %s::jsonb
            """, (psycopg.types.json.Jsonb([reference]),)).fetchone()[0]
        self.assertEqual([row[1] for row in rows], [1, 2])
        self.assertEqual(rows[1][2], rows[0][0])
        self.assertEqual(event_count, 2)

    def test_bp39_checkpoint_captures_and_bp22_owner_validates_real_records(self):
        scene = self.build_scene()
        self.store.save_scene(scene, actor_ref=self.actor)
        scene = set_scene_state(
            scene, state="EXAMINATION", actor_ref="player", tick=113,
            event_id=f"{self.scene_id}:EXAMINATION", reason="Version-chain checkpoint acceptance",
        )
        self.store.save_scene(scene, actor_ref=self.actor)
        recovery = PostgresRecoveryStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"])
        )
        checkpoint_id = recovery.capture_checkpoint(CheckpointSource(
            environment="disposable-ci", project="saltwater", branch="main",
            database="saltwater_test", actor_ref="test:bp22-owner-validator",
            approval_ref="approval:BP22-BP39-POSTGRES-ACCEPTANCE",
        ))
        checkpoint_report = recovery.validate_checkpoint(checkpoint_id)
        self.assertEqual(checkpoint_report["checkpoint_id"], str(checkpoint_id))
        self.assertEqual(checkpoint_report["gates"]["manifest_identity"]["status"], "pass")
        self.assertEqual(checkpoint_report["gates"]["domain_record_manifest"]["status"], "pass")
        self.assertEqual(checkpoint_report["gates"]["permission_hidden_truth"]["status"], "pass")
        domain_manifest = recovery.validate_domain_record_manifest(checkpoint_id)
        self.assertEqual(domain_manifest["status"], "pass")
        owner_report = validate_bp22_checkpoint_records(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            checkpoint_report,
        )
        self.assertEqual(owner_report["status"], "pass")
        self.assertTrue(owner_report["checkpoint_digest_matches"])
        self.assertEqual(owner_report["records_without_matching_event"], 0)
        self.assertEqual(owner_report["records_with_non_single_event_history"], 0)
        self.assertEqual(owner_report["broken_version_links"], 0)

    def test_list_returns_latest_scene_version_only(self):
        scene = self.build_scene()
        self.store.save_scene(scene, actor_ref=self.actor)
        updated = set_scene_state(
            scene, state="EXAMINATION", actor_ref="player", tick=104,
            event_id=f"{self.scene_id}:EXAMINATION", reason="Examination started",
        )
        self.store.save_scene(updated, actor_ref=self.actor)
        listed = [item for item in self.store.list_scenes(actor_ref=self.actor)
                  if item.scene_id == self.scene_id]
        self.assertEqual(listed, [updated])


if __name__ == "__main__":
    unittest.main()
