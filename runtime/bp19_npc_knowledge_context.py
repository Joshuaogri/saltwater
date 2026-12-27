"""BP19 NPC interview context from the NPC's own BP03 knowledge.

Only durable BP20 observations are currently supported. The adapter reads the
canonical BP38 record through its BP42 authorizer and requires an exact match
between BP03 information_ref and a stored observation_id. It never searches
unrelated records or supplies hidden-truth data.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Callable

from runtime.bp20_surveillance import PostgresSurveillanceStore
from runtime.bp36_social_context import PostgresBP03PersonKnowledgeReader


@dataclass(frozen=True, slots=True)
class BP19KnownFact:
    information_ref: str
    source_ref: str
    knowledge_kind: str
    acquired_tick: int
    confidence: float
    observation_id: str
    observation_tick: int
    description: str
    certainty: str
    limitation: str
    context: str
    method: str


class PostgresBP19NPCKnowledgeContext:
    """Project exact BP20 observations already known to one NPC at a tick."""

    def __init__(
        self,
        connect,
        authorize: Callable,
        resolve_person_id: Callable[[str], int | None],
        record_store,
        *,
        director_actor_ref: str,
    ):
        if not callable(connect) or not callable(authorize):
            raise TypeError("trusted BP03 connection and BP42 authorization are required")
        if not callable(resolve_person_id):
            raise TypeError("a trusted NPC-to-person resolver is required")
        if not isinstance(director_actor_ref, str) or not director_actor_ref.startswith("npc-director:"):
            raise TypeError("a canonical NPC Director actor is required")
        self._resolve_person_id = resolve_person_id
        self._director_actor_ref = director_actor_ref
        self._knowledge = PostgresBP03PersonKnowledgeReader(connect, authorize)
        self._records = record_store

    def for_npc(self, npc_ref: str, as_of_tick: int) -> tuple[dict, ...]:
        if not isinstance(npc_ref, str) or not npc_ref.startswith("npc:"):
            return ()
        if type(as_of_tick) is not int or as_of_tick < 0:
            return ()
        try:
            person_id = self._resolve_person_id(npc_ref)
            if type(person_id) is not int or person_id < 1:
                return ()
            known = self._knowledge.read_for_person(
                person_id,
                actor_kind="npc_director",
                actor_ref=self._director_actor_ref,
                as_of_tick=as_of_tick,
            )
        except Exception:
            return ()

        facts: list[dict] = []
        seen: set[tuple[str, str]] = set()
        for item in known:
            # The information reference must identify one exact observation.
            # A source/operation reference alone is not permission to disclose
            # every observation contained in that operation.
            information_ref = item.information_ref
            source_ref = item.source_ref
            if not isinstance(information_ref, str) or not information_ref:
                continue
            if not isinstance(source_ref, str) or not source_ref:
                continue
            if information_ref.casefold().startswith(("bp14:", "hidden_truth", "hidden-truth")):
                continue
            try:
                matches = self._records.find_by_reference(
                    source_ref, actor_ref=self._director_actor_ref
                )
            except Exception:
                continue
            for canonical in matches:
                if canonical.owner_domain != "investigations" or canonical.record_type != "surveillance.operation":
                    continue
                try:
                    operation = PostgresSurveillanceStore._decode(canonical.payload())
                except Exception:
                    continue
                for observation in operation.observations:
                    if observation.observation_id != information_ref:
                        continue
                    if observation.tick > as_of_tick:
                        continue
                    key = (information_ref, source_ref)
                    if key in seen:
                        continue
                    seen.add(key)
                    facts.append({
                        "information_ref": information_ref,
                        "source_ref": source_ref,
                        "knowledge_kind": item.knowledge_kind,
                        "acquired_tick": item.acquired_tick,
                        "confidence": item.confidence,
                        "observation_id": observation.observation_id,
                        "observation_tick": observation.tick,
                        "description": observation.description,
                        "certainty": observation.certainty,
                        "limitation": observation.limitation,
                        "context": observation.context,
                        "method": observation.method,
                    })
        return tuple(facts)
