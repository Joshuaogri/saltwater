import unittest
from unittest.mock import MagicMock

from runtime.bp10_access_node_connector import PostgresPatrolAccessNodeResolver
from runtime.bp10_patrol_route_policy import (
    BP10PatrolTravelPolicyProvider,
    PatrolRoadGraphUnavailable,
    PostgresBP02PatrolRouteFeasibility,
    PostgresBP02RoadGraphReader,
)


class BP02PatrolRoutePolicyTests(unittest.TestCase):
    def _graph_connect(self, release_rows, segment_rows):
        cur = MagicMock()
        cur.fetchall.side_effect = [release_rows, segment_rows]
        cursor_cm = MagicMock()
        cursor_cm.__enter__.return_value = cur
        conn = MagicMock()
        conn.__enter__.return_value = conn
        conn.cursor.return_value = cursor_cm
        return MagicMock(return_value=conn), cur

    def _segments(self):
        return [
            ("SEG-A", "NODE-A", "NODE-B", 80, "both",
             ["pedestrian", "motor_vehicle"], "public",
             {"version": "SW-GEO-V1"}),
            ("SEG-B", "NODE-B", "NODE-C", 80, "both",
             ["pedestrian", "motor_vehicle"], "public",
             {"version": "SW-GEO-V1"}),
        ]

    def test_reads_only_accepted_release_and_manifest_complete_graph(self):
        connect, cur = self._graph_connect(
            [("SW-BP02-OPERATIONAL-GEOGRAPHY-V1", True, {"road_segments": 2})],
            self._segments(),
        )
        graph = PostgresBP02RoadGraphReader(connect).read()
        self.assertEqual(graph.graph_version, "SW-GEO-V1")
        self.assertEqual(len(graph.geography_payload["network"]["segments"]), 2)
        self.assertEqual(cur.execute.call_count, 2)

    def test_missing_release_or_segment_count_mismatch_fails_closed(self):
        connect, _ = self._graph_connect([], [])
        with self.assertRaises(PatrolRoadGraphUnavailable):
            PostgresBP02RoadGraphReader(connect).read()
        connect, _ = self._graph_connect(
            [("SW-BP02-OPERATIONAL-GEOGRAPHY-V1", True, {"road_segments": 3})],
            self._segments(),
        )
        with self.assertRaises(PatrolRoadGraphUnavailable):
            PostgresBP02RoadGraphReader(connect).read()

    def test_unit_travel_policy_is_versioned_and_unknown_units_fail_closed(self):
        provider = BP10PatrolTravelPolicyProvider()
        foot = provider.for_unit("general_patrol", world_tick=5)
        vehicle = provider.for_unit("traffic_road_policing", world_tick=5)
        self.assertEqual(foot.policy_ref, "SW-BP10-PATROL-TRAVEL-POLICY-V1")
        self.assertEqual(foot.mode, "pedestrian")
        self.assertEqual(vehicle.mode, "motor_vehicle")
        with self.assertRaises(PatrolRoadGraphUnavailable):
            provider.for_unit("unknown_unit", world_tick=5)

    def test_npc_route_feasibility_resolves_access_and_uses_current_bp02_graph(self):
        connect, _ = self._graph_connect(
            [("SW-BP02-OPERATIONAL-GEOGRAPHY-V1", True, {"road_segments": 2})],
            self._segments(),
        )
        resolver = PostgresPatrolAccessNodeResolver(lambda: None)
        resolver.resolve_location_node = lambda ref, effective_tick: {
            "DEPOT-AP": "NODE-A", "CHECKPOINT-AP": "NODE-C",
        }[ref]
        feasibility = PostgresBP02PatrolRouteFeasibility(
            PostgresBP02RoadGraphReader(connect), resolver,
            BP10PatrolTravelPolicyProvider(),
        )
        self.assertTrue(feasibility(
            "DEPOT-AP", ("CHECKPOINT-AP",), 12, "general_patrol"
        ))
        self.assertEqual(feasibility.last_route_evidence["graph_version"], "SW-GEO-V1")
        self.assertEqual(feasibility.last_route_evidence["mode"], "pedestrian")
        self.assertEqual(feasibility.last_route_evidence["route_edge_refs"], ("SEG-A", "SEG-B"))
        evidence = feasibility.last_route_evidence
        self.assertTrue(evidence["feasible"])
        self.assertEqual(evidence["release_id"], "SW-BP02-OPERATIONAL-GEOGRAPHY-V1")
        self.assertEqual(evidence["destination_node_ref"], "NODE-C")
        self.assertGreater(evidence["total_ticks"], 0)
        self.assertEqual(evidence["total_ticks"], sum(evidence["route_leg_ticks"]))

    def test_closed_route_and_unresolved_access_point_are_not_feasible(self):
        connect, _ = self._graph_connect(
            [("SW-BP02-OPERATIONAL-GEOGRAPHY-V1", True, {"road_segments": 2})],
            self._segments(),
        )
        resolver = PostgresPatrolAccessNodeResolver(lambda: None)
        resolver.resolve_location_node = lambda ref, effective_tick: (
            {"DEPOT": "NODE-A", "DEST": "NODE-C"}[ref]
        )
        provider = BP10PatrolTravelPolicyProvider(
            lambda tick: {"closed_segment_refs": ("SEG-A", "SEG-B")}
        )
        feasibility = PostgresBP02PatrolRouteFeasibility(
            PostgresBP02RoadGraphReader(connect), resolver, provider,
        )
        self.assertFalse(feasibility("DEPOT", ("DEST",), 4, "general_patrol"))
        resolver.resolve_location_node = lambda ref, effective_tick: (
            "NODE-A" if ref == "DEPOT" else (_ for _ in ()).throw(LookupError("unmapped"))
        )
        self.assertFalse(feasibility("DEPOT", ("UNMAPPED",), 4, "general_patrol"))

    def test_conditions_provider_applies_tick_specific_congestion_and_weather(self):
        seen = []
        def conditions(tick):
            seen.append(tick)
            return {"segment_congestion": {"SEG-A": 1.5},
                    "segment_weather": {"SEG-B": 2.0}}
        provider = BP10PatrolTravelPolicyProvider(conditions)
        policy = provider.for_unit("general_patrol", world_tick=31)
        self.assertEqual(seen, [31])
        self.assertEqual(policy.segment_congestion["SEG-A"], 1.5)
        self.assertEqual(policy.segment_weather["SEG-B"], 2.0)


if __name__ == "__main__":
    unittest.main()
