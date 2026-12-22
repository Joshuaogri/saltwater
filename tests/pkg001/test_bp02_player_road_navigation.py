import unittest
from types import SimpleNamespace

from runtime.bp10_patrol_route_policy import PostgresBP02RoadGraphReader, PatrolRoadGraphUnavailable
from runtime.bp02_player_road_navigation import (
    BP02PlayerRoadNavigation,
    PlayerRoadNavigationUnavailable,
)


class FakeGraphReader:
    def __init__(self, segments):
        self.snapshot = SimpleNamespace(
            release_id="SW-BP02-OPERATIONAL-GEOGRAPHY-V1",
            graph_version="SW-GEO-V1",
            geography_payload={"network": {"segments": segments}},
        )

    def read(self):
        return self.snapshot


class FakeAccessResolver:
    def __init__(self, refs):
        self.refs = refs
        self.seen_ticks = []

    def resolve_location_node(self, ref, *, effective_tick):
        self.seen_ticks.append(effective_tick)
        if ref not in self.refs:
            raise LookupError("unapproved or unknown endpoint")
        return self.refs[ref]



class FakeRoadIndexCursor:
    def __init__(self, responses):
        self.responses = iter(responses)
        self.statements = []

    def execute(self, statement, params=None):
        self.statements.append((statement, params))

    def fetchall(self):
        return next(self.responses)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class FakeRoadIndexConnection:
    def __init__(self, responses):
        self.fake_cursor = FakeRoadIndexCursor(responses)

    def cursor(self):
        return self.fake_cursor

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class BP02RoadNameIndexReaderTests(unittest.TestCase):
    def test_reads_road_names_joined_to_canonical_segment_endpoints(self):
        connection = FakeRoadIndexConnection([
            [("SW-BP02-OPERATIONAL-GEOGRAPHY-V1", True)],
            [("Crown Street", "NODE-A", "NODE-B"), ("Crown Street", "NODE-B", "NODE-C")],
        ])
        reader = PostgresBP02RoadGraphReader(lambda: connection)
        rows = reader.read_road_name_index()
        self.assertEqual(rows, (
            ("Crown Street", "NODE-A", "NODE-B"),
            ("Crown Street", "NODE-B", "NODE-C"),
        ))
        self.assertIn("JOIN sw_geo.bp02_road", connection.fake_cursor.statements[1][0])
        self.assertIn("s.road_source_id", connection.fake_cursor.statements[1][0])

    def test_refuses_road_name_index_when_release_is_not_accepted(self):
        connection = FakeRoadIndexConnection([
            [("SW-BP02-OPERATIONAL-GEOGRAPHY-V1", False)],
        ])
        reader = PostgresBP02RoadGraphReader(lambda: connection)
        with self.assertRaises(PatrolRoadGraphUnavailable):
            reader.read_road_name_index()

