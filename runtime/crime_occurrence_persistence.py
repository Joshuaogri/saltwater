"""Trusted BP09 adapter for translating generated cases to canonical DB identities.

This module performs no database I/O. It creates the complete write payload for
one atomic sw_crime.create_occurrence(jsonb) call; callers must keep the payload
inside the trusted persistence boundary and never return it to player reads.
"""
from __future__ import annotations

from typing import Any, Mapping

from runtime.crime_occurrence import CrimeOccurrence


class CrimeOccurrencePersistenceError(ValueError):
    """Raised when a generated occurrence cannot be mapped safely to the world."""


def build_crime_persistence_payload(
    occurrence: CrimeOccurrence,
    *,
    person_id_map: Mapping[str, int],
    location_identity: Mapping[str, object],
) -> dict[str, Any]:
    """Map generator string IDs to canonical integer people and spatial identity.

    The witness is derived only from explicit witness-observation knowledge.
    The perpetrator and full solution are included solely in the trusted write
    payload; this object must never be serialised into a player-facing response.
    """
    if not isinstance(occurrence, CrimeOccurrence):
        raise CrimeOccurrencePersistenceError("a generated CrimeOccurrence is required")
    required_person_ids = {
        occurrence.hidden_truth.perpetrator_person_id,
        occurrence.hidden_truth.victim_person_id,
        *occurrence.affected_person_ids,
    }
    witness_ids: set[str] = set()
    for fact in occurrence.facts:
        if fact.channel == "witness_observation":
            witness_ids.update(fact.known_to_person_ids)
    if len(witness_ids) > 1:
        raise CrimeOccurrencePersistenceError(
            "the occurrence has more than one designated witness identity"
        )
    required_person_ids.update(witness_ids)

    mapped: dict[str, int] = {}
    for source_id in required_person_ids:
        canonical_id = person_id_map.get(source_id)
        if type(canonical_id) is not int or canonical_id < 1:
            raise CrimeOccurrencePersistenceError(
                f"canonical person mapping is missing or invalid: {source_id}"
            )
        mapped[source_id] = canonical_id
    if len(set(mapped.values())) != len(mapped):
        raise CrimeOccurrencePersistenceError(
            "distinct generated people cannot map to the same canonical person"
        )

    if location_identity.get("location_ref") != occurrence.location_ref:
        raise CrimeOccurrencePersistenceError("location reference does not match generated occurrence")
    spatial_id = location_identity.get("spatial_id")
    if type(spatial_id) is not int or spatial_id < 1:
        raise CrimeOccurrencePersistenceError("canonical spatial identity is invalid")

    facts = []
    for fact in occurrence.facts:
        knowledge_ids = []
        for source_id in fact.known_to_person_ids:
            if source_id not in mapped:
                raise CrimeOccurrencePersistenceError(
                    "fact knowledge references a person outside the occurrence"
                )
            knowledge_ids.append(mapped[source_id])
        facts.append({
            "fact_id": fact.fact_id,
            "channel": fact.channel,
            "description": fact.description,
            "source_ref": fact.source_ref,
            "occurred_tick": fact.occurred_tick,
            "discovered_tick": fact.discovered_tick,
            "is_exculpatory": fact.is_exculpatory,
            "known_to_person_ids": knowledge_ids,
        })

    truth = occurrence.hidden_truth
    return {
        "occurrence_id": occurrence.occurrence_id,
        "scenario_type_id": occurrence.scenario_type_id,
        "offence_concept_code": occurrence.offence_concept_code,
        "offence_family_code": occurrence.offence_family_code,
        "scenario_title": occurrence.scenario_title,
        "location_ref": occurrence.location_ref,
        "spatial_id": spatial_id,
        "occurred_tick": occurrence.occurred_tick,
        "solution_fixed_tick": truth.solution_fixed_tick,
        "source_ref": f"bp09:occurrence:{occurrence.occurrence_id}",
        "victim_person_id": mapped[truth.victim_person_id],
        "witness_person_id": mapped[next(iter(witness_ids))] if witness_ids else None,
        "hidden_truth": {
            "perpetrator_person_id": mapped[truth.perpetrator_person_id],
            "victim_person_id": mapped[truth.victim_person_id],
            "motive": truth.motive,
            "method_pattern_code": truth.method_pattern_code,
            "chronology": [
                {"event": event, "tick": tick}
                for event, tick in truth.chronology
            ],
            "solution_fixed_tick": truth.solution_fixed_tick,
        },
        "facts": facts,
    }
