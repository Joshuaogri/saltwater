"""Trusted BP09 adapter for translating generated cases to canonical DB identities.

This module performs no database I/O. It creates the complete write payload for
one atomic sw_crime.create_occurrence(jsonb) call; callers must keep the payload
inside the trusted persistence boundary and never return it to player reads.
"""
from __future__ import annotations

from dataclasses import asdict, is_dataclass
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


def _json_profile(value: Any) -> Any:
    """Convert dataclass profile values to JSON-safe dictionaries."""
    return asdict(value) if is_dataclass(value) else value


def build_expanded_crime_persistence_payload(
    expanded: Any, *, person_id_map: Mapping[str, int],
    location_identity: Mapping[str, object],
) -> dict[str, Any]:
    """Build BP14 payload with player context and hidden relationships separated."""
    from runtime.bp14_occurrence_expansion import ExpandedCrimeOccurrence
    if not isinstance(expanded, ExpandedCrimeOccurrence):
        raise CrimeOccurrencePersistenceError("a trusted ExpandedCrimeOccurrence is required")
    payload = build_crime_persistence_payload(
        expanded.occurrence, person_id_map=person_id_map,
        location_identity=location_identity,
    )
    detailed = expanded.detailed_archetype or {}
    payload["source_ref"] = f"bp14:occurrence:{expanded.occurrence.occurrence_id}"
    payload["context_payload"] = {
        "expansion_version": "SW-BP14-EXPANSION-V1",
        "detailed_archetype_id": detailed.get("scenario_type_id"),
        "gameplay_family_code": detailed.get("gameplay_family_code"),
        "gameplay_family_label": detailed.get("gameplay_family_label"),
        "scenario_detail_title": detailed.get("scenario_title"),
        "variation_profile_code": expanded.variation_profile_code,
        "setting_context": _json_profile(expanded.setting_context),
        "impact_profile": _json_profile(expanded.impact_profile),
        "reporting_path": _json_profile(expanded.reporting_path),
        "witness_context": _json_profile(expanded.witness_context),
        "uncertainty_factors": [_json_profile(row) for row in expanded.uncertainty_factors],
        "aftermath_profile": _json_profile(expanded.aftermath_profile),
        "recurrence_profile": _json_profile(expanded.recurrence_profile),
        "environmental_context": _json_profile(expanded.environmental_context),
        "economic_context": _json_profile(expanded.economic_context),
        "affected_party_context": _json_profile(expanded.affected_party_context),
        "institutional_context": _json_profile(expanded.institutional_context),
        "chronology_profile": _json_profile(expanded.chronology_profile),
        "contextual_timeline": [_json_profile(row) for row in expanded.contextual_timeline],
        "variation_effects": _json_profile(expanded.variation_effects),
    }
    relationship = dict(expanded.hidden_relationship_context)
    for key in ("perpetrator_person_id", "victim_person_id"):
        source_id = relationship.get(key)
        if source_id not in person_id_map:
            raise CrimeOccurrencePersistenceError(
                f"hidden relationship context has no canonical mapping for {key}"
            )
        relationship[key] = person_id_map[source_id]
    payload["hidden_truth"]["hidden_context"] = {"relationship_context": relationship}
    return payload
