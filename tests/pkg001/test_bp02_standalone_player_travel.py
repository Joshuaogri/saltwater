"""Focused tests for BP02 road travel before the player joins the police."""
import unittest
from dataclasses import replace
from types import SimpleNamespace
from uuid import UUID, uuid4

from runtime.bp02_player_road_travel import PlayerRoadTravelUnavailable
from runtime.bp02_standalone_player_travel import (
    PostgresStandalonePlayerRoadTravelService,
    StandaloneJourneySnapshot,
)


class FakeReader:
    def __init__(self):
        self.snapshot = None
        self.position = None

    def latest_position(self):
        return self.position

    def latest_journey(self):
        return self.snapshot

    def journey(self, journey_id):
        if self.snapshot is None or self.snapshot.journey_id != journey_id:
            return None
        return self.snapshot


class FakeKernel:
    def __init__(self, reader):
        self.reader = reader
        self.tick = 0
        self.events = []

    def status(self):
        return SimpleNamespace(world_tick=self.tick)

    def record(self, code, **kwargs):
        self.events.append((code, kwargs))
        attrs = kwargs.get("attributes", {})
        if "player_road_journey" in attrs:
            plan = attrs["player_road_journey"]
            self.reader.snapshot = StandaloneJourneySnapshot(
                journey_id=UUID(plan["journey_id"]), plan=plan,
                state="active", state_tick=self.tick,
                last_movement=None, movement_tick=None,
            )
        elif "player_road_journey_state" in attrs and self.reader.snapshot:
            state = attrs["player_road_journey_state"]["state"]
            self.reader.snapshot = replace(self.reader.snapshot, state=state, state_tick=self.tick)
        return SimpleNamespace(event_id=len(self.events))

    def advance_tick(self, **kwargs):
        self.tick += 1
        self.events.append(("CLOCK_ADVANCE", kwargs))
        movement = kwargs["attributes"]["player_road_movement"]
        self.reader.position = (movement["to_node_ref"], self.tick)
        self.reader.snapshot = replace(
            self.reader.snapshot, last_movement=movement, movement_tick=self.tick,
        )
        return SimpleNamespace(world_tick=self.tick)


class FakeNavigation:
    def plan_route(self, *, mode, origin_ref, destination_ref, effective_tick):
        steps = (
            SimpleNamespace(index=0, segment_ref="SWS-0010",
                             from_node_ref=origin_ref, to_node_ref="SWN-10-02",
                             road_name="West Coast Road", distance_m=250.0),
            SimpleNamespace(index=1, segment_ref="SWS-0011",
                             from_node_ref="SWN-10-02", to_node_ref=destination_ref,
                             road_name="West Coast Road", distance_m=250.0),
        )
        return SimpleNamespace(
            origin_node_ref=origin_ref, destination_node_ref=destination_ref,
            release_id="SW-BP02-OPERATIONAL-GEOGRAPHY-V1",
            graph_version="SW-GEO-V1", distance_m=500.0, steps=steps,
        )


class StandaloneRoadTravelTests(unittest.TestCase):
    def setUp(self):
        self.reader = FakeReader()
        self.kernel = FakeKernel(self.reader)
        self.service = PostgresStandalonePlayerRoadTravelService(
            kernel=self.kernel, navigation=FakeNavigation(), reader=self.reader,
            player_record_id=1,
            player_id="909927e3-5688-4782-9c61-230d9f68dbd5",
        )

    def test_drives_route_on_shared_clock_without_creating_person_identity(self):
        journey_id = uuid4()
        result = self.service.start(
            mode="car", origin_ref="SWN-10-01",
            destination_ref="SWN-11-01", journey_id=journey_id,
        )
        self.assertIn("ROAD JOURNEY COMPLETED", result)
        self.assertEqual(self.kernel.tick, 2)
        self.assertEqual(self.reader.latest_position(), ("SWN-11-01", 2))
        self.assertTrue(all(event[1].get("subject_kind") == "player"
                            for event in self.kernel.events))
        self.assertFalse(any("bp03_movement" in event[1].get("attributes", {})
                             for event in self.kernel.events))

    def test_refuses_to_teleport_from_a_saved_position(self):
        self.reader.position = ("SWN-99-01", 4)
        with self.assertRaises(PlayerRoadTravelUnavailable):
            self.service.start(
                mode="walk", origin_ref="SWN-10-01",
                destination_ref="SWN-11-01", journey_id=uuid4(),
            )
        self.assertEqual(self.kernel.tick, 0)
        self.assertEqual(self.reader.position, ("SWN-99-01", 4))


if __name__ == "__main__":
    unittest.main()
