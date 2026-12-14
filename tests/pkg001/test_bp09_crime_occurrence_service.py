"""Tests for the trusted BP09 PostgreSQL occurrence writer service."""
import json
import unittest

from runtime.crime_occurrence import WorldLocation, WorldPerson, generate_crime_occurrence
from runtime.bp09_crime_occurrence_service import (
    CrimeOccurrencePersistenceServiceError,
    PostgresCrimeOccurrencePersistenceService,
)
from runtime.crime_scenario_catalogue import load_catalogue


class FakeCursor:
    def __init__(self, connection):
        self.connection = connection

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def execute(self, query, params):
        self.connection.query = query
        self.connection.params = params

    def fetchone(self):
        return self.connection.result


class FakeConnection:
    def __init__(self, result=(314,)):
        self.result = result
        self.query = None
        self.params = None
        self.commits = 0
        self.rolled_back = False

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        self.rolled_back = exc_type is not None
        return False

    def cursor(self):
        return FakeCursor(self)

    def commit(self):
        self.commits += 1


class CrimeOccurrenceServiceTests(unittest.TestCase):
    def setUp(self):
        self.people = tuple(
            WorldPerson(f"person-{i}", f"Person {i}") for i in range(5)
        )
        template = next(
            row for row in load_catalogue()
            if "witness_observation" in row["evidence_channels"].split(";")
        )
        self.occurrence = generate_crime_occurrence(
            occurrence_id="BP09-SERVICE-001",
            seed=91,
            occurred_tick=20,
            location=WorldLocation(
                "bp02:bp02_access_point:ACCESS-01", "Access point"
            ),
            people=self.people,
            scenario_type_id=template["scenario_type_id"],
        )
        self.person_map = {
            person.person_id: index
            for index, person in enumerate(self.people, start=101)
        }
        self.location = {
            "location_ref": self.occurrence.location_ref,
            "spatial_id": 7001,
        }

    def test_persists_json_payload_and_returns_only_safe_player_projection(self):
        connection = FakeConnection()
        service = PostgresCrimeOccurrencePersistenceService(
            lambda: connection,
            current_tick=lambda: self.occurrence.occurred_tick,
        )
        result = service.persist(
            self.occurrence,
            person_id_map=self.person_map,
            location_identity=self.location,
            as_of_tick=self.occurrence.occurred_tick,
        )

        self.assertEqual(connection.query, "SELECT sw_crime.create_occurrence(%s::jsonb)")
        payload = json.loads(connection.params[0])
        self.assertEqual(
            payload["hidden_truth"]["perpetrator_person_id"],
            self.person_map[self.occurrence.hidden_truth.perpetrator_person_id],
        )
        self.assertEqual(result.incident_id, 314)
        self.assertEqual(result.occurrence_id, self.occurrence.occurrence_id)
        self.assertEqual(result.player_brief["known_facts"], ())
        self.assertEqual(
            result.player_brief["affected_person_ids"],
            tuple(self.person_map[source_id]
                  for source_id in self.occurrence.affected_person_ids),
        )
        self.assertNotIn(
            self.occurrence.hidden_truth.victim_person_id,
            result.player_brief["affected_person_ids"],
        )
        self.assertNotIn("hidden_truth", result.player_brief)
        self.assertNotIn("perpetrator_person_id", result.player_brief)
        self.assertNotIn(
            self.occurrence.hidden_truth.perpetrator_person_id,
            repr(result.player_brief),
        )
        self.assertEqual(connection.commits, 1)
        self.assertFalse(connection.rolled_back)

    def test_discovered_facts_appear_only_at_the_requested_tick(self):
        connection = FakeConnection()
        result = PostgresCrimeOccurrencePersistenceService(
            lambda: connection, current_tick=lambda: self.occurrence.occurred_tick + 10
        ).persist(
            self.occurrence,
            person_id_map=self.person_map,
            location_identity=self.location,
            as_of_tick=self.occurrence.occurred_tick + 10,
        )
        self.assertEqual(
            len(result.player_brief["known_facts"]), len(self.occurrence.facts)
        )

    def test_invalid_writer_result_fails_closed(self):
        connection = FakeConnection(result=("314",))
        service = PostgresCrimeOccurrencePersistenceService(lambda: connection, current_tick=lambda: self.occurrence.occurred_tick)
        with self.assertRaises(CrimeOccurrencePersistenceServiceError):
            service.persist(
                self.occurrence,
                person_id_map=self.person_map,
                location_identity=self.location,
            )
        self.assertEqual(connection.commits, 0)
        self.assertTrue(connection.rolled_back)

    def test_invalid_canonical_mapping_fails_before_database_connection(self):
        called = []
        service = PostgresCrimeOccurrencePersistenceService(
            lambda: called.append(True), current_tick=lambda: self.occurrence.occurred_tick
        )
        with self.assertRaises(ValueError):
            service.persist(
                self.occurrence,
                person_id_map={},
                location_identity=self.location,
            )
        self.assertEqual(called, [])

    def test_future_projection_tick_is_rejected_before_database_connection(self):
        called = []
        service = PostgresCrimeOccurrencePersistenceService(
            lambda: called.append(True),
            current_tick=lambda: self.occurrence.occurred_tick + 2,
        )
        with self.assertRaises(ValueError):
            service.persist(
                self.occurrence,
                person_id_map=self.person_map,
                location_identity=self.location,
                as_of_tick=self.occurrence.occurred_tick + 3,
            )
        self.assertEqual(called, [])

    def test_player_projection_cannot_precede_occurrence(self):
        service = PostgresCrimeOccurrencePersistenceService(
            lambda: FakeConnection(),
            current_tick=lambda: self.occurrence.occurred_tick,
        )
        with self.assertRaises(ValueError):
            service.persist(
                self.occurrence,
                person_id_map=self.person_map,
                location_identity=self.location,
                as_of_tick=self.occurrence.occurred_tick - 1,
            )


if __name__ == "__main__":
    unittest.main()
