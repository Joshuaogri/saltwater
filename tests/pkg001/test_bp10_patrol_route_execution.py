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
            "from_location_ref":"node-a","to_location_ref":"node-b","event_id":12,
        }
        self.executor=PostgresPatrolRouteExecutor(self.service,"trusted-session")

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
        result=self.executor.advance(
            route=self.route,route_execution_ref="route-1",
            field_activity_id=self.activity_id,completed_edge_count=2,
            current_location_ref="node-c",current_tick=15,reason="Route complete",
        )
        self.assertIsNone(result)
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
