import unittest

from runtime.bp10_patrol_routing import (
    DeterministicPatrolRoutePlanner, PatrolRouteError, RoadEdge, build_bp02_road_edges, next_patrol_route_leg,
)
from runtime.bp10_npc_patrol import (
    NPCPatrolDecisionEngine, PatrolOpportunity,
)


class PatrolRoutePlannerTests(unittest.TestCase):
    def setUp(self):
        self.planner = DeterministicPatrolRoutePlanner()

    def test_chooses_lowest_cost_and_stable_tie_break(self):
        edges = [
            RoadEdge("z", "A", "C", 2),
            RoadEdge("b", "A", "B", 1),
            RoadEdge("c", "B", "C", 1),
        ]
        route = self.planner.plan(edges, origin_ref="A", destination_ref="C",
                                  graph_version="bp02:v1")
        self.assertEqual(route.edge_refs, ("b", "c"))
        self.assertEqual(route.location_refs, ("A", "B", "C"))
        self.assertEqual(route.total_ticks, 2)

    def test_closures_weather_congestion_and_capability_are_respected(self):
        edges = [
            RoadEdge("closed", "A", "C", 1, open_for_travel=False),
            RoadEdge("restricted", "A", "B", 1, capability_tags=frozenset({"4x4"})),
            RoadEdge("open", "A", "C", 2, congestion_factor=2, weather_factor=1.5),
        ]
        route = self.planner.plan(edges, origin_ref="A", destination_ref="C",
                                  graph_version="bp02:v2")
        self.assertEqual(route.edge_refs, ("open",))
        self.assertEqual(route.total_ticks, 6)

    def test_route_execution_advances_one_leg_and_respects_travel_ticks(self):
        route = self.planner.plan([
            RoadEdge("e1","A","B",3), RoadEdge("e2","B","C",2),
        ],origin_ref="A",destination_ref="C",graph_version="SW-GEO-V1")
        first = next_patrol_route_leg(route,completed_edge_count=0,
                                      current_location_ref="A",current_tick=10)
        self.assertEqual((first.edge_ref,first.from_location_ref,first.to_location_ref,
                          first.departure_tick,first.arrival_tick),("e1","A","B",10,13))
        second = next_patrol_route_leg(route,completed_edge_count=1,
                                       current_location_ref="B",current_tick=13)
        self.assertEqual((second.edge_ref,second.departure_tick,second.arrival_tick),("e2",13,15))
        self.assertIsNone(next_patrol_route_leg(route,completed_edge_count=2,
                                                current_location_ref="C",current_tick=15))

    def test_route_execution_rejects_location_teleport_or_wrong_progress(self):
        route = self.planner.plan([RoadEdge("e1","A","B",1)],
                                  origin_ref="A",destination_ref="B",graph_version="v1")
        with self.assertRaises(PatrolRouteError):
            next_patrol_route_leg(route,completed_edge_count=0,
                                  current_location_ref="B",current_tick=1)

    def test_no_route_is_not_replaced_with_teleport(self):
        with self.assertRaises(PatrolRouteError):
            self.planner.plan([RoadEdge("x", "A", "B", 1)],
                              origin_ref="A", destination_ref="C",
                              graph_version="bp02:v1")

    def test_bp02_network_snapshot_generates_bidirectional_mode_specific_edges(self):
        payload = {"network":{"segments":[
            {"id":"S1","from_node_id":"N1","to_node_id":"N2","length_m":100,
             "modes":["motor_vehicle","pedestrian"],"access":"public","direction":"both"},
            {"id":"S2","from_node_id":"N2","to_node_id":"N3","length_m":100,
             "modes":["emergency"],"access":"emergency_only","direction":"both"},
        ]}}
        edges = build_bp02_road_edges(payload,mode="motor_vehicle",speed_metres_per_tick=50)
        self.assertEqual(len(edges),2)
        route = self.planner.plan(edges,origin_ref="N1",destination_ref="N2",
                                  graph_version="SW-GEO-V1",available_capabilities={"motor_vehicle"})
        self.assertEqual(route.edge_refs,("S1",))
        self.assertEqual(route.total_ticks,2)

    def test_bp02_closure_overlay_removes_canonical_segment(self):
        payload = {"network":{"segments":[
            {"id":"S1","from_node_id":"N1","to_node_id":"N2","length_m":100,
             "modes":["pedestrian"],"access":"public","direction":"both"},
        ]}}
        edges = build_bp02_road_edges(payload,mode="pedestrian",speed_metres_per_tick=50,
                                      closed_segment_refs={"S1"})
        with self.assertRaises(PatrolRouteError):
            self.planner.plan(edges,origin_ref="N1",destination_ref="N2",
                              graph_version="SW-GEO-V1",available_capabilities={"pedestrian"})

    def test_same_location_has_zero_cost(self):
        route = self.planner.plan([], origin_ref="A", destination_ref="A",
                                  graph_version="bp02:v1")
        self.assertEqual(route.location_refs, ("A",))
        self.assertEqual(route.total_ticks, 0)


class NPCPatrolDecisionTests(unittest.TestCase):
    def setUp(self):
        self.engine = NPCPatrolDecisionEngine()

    def test_selects_highest_scoring_feasible_known_opportunity(self):
        result = self.engine.decide([
            PatrolOpportunity("beat-b", 2, 0.5, 0.2, 0.1),
            PatrolOpportunity("beat-a", 2, 0.5, 0.2, 0.1),
            PatrolOpportunity("beat-c", 9, 1, 1, 0.1, route_feasible=False),
        ], officer_present=True, officer_qualified=True, unit_available=True,
           resources_ready=True, known_information_refs={"demand:known"})
        self.assertEqual(result.action, "propose_patrol")
        self.assertEqual(result.beat_ref, "beat-a")

    def test_unknown_demand_and_coverage_do_not_influence_npc_choice(self):
        result = self.engine.decide([
            PatrolOpportunity("unverified", 2, 100, 100, 0.1,
                              coverage_source_ref="not-known", demand_source_ref="not-known"),
            PatrolOpportunity("verified", 2, 0, 0, 0.1),
        ], officer_present=True, officer_qualified=True, unit_available=True,
           resources_ready=True, known_information_refs={"known-only"})
        self.assertEqual(result.beat_ref,"unverified")

    def test_blocks_absent_or_unready_officer(self):
        result = self.engine.decide([], officer_present=False, officer_qualified=True,
            unit_available=True, resources_ready=True, known_information_refs=())
        self.assertEqual(result.action, "remain_available")

    def test_does_not_assign_committed_or_overloaded_opportunities(self):
        result = self.engine.decide([
            PatrolOpportunity("committed", 10, 1, 1, 0.1, active_commitment=True),
            PatrolOpportunity("overloaded", 10, 1, 1, 1.0),
        ], officer_present=True, officer_qualified=True, unit_available=True,
           resources_ready=True, known_information_refs=(), workload_limit=1.0)
        self.assertEqual(result.action, "remain_available")


if __name__ == "__main__":
    unittest.main()
