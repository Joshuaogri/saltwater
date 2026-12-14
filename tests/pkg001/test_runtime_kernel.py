import json
import unittest
from types import SimpleNamespace

from runtime.bp07_retirement_scheduler import RetirementTickCoordinator
from runtime.kernel import (
    Event, InMemoryRuntimeStore, KernelError, Lifecycle, PostgresRuntimeStore, RuntimeKernel,
)


class RuntimeKernelTests(unittest.TestCase):
    def setUp(self):
        self.store = InMemoryRuntimeStore()
        self.kernel = RuntimeKernel(self.store)

    def start(self):
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)

    def test_stopped_and_paused_time_never_advances(self):
        with self.assertRaises(KernelError):
            self.kernel.advance_tick()
        self.start()
        self.kernel.transition(Lifecycle.PAUSED)
        with self.assertRaises(KernelError):
            self.kernel.advance_tick()
        self.assertEqual(self.kernel.status().world_tick, 0)

    def test_bootstrap_must_close_before_start(self):
        self.kernel.transition(Lifecycle.READY)
        with self.assertRaises(KernelError):
            self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.assertFalse(self.kernel.close_bootstrap().bootstrap_open)

    def test_valid_transitions_and_tick(self):
        self.start()
        state = self.kernel.advance_tick(idempotency_key="tick-1")
        self.assertEqual(state.world_tick, 1)
        self.kernel.transition(Lifecycle.PAUSED)
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.assertEqual(self.kernel.advance_tick().world_tick, 2)

    def test_tick_event_metadata_is_persisted_and_idempotent(self):
        self.start()
        journey_id = "f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a"
        metadata = {
            "correlation_id": __import__("uuid").UUID(journey_id),
            "subject_kind": "person",
            "subject_id": 3,
            "source_ref": "player-road-journey:" + journey_id,
            "attributes": {
                "player_road_movement": {
                    "journey_id": journey_id,
                    "from_ref": "SWN-01-01",
                    "to_ref": "SWN-01-02",
                    "step_index": 0,
                }
            },
        }
        first = self.kernel.advance_tick(idempotency_key="road-step-1", **metadata)
        self.assertEqual(first.world_tick, 1)
        event = self.store.events[-1]
        self.assertEqual(event.subject_kind, "person")
        self.assertEqual(event.subject_id, 3)
        self.assertEqual(event.source_ref, "player-road-journey:" + journey_id)
        self.assertEqual(event.attributes["player_road_movement"]["to_ref"], "SWN-01-02")
        replay = self.kernel.advance_tick(idempotency_key="road-step-1", **metadata)
        self.assertEqual(replay.world_tick, 1)
        self.assertEqual(len([item for item in self.store.events if item.code == "CLOCK_ADVANCE"]), 1)
        changed = {**metadata, "attributes": {"player_road_movement": {"to_ref": "SWN-01-03"}}}
        with self.assertRaises(KernelError):
            self.kernel.advance_tick(idempotency_key="road-step-1", **changed)

    def test_record_event_metadata_is_persisted_and_idempotent(self):
        self.start()
        event = self.kernel.record(
            "PLAYER_ROAD_JOURNEY_STATE_CHANGED",
            idempotency_key="road-journey-started",
            correlation_id=__import__("uuid").UUID("f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a"),
            subject_kind="person",
            subject_id=3,
            source_ref="player-road-journey:f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a",
            attributes={"player_road_journey_state": {"state": "active"}},
        )
        replay = self.kernel.record(
            "PLAYER_ROAD_JOURNEY_STATE_CHANGED",
            idempotency_key="road-journey-started",
            correlation_id=event.correlation_id,
            subject_kind="person",
            subject_id=3,
            source_ref=event.source_ref,
            attributes=event.attributes,
        )
        self.assertEqual(replay.event_id, event.event_id)
        self.assertEqual(event.attributes["player_road_journey_state"]["state"], "active")

    def test_postgres_event_insert_serializes_metadata_into_existing_event_log(self):
        class Cursor:
            def __init__(self):
                self.rows = [(7,), (101,)]
                self.statements = []
            def execute(self, sql, params=None):
                self.statements.append((sql, params))
            def fetchone(self):
                return self.rows.pop(0)

        cursor = Cursor()
        store = PostgresRuntimeStore(lambda: None)
        event_id = store._insert_event(
            cursor, "CLOCK_ADVANCE", 21, None,
            __import__("uuid").UUID("f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a"),
            "road-step-1",
            subject_kind="person",
            subject_id=3,
            source_ref="player-road-step:1",
            attributes={"player_road_movement": {"from_ref": "SWN-01-01", "to_ref": "SWN-01-02"}},
        )
        self.assertEqual(event_id, 101)
        sql, params = cursor.statements[1]
        self.assertIn("subject_kind,subject_id,source_ref,attributes", sql)
        self.assertEqual(params[6:9], ("person", 3, "player-road-step:1"))
        self.assertEqual(json.loads(params[9]), {
            "player_road_movement": {"from_ref": "SWN-01-01", "to_ref": "SWN-01-02"}
        })

    def test_postgres_tick_writes_bp03_movement_in_the_clock_transaction(self):
        class Cursor:
            def __init__(self, *, fail_movement=False):
                self.rows = [(2, True, 0), None, (7,), (101,), (102,), (2, True, False, 1, 0, 0, 102)]
                self.statements = []
                self.fail_movement = fail_movement
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def execute(self, sql, params=None):
                self.statements.append((sql, params))
                if self.fail_movement and "record_person_movement" in sql:
                    raise RuntimeError("simulated BP03 movement write failure")
            def fetchone(self):
                return self.rows.pop(0) if self.rows else None

        class Connection:
            def __init__(self, *, fail_movement=False):
                self.cursor_value = Cursor(fail_movement=fail_movement)
                self.committed = False
                self.rolled_back = False
                self.closed = False
            def __enter__(self):
                return self
            def __exit__(self, exc_type, exc, tb):
                self.committed = exc_type is None
                self.rolled_back = exc_type is not None
                return False
            def cursor(self):
                return self.cursor_value
            def close(self):
                self.closed = True

        metadata = {
            "player_road_movement": {"step_index": 0, "to_node_ref": "NODE-B"},
            "bp03_movement": {
                "from_location_ref": "NODE-A",
                "to_location_ref": "NODE-B",
                "movement_kind": "estimated",
                "travel_mode": "driving",
                "confidence": 0.8,
                "occurred_tick": 1,
                "source_ref": "player-road-step:journey:0",
                "actor_ref": "player:00000000-0000-0000-0000-000000000001",
                "reason": "Player road travel on the accepted BP02 road graph",
            },
        }
        event = Event(
            0, "CLOCK_ADVANCE", 1, 1,
            idempotency_key="player-road-step:journey:0",
            subject_kind="person", subject_id=3,
            source_ref="player-road-journey:journey",
            attributes=metadata,
        )
        connection = Connection()
        state = PostgresRuntimeStore(lambda: connection).append_tick(event)
        self.assertEqual(state.world_tick, 1)
        self.assertEqual(state.last_event_id, 102)
        self.assertTrue(connection.committed)
        self.assertFalse(connection.rolled_back)
        sql = [item[0] for item in connection.cursor_value.statements]
        self.assertTrue(any("record_person_movement" in item for item in sql))
        self.assertTrue(any("person_movement_event" in item for item in sql))
        self.assertIn("UPDATE sw_runtime.state SET last_event_id=%s WHERE singleton=1", sql[-2])

    def test_postgres_tick_rolls_back_clock_when_bp03_movement_write_fails(self):
        class Cursor:
            def __init__(self):
                self.rows = [(2, True, 0), None, (7,), (101,)]
                self.statements = []
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def execute(self, sql, params=None):
                self.statements.append((sql, params))
                if "record_person_movement" in sql:
                    raise RuntimeError("simulated BP03 movement write failure")
            def fetchone(self):
                return self.rows.pop(0) if self.rows else None

        class Connection:
            def __init__(self):
                self.cursor_value = Cursor()
                self.rolled_back = False
                self.committed = False
            def __enter__(self):
                return self
            def __exit__(self, exc_type, exc, tb):
                self.rolled_back = exc_type is not None
                self.committed = exc_type is None
                return False
            def cursor(self):
                return self.cursor_value
            def close(self):
                return None

        event = Event(
            0, "CLOCK_ADVANCE", 1, 1,
            idempotency_key="player-road-step:journey:0",
            subject_kind="person", subject_id=3,
            source_ref="player-road-journey:journey",
            attributes={
                "bp03_movement": {
                    "from_location_ref": "NODE-A", "to_location_ref": "NODE-B",
                    "movement_kind": "estimated", "travel_mode": "walking",
                    "confidence": 0.8, "occurred_tick": 1,
                    "source_ref": "player-road-step:journey:0",
                    "actor_ref": "player:00000000-0000-0000-0000-000000000001",
                    "reason": "Player road travel on the accepted BP02 road graph",
                }
            },
        )
        connection = Connection()
        with self.assertRaisesRegex(RuntimeError, "BP03 movement write failure"):
            PostgresRuntimeStore(lambda: connection).append_tick(event)
        self.assertTrue(connection.rolled_back)
        self.assertFalse(connection.committed)

    def test_postgres_event_insert_rejects_non_json_attributes(self):
        class Cursor:
            def __init__(self):
                self.rows = [(7,)]
                self.statements = []
            def execute(self, sql, params=None):
                self.statements.append((sql, params))
            def fetchone(self):
                return self.rows.pop(0)

        cursor = Cursor()
        store = PostgresRuntimeStore(lambda: None)
        with self.assertRaises(KernelError):
            store._insert_event(
                cursor, "CLOCK_ADVANCE", 21, None, None, "bad-event",
                attributes={"bad": object()},
            )
        self.assertEqual(len(cursor.statements), 1)

    def test_retirement_tick_coordinator_forwards_movement_event_metadata(self):
        class FakeKernel:
            def status(self):
                return SimpleNamespace(lifecycle=SimpleNamespace(value="running"), player_present=True)
            def advance_tick(self, **kwargs):
                return kwargs
        class FakeRegistrar:
            def schedule_active_workforce(self):
                return None
        class FakeDirector:
            def __init__(self, kernel, scheduler):
                self.kernel = kernel
                self.scheduler = scheduler
            def run_cycle(self):
                return SimpleNamespace(schedules_dispatched=0, schedule_results=())
        kernel = FakeKernel()
        scheduler = object()
        director = FakeDirector(kernel, scheduler)
        coordinator = RetirementTickCoordinator(
            kernel, scheduler, FakeRegistrar(), director=director
        )
        metadata = {
            "subject_kind": "person",
            "subject_id": 3,
            "source_ref": "player-road-step:1",
            "attributes": {"player_road_movement": {"to_ref": "SWN-01-02"}},
        }
        result = coordinator.advance_one_tick(
            idempotency_key="road-step-1", event_metadata=metadata
        )
        self.assertEqual(result["idempotency_key"], "road-step-1")
        self.assertEqual(result["subject_id"], 3)
        self.assertEqual(result["attributes"]["player_road_movement"]["to_ref"], "SWN-01-02")

    def test_invalid_transition_rejected(self):
        with self.assertRaises(KernelError):
            self.kernel.transition(Lifecycle.RUNNING, player_present=True)

    def test_event_causation_and_idempotency(self):
        self.start()
        first = self.kernel.record("INCIDENT_CREATED", idempotency_key="i-1")
        second = self.kernel.record("CASE_OPENED", causation_id=first.event_id)
        self.assertEqual(second.causation_id, first.event_id)
        self.assertEqual(self.kernel.record("INCIDENT_CREATED", idempotency_key="i-1").event_id, first.event_id)
        with self.assertRaises(KernelError):
            self.kernel.record("CASE_OPENED", idempotency_key="i-1")

    def test_event_tick_must_match_committed_tick(self):
        self.start()
        self.kernel.advance_tick()
        self.assertEqual(self.kernel.status().world_tick, 1)
        self.assertEqual(self.kernel.store.events[-1].world_tick, 1)

    def test_recovery_and_safe_halt_freeze_world_time(self):
        self.start()
        self.kernel.advance_tick()
        self.kernel.transition(Lifecycle.RECOVERING)
        with self.assertRaises(KernelError):
            self.kernel.advance_tick()
        with self.assertRaises(KernelError):
            self.kernel.record("INCIDENT_CREATED")
        self.kernel.transition(Lifecycle.SAFE_HALT)
        with self.assertRaises(KernelError):
            self.kernel.advance_tick()
        self.kernel.transition(Lifecycle.RECOVERING)
        self.kernel.transition(Lifecycle.READY)
        self.assertEqual(self.kernel.status().world_tick, 1)
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.assertEqual(self.kernel.advance_tick().world_tick, 2)


if __name__ == "__main__":
    unittest.main()
