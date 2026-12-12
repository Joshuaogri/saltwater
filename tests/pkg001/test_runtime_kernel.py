import unittest

from runtime.kernel import (
    InMemoryRuntimeStore, KernelError, Lifecycle, RuntimeKernel,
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
