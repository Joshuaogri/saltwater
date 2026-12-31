import unittest

from runtime.event_engine import PostgresBP03NPCActionEventWorkStore, PostgresEventWorkStore


class FakeCursor:
    def __init__(self):
        self.statement = None

    def execute(self, statement):
        self.statement = statement

    def fetchone(self):
        return None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class FakeConnection:
    def __init__(self):
        self.cursor_instance = FakeCursor()
        self.closed = False

    def cursor(self):
        return self.cursor_instance

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def close(self):
        self.closed = True


class BP03IsolatedEventStoreTests(unittest.TestCase):
    def test_bp03_store_claims_only_its_dedicated_database_queue(self):
        connection = FakeConnection()
        store = PostgresBP03NPCActionEventWorkStore(lambda: connection)

        result = store.claim_due(world_tick=68)

        self.assertIsNone(result)
        self.assertEqual(
            connection.cursor_instance.statement,
            "SELECT * FROM sw_runtime.claim_due_bp03_npc_action_work()",
        )
        self.assertTrue(connection.closed)

    def test_general_store_keeps_existing_global_claim_function(self):
        connection = FakeConnection()
        store = PostgresEventWorkStore(lambda: connection)

        result = store.claim_due(world_tick=68)

        self.assertIsNone(result)
        self.assertEqual(
            connection.cursor_instance.statement,
            "SELECT * FROM sw_runtime.claim_due_event_work()",
        )


if __name__ == "__main__":
    unittest.main()
