import unittest
from uuid import uuid4
from unittest.mock import Mock

from runtime.bp10_patrol_routing import DeterministicPatrolRoutePlanner, RoadEdge
from runtime.bp10_patrol_route_execution import (
    PostgresPatrolRouteExecutor, PatrolRouteExecutionError,
)


class PatrolRouteExecutionTests(unittest.TestCase):
    def setUp(self):
        self.route = DeterministicPatrolRoutePlanner().plan(
            [RoadEdge("edge-1","node-a","node-b",3),
             RoadEdge("edge-2","node-b","node-c",2)],
            origin_ref="node-a",destination_ref="node-c",graph_version="SW-GEO-V1",
        )
        self.activity_id=uuid4()
        self.service=Mock()
        self.service.record_movement.return_value={
            "field_activity_id":self.activity_id,
            "from_location_ref":"node-a","to_location_ref":"node-b","sequence_no":1,"event_id":12,
        }
        self.history=Mock()
        self.history.read_history.return_value=[]
        self.executor=PostgresPatrolRouteExecutor(
            self.service,"trusted-session",movement_history_reader=self.history
        )

    def test_route_executor_requires_authorised_durable_movement_history(self):
        with self.assertRaises(TypeError):
            PostgresPatrolRouteExecutor(self.service, "trusted-session", None)

    def test_records_one_route_edge_through_authorised_bp10_service(self):
        result=self.executor.advance(
            route=self.route,route_execution_ref="route-1",
            field_activity_id=self.activity_id,completed_edge_count=0,
            current_location_ref="node-a",current_tick=10,reason="Proceed along planned route",
        )
        self.assertEqual(result["completed_edge_count"],1)
        self.assertFalse(result["route_complete"])
        kwargs=self.service.record_movement.call_args.kwargs
        self.assertEqual(kwargs["effective_tick"],13)
        self.assertIn("edge-1",kwargs["source_ref"])
        self.assertIn("SW-GEO-V1",kwargs["idempotency_key"])

    def test_completed_route_does_not_write_extra_movement(self):
        self.history.read_history.return_value=[
            {
                "movement_event_id":13,"field_activity_id":self.activity_id,
                "sequence_no":2,"from_location_ref":"node-b","to_location_ref":"node-c",
                "effective_tick":15,"source_ref":"bp10-route:route-1:edge-2",
            },
            {
                "movement_event_id":12,"field_activity_id":self.activity_id,
                "sequence_no":1,"from_location_ref":"node-a","to_location_ref":"node-b",
                "effective_tick":13,"source_ref":"bp10-route:route-1:edge-1",
            },
        ]
        result=self.executor.advance(
            route=self.route,route_execution_ref="route-1",
            field_activity_id=self.activity_id,completed_edge_count=2,
            current_location_ref="node-c",current_tick=15,reason="Route complete",
        )
        self.assertIsNone(result)
        self.service.record_movement.assert_not_called()

    def test_reconstructs_progress_from_authorised_persisted_movement_history(self):
        self.service.record_movement.return_value = {
            "field_activity_id": self.activity_id,
            "from_location_ref": "node-b", "to_location_ref": "node-c",
            "sequence_no": 2, "event_id": 13,
        }
        self.history.read_history.return_value=[{
            "movement_event_id":12,"field_activity_id":self.activity_id,
            "sequence_no":1,"from_location_ref":"node-a","to_location_ref":"node-b",
            "effective_tick":13,"source_ref":"bp10-route:route-1:edge-1",
        }]
        result=self.executor.advance(
            route=self.route,route_execution_ref="route-1",
            field_activity_id=self.activity_id,completed_edge_count=0,
            current_location_ref="node-a",current_tick=13,reason="Resume planned route",
        )
        self.assertEqual(result["completed_edge_count"],2)
        self.assertTrue(result["route_complete"])
        kwargs=self.service.record_movement.call_args.kwargs
        self.assertEqual(kwargs["from_location_ref"],"node-b")
        self.assertEqual(kwargs["to_location_ref"],"node-c")
        self.assertEqual(kwargs["effective_tick"],15)

    def test_incomplete_movement_history_fails_closed(self):
        self.history.read_history.return_value=[{
            "movement_event_id":12,"field_activity_id":self.activity_id,
            "sequence_no":2,"from_location_ref":"node-a","to_location_ref":"node-b",
            "effective_tick":13,"source_ref":"bp10-route:route-1:edge-1",
        }]
        with self.assertRaises(PatrolRouteExecutionError):
            self.executor.advance(
                route=self.route,route_execution_ref="route-1",
                field_activity_id=self.activity_id,completed_edge_count=0,
                current_location_ref="node-a",current_tick=13,reason="Resume",
            )
        self.service.record_movement.assert_not_called()

    def test_writer_failure_is_not_reported_as_route_progress(self):
        self.service.record_movement.side_effect=RuntimeError("database unavailable")
        with self.assertRaises(PatrolRouteExecutionError):
            self.executor.advance(
                route=self.route,route_execution_ref="route-1",
                field_activity_id=self.activity_id,completed_edge_count=0,
                current_location_ref="node-a",current_tick=10,reason="Proceed",
            )


if __name__=="__main__":
    unittest.main()
