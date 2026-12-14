import unittest

from runtime.postgres_npc_action_population import PostgresNPCActionPopulationReader


class FakeCursor:
    def __init__(self, rows):
        self.rows = rows
        self.statement = None
        self.params = None

    def execute(self, statement, params):
        self.statement = statement
        self.params = params

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeConnection:
    def __init__(self, rows):
        self.cursor_instance = FakeCursor(rows)

    def cursor(self):
        return self.cursor_instance

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class PostgresNPCActionPopulationReaderTests(unittest.TestCase):
    def test_reads_only_canonical_active_population_and_maps_evidenced_roles(self):
        connection = FakeConnection([
            (11, False, True),
            (12, True, False),
            (13, False, False),
        ])
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        subjects = reader.read(25)

        self.assertEqual(
            subjects,
            (
                # Residents are the base role; employment and police roles are additional.
                subjects[0],
                subjects[1],
                subjects[2],
            ),
        )
        self.assertEqual(subjects[0].npc_ref, "person:11")
        self.assertEqual(subjects[0].eligible_roles, ("resident", "employed"))
        self.assertEqual(subjects[1].npc_ref, "person:12")
        self.assertEqual(subjects[1].eligible_roles, ("resident", "police_officer"))
        self.assertEqual(subjects[2].eligible_roles, ("resident",))
        self.assertEqual(reader.last_summary.eligible_people, 3)
        self.assertEqual(reader.last_summary.civilian_residents, 2)
        self.assertEqual(reader.last_summary.police_officers, 1)
        self.assertEqual(reader.last_summary.employed_people, 1)
        self.assertIn("ps.life_status=1 AND ps.scope_status=1", connection.cursor_instance.statement)
        self.assertIn("sw_player.identity_binding", connection.cursor_instance.statement)
        self.assertEqual(connection.cursor_instance.params, (25, 25))

    def test_rejects_invalid_world_tick(self):
        reader = PostgresNPCActionPopulationReader(lambda: FakeConnection([]))
        with self.assertRaises(ValueError):
            reader.read(-1)

    def test_empty_canonical_population_is_a_valid_empty_result(self):
        reader = PostgresNPCActionPopulationReader(lambda: FakeConnection([]))
        self.assertEqual(reader.read(0), ())
        self.assertEqual(reader.last_summary.eligible_people, 0)


if __name__ == "__main__":
    unittest.main()
