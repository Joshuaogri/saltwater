import unittest
from unittest.mock import MagicMock
from uuid import NAMESPACE_URL, uuid4, uuid5

from runtime.bp10_npc_patrol_postgres import (
    PostgresNPCPatrolInputReader, PostgresNPCPatrolActivityExecutor,
    NPCPatrolPersistenceError,
)
from runtime.bp10_npc_patrol import NPCPatrolDecision


class NPCPatrolPostgresTests(unittest.TestCase):
    def bind(self, reader, authorize=None):
        reader.bind_bp42(authorize or (lambda action, resource, purpose: True))
        return reader

    def connection(self, fetchone_values=(), fetchall_values=(), deployment_schema=None):
        cur = MagicMock()
        values = list(fetchone_values)
        cur.fetchone.side_effect = ([(deployment_schema,), *values] if deployment_schema is not None else values)
        cur.fetchall.return_value = list(fetchall_values)
        cursor_cm = MagicMock()
        cursor_cm.__enter__.return_value = cur
        conn = MagicMock()
        conn.__enter__.return_value = conn
        conn.cursor.return_value = cursor_cm
        factory = MagicMock(return_value=conn)
        return factory, cur

    def test_missing_deployment_schema_returns_explicit_unavailable_empty_snapshot(self):
        factory, cur = self.connection(deployment_schema=False)
        reader = self.bind(PostgresNPCPatrolInputReader(factory, lambda *_args: True))
        snapshot = reader(1)
        self.assertEqual(snapshot["availability"], "unavailable")
        self.assertEqual(snapshot["opportunities"], [])
        self.assertEqual(cur.execute.call_count, 1)

    def test_reader_uses_authoritative_tick_and_verified_attendance(self):
        deployment_id, personnel_id = uuid4(), uuid4()
        officer = (deployment_id, "SWPS-UNIT-PATROL", "NODE-01", "authority-1",
                   personnel_id, 7001, True, True, "general_patrol", ["patrol", "first_response"])
        plan_id, beat_id = uuid4(), uuid4()
        factory, cur = self.connection([officer], [(plan_id, beat_id, "BEAT-A", "high",
                                                      ["AP-01"], "Visible patrol")], deployment_schema=True)
        reader = self.bind(PostgresNPCPatrolInputReader(
            factory, lambda origin, checkpoints, tick, unit_type: origin == "NODE-01" and unit_type == "general_patrol"
        ))
        snapshot = reader(14)
        self.assertTrue(snapshot["officer_present"])
        self.assertTrue(snapshot["officer_qualified"])
        self.assertTrue(snapshot["resources_ready"])
        self.assertEqual(snapshot["opportunities"][0].beat_ref, str(beat_id))
        self.assertEqual(len(cur.execute.call_args_list[1].args[1]), 12)
        self.assertEqual(snapshot["available_capabilities"], ("patrol",))
        self.assertEqual(snapshot["opportunities"][0].required_capabilities, frozenset({"patrol"}))
        self.assertIn("personnel_qualification_current", reader._ELIGIBLE_SQL)
        self.assertIn("sw_auth.is_player_person_bound(p.person_id)", reader._ELIGIBLE_SQL)
        self.assertNotIn("sw_player.identity_binding", reader._ELIGIBLE_SQL)
        self.assertIn("req.capability_code=CASE u.unit_type_code", reader._ELIGIBLE_SQL)
        self.assertEqual(reader.last_context[str(beat_id)]["personnel_id"], personnel_id)

    def test_reader_does_not_offer_unroutable_or_unmapped_beat(self):
        deployment_id, personnel_id = uuid4(), uuid4()
        officer = (deployment_id, "SWPS-UNIT-PATROL", "UNRESOLVED-AP", "authority-1",
                   personnel_id, 7001, True, True, "general_patrol", ["patrol"])
        plan_id, beat_id = uuid4(), uuid4()
        factory, _ = self.connection([officer], [(plan_id, beat_id, "BEAT-A", "routine",
                                                    ["AP-UNKNOWN"], "Patrol")], deployment_schema=True)
        reader = self.bind(PostgresNPCPatrolInputReader(factory, lambda *args: False))
        snapshot = reader(3)
        self.assertFalse(snapshot["opportunities"][0].route_feasible)
        self.assertEqual(reader.last_context, {})

    def test_no_authoritative_npc_candidate_keeps_officer_unavailable(self):
        factory, _ = self.connection([None], deployment_schema=True)
        snapshot = self.bind(PostgresNPCPatrolInputReader(factory, lambda *args: True))(2)
        self.assertFalse(snapshot["officer_present"])
        self.assertEqual(snapshot["opportunities"], [])

    def test_reader_fails_closed_before_database_when_bp42_is_not_bound(self):
        factory, _ = self.connection([None])
        reader = PostgresNPCPatrolInputReader(factory, lambda *args: True)
        with self.assertRaises(NPCPatrolPersistenceError):
            reader(2)
        factory.assert_not_called()

    def test_reader_fails_closed_when_linked_person_read_is_denied(self):
        deployment_id, personnel_id = uuid4(), uuid4()
        officer = (deployment_id, "SWPS-UNIT-PATROL", "NODE-01", "authority-1",
                   personnel_id, 7001, True, True, "general_patrol", ["patrol"])
        factory, _ = self.connection([officer], [], deployment_schema=True)
        reader = self.bind(
            PostgresNPCPatrolInputReader(factory, lambda *args: True),
            authorize=lambda action, resource, purpose: resource != "person:7001",
        )
        with self.assertRaises(NPCPatrolPersistenceError):
            reader(14)
        self.assertEqual(reader.last_context, {})

    def test_executor_fails_closed_before_database_when_patrol_action_is_denied(self):
        beat_id = uuid4()
        reader = self.bind(
            PostgresNPCPatrolInputReader(lambda: None, lambda *args: True),
            authorize=lambda action, resource, purpose: resource != "npc/simulation/patrol_execute",
        )
        reader.last_context = {str(beat_id): {"beat_id": beat_id}}
        factory, _ = self.connection([])
        executor = PostgresNPCPatrolActivityExecutor(factory, reader)
        with self.assertRaises(NPCPatrolPersistenceError):
            executor(
                NPCPatrolDecision("propose_patrol", str(beat_id), "test", 1.0),
                world_tick=9, idempotency_key="saltwater:bp10:npc:denied",
            )
        factory.assert_not_called()

    def test_executor_rechecks_authority_and_writes_durable_activity(self):
        deployment_id, personnel_id, person_id = uuid4(), uuid4(), 7001
        beat_id = uuid4()
        reader = self.bind(PostgresNPCPatrolInputReader(lambda: None, lambda *args: True))
        reader.last_context = {str(beat_id): {
            "deployment_id": deployment_id, "personnel_id": personnel_id,
            "person_id": person_id, "location_ref": "NODE-01",
            "beat_id": beat_id, "beat_code": "BEAT-A", "objective": "Visible patrol",
        }}
        current = (deployment_id, "SWPS-UNIT-PATROL", "NODE-01", "authority",
                   personnel_id, person_id, True, True, "general_patrol", ["patrol"])
        activity_id = uuid5(NAMESPACE_URL, "saltwater:bp10:npc:beat:9")
        factory, cur = self.connection([current, (activity_id, "en_route", 123)])
        executor = PostgresNPCPatrolActivityExecutor(factory, reader)
        result = executor(
            NPCPatrolDecision("propose_patrol", str(beat_id), "test", 1.0),
            world_tick=9, idempotency_key="saltwater:bp10:npc:beat:9",
        )
        self.assertTrue(result["accepted"])
        self.assertEqual(result["npc_personnel_id"], str(personnel_id))
        self.assertEqual(len(cur.execute.call_args_list[0].args[1]), 12)
        self.assertEqual(len(cur.execute.call_args_list[1].args[1]), 8)

    def test_executor_fails_if_authoritative_eligibility_changed(self):
        deployment_id, personnel_id, person_id = uuid4(), uuid4(), 7001
        beat_id = uuid4()
        reader = self.bind(PostgresNPCPatrolInputReader(lambda: None, lambda *args: True))
        reader.last_context = {str(beat_id): {
            "deployment_id": deployment_id, "personnel_id": personnel_id,
            "person_id": person_id, "location_ref": "NODE-01",
            "beat_id": beat_id, "beat_code": "BEAT-A", "objective": "Visible patrol",
        }}
        factory, cur = self.connection([None])
        executor = PostgresNPCPatrolActivityExecutor(factory, reader)
        with self.assertRaises(NPCPatrolPersistenceError):
            executor(
                NPCPatrolDecision("propose_patrol", str(beat_id), "test", 1.0),
                world_tick=10, idempotency_key="saltwater:bp10:npc:beat:10",
            )
        self.assertEqual(cur.execute.call_count, 1)
        self.assertEqual(len(cur.execute.call_args.args[1]), 12)


if __name__ == "__main__":
    unittest.main()
