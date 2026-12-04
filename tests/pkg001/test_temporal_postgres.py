"""Disposable PostgreSQL integration for the persisted BP37 runtime calendar."""
import os
import unittest

import psycopg

from runtime.kernel import PostgresRuntimeStore, RuntimeKernel
from runtime.temporal import PostgresRuntimeTemporalClock, PostgresTemporalConfigurationStore


def connect():
    return psycopg.connect(
        host=os.environ["PGHOST"],
        port=os.environ["PGPORT"],
        user=os.environ["PGUSER"],
        password=os.environ["PGPASSWORD"],
        dbname=os.environ["PGDATABASE"],
    )


class PersistedTemporalRuntimeIntegrationTests(unittest.TestCase):
    def test_runtime_clock_reads_active_configuration_from_disposable_postgres(self):
        store = PostgresTemporalConfigurationStore(connect)
        active = store.load_active()
        self.assertEqual(active.configuration.configuration_id, "saltwater-gregorian")
        self.assertEqual(active.configuration.version, 1)
        self.assertEqual(active.configuration.calendar.calendar_id, "saltwater-gregorian")
        self.assertEqual(active.configuration.timezone.timezone_id, "UTC")
        self.assertEqual(len(active.content_sha256), 64)
        self.assertGreater(active.activation_event_id, 0)

        kernel = RuntimeKernel(PostgresRuntimeStore(connect))
        before = kernel.status().world_tick
        snapshot = PostgresRuntimeTemporalClock(kernel, store).snapshot()
        after = kernel.status().world_tick
        self.assertEqual(snapshot.configuration_id, "saltwater-gregorian")
        self.assertEqual(snapshot.configuration_sha256, active.content_sha256)
        self.assertEqual(snapshot.world_tick, before)
        self.assertEqual(after, before)
        self.assertTrue(snapshot.active)


if __name__ == "__main__":
    unittest.main()
