from types import SimpleNamespace

import pytest

from runtime import bp19_npc_knowledge_context as module


DIRECTOR = "npc-director:00000000-0000-0000-0000-000000000001"
SOURCE_REF = "bp20:surveillance:0123456789abcdef0123456789abcdef"
OBSERVATION_REF = "BP20:OBSERVATION-17"


class KnowledgeReader:
    items = ()

    def __init__(self, connect, authorize):
        pass

    def read_for_person(self, person_id, *, actor_kind, actor_ref, as_of_tick):
        assert person_id == 17
        assert actor_kind == "npc_director"
        assert actor_ref == DIRECTOR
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
        information_ref=information_ref,
        source_ref=source_ref,
        knowledge_kind="DIRECT_OBSERVATION",
        acquired_tick=acquired_tick,
        confidence=0.9,
    )


def record(observation_id=OBSERVATION_REF, observation_tick=3,
           owner="investigations", record_type="surveillance.operation"):
    payload = {
        "operation_id": "op-17",
        "case_id": "case-1",
        "investigation_id": "inv-1",
        "purpose": "documented purpose",
        "authority_ref": "authority-1",
        "scope": "limited scope",
        "start_tick": 1,
        "end_tick": None,
        "status": "ACTIVE",
        "sources": [],
        "observations": [{
            "observation_id": observation_id,
            "source_id": "camera-1",
            "observer_ref": "npc:observer",
            "tick": observation_tick,
            "description": "A blue delivery van was recorded entering the yard.",
            "certainty": "CLEAR",
            "limitation": "The rear registration was not visible.",
            "context": "north gate",
            "method": "FIXED_SOURCE",
        }],
        "events": [],
        "external_source_refs": [],
        "derivatives": [],
    }
    return SimpleNamespace(
        owner_domain=owner,
        record_type=record_type,
        payload=lambda: payload,
    )


@pytest.fixture
def patch_reader(monkeypatch):
    monkeypatch.setattr(module, "PostgresBP03PersonKnowledgeReader", KnowledgeReader)
    KnowledgeReader.items = (knowledge_item(),)


def make_context(records):
    store = RecordStore(records)
    context = module.PostgresBP19NPCKnowledgeContext(
        lambda: None, lambda *args: True, lambda npc_ref: 17,
        store, director_actor_ref=DIRECTOR,
    )
    return context, store


def test_returns_only_exact_known_bp20_observation(patch_reader):
    context, store = make_context([record()])
    facts = context.for_npc("npc:observer", 8)
    assert len(facts) == 1
    fact = facts[0]
    assert fact["information_ref"] == OBSERVATION_REF
    assert fact["source_ref"] == SOURCE_REF
    assert fact["description"].startswith("A blue delivery van")
    assert fact["limitation"] == "The rear registration was not visible."
    assert store.lookups == [(SOURCE_REF, DIRECTOR)]


def test_does_not_disclose_other_observations_in_same_record(patch_reader):
    KnowledgeReader.items = (knowledge_item(information_ref="BP20:OBSERVATION-OTHER"),)
    context, _ = make_context([record()])
    assert context.for_npc("npc:observer", 8) == ()


def test_rejects_observation_after_interview_tick(patch_reader):
    context, _ = make_context([record(observation_tick=9)])
    assert context.for_npc("npc:observer", 8) == ()


def test_rejects_hidden_truth_and_non_bp20_owner_records(patch_reader):
    KnowledgeReader.items = (knowledge_item(information_ref="BP14:OCCURRENCE-1"),)
    context, _ = make_context([record()])
    assert context.for_npc("npc:observer", 8) == ()

    KnowledgeReader.items = (knowledge_item(),)
    context, _ = make_context([record(owner="cases")])
    assert context.for_npc("npc:observer", 8) == ()


def test_missing_person_or_invalid_npc_fails_closed(patch_reader):
    context, _ = make_context([record()])
    assert context.for_npc("person:17", 8) == ()

    missing = module.PostgresBP19NPCKnowledgeContext(
        lambda: None, lambda *args: True, lambda npc_ref: None,
        RecordStore([record()]), director_actor_ref=DIRECTOR,
    )
    assert missing.for_npc("npc:unknown", 8) == ()
