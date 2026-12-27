"""BP21 compact intelligence records for the fictional Saltwater simulation.

Intelligence remains distinct from evidence, fact, suspicion and hidden truth.
The module is text-first, reference-based and database-free; BP38/BP39 own
persistence. The NPC Director controls all NPC actors.
"""
from __future__ import annotations
from dataclasses import dataclass, replace
from runtime.bp42_game_access import is_hidden_truth_resource

ITEM_STATES = frozenset({"CURRENT", "SUPERSEDED", "WITHDRAWN"})
GRADES = frozenset({"A", "B", "C", "D", "E", "F", "UNKNOWN"})
CONFIDENCE = frozenset({"LOW", "MODERATE", "HIGH", "UNKNOWN"})


class IntelligenceError(ValueError):
    """Invalid intelligence record or action."""


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise IntelligenceError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("actor must be the player or an NPC Director actor")


def _tick(value: int, minimum: int = 0) -> int:
    if type(value) is not int or value < minimum:
        raise IntelligenceError("tick must be a non-negative monotonic integer")
    return value


@dataclass(frozen=True, slots=True)
class IntelligenceEvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    detail: str


@dataclass(frozen=True, slots=True)
class Evaluation:
    evaluation_id: str
    dimension: str
    grade: str
    framework: str
    caveat: str
    actor_ref: str
    tick: int


@dataclass(frozen=True, slots=True)
class IntelligenceItem:
    item_id: str
    source_ref: str
    source_type: str
    origin_ref: str | None
    received_tick: int
    information: str
    handling: str
    state: str
    evaluations: tuple[Evaluation, ...]
    linked_refs: tuple[str, ...]
    events: tuple[IntelligenceEvent, ...]
    source_limitations: str = "Not provided"


@dataclass(frozen=True, slots=True)
class Hypothesis:
    hypothesis_id: str
    explanation: str
    confidence: str
    caveats: str


@dataclass(frozen=True, slots=True)
class IntelligenceProduct:
    product_id: str
    title: str
    scope: str
    cutoff_tick: int
    item_refs: tuple[str, ...]
    hypotheses: tuple[Hypothesis, ...]
    gaps: str
    limitations: str
    actor_ref: str
    created_tick: int
    events: tuple[IntelligenceEvent, ...]
    source_versions: tuple[str, ...] = ()
    source_origin_refs: tuple[str | None, ...] = ()
    duplicate_origin_refs: tuple[str, ...] = ()
    contradictions: str = "Not recorded"


@dataclass(frozen=True, slots=True)
class Dissemination:
    dissemination_id: str
    product_id: str
    recipient_ref: str
    purpose: str
    restrictions: str
    actor_ref: str
    tick: int
    authority_ref: str = "UNSPECIFIED"
    scope: str = "UNSPECIFIED"
    delivery_result: str = "RECORDED"


def _append(events: tuple[IntelligenceEvent, ...], *, event_id: str,
            kind: str, actor_ref: str, tick: int, detail: str,
            minimum_tick: int) -> tuple[IntelligenceEvent, ...]:
    event_id = _required(event_id, "event_id")
    tick = _tick(tick, minimum_tick)
    if events and tick < events[-1].tick:
        raise IntelligenceError("event ticks must be monotonic")
    if any(e.event_id == event_id for e in events):
        raise IntelligenceError("event IDs must be unique")
    return events + (IntelligenceEvent(event_id, kind, _actor(actor_ref),
                                       tick, _required(detail, "detail")),)


def receive_item(*, item_id: str, source_ref: str, source_type: str,
                 information: str, actor_ref: str, tick: int,
                 event_id: str, handling: str = "INTERNAL",
                 origin_ref: str | None = None,
                 source_limitations: str = "Not provided") -> IntelligenceItem:
    """Register a report while preserving source and originating-claim refs."""
    actor = _actor(actor_ref)
    tick = _tick(tick)
    if handling not in {"INTERNAL", "RESTRICTED", "COMPARTMENTED"}:
        raise IntelligenceError("unknown handling restriction")
    item_id = _required(item_id, "item_id")
    source_ref = _required(source_ref, "source_ref")
    source_type = _required(source_type, "source_type")
    if is_hidden_truth_resource(source_ref) or (origin_ref is not None and is_hidden_truth_resource(origin_ref)):
        raise IntelligenceError("hidden-truth references cannot enter intelligence reports")
    if source_type.upper() == "ANONYMOUS" and not source_ref.upper().startswith("BP21:ANON-"):
        raise IntelligenceError("anonymous BP21 source references must use the BP21:ANON- owner namespace")
    item = IntelligenceItem(item_id, source_ref, source_type,
        _required(origin_ref, "origin_ref") if origin_ref is not None else None,
        tick, _required(information, "information"), handling, "CURRENT", (), (), ())
    events = _append((), event_id=event_id, kind="RECEIVED", actor_ref=actor,
                     tick=tick, detail="Intelligence received", minimum_tick=tick)
    return replace(item, events=events, source_limitations=_required(source_limitations, "source_limitations"))


