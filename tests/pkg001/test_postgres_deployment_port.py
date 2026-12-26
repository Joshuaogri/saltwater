import hashlib
import json
import unittest
from uuid import uuid4

from runtime.postgres_deployment_port import PostgresDeploymentPort


class Cursor:
    def __init__(self, row=None, rows=None):
        self.rows = list(rows) if rows is not None else [row]
        self.calls = []

    def execute(self, query, params=None):
        self.calls.append((query, params))

    def fetchone(self):
        return self.rows.pop(0) if self.rows else None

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


class BP08PostgresDeploymentPortTests(unittest.TestCase):
    def test_get_deployment_returns_canonical_bp08_record(self):
        deployment_id = uuid4()
        cursor = Cursor((deployment_id, "issued", "SWPS-UNIT-PATROL", "CALL-1", "SWADDR-1"))
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        result = port.get_deployment(deployment_id)
        self.assertEqual(result["status"], "issued")
        self.assertEqual(result["unit_id"], "SWPS-UNIT-PATROL")
        self.assertEqual(cursor.calls[0][1], (deployment_id,))

    def test_get_deployment_event_reads_exact_immutable_bp08_event(self):
        deployment_id = uuid4()
        cursor = Cursor((deployment_id, 901, "acknowledged", "acknowledged", 52, "CAD:CALL-1"))
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        result = port.get_deployment_event(deployment_id, 901)
        self.assertEqual(result["event_kind"], "acknowledged")
        self.assertEqual(result["source_event_id"], 901)
        self.assertIn("sw_police.unit_deployment_event", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], (deployment_id, 901))

    def test_transition_calls_atomic_database_function(self):
        deployment_id = uuid4()
        cursor = Cursor((deployment_id, "acknowledged", 901))
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        result = port.transition_deployment(
            deployment_id=deployment_id, expected_status="issued",
            resulting_status="acknowledged", event_kind="acknowledged",
            actor_ref="officer-person:19", reason="Radio acknowledgement",
            source_ref="CAD:CALL-1", idempotency_key="dispatch:CALL-1:ack",
            effective_tick=52,
        )
        self.assertEqual(result["event_id"], 901)
        self.assertIn("sw_police.transition_unit_deployment", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1][0], deployment_id)

    def test_corrected_destination_calls_atomic_bp12_bp11_writer(self):
        deployment_id = uuid4()
        assessment_id = uuid4()
        update_id = uuid4()
        cursor = Cursor((update_id, assessment_id, 901, False))
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        evidence = {
            "feasible": True,
            "world_tick": 54,
            "destination_node_ref": "bp02:node:corrected",
            "destination_location_ref": "bp02:location:corrected",
            "destination_location_type": "canonical_spatial",
            "destination_description": "Corrected destination from caller update",
            "destination_confidence": "high",
            "destination_source_ref": "CAD:CALL-1:location-correction",
            "total_ticks": 4,
            "route_leg_ticks": [4],
        }

        result = port.record_route_correction(
            deployment_id=deployment_id,
            incident_id=12,
            unit_id="SWPS-UNIT-PATROL",
            actor_ref="npc-director:00000000-0000-0000-0000-000000000001",
            effective_tick=54,
            route_evidence=evidence,
            idempotency_key="route:corrected:call-1",
        )

        self.assertEqual(result["update_id"], update_id)
        self.assertEqual(result["location_id"], 901)
        self.assertEqual(result["assessment_id"], assessment_id)
        self.assertIn("record_dispatch_route_correction", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], (
            deployment_id, 12, "SWPS-UNIT-PATROL",
            "npc-director:00000000-0000-0000-0000-000000000001", 54,
            json.dumps(evidence),
            "dispatch-route-correction:" + hashlib.sha256(b"route:corrected:call-1").hexdigest()[:40],
            "bp02:location:corrected", "canonical_spatial",
            "Corrected destination from caller update", "high",
            "CAD:CALL-1:location-correction",
        ))

    def test_route_update_acknowledgement_calls_controlled_database_writer(self):
        assessment_id = uuid4()
        acknowledgement_id = uuid4()
        deployment_id = uuid4()
        update_id = uuid4()
        cursor = Cursor(rows=[
            (update_id, "AUTH:19", deployment_id, "SWPS-UNIT-PATROL"),
            (acknowledgement_id, 904, False),
        ])
        port = PostgresDeploymentPort(lambda: Connection(cursor))

        result = port.record_route_update_acknowledgement(
            assessment_id=assessment_id,
            actor_ref="officer-person:19",
            source_ref="CAD:CALL-1:route-correction",
            idempotency_key="route-update-ack:call-1:19",
            effective_tick=54,
        )

        self.assertEqual(result["acknowledgement_id"], acknowledgement_id)
        self.assertEqual(result["assessment_id"], assessment_id)
        self.assertEqual(result["deployment_id"], deployment_id)
        self.assertEqual(result["unit_id"], "SWPS-UNIT-PATROL")
        self.assertEqual(result["event_id"], 904)
        self.assertIn("dispatch_route_update_queue", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], (assessment_id,))
        self.assertIn("acknowledge_dispatch_route_update", cursor.calls[1][0])
        self.assertEqual(cursor.calls[1][1], (
            update_id, "officer-person:19", "AUTH:19",
            "CAD:CALL-1:route-correction",
            "dispatch-route-ack:" + hashlib.sha256(b"route-update-ack:call-1:19").hexdigest()[:40],
            54,
        ))

    def test_create_calls_authorised_deployment_function(self):
        deployment_id = uuid4()
        membership_id = uuid4()
        cursor = Cursor((deployment_id, "authorised", "SWPS-UNIT-PATROL", 2, 902))
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        result = port.create_deployment(
            unit_id="SWPS-UNIT-PATROL", capability_code="patrol", incident_id=12,
            membership_ids=[membership_id], objective="Respond to incident",
            priority=2, actor_ref="officer-person:19", authority_ref="AUTH:19",
            source_ref="CAD:CALL-12", idempotency_key="dispatch:create:12",
            effective_tick=53,
        )
        self.assertEqual(result["deployment_id"], deployment_id)
        self.assertEqual(result["assigned_members"], 2)
        self.assertIn("create_authorised_unit_deployment", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1][1], "patrol")
        self.assertEqual(cursor.calls[0][1][3], [membership_id])

    def test_create_reserves_available_vehicle_in_same_transaction(self):
        deployment_id = uuid4()
        assignment_id = uuid4()
        cursor = Cursor(rows=[
            (deployment_id, "authorised", "SWPS-UNIT-PATROL", 2, 902),
            None,
            ("SWPS-ASSET-PATROL-01",),
            (assignment_id, 903),
        ])
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        result = port.create_deployment(
            unit_id="SWPS-UNIT-PATROL", capability_code="patrol", incident_id=12,
            membership_ids=[uuid4(), uuid4()], objective="Respond to incident",
            priority=2, actor_ref="officer-person:19", authority_ref="AUTH:19",
            source_ref="CAD:CALL-12", idempotency_key="dispatch:create:12",
            effective_tick=53,
        )
        self.assertEqual(result["deployment_id"], deployment_id)
        self.assertTrue(any(
            "assign_unit_deployment_vehicle" in query for query, _ in cursor.calls
        ))
        reservation_call = next(
            params for query, params in cursor.calls
            if "assign_unit_deployment_vehicle" in query
        )
        self.assertEqual(reservation_call[0], deployment_id)
        self.assertEqual(reservation_call[1], "SWPS-ASSET-PATROL-01")
        self.assertIn("'primary_vehicle'", next(
            query for query, params in cursor.calls
            if "assign_unit_deployment_vehicle" in query
        ))
        self.assertEqual(reservation_call[2], "officer-person:19")

    def test_service_principal_creation_records_route_under_npc_director_actor(self):
        deployment_id, assessment_id = uuid4(), uuid4()
        cursor = Cursor(rows=[
            (deployment_id, "authorised", "SWPS-UNIT-PATROL", 2, 902),
            None,
            None,
            (assessment_id, 4, False),
        ])
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        actor_ref = f"npc-director:{uuid4()}"
        route = {
            "release_id": "bp02-release:test-v1",
            "graph_version": "bp02-graph:test-v1",
            "policy_ref": "bp10-policy:test-v1",
            "policy_version": 1,
            "mode": "motor_vehicle",
            "origin_node_ref": "bp02:node:unit",
            "destination_node_ref": "bp02:node:incident",
            "route_edge_refs": ["bp02:edge:1"],
            "route_leg_ticks": [4],
            "total_ticks": 4,
            "world_tick": 56,
            "feasible": True,
        }

        result = port.create_deployment(
            unit_id="SWPS-UNIT-PATROL", capability_code="patrol", incident_id=12,
            membership_ids=[uuid4(), uuid4()], objective="Respond to incident",
            priority=2, actor_ref=actor_ref, authority_ref=actor_ref,
            source_ref="CAD:CALL-12", idempotency_key="dispatch:create:npc:12",
            effective_tick=56, route_evidence=route,
        )

        self.assertEqual(result["deployment_id"], deployment_id)
        route_call = next(
            params for query, params in cursor.calls
            if "record_dispatch_route_assessment" in query
        )
        self.assertEqual(route_call[3], actor_ref)

    def test_create_allows_a_foot_unit_without_allocated_vehicle(self):
        deployment_id = uuid4()
        cursor = Cursor(rows=[
            (deployment_id, "authorised", "SWPS-UNIT-FOOT", 2, 902),
            None,
            None,
        ])
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        result = port.create_deployment(
            unit_id="SWPS-UNIT-FOOT", capability_code="patrol", incident_id=13,
            membership_ids=[uuid4(), uuid4()], objective="Foot response",
            priority=3, actor_ref="officer-person:19", authority_ref="AUTH:19",
            source_ref="CAD:CALL-13", idempotency_key="dispatch:create:13",
            effective_tick=54,
        )
        self.assertEqual(result["deployment_id"], deployment_id)
        self.assertFalse(any(
            "assign_unit_deployment_vehicle" in query for query, _ in cursor.calls
        ))

    def test_route_reassessment_calls_authoritative_bp11_writer(self):
        deployment_id, assessment_id = uuid4(), uuid4()
        cursor = Cursor((assessment_id, 4, False))
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        actor_ref = f"npc-director:{uuid4()}"
        evidence = {
            "feasible": True,
            "world_tick": 57,
            "destination_node_ref": "bp02:node:corrected",
            "total_ticks": 4,
            "route_leg_ticks": [4],
        }

        result = port.record_route_assessment(
            deployment_id=deployment_id, incident_id=13,
            unit_id="SWPS-UNIT-TRAFFIC", actor_ref=actor_ref,
            effective_tick=57, route_evidence=evidence,
            idempotency_key="route:corrected:13",
        )

        self.assertEqual(result["assessment_id"], assessment_id)
        self.assertEqual(result["total_ticks"], 4)
        self.assertIn("record_dispatch_route_assessment", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1][3], actor_ref)

    def test_reassignment_handover_calls_authoritative_bp11_writer(self):
        prior, replacement, handover = uuid4(), uuid4(), uuid4()
        cursor = Cursor((handover, prior, replacement, False))
        port = PostgresDeploymentPort(lambda: Connection(cursor))

        result = port.record_reassignment_handover(
            prior_deployment_id=prior,
            replacement_deployment_id=replacement,
            actor_ref="npc-director:00000000-0000-0000-0000-000000000001",
            reason="Replacement unit acknowledged",
            source_ref="CAD:CALL-1",
            idempotency_key="handover:CALL-1",
            effective_tick=55,
        )

        self.assertEqual(result["handover_id"], handover)
        self.assertFalse(result["replayed"])
        self.assertIn("record_dispatch_reassignment_handover", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1][0:2], (prior, replacement))

    def test_current_tick_reads_authoritative_runtime_state(self):
        cursor = Cursor((55,))
        port = PostgresDeploymentPort(lambda: Connection(cursor))
        self.assertEqual(port.current_tick(), 55)
        self.assertIn("sw_runtime.state", cursor.calls[0][0])

    def test_create_rejects_non_uuid_membership(self):
        port = PostgresDeploymentPort(lambda: Connection(Cursor(None)))
        with self.assertRaises(ValueError):
            port.create_deployment(
                unit_id="SWPS-UNIT-PATROL", capability_code="patrol", incident_id=12,
                membership_ids=["not-a-uuid"], objective="Respond",
                priority=2, actor_ref="officer-person:19", authority_ref="AUTH:19",
                source_ref="CAD:CALL-12", idempotency_key="dispatch:create:12",
                effective_tick=53,
            )

    def test_transition_rejects_extra_or_missing_fields(self):
        port = PostgresDeploymentPort(lambda: Connection(Cursor(None)))
        with self.assertRaises(ValueError):
            port.transition_deployment(deployment_id=uuid4())


if __name__ == "__main__":
    unittest.main()
