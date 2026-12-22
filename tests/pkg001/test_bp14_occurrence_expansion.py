"""Acceptance tests for BP14's comprehensive context expansion."""
import unittest
from types import SimpleNamespace

from runtime.bp14_occurrence_expansion import (
    expanded_hidden_context_for_authorised_reveal,
    load_detailed_scenario_archetypes,
    expanded_player_occurrence_view,
    generate_expanded_occurrence,
    load_expansion_catalogue,
    setting_context_code_for_pattern,
    impact_profile_codes_for_family,
)
from runtime.crime_occurrence import WorldLocation, WorldPerson
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActor, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)

PEOPLE = (
    WorldPerson("SW-PER-A", "Ari Vale"),
    WorldPerson("SW-PER-B", "Mina Holt"),
    WorldPerson("SW-PER-C", "Tomas Reed"),
    WorldPerson("SW-PER-D", "Lena Cross"),
)
LOCATION = WorldLocation("bp02:access-point:ACCESS-01", "Harbour Exchange")


class BP14ExpansionTests(unittest.TestCase):
    def generate(self, **overrides):
        args = dict(
            occurrence_id="BP14-EXP-0001", seed=8142026, occurred_tick=100,
            location=LOCATION, people=PEOPLE, scenario_type_id="SWCR-0001",
        )
        args.update(overrides)
        return generate_expanded_occurrence(**args)

    def test_detailed_catalogue_covers_all_29_categories_and_196_families(self):
        from runtime.bp13_game_crime_hierarchy import game_crime_hierarchy
        detailed = load_detailed_scenario_archetypes()
        self.assertEqual(detailed["crime_category_count"], 29)
        self.assertEqual(detailed["gameplay_family_count"], 196)
        self.assertEqual(detailed["archetype_count"], 1960)
        self.assertEqual(len(detailed["archetypes"]), 1960)
        self.assertEqual(len(game_crime_hierarchy()["categories"]), 29)
        self.assertEqual(len({row["gameplay_family_code"] for row in detailed["archetypes"]}), 196)
        self.assertEqual(len(detailed["variation_profiles"]), 10)
        counts = {}
        for row in detailed["archetypes"]:
            counts[row["gameplay_family_code"]] = counts.get(row["gameplay_family_code"], 0) + 1
        self.assertTrue(all(count == 10 for count in counts.values()))
        from runtime.bp13_crime_classification import CRIME_CATEGORIES
        for row in detailed["archetypes"]:
            self.assertEqual(
                CRIME_CATEGORIES[row["offence_family_code"]]["offence_concept_code"],
                row["offence_concept_code"],
            )
            self.assertEqual(len(row["variation_options"]), 10)

    def test_default_expanded_generator_uses_the_full_detailed_catalogue(self):
        result = generate_expanded_occurrence(
            occurrence_id="BP14-DEFAULT-DETAILED-001", seed=90210,
            occurred_tick=150, location=LOCATION, people=PEOPLE,
        )
        self.assertIsNotNone(result.detailed_archetype)
        self.assertTrue(result.detailed_archetype["scenario_type_id"].startswith("SWCRX-"))
        self.assertIn(result.occurrence.offence_family_code, {
            "THEFT", "BURGLARY", "ROBBERY", "FRAUD", "EMBEZZLEMENT",
            "EXTORTION", "ASSAULT", "HOMICIDE", "UNLAWFUL_RESTRAINT",
            "ARSON", "SABOTAGE", "CYBER_INTRUSION", "IDENTITY_DOCUMENT_ABUSE",
            "EXPLOITATION", "CORRUPTION", "SMUGGLING", "SEXUAL_VIOLENCE",
            "DRUG_OFFENCES", "WEAPONS_OFFENCES", "PUBLIC_ORDER",
            "STALKING_HARASSMENT", "ENVIRONMENTAL_OFFENCES", "ANIMAL_CRUELTY",
            "JUSTICE_OBSTRUCTION", "FINANCIAL_CRIME", "MARITIME_SECURITY",
            "ORGANISED_CRIME", "TERRORISM", "BORDER_IMMIGRATION",
        })

    def test_rape_gameplay_family_generates_a_detailed_sexual_violence_occurrence(self):
        result = generate_expanded_occurrence(
            occurrence_id="BP14-RAPE-ARCHETYPE-001", seed=771, occurred_tick=200,
            location=LOCATION, people=PEOPLE, gameplay_family_code="SEXUAL_VIOLENCE-F01",
        )
        self.assertEqual(result.occurrence.offence_family_code, "SEXUAL_VIOLENCE")
        self.assertEqual(result.occurrence.offence_concept_code, "SW-OFF-SEXUAL-VIOLENCE")
        self.assertEqual(result.detailed_archetype["gameplay_family_label"], "Rape")
        self.assertTrue(result.detailed_archetype["scenario_type_id"].startswith("SWCRX-"))
        view = expanded_player_occurrence_view(result, current_tick=201)
        self.assertEqual(view["gameplay_family_code"], "SEXUAL_VIOLENCE-F01")
        self.assertNotIn(result.occurrence.hidden_truth.perpetrator_person_id, str(view))

    def test_every_bp13_category_can_generate_a_detailed_occurrence(self):
        from runtime.bp13_game_crime_hierarchy import game_crime_hierarchy
        for index, category in enumerate(game_crime_hierarchy()["categories"]):
            family_code = category["families"][0]["code"]
            with self.subTest(category=category["saltwater_code"]):
                result = generate_expanded_occurrence(
                    occurrence_id=f"BP14-CATEGORY-{index:02d}", seed=2000 + index,
                    occurred_tick=300, location=LOCATION, people=PEOPLE,
                    gameplay_family_code=family_code,
                )
                self.assertEqual(result.occurrence.offence_family_code, category["saltwater_code"])

    def test_detailed_archetype_ids_and_family_codes_are_validated(self):
        with self.assertRaises(ValueError):
            generate_expanded_occurrence(
                occurrence_id="BP14-INVALID-FAMILY", seed=1, occurred_tick=10,
                location=LOCATION, people=PEOPLE, gameplay_family_code="UNKNOWN-FAMILY",
            )
        with self.assertRaises(ValueError):
            generate_expanded_occurrence(
                occurrence_id="BP14-INVALID-ID", seed=1, occurred_tick=10,
                location=LOCATION, people=PEOPLE, detailed_archetype_id="SWCRX-9999",
            )

    def test_catalogue_has_all_expansion_dimensions(self):
        catalogue = load_expansion_catalogue()
        required = {
            "setting_contexts", "relationship_contexts", "impact_profiles",
            "reporting_paths", "witness_contexts", "uncertainty_factors",
            "aftermath_profiles", "recurrence_profiles", "environmental_contexts",
            "economic_contexts", "affected_party_contexts", "institutional_contexts",
            "chronology_profiles", "discovery_stages",
        }
        self.assertTrue(required.issubset(catalogue))
        for key in required:
            self.assertTrue(catalogue[key], key)

    def test_every_existing_scenario_context_resolves_to_a_supported_world_setting(self):
        from runtime.crime_scenario_catalogue import load_catalogue
        contexts = {row["context_pattern_code"] for row in load_catalogue()}
        contexts.update(row["context_pattern_code"] for row in load_detailed_scenario_archetypes()["archetypes"])
        supported = {row["code"] for row in load_expansion_catalogue()["setting_contexts"]}
        for context in contexts:
            with self.subTest(context=context):
                self.assertIn(setting_context_code_for_pattern(context), supported)

    def test_hidden_relationship_context_is_unverified_and_person_linked(self):
        result = self.generate()
        hidden = result.hidden_relationship_context
        self.assertEqual(hidden["verification_state"], "UNVERIFIED")
        self.assertEqual(hidden["perpetrator_person_id"], result.occurrence.hidden_truth.perpetrator_person_id)
        self.assertEqual(hidden["victim_person_id"], result.occurrence.hidden_truth.victim_person_id)
        self.assertIn("NOT_A_BP36_VERIFIED_RELATIONSHIP", hidden["authority"])

    def test_every_crime_family_generates_a_compatible_impact_profile(self):
        from runtime.crime_scenario_catalogue import load_catalogue
        templates = {}
        for row in load_catalogue():
            templates.setdefault(row["offence_family_code"], row)
        for index, (family, template) in enumerate(sorted(templates.items())):
            with self.subTest(family=family):
                result = self.generate(
                    seed=9000 + index,
                    scenario_type_id=template["scenario_type_id"],
                )
                self.assertEqual(result.occurrence.offence_family_code, family)
                self.assertNotEqual(result.impact_profile["code"], "")

    def test_all_29_crime_categories_have_only_defined_impact_profiles(self):
        from runtime.bp13_crime_classification import CRIME_CATEGORIES
        catalogue_codes = {row["code"] for row in load_expansion_catalogue()["impact_profiles"]}
        for category in CRIME_CATEGORIES:
            with self.subTest(category=category):
                allowed = impact_profile_codes_for_family(category)
                self.assertTrue(allowed)
                self.assertTrue(set(allowed).issubset(catalogue_codes))
        with self.assertRaises(ValueError):
            impact_profile_codes_for_family("UNKNOWN_FAMILY")

    def test_expansion_is_deterministic_for_same_seed(self):
        self.assertEqual(self.generate(), self.generate())

    def test_expansion_varies_across_seed_values(self):
        profiles = {
            (
                self.generate(seed=seed).setting_context["code"],
                self.generate(seed=seed).impact_profile["code"],
                self.generate(seed=seed).chronology_profile["code"],
            )
            for seed in range(30)
        }
        self.assertGreater(len(profiles), 1)

    def test_expansion_preserves_base_occurrence_and_canonical_location(self):
        result = self.generate()
        self.assertEqual(result.occurrence.scenario_type_id, "SWCR-0001")
        self.assertEqual(result.occurrence.location_ref, LOCATION.location_ref)
        self.assertEqual(result.occurrence.hidden_truth.solution_fixed_tick, 100)

    def test_player_view_never_contains_hidden_relationship_or_solution(self):
        result = self.generate()
        view = expanded_player_occurrence_view(result, current_tick=120)
        self.assertNotIn("hidden_relationship_context", view)
        self.assertNotIn("perpetrator_person_id", str(view))
        self.assertNotIn(result.occurrence.hidden_truth.perpetrator_person_id, str(view))
        self.assertNotIn("victim_person_id", str(view))
        self.assertNotIn("motive", view)
        self.assertNotIn("crime_truth", view)

    def test_relationship_context_is_revealed_only_by_bp42_authorised_exact_bingo(self):
        result = self.generate()
        policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.PLAYER, "reveal_hidden_truth", "hidden_truth",
                "exact_bingo_reveal",
            ),
        ), InMemoryGameAccessAudit(), policy_version="bp42-bp14-reveal")
        player = GameActor("player:1", GameActorKind.PLAYER)
        with self.assertRaises(PermissionError):
            expanded_hidden_context_for_authorised_reveal(
                result, "Bingo", actor=player, policy=policy,
            )
        with self.assertRaises(PermissionError):
            expanded_hidden_context_for_authorised_reveal(
                result, "who did it?", actor=player, policy=policy,
            )
        revealed = expanded_hidden_context_for_authorised_reveal(
            result, "bingo", actor=player, policy=policy,
        )
        self.assertIn("perpetrator_person_id", revealed["crime_truth"])
        self.assertIn("code", revealed["relationship_context"])

    def test_hidden_truth_reveal_rejects_npc_even_with_player_grant(self):
        result = self.generate()
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "reveal_hidden_truth", "hidden_truth",
                      "exact_bingo_reveal"),
        ), InMemoryGameAccessAudit())
        npc_director = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        with self.assertRaises(PermissionError):
            expanded_hidden_context_for_authorised_reveal(
                result, "bingo", actor=npc_director, policy=policy,
            )

    def test_hidden_truth_reveal_requires_explicit_bp42_reveal_grant(self):
        result = self.generate()
        policy = GameAccessPolicy((), InMemoryGameAccessAudit())
        player = GameActor("player:1", GameActorKind.PLAYER)
        with self.assertRaises(PermissionError):
            expanded_hidden_context_for_authorised_reveal(
                result, "bingo", actor=player, policy=policy,
            )

    def test_reporting_and_witness_context_are_tick_gated(self):
        result = self.generate()
        early = expanded_player_occurrence_view(result, current_tick=100)
        self.assertIsNone(early["reporting_path"])
        self.assertIsNone(early["witness_context"])
        middle = expanded_player_occurrence_view(result, current_tick=102)
        self.assertIsNotNone(middle["reporting_path"])
        self.assertIsNotNone(middle["witness_context"])

    def test_uncertainty_and_recurrence_are_disclosed_only_when_available(self):
        result = self.generate()
        early = expanded_player_occurrence_view(result, current_tick=103)
        self.assertEqual(early["uncertainty_factors"], ())
        self.assertIsNone(early["recurrence_profile"])
        later = expanded_player_occurrence_view(result, current_tick=108)
        self.assertEqual(len(later["uncertainty_factors"]), 2)
        self.assertIsNotNone(later["recurrence_profile"])

    def test_new_world_context_dimensions_are_time_gated(self):
        result = self.generate()
        early = expanded_player_occurrence_view(result, current_tick=100)
        self.assertIsNone(early["environmental_context"])
        self.assertIsNone(early["economic_context"])
        self.assertIsNone(early["affected_party_context"])
        self.assertIsNone(early["institutional_context"])
        later = expanded_player_occurrence_view(result, current_tick=104)
        self.assertIsNotNone(later["environmental_context"])
        self.assertIsNotNone(later["economic_context"])
        self.assertIsNotNone(later["affected_party_context"])
        self.assertIsNotNone(later["institutional_context"])

    def test_possible_recurrence_never_claims_a_confirmed_criminal_series(self):
        catalogue = load_expansion_catalogue()
        labels = " ".join(row["label"].lower() for row in catalogue["recurrence_profiles"])
        self.assertNotIn("confirmed series", labels)
        self.assertNotIn("known contextual link", labels)
        self.assertIn("not linked", labels)

    def test_contextual_timeline_progresses_by_tick(self):
        result = self.generate()
        early = expanded_player_occurrence_view(result, current_tick=100)
        later = expanded_player_occurrence_view(result, current_tick=108)
        self.assertEqual(len(early["contextual_timeline"]), 1)
        self.assertGreater(len(later["contextual_timeline"]), 1)

    def test_verified_bp36_relationship_is_reused_without_being_recreated(self):
        base = self.generate().occurrence
        result = self.generate(social_relationship=SimpleNamespace(
            party_refs=(
                base.hidden_truth.perpetrator_person_id,
                base.hidden_truth.victim_person_id,
            ),
            relationship_type="FAMILY",
            status="ACTIVE",
            verification="VERIFIED",
            source_ref="bp36:relationship:verified-01",
        ))
        hidden = result.hidden_relationship_context
        self.assertEqual(hidden["authority"], "BP36_SOCIAL_CONTEXT")
        self.assertEqual(hidden["verification_state"], "VERIFIED")
        self.assertEqual(hidden["source_ref"], "bp36:relationship:verified-01")
        self.assertEqual(hidden["code"], "FAMILY_OR_HOUSEHOLD")

    def test_bp36_relationship_for_other_people_is_rejected(self):
        with self.assertRaises(ValueError):
            self.generate(social_relationship=SimpleNamespace(
                party_refs=("SW-PER-X", "SW-PER-Y"),
                relationship_type="FAMILY", status="ACTIVE",
                verification="VERIFIED", source_ref="bp36:relationship:wrong",
            ))

    def test_projection_rejects_wrong_type_and_pre_occurrence_tick(self):
        result = self.generate()
        with self.assertRaises(TypeError):
            expanded_player_occurrence_view(object(), current_tick=100)
        with self.assertRaises(ValueError):
            expanded_player_occurrence_view(result, current_tick=99)

    def test_all_catalogue_dimensions_have_unique_stable_codes(self):
        catalogue = load_expansion_catalogue()
        for key, rows in catalogue.items():
            if isinstance(rows, list) and rows and isinstance(rows[0], dict) and "code" in rows[0]:
                codes = [row["code"] for row in rows]
                self.assertEqual(len(codes), len(set(codes)), key)


if __name__ == "__main__":
    unittest.main()
