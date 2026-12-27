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
)
from runtime.bp22_crime_scene_store import PostgresBP22CrimeSceneStore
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
        scene = link_recovery_request(
            scene, recovery_ref="bp23:recovery-test", actor_ref="player",
            tick=108, event_id=f"{self.scene_id}:recovery",
            reason="Refer possible recovered item",
        )
        self.store.save_scene(scene, actor_ref=self.actor)

        restored = self.store.get_scene(self.scene_id, actor_ref=self.actor)
        self.assertEqual(restored, scene)
        self.assertEqual(restored.access_log[0].uncertainty, "Arrival time approximate")
        self.assertEqual(restored.search_areas[0].status, "PARTIAL")
        self.assertEqual(restored.notes[0].source_ref, "bp20:observation-test")
        self.assertEqual(restored.recovery_refs, ("bp23:recovery-test",))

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
