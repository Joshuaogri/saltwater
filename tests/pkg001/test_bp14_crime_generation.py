"""BP14 generation and BP13 integration acceptance tests."""
import unittest

from runtime.bp13_crime_classification import CRIME_CATEGORIES
from runtime.bp14_crime_generation import (
    BP14GenerationError,
    generate_occurrence,
    player_occurrence_view,
)
from runtime.crime_occurrence import WorldLocation, WorldPerson
from runtime.crime_scenario_catalogue import load_catalogue


PEOPLE = (
    WorldPerson("person-a", "Person A"),
    WorldPerson("person-b", "Person B"),
    WorldPerson("person-c", "Person C"),
    WorldPerson("person-d", "Person D"),
)
LOCATION = WorldLocation("bp02:access-point:ACCESS-01", "Access point")


class BP14CrimeGenerationTests(unittest.TestCase):
    def generate(self, **kwargs):
        return generate_occurrence(
            occurrence_id="BP14-TEST-001", seed=123, occurred_tick=50,
            location=LOCATION, people=PEOPLE, **kwargs,
        )

    def test_all_existing_scenario_archetypes_map_to_bp13(self):
        for template in load_catalogue():
            with self.subTest(scenario=template["scenario_type_id"]):
                category = CRIME_CATEGORIES[template["offence_family_code"]]
                self.assertEqual(
                    category["offence_concept_code"], template["offence_concept_code"]
                )

    def test_generation_is_reproducible_and_uses_canonical_references(self):
        first = self.generate()
        second = self.generate()
        self.assertEqual(first, second)
        self.assertEqual(first.location_ref, LOCATION.location_ref)
        self.assertIn(first.offence_family_code, CRIME_CATEGORIES)

    def test_player_view_contains_discovered_facts_but_no_hidden_solution(self):
        occurrence = self.generate()
        view = player_occurrence_view(occurrence, current_tick=51)
        self.assertEqual(view["occurrence_id"], occurrence.occurrence_id)
        self.assertNotIn("hidden_truth", view)
        self.assertNotIn("perpetrator_person_id", view)
        self.assertNotIn("motive", view)
        self.assertTrue(all(
            fact["discovered_tick"] <= 51 for fact in view["known_facts"]
        ))

    def test_future_facts_are_not_disclosed_early(self):
        occurrence = self.generate()
        view = player_occurrence_view(occurrence, current_tick=50)
        self.assertEqual(view["known_facts"], ())

    def test_invalid_projection_and_unknown_template_are_rejected(self):
        occurrence = self.generate()
        with self.assertRaises(ValueError):
            player_occurrence_view(occurrence, current_tick=49)
        with self.assertRaises(ValueError):
            self.generate(scenario_type_id="SWCR-9999")

    def test_invalid_occurrence_type_is_rejected(self):
        with self.assertRaises(TypeError):
            player_occurrence_view(object(), current_tick=50)


if __name__ == "__main__":
    unittest.main()
