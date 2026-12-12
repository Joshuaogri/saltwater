import unittest
from types import SimpleNamespace
from uuid import UUID

from runtime.bp02_player_road_navigation import PlayerRoadRoutePlan, PlayerRoadRouteStep
from runtime.bp02_player_road_travel import (
    PlayerRoadJourneySnapshot,
    PlayerRoadTravelUnavailable,
    PostgresPlayerRoadTravelService,
)


JOURNEY_ID = UUID("f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a")


class MemoryReader:
    def __init__(self):
        self.journeys = {}
        self.latest_id = None
        self.position = None

    def save(self, snapshot):
        self.journeys[snapshot.journey_id] = snapshot
        self.latest_id = snapshot.journey_id

    def latest_journey(self, person_id):
        return self.journeys.get(self.latest_id) if self.latest_id else None

    def journey(self, person_id, journey_id):
        return self.journeys.get(journey_id)

    def latest_position(self, person_id):
        if self.position is not None:
            return self.position
        snapshot = self.latest_journey(person_id)
        if snapshot is None:
            return None
        return snapshot.plan["origin_node_ref"], snapshot.state_tick


class FakeKernel:
    def __init__(self, reader):
        self.reader = reader
        self.world_tick = 0
        self.events = {}

    def status(self):
        return SimpleNamespace(world_tick=self.world_tick)

    def record(self, code, *, idempotency_key=None, correlation_id=None,
               subject_kind=None, subject_id=None, source_ref=None, attributes=None):
        if idempotency_key in self.events:
            return self.events[idempotency_key]
        attrs = attributes or {}
        state = attrs.get("player_road_journey_state", {})
        existing = self.reader.journey(subject_id, correlation_id)
        if "player_road_journey" in attrs:
            plan = attrs["player_road_journey"]
            snapshot = PlayerRoadJourneySnapshot(
                correlation_id, plan, state.get("state", "active"),
                self.world_tick, None, None,
            )
        elif existing is not None:
            snapshot = PlayerRoadJourneySnapshot(
                existing.journey_id, existing.plan, state.get("state", existing.state),
                self.world_tick, existing.last_movement, existing.movement_tick,
            )
        else:
            raise AssertionError("state event arrived before journey plan")
        self.reader.save(snapshot)
        result = SimpleNamespace(event_id=len(self.events) + 1)
        self.events[idempotency_key] = result
        return result


class FakeNavigation:
    def __init__(self, steps):
        self.steps = tuple(steps)

    def plan_route(self, *, mode, origin_ref, destination_ref, effective_tick):
        if origin_ref != "NODE-A" or destination_ref != self.steps[-1].to_node_ref:
            raise PlayerRoadTravelUnavailable("route endpoints do not match fixture")
        return PlayerRoadRoutePlan(
            mode, "NODE-A", destination_ref, "SW-BP02-OPERATIONAL-GEOGRAPHY-V1",
            "SW-GEO-V1", sum(step.distance_m for step in self.steps), self.steps,
        )


class FakeTickCoordinator:
    def __init__(self, kernel, reader, *, fail_before=False, fail_after_commit=False):
        self.kernel = kernel
        self.reader = reader
        self.fail_before = fail_before
        self.fail_after_commit = fail_after_commit
        self.keys = set()

    def advance_one_tick(self, *, idempotency_key, event_metadata):
        if idempotency_key in self.keys:
            return self.kernel.status()
        if self.fail_before:
            raise RuntimeError("simulated pre-commit failure")
        self.kernel.world_tick += 1
        movement = event_metadata["attributes"]["player_road_movement"]
        journey_id = UUID(movement["journey_id"])
        snapshot = self.reader.journey(self.kernel.reader_person_id, journey_id)
        self.reader.position = (movement["to_node_ref"], self.kernel.world_tick)
        self.reader.save(PlayerRoadJourneySnapshot(
            snapshot.journey_id, snapshot.plan, snapshot.state,
            snapshot.state_tick, movement, self.kernel.world_tick,
        ))
        self.keys.add(idempotency_key)
        if self.fail_after_commit:
            raise RuntimeError("simulated post-commit schedule failure")
        return self.kernel.status()


