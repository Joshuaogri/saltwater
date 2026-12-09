import unittest

from runtime.bp12_incident_supervision import PostgresBP12IncidentSupervisionProvider


class Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.query = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, query, params):
        self.query = query
        self.params = params

    def fetchall(self):
        return self.rows


class Connection:
    def __init__(self, rows):
        self.cursor_value = Cursor(rows)

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self.cursor_value


class CanonicalBP12ProviderTests(unittest.TestCase):
    def rows(self):
        return [
            (1, "SWI-0000001", "ACTIVE_MANAGEMENT", "collision", 2,
             "high", 10, 10, 12, "road:main", 11, None, "personnel-uuid-1"),
            (2, "SWI-0000002", "RESPONDING", "collision", 3,
             "moderate", 11, 11, 12, "road:main", 12, None, None),
        ]

    def test_reads_canonical_open_incidents_and_builds_supervision_batch(self):
        connection = Connection(self.rows())
        provider = PostgresBP12IncidentSupervisionProvider(lambda: connection)
        batch = provider(15)

        self.assertEqual(connection.cursor_value.params, (15, 100))
        self.assertIn("FROM sw_incident.incident i", connection.cursor_value.query)
        self.assertIn("sw_core.simulation_event", connection.cursor_value.query)
        self.assertEqual(len(batch["performance_incidents"]), 2)
        self.assertEqual(batch["performance_incidents"][0]["commander_ref"], "personnel:personnel-uuid-1")
        self.assertEqual(batch["performance_incidents"][1]["first_dispatch_tick"], 12)
        self.assertEqual(batch["related_incident_groups"][0]["incidents"][0]["incident_id"], 1)
        self.assertEqual(batch["related_incident_groups"][0]["incidents"][1]["incident_id"], 2)
        self.assertEqual(batch["interagency_requests"], [])

    def test_rejects_future_or_malformed_incident_snapshots(self):
        bad = [(1, "SWI-1", "CLOSED", "collision", 2, "high", 10, 10, 12,
                "road:main", None, None, None)]
        provider = PostgresBP12IncidentSupervisionProvider(lambda: Connection(bad))
        with self.assertRaises(RuntimeError):
            provider(15)

    def test_requires_valid_tick_and_bounded_limit(self):
        with self.assertRaises(ValueError):
            PostgresBP12IncidentSupervisionProvider(lambda: Connection([]), limit=0)
        provider = PostgresBP12IncidentSupervisionProvider(lambda: Connection([]))
        with self.assertRaises(ValueError):
            provider(-1)


if __name__ == "__main__":
    unittest.main()
