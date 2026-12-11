"""BP09 deterministic crime-occurrence and hidden-truth boundary tests."""
import unittest

from runtime.bp42_game_access import (
    GameAccessPolicy, GameActor, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)

from runtime.crime_occurrence import (
    WorldLocation,
    WorldPerson,
    fact_knowledge_for_person,
    generate_crime_occurrence,
    reveal_hidden_truth,
)


PEOPLE = (
    WorldPerson("SW-PER-001", "Ari Vale"),
    WorldPerson("SW-PER-002", "Mina Holt"),
    WorldPerson("SW-PER-003", "Tomas Reed"),
    WorldPerson("SW-PER-004", "Lena Cross"),
)
LOCATION = WorldLocation("SW-LOC-0042", "Harbour Exchange")


class CrimeOccurrenceTests(unittest.TestCase):
    def generate(self, **overrides):
        args = dict(
            occurrence_id="SW-CRIME-TEST-0001",
            seed=7419,
            occurred_tick=500,
            location=LOCATION,
            people=PEOPLE,
        )
        args.update(overrides)
        return generate_crime_occurrence(**args)

    def test_generation_fixes_truth_before_public_projection(self):
        occurrence = self.generate()
        brief = occurrence.player_brief()
        self.assertEqual(occurrence.hidden_truth.solution_fixed_tick, 500)
        self.assertIn(occurrence.hidden_truth.perpetrator_person_id, {p.person_id for p in PEOPLE})
        self.assertNotIn("hidden_truth", brief)
        self.assertNotIn(occurrence.hidden_truth.perpetrator_person_id, str(brief))
        self.assertNotIn("motive", brief)

    def test_player_projection_reveals_facts_only_after_discovery(self):
        occurrence = self.generate()
        self.assertEqual(occurrence.player_brief()["known_facts"], ())
        later = occurrence.player_brief(as_of_tick=505)
        self.assertEqual(len(later["known_facts"]), 4)
        # Public facts may describe perpetrator-related evidence; the concealed
        # identity and motive, not ordinary vocabulary, must remain absent.
        public_text = str(later)
        self.assertNotIn(occurrence.hidden_truth.perpetrator_person_id, public_text)
        self.assertNotIn(occurrence.hidden_truth.motive, public_text)
        self.assertNotIn("hidden_truth", public_text)
        with self.assertRaises(ValueError):
            occurrence.player_brief(as_of_tick=499)

    def test_three_independent_evidence_paths_and_alternative_lead(self):
        occurrence = self.generate()
        independent = [f for f in occurrence.facts if not f.is_exculpatory]
        alternatives = [f for f in occurrence.facts if f.is_exculpatory]
        self.assertEqual(len(independent), 3)
        self.assertEqual(len({f.channel for f in independent}), 3)
        self.assertEqual(len(alternatives), 1)
        self.assertNotEqual(alternatives[0].channel, independent[0].channel)

    def test_witness_knowledge_is_source_bounded(self):
        occurrence = self.generate(scenario_type_id="SWCR-0001")
        witness_facts = [f for f in occurrence.facts if f.channel == "witness_observation"]
        self.assertTrue(witness_facts)
        witness_id = witness_facts[0].known_to_person_ids[0]
        self.assertEqual(
            fact_knowledge_for_person(occurrence, witness_id),
            tuple(witness_facts),
        )
        other_ids = {p.person_id for p in PEOPLE} - {witness_id}
        for other in other_ids:
            self.assertFalse(any(f.channel == "witness_observation" for f in fact_knowledge_for_person(occurrence, other)))

    def test_public_projection_contains_only_canonical_world_references(self):
        occurrence = self.generate()
        self.assertEqual(occurrence.location_ref, LOCATION.location_ref)
        self.assertEqual(occurrence.affected_person_ids, (occurrence.hidden_truth.victim_person_id,))
        self.assertEqual(occurrence.player_brief()["location_ref"], LOCATION.location_ref)

    def test_same_seed_and_inputs_are_reproducible(self):
        self.assertEqual(self.generate(), self.generate())

    def test_hidden_truth_reveal_requires_bp42_player_and_exact_bingo_grant(self):
        occurrence = self.generate()
        policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.PLAYER, "reveal_hidden_truth", "hidden_truth",
                "exact_bingo_reveal",
            ),
        ), InMemoryGameAccessAudit(), policy_version="bp42-crime-occurrence-reveal")
        player = GameActor("player:1", GameActorKind.PLAYER)
        with self.assertRaises(PermissionError):
            reveal_hidden_truth(occurrence, "who did it?", actor=player, policy=policy)
        with self.assertRaises(PermissionError):
            reveal_hidden_truth(occurrence, "Bingo", actor=player, policy=policy)
        self.assertEqual(
            reveal_hidden_truth(occurrence, "bingo", actor=player, policy=policy)["perpetrator_person_id"],
            occurrence.hidden_truth.perpetrator_person_id,
        )

    def test_hidden_truth_reveal_denies_npc_director(self):
        occurrence = self.generate()
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "reveal_hidden_truth", "hidden_truth",
                      "exact_bingo_reveal"),
        ), InMemoryGameAccessAudit())
        npc = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        with self.assertRaises(PermissionError):
            reveal_hidden_truth(occurrence, "bingo", actor=npc, policy=policy)

    def test_hidden_truth_reveal_denies_player_without_explicit_grant(self):
        occurrence = self.generate()
        player = GameActor("player:1", GameActorKind.PLAYER)
        with self.assertRaises(PermissionError):
            reveal_hidden_truth(
                occurrence, "bingo", actor=player,
                policy=GameAccessPolicy((), InMemoryGameAccessAudit()),
            )

    def test_rejects_duplicate_or_insufficient_canonical_people(self):
        with self.assertRaises(ValueError):
            self.generate(people=PEOPLE[:2])
        with self.assertRaises(ValueError):
            self.generate(people=(PEOPLE[0], PEOPLE[0], PEOPLE[2]))

    def test_rejects_unknown_template_and_negative_tick(self):
        with self.assertRaises(ValueError):
            self.generate(scenario_type_id="SWCR-9999")
        with self.assertRaises(ValueError):
            self.generate(occurred_tick=-1)


if __name__ == "__main__":
    unittest.main()