class BP02PlayerRoadNavigationTests(unittest.TestCase):
    def setUp(self):
        self.segments = [
            {
                "id": "SEG-A",
                "from_node_id": "NODE-A",
                "to_node_id": "NODE-B",
                "length_m": 40,
                "direction": "both",
                "modes": ["motor_vehicle", "pedestrian"],
                "access": "public",
                "road_name": "Harbour Avenue", "record": {"version": "SW-GEO-V1"},
            },
            {
                "id": "SEG-B",
                "from_node_id": "NODE-B",
                "to_node_id": "NODE-C",
                "length_m": 60,
                "direction": "forward",
                "modes": ["motor_vehicle", "pedestrian"],
                "access": "public",
                "road_name": "Civic Road", "record": {"version": "SW-GEO-V1"},
            },
            {
                "id": "SEG-RESTRICTED",
                "from_node_id": "NODE-A",
                "to_node_id": "NODE-C",
                "length_m": 10,
                "direction": "both",
                "modes": ["emergency"],
                "access": "emergency_only",
                "road_name": "Restricted Road",
                "record": {"version": "SW-GEO-V1"},
            },
        ]
        self.resolver = FakeAccessResolver({
            "NODE-A": "NODE-A",
            "NODE-C": "NODE-C",
            "DEPOT-ACCESS": "NODE-A",
            "CIVIC-ACCESS": "NODE-C",
        })
        self.service = BP02PlayerRoadNavigation(
            FakeGraphReader(self.segments), self.resolver
        )

    def test_atlas_road_label_resolves_to_exact_canonical_junction_ids(self):
        result = self.service.find_road_nodes("Harbour Avenue")
        self.assertIn("BP02 ROAD LOCATION CHOICES", result)
        self.assertIn("Road: Harbour Avenue", result)
        self.assertIn("NODE-A", result)
        self.assertIn("NODE-B", result)

    def test_ambiguous_or_unknown_road_labels_fail_closed(self):
        with self.assertRaisesRegex(PlayerRoadNavigationUnavailable, "ambiguous"):
            self.service.find_road_nodes("Road")
        with self.assertRaisesRegex(PlayerRoadNavigationUnavailable, "No accepted BP02 road name"):
            self.service.find_road_nodes("Unknown Boulevard")

    def test_structured_route_plan_preserves_canonical_leg_identity(self):
        plan = self.service.plan_route(
            mode="car", origin_ref="DEPOT-ACCESS",
            destination_ref="CIVIC-ACCESS", effective_tick=17,
        )
        self.assertEqual(plan.origin_node_ref, "NODE-A")
        self.assertEqual(plan.destination_node_ref, "NODE-C")
        self.assertEqual(plan.release_id, "SW-BP02-OPERATIONAL-GEOGRAPHY-V1")
        self.assertEqual(plan.graph_version, "SW-GEO-V1")
        self.assertEqual(plan.distance_m, 100)
        self.assertEqual(
            [(step.segment_ref, step.from_node_ref, step.to_node_ref, step.distance_m)
             for step in plan.steps],
            [("SEG-A", "NODE-A", "NODE-B", 40), ("SEG-B", "NODE-B", "NODE-C", 60)],
        )

    def test_car_route_uses_canonical_graph_and_returns_named_ordered_legs(self):
        result = self.service.preview(
            mode="car", origin_ref="DEPOT-ACCESS",
            destination_ref="CIVIC-ACCESS", effective_tick=17,
        )
        self.assertIn("Distance: 100 fictional metres", result)
        self.assertIn("Harbour Avenue [SEG-A] — NODE-A → NODE-B — 40 m", result)
        self.assertIn("Civic Road [SEG-B] — NODE-B → NODE-C — 60 m", result)
        self.assertIn("Road graph version: SW-GEO-V1", result)
        self.assertIn("No simulation time advanced", result)
        self.assertIn("ETA was inferred", result)
        self.assertEqual(self.resolver.seen_ticks, [17, 17])

    def test_walk_mode_is_read_only_and_uses_pedestrian_edges(self):
        result = self.service.preview(
            mode="walk", origin_ref="NODE-A",
            destination_ref="NODE-C", effective_tick=0,
        )
        self.assertIn("Mode: walk", result)
        self.assertIn("Distance: 100 fictional metres", result)
        self.assertIn("No vehicle or pedestrian movement was started", result)

    def test_disconnected_endpoints_fail_closed_without_inventing_route(self):
        service = BP02PlayerRoadNavigation(
            FakeGraphReader([self.segments[0]]), self.resolver
        )
        with self.assertRaisesRegex(PlayerRoadNavigationUnavailable, "No feasible route"):
            service.preview(
                mode="car", origin_ref="NODE-A",
                destination_ref="NODE-C", effective_tick=2,
            )

    def test_unknown_access_point_fails_closed(self):
        with self.assertRaises(PlayerRoadNavigationUnavailable):
            self.service.preview(
                mode="car", origin_ref="UNKNOWN-ACCESS",
                destination_ref="NODE-C", effective_tick=2,
            )

    def test_unsupported_mode_and_malformed_ids_are_rejected(self):
        with self.assertRaisesRegex(PlayerRoadNavigationUnavailable, "car or walk"):
            self.service.preview(
                mode="bicycle", origin_ref="NODE-A",
                destination_ref="NODE-C", effective_tick=2,
            )
        with self.assertRaises(PlayerRoadNavigationUnavailable):
            self.service.preview(
                mode="car", origin_ref=" " * 161,
                destination_ref="NODE-C", effective_tick=2,
            )

    def test_same_resolved_node_returns_zero_leg_preview(self):
        result = self.service.preview(
            mode="car", origin_ref="NODE-A",
            destination_ref="NODE-A", effective_tick=0,
        )
        self.assertIn("Distance: 0 fictional metres", result)
        self.assertIn("no road leg is required", result)


if __name__ == "__main__":
    unittest.main()
