"""Tests for canonical BP09 crime persistence payload construction."""
import unittest

from runtime.crime_occurrence import WorldLocation, WorldPerson, generate_crime_occurrence
from runtime.crime_occurrence_persistence import (
    CrimeOccurrencePersistenceError,
    build_crime_persistence_payload,
)


class CrimeOccurrencePersistenceTests(unittest.TestCase):
    def setUp(self):
        self.people = (
            WorldPerson("person-a", "Person A"),
            WorldPerson("person-b", "Person B"),
            WorldPerson("person-c", "Person C"),
            WorldPerson("person-d", "Person D"),
        )
        from runtime.crime_scenario_catalogue import load_catalogue
        witness_template = next(
            row for row in load_catalogue()
            if "witness_observation" in row["evidence_channels"].split(";")
        )
        self.occurrence = generate_crime_occurrence(
            occurrence_id="BP09-PERSIST-001",
            seed=91,
            occurred_tick=20,
            location=WorldLocation("bp02:bp02_access_point:ACCESS-01", "Access point"),
            people=self.people,
            scenario_type_id=witness_template["scenario_type_id"],
        )
        self.person_map = {
            person.person_id: index
            for index, person in enumerate(self.people, start=101)
        }
        self.location = {
            "location_ref": self.occurrence.location_ref,
            "spatial_id": 7001,
        }

    def test_maps_people_location_facts_and_hidden_truth_for_trusted_write(self):
        payload = build_crime_persistence_payload(
            self.occurrence,
            person_id_map=self.person_map,
            location_identity=self.location,
        )
        self.assertEqual(payload["spatial_id"], 7001)
        self.assertEqual(payload["victim_person_id"], self.person_map[
            self.occurrence.hidden_truth.victim_person_id
        ])
        self.assertEqual(payload["hidden_truth"]["perpetrator_person_id"],
                         self.person_map[self.occurrence.hidden_truth.perpetrator_person_id])
        witness_facts = [fact for fact in payload["facts"]
                         if fact["channel"] == "witness_observation"]
        self.assertEqual(len(witness_facts), 1)
        self.assertEqual(witness_facts[0]["known_to_person_ids"],
                         [payload["witness_person_id"]])
        self.assertTrue(any(fact["is_exculpatory"] for fact in payload["facts"]))

    def test_missing_person_mapping_is_rejected(self):
        with self.assertRaises(CrimeOccurrencePersistenceError):
            build_crime_persistence_payload(
                self.occurrence, person_id_map={}, location_identity=self.location
            )

    def test_duplicate_canonical_identity_is_rejected(self):
        mapping = dict(self.person_map)
        required = {
            self.occurrence.hidden_truth.perpetrator_person_id,
            self.occurrence.hidden_truth.victim_person_id,
            *self.occurrence.affected_person_ids,
        }
        for fact in self.occurrence.facts:
            if fact.channel == "witness_observation":
                required.update(fact.known_to_person_ids)
        ids = sorted(required)
        self.assertGreaterEqual(len(ids), 2)
        mapping[ids[1]] = mapping[ids[0]]
        with self.assertRaises(CrimeOccurrencePersistenceError):
            build_crime_persistence_payload(
                self.occurrence, person_id_map=mapping, location_identity=self.location
            )

    def test_mismatched_or_invalid_location_is_rejected(self):
        with self.assertRaises(CrimeOccurrencePersistenceError):
            build_crime_persistence_payload(
                self.occurrence,
                person_id_map=self.person_map,
                location_identity={"location_ref": "wrong", "spatial_id": 7001},
            )
        with self.assertRaises(CrimeOccurrencePersistenceError):
            build_crime_persistence_payload(
                self.occurrence,
                person_id_map=self.person_map,
                location_identity={
                    "location_ref": self.occurrence.location_ref,
                    "spatial_id": True,
                },
            )


if __name__ == "__main__":
    unittest.main()
