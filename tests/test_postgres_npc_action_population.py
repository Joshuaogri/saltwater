import unittest

from runtime.postgres_npc_action_population import (
    NPCActionPopulationReadError,
    PostgresNPCActionPopulationReader,
)


LEGACY_CAPABILITIES = (False, True, False, False, True, True)
MODERN_CAPABILITIES = (True, True, True, True, True, True)


class FakeCursor:
    def __init__(self, rows, capabilities=LEGACY_CAPABILITIES):
        self.rows = rows
        self.capabilities = capabilities
        self.statements = []
        self.params = []
        self.call = 0

    @property
    def statement(self):
        return self.statements[-1] if self.statements else None

    def execute(self, statement, params):
        self.statements.append(statement)
        self.params.append(params)
        self.call += 1

    def fetchall(self):
        return self.rows

    def fetchone(self):
        if self.call == 1:
            return self.capabilities
        return self.rows[0] if self.rows else None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeConnection:
    def __init__(self, rows, capabilities=LEGACY_CAPABILITIES):
        self.cursor_instance = FakeCursor(rows, capabilities)

    def cursor(self):
        return self.cursor_instance

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class ActivityEvidenceCursor:
    def __init__(self, *, canonical_activity=False):
        self.call = 0
        self.statement = ""
        self.statements = []
        self.params = []
        self.canonical_activity = canonical_activity

    def execute(self, statement, params):
        self.call += 1
        self.statement = statement
        self.statements.append(statement)
        self.params.append(params)

    def fetchone(self):
        if self.call == 1:
            return LEGACY_CAPABILITIES
        if self.call == 3:
            return (True, False, True, False, self.canonical_activity)
        if self.call == 5:
            return (72, "SWN-1", "SWN-2", "walking", 67, "observed")
        return None

    def fetchall(self):
        if self.call == 2:
            return [(11, True, False, False, ())]
        if self.call == 4:
            return [(5, "workday", "SWN-1", {"weekday": [1, 2, 3]}, 60, None)]
        if self.call == 6 and self.canonical_activity:
            return [
                (8, "sleep_start", 5, 62, 0, "mon", 1320),
                (9, "wake_up", 5, 68, 0, "mon", 480),
            ]
        return []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class ActivityEvidenceConnection:
    def __init__(self, *, canonical_activity=False):
        self.cursor_instance = ActivityEvidenceCursor(canonical_activity=canonical_activity)

    def cursor(self):
        return self.cursor_instance

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class PostgresNPCActionPopulationReaderTests(unittest.TestCase):
    def test_reads_legacy_live_schema_and_excludes_player_by_binding_table(self):
        connection = FakeConnection([
            (11, True, False, False, ()),
            (12, False, True, False, ()),
            (13, True, False, False, ()),
            (14, False, False, False, ()),
        ])
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        subjects = reader.read(68)

        self.assertEqual(len(subjects), 4)
        self.assertEqual(subjects[0].npc_ref, "person:11")
        self.assertEqual(subjects[0].eligible_roles, ("resident",))
        self.assertEqual(subjects[1].eligible_roles, ("person", "police_officer"))
        self.assertEqual(reader.last_summary.eligible_people, 4)
        self.assertEqual(reader.last_summary.civilian_residents, 2)
        self.assertEqual(reader.last_summary.police_officers, 1)
        self.assertEqual(reader.last_summary.nonresident_people, 2)
        self.assertEqual(reader.last_summary.employed_people, 0)
        self.assertFalse(reader.last_summary.employment_source_available)
        sql = connection.cursor_instance.statement
        self.assertIn("ps.life_status=1 AND ps.scope_status=1", sql)
        self.assertIn("sw_player.identity_binding", sql)
        self.assertIn("sw_police.personnel", sql)
        self.assertNotIn("sw_hr.employment", sql)
        self.assertNotIn("sw_auth.is_player_person_bound", sql)
        self.assertEqual(connection.cursor_instance.params[-1], (68,))

    def test_every_non_player_person_is_an_npc_including_police_and_nonresidents(self):
        # The population query returns every in-scope non-player person;
        # occupation and residency refine roles, never human/NPC status.
        connection = FakeConnection([
            (21, True, False, False, ()),   # civilian resident NPC
            (22, False, True, False, ()),  # police NPC
            (23, False, False, True, ("judge",)),  # employed official NPC
            (24, False, False, False, ()), # other nonresident NPC
        ])
        subjects = PostgresNPCActionPopulationReader(lambda: connection).read(68)

        self.assertEqual([s.npc_ref for s in subjects],
                         ["person:21", "person:22", "person:23", "person:24"])
        self.assertEqual(subjects[1].eligible_roles, ("person", "police_officer"))
        self.assertEqual(subjects[2].eligible_roles, ("person", "employed", "justice_official"))
        self.assertEqual(len({s.npc_ref for s in subjects}), 4)

    def test_uses_owner_backed_service_and_employment_sources_when_available(self):
        connection = FakeConnection([
            (11, True, True, True, ("primary school teacher",)),
            (12, True, False, False, ()),
            (13, False, False, True, ("judge",)),
        ], MODERN_CAPABILITIES)
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        subjects = reader.read(25)

        self.assertEqual(subjects[0].eligible_roles,
                         ("resident", "police_officer", "employed", "teacher"))
        self.assertEqual(subjects[2].eligible_roles,
                         ("person", "employed", "justice_official"))
        self.assertTrue(reader.last_summary.employment_source_available)
        self.assertEqual(reader.last_summary.employed_people, 2)
        self.assertEqual(reader.last_summary.civilian_residents, 1)
        self.assertEqual(reader.last_summary.nonresident_people, 1)
        self.assertEqual(reader.last_summary.teachers, 1)
        self.assertEqual(reader.last_summary.justice_officials, 1)
        sql = connection.cursor_instance.statement
        self.assertIn("personnel_service_current", sql)
        self.assertIn("sw_hr.employment", sql)
        self.assertEqual(connection.cursor_instance.params[-1], (25, 25, 25, 25, 25, 25, 25))

    def test_resolves_one_canonical_npc_for_delayed_event(self):
        connection = FakeConnection([(11, False, True, False, ())])
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        subject = reader.resolve("person:11", 68)
        self.assertEqual(subject.npc_ref, "person:11")
        self.assertEqual(subject.eligible_roles, ("person", "police_officer"))
        self.assertIn("p.person_id=%s", connection.cursor_instance.statement)
        self.assertEqual(connection.cursor_instance.params[-1], (68, 11))

    def test_fails_closed_when_player_binding_source_is_missing(self):
        connection = FakeConnection([], (False, True, False, False, False, True))
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        with self.assertRaises(NPCActionPopulationReadError):
            reader.read(68)

    def test_does_not_resolve_player_bound_or_out_of_scope_npc(self):
        reader = PostgresNPCActionPopulationReader(lambda: FakeConnection([]))
        self.assertIsNone(reader.resolve("person:11", 25))
        self.assertIsNone(reader.resolve("npc:11", 25))


    def test_reads_current_routines_and_legacy_compatibility_movement_without_mutation(self):
        connection = ActivityEvidenceConnection()
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        evidence = reader.read_activity_evidence("person:11", 68)

        self.assertEqual(len(evidence.routines), 1)
        self.assertEqual(evidence.routines[0][0:3], (5, "workday", "SWN-1"))
        self.assertEqual(evidence.routines[0][3], {"weekday": [1, 2, 3]})
        self.assertEqual(evidence.latest_movement,
                         (72, "SWN-1", "SWN-2", "walking", 67, "observed"))
        self.assertTrue(any("person_routine_bp03_compat" in sql
                            for sql in connection.cursor_instance.statements))
        self.assertIn("movement_kind", connection.cursor_instance.statement)

    def test_reads_persistent_bp03_activity_history_when_available(self):
        connection = ActivityEvidenceConnection(canonical_activity=True)
        reader = PostgresNPCActionPopulationReader(lambda: connection)
        evidence = reader.read_activity_evidence("person:11", 68, 0)
        self.assertEqual(
            evidence.activities,
            (
                (8, "sleep_start", 5, 62, 0, "mon", 1320),
                (9, "wake_up", 5, 68, 0, "mon", 480),
            ),
        )
        self.assertTrue(evidence.activity_store_available)
        self.assertIn("sw_people.person_activity_event", connection.cursor_instance.statement)
        self.assertIn("activity_kind IN ('sleep_start','wake_up')", connection.cursor_instance.statement)
        self.assertIn("local_day_index=%s", connection.cursor_instance.statement)
        self.assertEqual(connection.cursor_instance.params[-1], (11, 0, 68))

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