def evaluate_item(item: IntelligenceItem, *, evaluation_id: str,
                  dimension: str, grade: str, framework: str, caveat: str,
                  actor_ref: str, tick: int, event_id: str) -> IntelligenceItem:
    if item.state != "CURRENT":
        raise IntelligenceError("only current items can be evaluated")
    if dimension not in {"SOURCE_RELIABILITY", "INFORMATION_CREDIBILITY"}:
        raise IntelligenceError("evaluate source reliability and information credibility separately")
    if grade not in GRADES:
        raise IntelligenceError("unknown evaluation grade")
    eid = _required(evaluation_id, "evaluation_id")
    if any(e.evaluation_id == eid for e in item.evaluations):
        raise IntelligenceError("evaluation IDs must be unique")
    actor = _actor(actor_ref)
    tick = _tick(tick, item.received_tick)
    evaluation = Evaluation(eid, dimension, grade, _required(framework, "framework"),
                            _required(caveat, "caveat"), actor, tick)
    events = _append(item.events, event_id=event_id, kind="EVALUATED",
        actor_ref=actor, tick=tick, detail=f"{dimension}:{grade}", minimum_tick=item.received_tick)
    return replace(item, evaluations=item.evaluations + (evaluation,), events=events)


def link_item(item: IntelligenceItem, *, source_ref: str, actor_ref: str,
              tick: int, event_id: str, reason: str) -> IntelligenceItem:
    """Link related records without copying them or implying corroboration."""
    source_ref = _required(source_ref, "source_ref")
    if is_hidden_truth_resource(source_ref):
        raise IntelligenceError("hidden-truth references cannot be linked to intelligence")
    if source_ref in item.linked_refs:
        raise IntelligenceError("reference already linked")
    events = _append(item.events, event_id=event_id, kind="REFERENCE_LINKED",
        actor_ref=actor_ref, tick=tick, detail=reason, minimum_tick=item.received_tick)
    return replace(item, linked_refs=item.linked_refs + (source_ref,), events=events)


def correct_item(item: IntelligenceItem, *, information: str,
                 source_limitations: str, reason: str,
                 actor_ref: str, tick: int, event_id: str) -> IntelligenceItem:
    """Append a reasoned correction without erasing the prior BP38 version."""
    if item.state != "CURRENT":
        raise IntelligenceError("only current intelligence items can be corrected")
    actor = _actor(actor_ref)
    events = _append(
        item.events, event_id=event_id, kind="ITEM_CORRECTED",
        actor_ref=actor, tick=tick, detail=reason,
        minimum_tick=item.received_tick,
    )
    return replace(
        item,
        information=_required(information, "information"),
        source_limitations=_required(source_limitations, "source_limitations"),
        events=events,
    )


def change_item_state(item: IntelligenceItem, *, state: str, actor_ref: str,
                      tick: int, event_id: str, reason: str) -> IntelligenceItem:
    if item.state != "CURRENT" or state not in {"SUPERSEDED", "WITHDRAWN"}:
        raise IntelligenceError("current item may only be superseded or withdrawn once")
    events = _append(item.events, event_id=event_id, kind="ITEM_" + state,
        actor_ref=actor_ref, tick=tick, detail=reason, minimum_tick=item.received_tick)
    return replace(item, state=state, events=events)


