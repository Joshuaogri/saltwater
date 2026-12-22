"""Disposable PostgreSQL integration for the BP35 runtime/event foundation."""
import os
import unittest

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.kernel import Lifecycle, PostgresRuntimeStore, RuntimeKernel


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class PostgresRuntimeFoundationTests(unittest.TestCase):
    def test_bootstrap_tick_pause_resume_and_event_replay(self):
        store = PostgresRuntimeStore(lambda: psycopg.connect(os.environ["DATABASE_URL"]))
        kernel = RuntimeKernel(store)

        initial = kernel.status()
        self.assertEqual(initial.lifecycle, Lifecycle.STOPPED)
        self.assertTrue(initial.bootstrap_open)
        self.assertEqual(initial.world_tick, 0)

        ready = kernel.transition(Lifecycle.READY)
        self.assertEqual(ready.lifecycle, Lifecycle.READY)
        kernel.close_bootstrap()
        running = kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.assertEqual(running.lifecycle, Lifecycle.RUNNING)

        first_tick = kernel.advance_tick(idempotency_key="bp35-runtime-test:tick:1")
        self.assertEqual(first_tick.world_tick, 1)
        replay_tick = kernel.advance_tick(idempotency_key="bp35-runtime-test:tick:1")
        self.assertEqual(replay_tick.world_tick, 1)

        incident = kernel.record("INCIDENT_CREATED", idempotency_key="bp35-runtime-test:incident")
        replay_incident = kernel.record("INCIDENT_CREATED", idempotency_key="bp35-runtime-test:incident")
        self.assertEqual(incident.event_id, replay_incident.event_id)

        kernel.transition(Lifecycle.PAUSED)
        with self.assertRaises(Exception):
            kernel.advance_tick(idempotency_key="bp35-runtime-test:paused-tick")
        self.assertEqual(kernel.status().world_tick, 1)

        kernel.transition(Lifecycle.RUNNING, player_present=True)
        second_tick = kernel.advance_tick(idempotency_key="bp35-runtime-test:tick:2")
        self.assertEqual(second_tick.world_tick, 2)
        stopped = kernel.transition(Lifecycle.STOPPED)
        self.assertEqual(stopped.lifecycle, Lifecycle.STOPPED)
        self.assertEqual(stopped.world_tick, 2)

        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            count = conn.execute(
                "SELECT count(*) FROM sw_core.simulation_event WHERE idempotency_key='bp35-runtime-test:tick:1'"
            ).fetchone()[0]
            self.assertEqual(count, 1)
            state = conn.execute(
                "SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1"
            ).fetchone()
        self.assertEqual(state, (0, False, False, 2))


if __name__ == "__main__":
    unittest.main()