class PlayerRoadTravelTests(unittest.TestCase):
    def make_service(self, count, *, position=None, fail_before=False, fail_after_commit=False):
        reader = MemoryReader()
        reader.reader_person_id = 3
        reader.position = position
        steps = tuple(
            PlayerRoadRouteStep(
                index=i, segment_ref=f"SEG-{i+1}",
                from_node_ref="NODE-A" if i == 0 else f"NODE-{i+1}",
                to_node_ref=f"NODE-{i+2}",
                road_name=f"Road {i+1}", distance_m=100.0,
            )
            for i in range(count)
        )
        navigation = FakeNavigation(steps)
        kernel = FakeKernel(reader)
        coordinator = FakeTickCoordinator(
            kernel, reader, fail_before=fail_before,
            fail_after_commit=fail_after_commit,
        )
        service = PostgresPlayerRoadTravelService(
            kernel=kernel, navigation=navigation, tick_coordinator=coordinator,
            reader=reader, person_id=3,
        )
        return service, reader, kernel

    def test_start_moves_over_canonical_segments_and_completes_at_destination(self):
        service, reader, kernel = self.make_service(2)
        result = service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-C",
            journey_id=JOURNEY_ID,
        )
        snapshot = reader.journey(3, JOURNEY_ID)
        self.assertIn("State: completed", result)
        self.assertIn("Current position: NODE-C", result)
        self.assertEqual(snapshot.state, "completed")
        self.assertEqual(kernel.world_tick, 2)
        self.assertEqual(reader.latest_position(3)[0], "NODE-C")

    def test_long_route_is_bounded_and_continue_resumes_from_last_junction(self):
        service, reader, kernel = self.make_service(27)
        first = service.start(
            mode="walk", origin_ref="NODE-A", destination_ref="NODE-28",
            journey_id=JOURNEY_ID,
        )
        self.assertIn("Progress: 25/27 road segments", first)
        self.assertIn("Continue with: travel continue", first)
        self.assertEqual(kernel.world_tick, 25)
        second = service.continue_journey(JOURNEY_ID)
        self.assertIn("State: completed", second)
        self.assertIn("Current position: NODE-28", second)
        self.assertEqual(kernel.world_tick, 27)

    def test_player_cannot_teleport_to_a_different_origin(self):
        service, reader, kernel = self.make_service(2, position=("NODE-Z", 4))
        with self.assertRaisesRegex(PlayerRoadTravelUnavailable, "cannot teleport"):
            service.start(
                mode="car", origin_ref="NODE-A", destination_ref="NODE-C",
                journey_id=JOURNEY_ID,
            )
        self.assertEqual(kernel.world_tick, 0)
        self.assertIsNone(reader.latest_journey(3))

    def test_stop_preserves_last_completed_junction(self):
        service, reader, kernel = self.make_service(30)
        service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-31",
            journey_id=JOURNEY_ID,
        )
        result = service.stop(JOURNEY_ID)
        self.assertIn("Current position: NODE-26", result)
        self.assertEqual(reader.latest_position(3)[0], "NODE-26")
        self.assertEqual(kernel.world_tick, 25)
        self.assertEqual(reader.journey(3, JOURNEY_ID).state, "stopped")

    def test_precommit_tick_failure_does_not_move_or_advance_time(self):
        service, reader, kernel = self.make_service(2, fail_before=True)
        result = service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-C",
            journey_id=JOURNEY_ID,
        )
        self.assertIn("Current position: NODE-A", result)
        self.assertEqual(kernel.world_tick, 0)
        self.assertEqual(reader.latest_position(3)[0], "NODE-A")
        self.assertEqual(reader.journey(3, JOURNEY_ID).state, "active")

    def test_postcommit_schedule_failure_preserves_committed_position_and_tick(self):
        service, reader, kernel = self.make_service(2, fail_after_commit=True)
        result = service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-C",
            journey_id=JOURNEY_ID,
        )
        self.assertIn("Current position: NODE-B", result)
        self.assertIn("due simulation task needs attention", result)
        self.assertEqual(kernel.world_tick, 1)
        self.assertEqual(reader.latest_position(3)[0], "NODE-B")
        self.assertEqual(reader.journey(3, JOURNEY_ID).state, "active")


if __name__ == "__main__":
    unittest.main()