def create_product(*, product_id: str, title: str, scope: str, cutoff_tick: int,
                   item_refs: tuple[str, ...], hypotheses: tuple[Hypothesis, ...],
                   gaps: str, limitations: str, actor_ref: str, tick: int,
                   event_id: str, source_versions: tuple[str, ...] = (),
                   source_origin_refs: tuple[str | None, ...] = (),
                   contradictions: str = "Not recorded") -> IntelligenceProduct:
    actor = _actor(actor_ref)
    tick = _tick(tick)
    cutoff = _tick(cutoff_tick)
    refs = tuple(_required(x, "item_ref") for x in item_refs)
    if not refs or len(set(refs)) != len(refs):
        raise IntelligenceError("product requires unique source item references")
    versions = tuple(_required(value, "source_version") for value in source_versions)
    if versions and len(versions) != len(refs):
        raise IntelligenceError("each product source must have one exact source version reference")
    origins = tuple(source_origin_refs)
    if origins and len(origins) != len(refs):
        raise IntelligenceError("each product source must preserve its originating-claim reference")
    duplicates = tuple(sorted({origin for origin in origins if origin and origins.count(origin) > 1}))
    if not hypotheses:
        raise IntelligenceError("product must preserve at least one explicit explanation")
    ids = [h.hypothesis_id for h in hypotheses]
    if len(set(ids)) != len(ids) or any(h.confidence not in CONFIDENCE for h in hypotheses):
        raise IntelligenceError("hypothesis IDs and confidence grades must be valid")
    if any(not h.explanation.strip() or not h.caveats.strip() for h in hypotheses):
        raise IntelligenceError("each explanation requires caveats")
    events = _append((), event_id=event_id, kind="PRODUCT_CREATED",
        actor_ref=actor, tick=tick, detail="Analytical product created", minimum_tick=tick)
    return IntelligenceProduct(_required(product_id, "product_id"),
        _required(title, "title"), _required(scope, "scope"), cutoff, refs,
        tuple(hypotheses), _required(gaps, "gaps"), _required(limitations, "limitations"),
        actor, tick, events, versions, origins, duplicates,
        _required(contradictions, "contradictions"))


def disseminate(product: IntelligenceProduct, *, dissemination_id: str,
                recipient_ref: str, purpose: str, restrictions: str,
                actor_ref: str, tick: int, authority_ref: str = "UNSPECIFIED",
                scope: str = "UNSPECIFIED", delivery_result: str = "RECORDED") -> Dissemination:
    actor = _actor(actor_ref)
    tick = _tick(tick, product.created_tick)
    return Dissemination(_required(dissemination_id, "dissemination_id"),
        product.product_id, _required(recipient_ref, "recipient_ref"),
        _required(purpose, "purpose"), _required(restrictions, "restrictions"),
        actor, tick, _required(authority_ref, "authority_ref"),
        _required(scope, "scope"), _required(delivery_result, "delivery_result"))



def secure_disseminate(policy, product: IntelligenceProduct, *,
                       dissemination_id: str, recipient_ref: str,
                       purpose: str, restrictions: str,
                       actor_ref: str, tick: int) -> Dissemination:
    """Create a dissemination only after BP42 authorises product, sources and recipient."""
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor, GameActorKind,
    )
    if not isinstance(policy, GameAccessPolicy):
        raise PermissionError("an authoritative BP42 policy is required")
    if not isinstance(product, IntelligenceProduct):
        raise IntelligenceError("a canonical intelligence product is required")
    if actor_ref == "player":
        actor = GameActor("player:primary", GameActorKind.PLAYER)
    elif isinstance(actor_ref, str) and actor_ref.startswith("npc-director:"):
        actor = GameActor(actor_ref, GameActorKind.NPC_DIRECTOR)
    else:
        raise PermissionError("actor must be the player or NPC Director")
    recipient = _required(recipient_ref, "recipient_ref")
    declared_purpose = _required(purpose, "purpose")
    try:
        policy.require(
            actor, action="intelligence.disseminate",
            resource=f"intelligence:{product.product_id}",
            purpose=declared_purpose,
        )
        policy.require_sources(
            actor, tuple(product.item_refs), action="read",
            purpose=f"{declared_purpose}:source",
        )
        policy.require(
            actor, action="intelligence.receive",
            resource=f"recipient:{recipient}",
            purpose=declared_purpose,
        )
    except GameAccessError as exc:
        raise PermissionError("BP42 denied intelligence dissemination") from exc
    return disseminate(
        product, dissemination_id=dissemination_id,
        recipient_ref=recipient, purpose=declared_purpose,
        restrictions=restrictions, actor_ref=actor_ref, tick=tick,
    )
