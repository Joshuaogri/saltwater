"""Focused BP14 additive realism acceptance tests."""
import unittest

from runtime.bp14_realism import (
    apply_variation_effects,
    compatible_archetypes,
    validate_contextual_coherence,
)
from runtime.bp14_occurrence_expansion import (
    load_detailed_scenario_archetypes,
    load_expansion_catalogue,
    generate_expanded_occurrence,
    expanded_hidden_context_for_authorised_reveal,
)


class BP14RealismTests(unittest.TestCase):
    def test_generator_uses_family_filtered_archetypes(self):
        from runtime.crime_occurrence import WorldLocation, WorldPerson
        result = generate_expanded_occurrence(
            occurrence_id="BP14-REALISM-RETAIL-001", seed=441,
            occurred_tick=100, location=WorldLocation("SW-LOC-TEST", "Test Retail Area"),
            people=(
                WorldPerson("SW-PER-A", "Ari Vale"),
                WorldPerson("SW-PER-B", "Mina Holt"),
                WorldPerson("SW-PER-C", "Tomas Reed"),
                WorldPerson("SW-PER-D", "Lena Cross"),
            ),
            gameplay_family_code="THEFT-F01",
        )
        self.assertIn(result.detailed_archetype["context_pattern_code"], {
            "RETAIL_PREMISES", "EVENT_VENUE", "HOSPITALITY_SITE", "TRANSPORT_HUB",
        })

    def test_trust_variation_keeps_relationship_hidden_context_metadata(self):
        from runtime.crime_occurrence import WorldLocation, WorldPerson
        people = (
            WorldPerson("SW-PER-A", "Ari Vale"),
            WorldPerson("SW-PER-B", "Mina Holt"),
            WorldPerson("SW-PER-C", "Tomas Reed"),
            WorldPerson("SW-PER-D", "Lena Cross"),
        )
        result = None
        for seed in range(100):
            candidate = generate_expanded_occurrence(
                occurrence_id=f"BP14-REALISM-TRUST-{seed}", seed=seed,
                occurred_tick=100, location=WorldLocation("SW-LOC-TEST", "Test Area"),
                people=people, gameplay_family_code="THEFT-F01",
            )
            if candidate.variation_profile_code == "TRUST_OR_ACCESS_CONTEXT":
                result = candidate
                break
        self.assertIsNotNone(result)
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor(
            "player:00000000-0000-4000-8000-000000000001",
            GameActorKind.PLAYER,
        )
        policy = GameAccessPolicy(
            (
                GameGrant(
                    GameActorKind.PLAYER, "reveal_hidden_truth",
                    "hidden_truth", "exact_bingo_reveal",
                ),
            ),
            InMemoryGameAccessAudit(),
        )
        hidden = expanded_hidden_context_for_authorised_reveal(
            result, "bingo", actor=actor, policy=policy
        )
        relationship = hidden["relationship_context"]
        self.assertIn("perpetrator_person_id", relationship)
        self.assertIn("victim_person_id", relationship)
        self.assertEqual(relationship["context_is_hidden_until_bingo"], "true")

    @classmethod
    def setUpClass(cls):
        cls.rows = load_detailed_scenario_archetypes()["archetypes"]
        cls.catalogue = load_expansion_catalogue()

    def test_retail_theft_contexts_are_family_specific(self):
        rows = compatible_archetypes(self.rows, "THEFT-F01")
        contexts = {row["context_pattern_code"] for row in rows}
        self.assertTrue(contexts)
        self.assertTrue(all(any(token in code for token in ("RETAIL", "EVENT", "HOSPITALITY", "TRANSPORT")) for code in contexts))
        self.assertNotIn("RESIDENTIAL_PROPERTY", contexts)

    def test_residential_theft_contexts_prioritise_residential_settings(self):
        rows = compatible_archetypes(self.rows, "THEFT-F02")
        contexts = {row["context_pattern_code"] for row in rows}
        self.assertTrue(contexts)
        self.assertTrue(all(any(token in code for token in ("RESIDENCE", "RESIDENTIAL", "HOUSEHOLD", "PRIVATE")) for code in contexts))

    def test_delayed_discovery_changes_reporting_and_chronology(self):
        profiles, effect = apply_variation_effects(
            "DELAYED_DISCOVERY", catalogue=self.catalogue,
            profiles={
                "chronology": self.catalogue["chronology_profiles"][0],
                "reporting": self.catalogue["reporting_paths"][0],
            },
        )
        self.assertTrue(effect["applied"])
        self.assertEqual(profiles["chronology"]["code"], "DELAYED_DISCOVERY")
        self.assertEqual(profiles["reporting"]["code"], "DELAYED_REPORT")
        self.assertIn("chronology", effect["changed_profiles"])

    def test_multi_party_variation_changes_affected_party_and_timeline_type(self):
        profiles, effect = apply_variation_effects(
            "MULTI_PARTY_CONTEXT", catalogue=self.catalogue,
            profiles={
                "chronology": self.catalogue["chronology_profiles"][0],
                "affected": self.catalogue["affected_party_contexts"][0],
            },
        )
        self.assertEqual(profiles["chronology"]["code"], "MULTI_PARTY_SEQUENCE")
        self.assertEqual(profiles["affected"]["code"], "MULTIPLE_INDIVIDUALS")
        self.assertTrue(effect["applied"])

    def test_trust_variation_does_not_override_bp36_relationship_authority(self):
        bp36 = {
            "code": "WORKPLACE_CONNECTION",
            "authority": "BP36_SOCIAL_CONTEXT",
            "source_ref": "SW-BP36-TEST",
        }
        profiles, _ = apply_variation_effects(
            "TRUST_OR_ACCESS_CONTEXT", catalogue=self.catalogue,
            profiles={"relationship": bp36},
        )
        self.assertEqual(profiles["relationship"]["code"], "WORKPLACE_CONNECTION")
        self.assertEqual(profiles["relationship"]["authority"], "BP36_SOCIAL_CONTEXT")

    def test_witness_context_cannot_claim_an_observation_without_a_witness_fact(self):
        chronology = self.catalogue["chronology_profiles"][0]
        timeline = tuple(
            {"stage": stage, "available_tick": index}
            for index, stage in enumerate(chronology["stages"])
        )
        with self.assertRaises(ValueError):
            validate_contextual_coherence(
                family_code="THEFT", impact={"code": "LIMITED_PROPERTY_LOSS"},
                witness={"code": "CLEAR_OPPORTUNITY"}, has_witness_fact=False,
                chronology=chronology, timeline=timeline,
            )

    def test_valid_witness_and_chronology_pass_coherence_gate(self):
        chronology = self.catalogue["chronology_profiles"][0]
        timeline = tuple(
            {"stage": stage, "available_tick": index}
            for index, stage in enumerate(chronology["stages"])
        )
        validate_contextual_coherence(
            family_code="THEFT", impact={"code": "LIMITED_PROPERTY_LOSS"},
            witness={"code": "NO_KNOWN_WITNESS"}, has_witness_fact=False,
            chronology=chronology, timeline=timeline,
        )


if __name__ == "__main__":
    unittest.main()
