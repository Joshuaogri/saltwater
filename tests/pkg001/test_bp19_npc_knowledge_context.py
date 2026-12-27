from types import SimpleNamespace
import unittest

from runtime import bp19_npc_knowledge_context as module
from runtime.bp19_interviews import add_npc_turn, create_interview, change_state


DIRECTOR = "npc-director:00000000-0000-0000-0000-000000000001"
SOURCE_REF = "bp20:surveillance:0123456789abcdef0123456789abcdef"
OBSERVATION_REF = "BP20:OBSERVATION-17"


class KnowledgeReader:
    items = ()

    def __init__(self, connect, authorize):
        pass

    def read_for_person(self, person_id, *, actor_kind, actor_ref, as_of_tick):
        if person_id != 17 or actor_kind != "npc_director" or actor_ref != DIRECTOR:
            raise AssertionError("unexpected BP03 knowledge read identity")
        return self.items


class RecordStore:
    def __init__(self, records):
        self.records = records
        self.lookups = []

    def find_by_reference(self, ref, *, actor_ref):
        self.lookups.append((ref, actor_ref))
        return self.records if ref == SOURCE_REF else ()


def knowledge_item(information_ref=OBSERVATION_REF, source_ref=SOURCE_REF,
                   acquired_tick=4):
    return SimpleNamespace(
        information_ref=information_ref, source_ref=source_ref,
        knowledge_kind="DIRECT_OBSERVATION", acquired_tick=acquired_tick,
        confidence=0.9,
    )


def record(observation_id=OBSERVATION_REF, observation_tick=3,
           owner="investigations", record_type="surveillance.operation"):
    payload = {
        "operation_id": "op-17", "case_id": "case-1",
        "investigation_id": "inv-1", "purpose": "documented purpose",
        "authority_ref": "authority-1", "scope": "limited scope",
        "start_tick": 1, "end_tick": None, "status": "ACTIVE",
        "sources": [],
        "observations": [{
            "observation_id": observation_id, "source_id": "camera-1",
            "observer_ref": "npc:observer", "tick": observation_tick,
            "description": "A blue delivery van was recorded entering the yard.",
            "certainty": "CLEAR",
            "limitation": "The rear registration was not visible.",
            "context": "north gate", "method": "FIXED_SOURCE",
        }],
        "events": [], "external_source_refs": [], "derivatives": [],
    }
    return SimpleNamespace(
        owner_domain=owner, record_type=record_type, payload=lambda: payload,
    )


class BP19KnownKnowledgeContextTests(unittest.TestCase):
    def setUp(self):
        self.original_reader = module.PostgresBP03PersonKnowledgeReader
        module.PostgresBP03PersonKnowledgeReader = KnowledgeReader
        KnowledgeReader.items = (knowledge_item(),)

    def tearDown(self):
        module.PostgresBP03PersonKnowledgeReader = self.original_reader

    def make_context(self, records, resolver=lambda npc_ref: 17):
        store = RecordStore(records)
        context = module.PostgresBP19NPCKnowledgeContext(
            lambda: None, lambda *args: True, resolver, store,
            director_actor_ref=DIRECTOR,
        )
        return context, store

    def test_returns_only_exact_known_bp20_observation(self):
        context, store = self.make_context([record()])
        facts = context.for_npc("npc:observer", 8)
        self.assertEqual(len(facts), 1)
        self.assertEqual(facts[0]["information_ref"], OBSERVATION_REF)
        self.assertEqual(facts[0]["source_ref"], SOURCE_REF)
        self.assertIn("blue delivery van", facts[0]["description"])
        self.assertEqual(store.lookups, [(SOURCE_REF, DIRECTOR)])

    def test_does_not_disclose_other_observations_in_same_record(self):
        KnowledgeReader.items = (knowledge_item(information_ref="BP20:OBSERVATION-OTHER"),)
        context, _ = self.make_context([record()])
        self.assertEqual(context.for_npc("npc:observer", 8), ())

    def test_rejects_observation_after_interview_tick(self):
        context, _ = self.make_context([record(observation_tick=9)])
        self.assertEqual(context.for_npc("npc:observer", 8), ())

    def test_rejects_hidden_truth_and_non_bp20_owner_records(self):
        KnowledgeReader.items = (knowledge_item(information_ref="BP14:OCCURRENCE-1"),)
        context, _ = self.make_context([record()])
        self.assertEqual(context.for_npc("npc:observer", 8), ())
        KnowledgeReader.items = (knowledge_item(),)
        context, _ = self.make_context([record(owner="cases")])
        self.assertEqual(context.for_npc("npc:observer", 8), ())

    def test_missing_person_or_invalid_npc_fails_closed(self):
        context, _ = self.make_context([record()])
        self.assertEqual(context.for_npc("person:17", 8), ())
        missing, _ = self.make_context([record()], resolver=lambda _npc: None)
        self.assertEqual(missing.for_npc("npc:unknown", 8), ())

    def test_default_responder_uses_matching_known_fact_or_non_answer(self):
        fact = {
            "description": "A blue delivery van entered the north gate.",
            "source_ref": SOURCE_REF, "certainty": "CLEAR",
            "limitation": "Rear registration not visible.",
            "context": "north gate", "method": "FIXED_SOURCE",
            "observation_tick": 3, "information_ref": OBSERVATION_REF,
        }
        prompt = SimpleNamespace(known_facts=(fact,))
        answer = module.respond_from_known_facts(
            prompt, "npc:observer", "ANSWER", "Did you see the blue van?", 8
        )
        self.assertEqual(answer["kind"], "ANSWER")
        self.assertEqual(answer["source_ref"], SOURCE_REF)
        self.assertIn("Rear registration not visible", answer["content"])
        no_match = module.respond_from_known_facts(
            prompt, "npc:observer", "ANSWER", "What colour was the building?", 8
        )
        self.assertEqual(no_match["kind"], "NON_ANSWER")
        self.assertIsNone(no_match["source_ref"])
        self.assertEqual(no_match["known_source_refs"], ())

    def test_source_free_non_answer_is_recorded_without_fabricated_citation(self):
        record = create_interview(
            interview_id="iv-1", case_id="case-1", participants=("npc:observer",),
            purpose="interview", actor="player", tick=1, event_id="created",
        )
        record = change_state(
            record, state="ACTIVE", actor="player", tick=2,
            event_id="active", detail="begin",
        )
        updated = add_npc_turn(
            record, turn_id="turn-1", speaker_ref="npc:observer",
            kind="NON_ANSWER", content="I do not know.", tick=3,
        )
        self.assertIsNone(updated.turns[-1].source_ref)
        self.assertEqual(updated.turns[-1].kind, "NON_ANSWER")


if __name__ == "__main__":
    unittest.main()
