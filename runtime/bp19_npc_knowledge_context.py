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
            hidden_prefixes = ("bp14:", "hidden_truth", "hidden-truth")
            if (information_ref.casefold().startswith(hidden_prefixes)
                    or source_ref.casefold().removeprefix("source:").startswith(hidden_prefixes)):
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


class PostgresBP03NPCPersonResolver:
    """Resolve canonical `npc:<person_id>` refs, excluding the player identity."""

    def __init__(self, connect):
        if not callable(connect):
            raise TypeError("a trusted PostgreSQL connection factory is required")
        self._connect = connect

    def __call__(self, npc_ref: str) -> int | None:
        if not isinstance(npc_ref, str) or not npc_ref.startswith("npc:"):
            return None
        suffix = npc_ref[4:]
        if not suffix.isdecimal():
            return None
        try:
            person_id = int(suffix)
            if person_id < 1 or str(person_id) != suffix:
                return None
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT p.person_id
                        FROM sw_people.person p
                        JOIN sw_people.population_state ps
                          ON ps.person_id=p.person_id AND ps.life_status=1
                        WHERE p.person_id=%s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_player.identity_binding b
                            WHERE b.person_id=p.person_id
                          )
                        """,
                        (person_id,),
                    )
                    row = cur.fetchone()
            return int(row[0]) if row is not None else None
        except Exception:
            return None


def respond_from_known_facts(prompt, npc_ref: str, requested_kind: str,
                             question: str, tick: int) -> dict:
    """Conservative default NPC Director response using only projected known facts.

    It answers only when a meaningful question term occurs in a known
    observation. Otherwise it records a source-free NON_ANSWER.
    """
    import re

    if not isinstance(question, str) or not question.strip():
        return {
            "kind": "NON_ANSWER",
            "content": "I do not know the answer to that question.",
            "source_ref": None,
            "known_source_refs": (),
        }
    facts = getattr(prompt, "known_facts", ())
    stop = {
        "what", "when", "where", "who", "whom", "which", "why", "how",
        "did", "does", "was", "were", "is", "are", "the", "a", "an",
        "to", "of", "in", "on", "at", "for", "and", "or", "about",
        "you", "your", "i", "me", "my", "see", "know", "tell", "please",
    }
    terms = {
        token.casefold() for token in re.findall(r"[A-Za-z0-9]{3,}", question)
        if token.casefold() not in stop
    }
    ranked = []
    for fact in facts if isinstance(facts, (tuple, list)) else ():
        if not isinstance(fact, dict):
            continue
        description = fact.get("description")
        source_ref = fact.get("source_ref")
        if not isinstance(description, str) or not description.strip():
            continue
        if not isinstance(source_ref, str) or not source_ref.strip():
            continue
        searchable = " ".join(
            str(fact.get(name, "")) for name in ("description", "context", "method")
        ).casefold()
        score = sum(1 for term in terms if term in searchable)
        if score:
            ranked.append((score, fact))
    if not ranked:
        return {
            "kind": "NON_ANSWER",
            "content": "I do not know the answer to that question from what I have personally recorded or learned.",
            "source_ref": None,
            "known_source_refs": (),
        }
    ranked.sort(key=lambda pair: (-pair[0], pair[1].get("observation_tick", 0),
                                  pair[1].get("information_ref", "")))
    fact = ranked[0][1]
    content = (
        f"I can report this recorded observation: {fact['description']} "
        f"Certainty recorded: {fact.get('certainty', 'not stated')}. "
        f"Limitation: {fact.get('limitation', 'not recorded')}."
    )
    answer_kind = requested_kind if requested_kind in {"ANSWER", "VOLUNTEERED", "CLARIFICATION"} else "ANSWER"
    return {
        "kind": answer_kind,
        "content": content,
        "source_ref": fact["source_ref"],
        "known_source_refs": (fact["source_ref"],),
    }
