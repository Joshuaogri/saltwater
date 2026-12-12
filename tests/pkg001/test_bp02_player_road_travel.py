import unittest
from pathlib import Path
from types import SimpleNamespace
from uuid import UUID

from runtime.bp02_player_road_navigation import PlayerRoadRoutePlan, PlayerRoadRouteStep
from runtime.bp02_player_road_travel import (
    PlayerRoadJourneySnapshot,
    PlayerRoadTravelUnavailable,
    PostgresPlayerRoadTravelReader,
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
        self.events = []

    def advance_one_tick(self, *, idempotency_key, event_metadata):
        if idempotency_key in self.keys:
            return self.kernel.status()
        if self.fail_before:
            raise RuntimeError("simulated pre-commit failure")
        self.events.append(event_metadata)
        self.kernel.world_tick += 1
        movement = event_metadata["attributes"]["player_road_movement"]
        journey_id = UUID(movement["journey_id"])
        snapshot = self.reader.journey(3, journey_id)
        self.reader.position = (movement["to_node_ref"], self.kernel.world_tick)
        self.reader.save(PlayerRoadJourneySnapshot(
            snapshot.journey_id, snapshot.plan, snapshot.state,
            snapshot.state_tick, movement, self.kernel.world_tick,
        ))
        self.keys.add(idempotency_key)
        if self.fail_after_commit:
            raise RuntimeError("simulated post-commit schedule failure")
        return self.kernel.status()


class FakeCursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.calls = []
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def execute(self, sql, params=None):
        self.calls.append((sql, params))
    def fetchone(self):
        return self.rows.pop(0) if self.rows else None


class FakeConnection:
    def __init__(self, rows):
        self.fake_cursor = FakeCursor(rows)
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def cursor(self):
        return self.fake_cursor


class PlayerRoadTravelMigrationTests(unittest.TestCase):
    def test_bp02_travel_domain_migration_is_small_idempotent_and_adds_no_schema_objects(self):
        sql = Path("db/proposals/0284_bp02_player_road_travel_event_contract.sql").read_text()
        upper = sql.upper()
        self.assertIn("INSERT INTO SW_CORE.EVENT_TYPE", upper)
        self.assertIn("INSERT INTO SW_AUTH.PERMISSION_GRANT", upper)
        self.assertIn("ON CONFLICT (EVENT_CODE) DO NOTHING", upper)
        self.assertIn("ACTIVE_POLICY_COUNT <> 1", upper)
        self.assertNotRegex(upper, r"\bCREATE\s+(TABLE|INDEX)\b")
        self.assertEqual(upper.count("INSERT INTO SW_CORE.EVENT_TYPE"), 1)
        self.assertEqual(upper.count("INSERT INTO SW_AUTH.PERMISSION_GRANT"), 1)


class PlayerRoadTravelReaderTests(unittest.TestCase):
    def test_latest_position_uses_last_committed_movement_event(self):
        connection = FakeConnection([("NODE-B", 12)])
        reader = PostgresPlayerRoadTravelReader(lambda: connection)
        self.assertEqual(reader.latest_position(3), ("NODE-B", 12))
        sql = connection.fake_cursor.calls[0][0]
        self.assertIn("sw_people.person_movement_event", sql)
        self.assertIn("m.to_location_ref", sql)
        self.assertIn("player-road-step:", sql)

    def test_latest_position_falls_back_to_initial_journey_origin(self):
        connection = FakeConnection([None, ("NODE-A", 4)])
        reader = PostgresPlayerRoadTravelReader(lambda: connection)
        self.assertEqual(reader.latest_position(3), ("NODE-A", 4))
        self.assertEqual(len(connection.fake_cursor.calls), 2)

    def test_journey_reader_reconstructs_plan_state_and_last_step(self):
        plan = {
            "journey_id": str(JOURNEY_ID),
            "mode": "car",
            "origin_node_ref": "NODE-A",
            "destination_node_ref": "NODE-C",
            "release_id": "SW-BP02-OPERATIONAL-GEOGRAPHY-V1",
            "graph_version": "SW-GEO-V1",
            "distance_m": 100.0,
            "steps": [],
        }
        state = {"state": "active"}
        movement = {"step_index": 0, "to_node_ref": "NODE-B"}
        connections = [
            FakeConnection([(JOURNEY_ID,)]),
            FakeConnection([(plan,), (state, 5), (movement, 6)]),
        ]
        reader = PostgresPlayerRoadTravelReader(lambda: connections.pop(0))
        snapshot = reader.latest_journey(3)
        self.assertEqual(snapshot.journey_id, JOURNEY_ID)
        self.assertEqual(snapshot.state, "active")
        self.assertEqual(snapshot.plan["destination_node_ref"], "NODE-C")
        self.assertEqual(snapshot.last_movement["to_node_ref"], "NODE-B")
        self.assertEqual(snapshot.state_tick, 5)
        self.assertEqual(snapshot.movement_tick, 6)


class PlayerRoadTravelTests(unittest.TestCase):
    def make_service(self, count, *, position=None, fail_before=False, fail_after_commit=False):
        reader = MemoryReader()
        reader.reader_person_id = 3
        reader.position = position
        steps = tuple(
            PlayerRoadRouteStep(
                index=i, segment_ref=f"SEG-{i+1}",
                from_node_ref="NODE-A" if i == 0 else f"NODE-{i}",
                to_node_ref=f"NODE-{i+1}",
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
        kernel.coordinator = coordinator
        service = PostgresPlayerRoadTravelService(
            kernel=kernel, navigation=navigation, tick_coordinator=coordinator,
            reader=reader, person_id=3,
            actor_ref="player:00000000-0000-0000-0000-000000000001",
        )
        return service, reader, kernel

    def test_start_moves_over_canonical_segments_and_completes_at_destination(self):
        service, reader, kernel = self.make_service(2)
        result = service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-2",
            journey_id=JOURNEY_ID,
        )
        snapshot = reader.journey(3, JOURNEY_ID)
        self.assertIn("State: completed", result)
        self.assertIn("Current position: NODE-2", result)
        self.assertEqual(snapshot.state, "completed")
        self.assertEqual(kernel.world_tick, 2)
        self.assertEqual(reader.latest_position(3)[0], "NODE-2")
        movement = kernel.coordinator.events[0]["attributes"]["bp03_movement"]
        self.assertEqual(movement["from_location_ref"], "NODE-A")
        self.assertEqual(movement["to_location_ref"], "NODE-1")
        self.assertEqual(movement["movement_kind"], "estimated")
        self.assertEqual(movement["travel_mode"], "driving")
        self.assertEqual(movement["actor_ref"], "player:00000000-0000-0000-0000-000000000001")

    def test_long_route_is_bounded_and_continue_resumes_from_last_junction(self):
        service, reader, kernel = self.make_service(27)
        first = service.start(
            mode="walk", origin_ref="NODE-A", destination_ref="NODE-27",
            journey_id=JOURNEY_ID,
        )
        self.assertIn("Progress: 25/27 road segments", first)
        self.assertIn("Continue with: travel continue", first)
        self.assertEqual(kernel.world_tick, 25)
        second = service.continue_journey(JOURNEY_ID)
        self.assertIn("State: completed", second)
        self.assertIn("Current position: NODE-27", second)
        self.assertEqual(kernel.world_tick, 27)

    def test_player_cannot_teleport_to_a_different_origin(self):
        service, reader, kernel = self.make_service(2, position=("NODE-Z", 4))
        with self.assertRaisesRegex(PlayerRoadTravelUnavailable, "cannot teleport"):
            service.start(
                mode="car", origin_ref="NODE-A", destination_ref="NODE-2",
                journey_id=JOURNEY_ID,
            )
        self.assertEqual(kernel.world_tick, 0)
        self.assertIsNone(reader.latest_journey(3))

    def test_stop_preserves_last_completed_junction(self):
        service, reader, kernel = self.make_service(30)
        service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-30",
            journey_id=JOURNEY_ID,
        )
        result = service.stop(JOURNEY_ID)
        self.assertIn("Current position: NODE-25", result)
        self.assertEqual(reader.latest_position(3)[0], "NODE-25")
        self.assertEqual(kernel.world_tick, 25)
        self.assertEqual(reader.journey(3, JOURNEY_ID).state, "stopped")

    def test_precommit_tick_failure_does_not_move_or_advance_time(self):
        service, reader, kernel = self.make_service(2, fail_before=True)
        result = service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-2",
            journey_id=JOURNEY_ID,
        )
        self.assertIn("Current position: NODE-A", result)
        self.assertEqual(kernel.world_tick, 0)
        self.assertEqual(reader.latest_position(3)[0], "NODE-A")
        self.assertEqual(reader.journey(3, JOURNEY_ID).state, "active")

    def test_postcommit_schedule_failure_preserves_committed_position_and_tick(self):
        service, reader, kernel = self.make_service(2, fail_after_commit=True)
        result = service.start(
            mode="car", origin_ref="NODE-A", destination_ref="NODE-2",
            journey_id=JOURNEY_ID,
        )
        self.assertIn("Current position: NODE-1", result)
        self.assertIn("due simulation task needs attention", result)
        self.assertEqual(kernel.world_tick, 1)
        self.assertEqual(reader.latest_position(3)[0], "NODE-1")
        self.assertEqual(reader.journey(3, JOURNEY_ID).state, "active")


if __name__ == "__main__":
    unittest.main()
