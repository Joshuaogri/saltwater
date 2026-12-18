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

    def fetchone(self):
        return self.rows[0] if self.rows else None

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
            (11, False, True, ("primary school teacher",)),
            (12, True, False, ()),
            (13, False, False, ()),
            (14, False, True, ("judge",)),
        ])
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        subjects = reader.read(25)

        self.assertEqual(len(subjects), 4)
        self.assertEqual(subjects[0].npc_ref, "person:11")
        self.assertEqual(subjects[0].eligible_roles, ("resident", "employed", "teacher"))
        self.assertEqual(subjects[1].npc_ref, "person:12")
        self.assertEqual(subjects[1].eligible_roles, ("resident", "police_officer"))
        self.assertEqual(subjects[2].eligible_roles, ("resident",))
        self.assertEqual(subjects[3].eligible_roles, ("resident", "employed", "justice_official"))
        self.assertEqual(reader.last_summary.eligible_people, 4)
        self.assertEqual(reader.last_summary.civilian_residents, 3)
        self.assertEqual(reader.last_summary.police_officers, 1)
        self.assertEqual(reader.last_summary.employed_people, 2)
        self.assertEqual(reader.last_summary.teachers, 1)
        self.assertEqual(reader.last_summary.justice_officials, 1)
        self.assertIn("pl.life_status=1", connection.cursor_instance.statement)
        self.assertIn("pq.usual_resident OR pq.physically_present OR pq.active_police_service", connection.cursor_instance.statement)
        self.assertIn("sw_bp03.person", connection.cursor_instance.statement)
        self.assertNotIn("sw_people.population_state", connection.cursor_instance.statement)
        self.assertIn("sw_player.identity_binding", connection.cursor_instance.statement)
        self.assertIn("pq.effective_tick<=%s", connection.cursor_instance.statement)
        self.assertEqual(connection.cursor_instance.params, (25, 25, 25, 25, 25, 25))

    def test_resolves_one_current_canonical_npc_for_delayed_event(self):
        connection = FakeConnection([(11, True, True, ("primary school teacher",))])
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        subject = reader.resolve("person:11", 25)
        self.assertEqual(subject.npc_ref, "person:11")
        self.assertEqual(subject.eligible_roles, ("resident", "police_officer", "employed", "teacher"))
        self.assertIn("p.person_id=%s", connection.cursor_instance.statement)
        self.assertIn("sw_bp03.person_lifecycle", connection.cursor_instance.statement)
        self.assertIn("sw_bp03.person_qualification", connection.cursor_instance.statement)
        self.assertNotIn("sw_people.population_state", connection.cursor_instance.statement)
        self.assertEqual(connection.cursor_instance.params, (25, 25, 25, 25, 11, 25, 25))

    def test_does_not_resolve_player_bound_or_out_of_scope_npc(self):
        reader = PostgresNPCActionPopulationReader(
            lambda: FakeConnection([])
        )
        self.assertIsNone(reader.resolve("person:11", 25))
        self.assertIsNone(reader.resolve("npc:11", 25))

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
