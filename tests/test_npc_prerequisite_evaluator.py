from runtime.npc_action_supervisor import NPCActionSubject
from runtime.npc_action_catalogue import NPC_ACTIONS
from runtime.npc_prerequisite_evaluator import (
    KNOWN_REQUIREMENTS,
    EvidenceBackedNPCPrerequisiteEvaluator, NPCFact,
)


def subject():
    return NPCActionSubject("person:1001", "resident")


def test_only_fresh_true_authoritative_fact_allows_action():
    evaluator = EvidenceBackedNPCPrerequisiteEvaluator(
        lambda npc, tick, req: [NPCFact(req, True, tick, "bp03:need:77")]
    )
    assert evaluator.check(subject(), 20, "food_available") is True
    assert evaluator.last_decisions[-1].reason == "verified"


def test_missing_stale_false_and_unknown_facts_fail_closed():
    evaluator = EvidenceBackedNPCPrerequisiteEvaluator(
        lambda npc, tick, req: [NPCFact(req, True, tick - 3, "source:1")]
    )
    assert not evaluator.check(subject(), 20, "food_available")
    assert evaluator.last_decisions[-1].reason == "evidence_invalid_or_stale"

    missing = EvidenceBackedNPCPrerequisiteEvaluator(lambda *args: [])
    assert not missing.check(subject(), 20, "food_available")
    assert missing.last_decisions[-1].reason == "evidence_missing"

    false = EvidenceBackedNPCPrerequisiteEvaluator(
        lambda npc, tick, req: [NPCFact(req, False, tick, "bp33:employment:1")]
    )
    assert not false.check(subject(), 20, "food_available")
    assert false.last_decisions[-1].reason == "condition_not_met"

    assert not false.check(subject(), 20, "made_up_requirement")
    assert false.last_decisions[-1].reason == "unknown_requirement"


def test_ambiguous_or_unavailable_evidence_fails_closed():
    duplicate = EvidenceBackedNPCPrerequisiteEvaluator(
        lambda npc, tick, req: [
            NPCFact(req, True, tick, "source:1"),
            NPCFact(req, True, tick, "source:2"),
        ]
    )
    assert not duplicate.check(subject(), 20, "awake")
    assert duplicate.last_decisions[-1].reason == "evidence_ambiguous"

    unavailable = EvidenceBackedNPCPrerequisiteEvaluator(
        lambda *args: (_ for _ in ()).throw(RuntimeError("database unavailable"))
    )
    assert not unavailable.check(subject(), 20, "awake")
    assert unavailable.last_decisions[-1].reason == "evidence_unavailable"


def test_future_and_non_boolean_facts_fail_closed():
    future = EvidenceBackedNPCPrerequisiteEvaluator(
        lambda npc, tick, req: [NPCFact(req, True, tick + 1, "source:1")]
    )
    assert not future.check(subject(), 20, "awake")

    malformed = EvidenceBackedNPCPrerequisiteEvaluator(
        lambda npc, tick, req: [NPCFact(req, 1, tick, "source:1")]
    )
    assert not malformed.check(subject(), 20, "awake")


def test_every_catalogue_prerequisite_is_registered():
    requirements = {requirement for action in NPC_ACTIONS for requirement in action.prerequisites}
    assert requirements <= KNOWN_REQUIREMENTS
