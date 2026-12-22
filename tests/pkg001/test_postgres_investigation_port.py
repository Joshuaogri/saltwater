import unittest
from runtime.bp16_investigation import create_investigation, add_work_item
from runtime.postgres_investigation_port import (
    PostgresInvestigationPort, PostgresInvestigationPortError,
    PostgresBP16LocationReferenceValidator,
)


class Cursor:
    def __init__(self, row=None, rows=None):
        self.row, self.rows, self.calls = row, list(rows or []), []
    def execute(self, query, params=None):
        self.calls.append((query, params))
    def fetchone(self):
        return self.row
    def fetchall(self):
        return self.rows
    def __enter__(self):
        return self
    def __exit__(self, *_args):
        return False


class Connection:
    def __init__(self, cursor):
        self._cursor = cursor
    def cursor(self):
        return self._cursor
    def __enter__(self):
        return self
    def __exit__(self, *_args):
        return False


class BP16PostgresInvestigationPortTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(investigation_id="INV-1", case_id="CASE-1",
            title="Port test", actor_ref="player", authority_ref="BP30:test-authority", tick=10)

    def test_save_uses_atomic_snapshot_writer_and_expected_version(self):
        cursor = Cursor(("INV-1", 1, False))
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        result = port.save(self.inv, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=10,
            reason="Initial durable checkpoint", idempotency_key="bp16:inv1:v1")
        self.assertEqual(result, {"investigation_id":"INV-1","record_version":1,"replayed":False})
        query, params = cursor.calls[0]
        self.assertIn("save_investigation_snapshot", query)
        self.assertEqual(params[:3], ("INV-1","CASE-1",0))
        self.assertIn('"investigation_id":"INV-1"', params[3])
        self.assertEqual(len(cursor.calls), 2)
        projection_query, projection_params = cursor.calls[1]
        self.assertIn("record_investigation_activity", projection_query)
        self.assertEqual(projection_params[:4],
            ("CASE-1", "INV-1", self.inv.events[0].event_id,
             self.inv.events[0].kind))

    def test_shared_transaction_exposes_the_same_caller_owned_connection(self):
        cursor = Cursor()
        connection = Connection(cursor)
        port = PostgresInvestigationPort(lambda: connection)
        with port.transaction() as shared:
            self.assertIs(shared, connection)
            self.assertIs(shared.cursor(), cursor)

    def test_save_rejects_invalid_version_and_non_investigation(self):
        cursor = Cursor()
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        with self.assertRaises(ValueError):
            port.save(self.inv, expected_version=-1, actor_ref="player", authority_ref="BP30:test-authority", tick=10,
                reason="x", idempotency_key="key")
        with self.assertRaises(ValueError):
            port.save({}, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=10,
                reason="x", idempotency_key="key")
        self.assertEqual(cursor.calls, [])

    def test_reader_restores_snapshot(self):
        from runtime.bp16_investigation import investigation_snapshot
        cursor = Cursor((1, investigation_snapshot(self.inv)))
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        restored = port.get("INV-1")
        self.assertEqual(restored, self.inv)
        versioned = port.get_versioned("INV-1")
        self.assertEqual(versioned, (self.inv, 1))
        self.assertIn("record_version,snapshot", cursor.calls[0][0])

    def test_history_reader_is_chronological(self):
        cursor = Cursor(rows=[("SNAPSHOT:1","INVESTIGATION_SNAPSHOT_SAVED","player",10,
            "Initial",[], "key-1", {})])
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        rows = port.history("INV-1")
        self.assertEqual(rows[0]["event_kind"], "INVESTIGATION_SNAPSHOT_SAVED")
        self.assertIn("ORDER BY effective_tick,event_id", cursor.calls[0][0])

    def test_idempotent_snapshot_lookup_returns_original_action_snapshot(self):
        import json
        snapshot = {"investigation_id": "INV-1", "status": "ACTIVE"}
        cursor = Cursor(("npc-director:one", 15, "NPC completed task",
                         ["BP19:SOURCE-1"], json.dumps(snapshot), 8))
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        result = port.find_idempotent_snapshot("INV-1", "bp16:npc:result:1")
        self.assertEqual(result["actor_ref"], "npc-director:one")
        self.assertEqual(result["effective_tick"], 15)
        self.assertEqual(result["reason"], "NPC completed task")
        self.assertEqual(result["source_refs"], ("BP19:SOURCE-1",))
        self.assertEqual(result["snapshot"], snapshot)
        self.assertEqual(result["record_version"], 8)
        self.assertIn("JOIN sw_police.investigation_record", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], ("INV-1", "bp16:npc:result:1"))

    def test_idempotent_snapshot_lookup_returns_none_when_key_is_unknown(self):
        cursor = Cursor(None)
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        self.assertIsNone(port.find_idempotent_snapshot("INV-1", "bp16:unknown"))

    def test_database_failure_is_wrapped(self):
        class Broken:
            def __enter__(self):
                raise RuntimeError("offline")
            def __exit__(self, *_args):
                return False
        port = PostgresInvestigationPort(lambda: Broken())
        with self.assertRaises(PostgresInvestigationPortError):
            port.get("INV-1")

    def test_scene_persistence_requires_validator_and_checks_bp02_reference(self):
        scene = add_work_item(self.inv, record_id="SCENE-1", kind="SCENE", actor_ref="player",
            tick=11, reason="Record scene", attributes={"scene_owner_ref":"team:one",
            "location_ref":"bp02:bp02_district:SW-D01"})
        class RecordingValidator:
            def __init__(self): self.refs = []
            def validate_in_transaction(self, conn, ref): self.refs.append(ref)
        validator = RecordingValidator()
        cursor = Cursor(("INV-1", 1, False))
        port = PostgresInvestigationPort(lambda: Connection(cursor), location_validator=validator)
        port.save(scene, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=11,
                  reason="Save scene", idempotency_key="bp16:scene:1")
        self.assertEqual(validator.refs, ["bp02:bp02_district:SW-D01"])
        with self.assertRaises(ValueError):
            PostgresInvestigationPort(lambda: Connection(Cursor(("INV-1", 1, False)))).save(
                scene, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=11,
                reason="Reject unknown BP02 location", idempotency_key="bp16:scene:2")

    def test_default_port_always_uses_bp02_location_validator_for_scenes(self):
        scene = add_work_item(self.inv, record_id="SCENE-DEFAULT", kind="SCENE",
            actor_ref="player", authority_ref="BP30:test-authority", tick=11, reason="Record scene",
            attributes={"scene_owner_ref":"team:one",
                        "location_ref":"bp02:bp02_district:SW-D01"})
        cursor = Cursor((17,))
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        port.save(scene, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=11,
                  reason="Save scene through default BP02 validator",
                  idempotency_key="bp16:scene:default")
        self.assertIn("sw_geo.resolve_bp02_location", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], ("bp02:bp02_district:SW-D01",))
        self.assertIn("save_investigation_snapshot", cursor.calls[1][0])

    def test_all_location_bearing_work_items_reject_unmapped_geography(self):
        contextual = add_work_item(self.inv, record_id="LOCATION-NOTE",
            kind="CHRONOLOGY_NOTE", actor_ref="player", authority_ref="BP30:test-authority", tick=11,
            reason="Record contextual location",
            attributes={"location_ref":"unmapped:invented-place"})
        cursor = Cursor(("INV-1", 1, False))
        port = PostgresInvestigationPort(lambda: Connection(cursor))
        with self.assertRaises(ValueError):
            port.save(contextual, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=11,
                      reason="Reject unresolvable location",
                      idempotency_key="bp16:location:reject")
        self.assertEqual(cursor.calls, [])

        offmap = add_work_item(self.inv, record_id="OFFMAP-NOTE",
            kind="CHRONOLOGY_NOTE", actor_ref="player", authority_ref="BP30:test-authority", tick=11,
            reason="Record off-map context",
            attributes={"location_ref":"offmap:external:Port of departure"})
        offmap_cursor = Cursor(("INV-1", 1, False))
        PostgresInvestigationPort(lambda: Connection(offmap_cursor)).save(
            offmap, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=11,
            reason="Save explicit off-map context",
            idempotency_key="bp16:location:offmap")
        self.assertIn("save_investigation_snapshot", offmap_cursor.calls[0][0])
        self.assertNotIn("resolve_bp02_location", offmap_cursor.calls[0][0])

    def test_bp02_location_validator_resolves_spatial_id_and_keeps_offmap_context_nonspatial(self):
        validator = PostgresBP16LocationReferenceValidator()
        cursor = Cursor((17,))
        validator.validate_in_transaction(Connection(cursor), "bp02:bp02_district:SW-D01")
        self.assertIn("sw_geo.resolve_bp02_location", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], ("bp02:bp02_district:SW-D01",))
        self.assertIn("sw_geo.resolve_bp02_location", cursor.calls[0][0])
        offmap_cursor = Cursor()
        validator.validate_in_transaction(Connection(offmap_cursor), "offmap:external:Port of departure")
        self.assertEqual(offmap_cursor.calls, [])
        with self.assertRaises(ValueError):
            validator.validate_in_transaction(Connection(Cursor((None,))), "bp02:bp02_district:UNKNOWN")


if __name__ == "__main__":
    unittest.main()
