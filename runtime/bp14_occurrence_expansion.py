"""BP14 comprehensive, deterministic occurrence-context expansion.

This layer enriches the existing BP14 generator without replacing the canonical
crime catalogue, NPC Director, simulation clock, BP12 incident or BP15 case.
All profiles are fictional, non-operational context. Hidden relationship data
is held separately and never appears in player-facing projections.
"""
from __future__ import annotations

from dataclasses import asdict, dataclass
import json
import random
from pathlib import Path
from typing import Any

from runtime.bp14_crime_generation import generate_occurrence
from runtime.crime_occurrence import CrimeOccurrence, WorldLocation, WorldPerson

ROOT = Path(__file__).resolve().parents[1]
CATALOGUE_PATH = ROOT / "data" / "crime" / "bp14_expansion_catalogue_v1.json"


@dataclass(frozen=True, slots=True)
class ExpandedCrimeOccurrence:
    occurrence: CrimeOccurrence
    setting_context: dict[str, Any]
    impact_profile: dict[str, Any]
    reporting_path: dict[str, Any]
    witness_context: dict[str, Any]
    uncertainty_factors: tuple[dict[str, Any], ...]
    aftermath_profile: dict[str, Any]
    recurrence_profile: dict[str, Any]
    chronology_profile: dict[str, Any]
    contextual_timeline: tuple[dict[str, Any], ...]
    hidden_relationship_context: dict[str, str]


def load_expansion_catalogue(path: Path = CATALOGUE_PATH) -> dict[str, Any]:
    """Load and validate the versioned expansion catalogue."""
    payload = json.loads(path.read_text(encoding="utf-8"))
    required = (
        "setting_contexts", "relationship_contexts", "impact_profiles",
        "reporting_paths", "witness_contexts", "uncertainty_factors",
        "aftermath_profiles", "recurrence_profiles", "chronology_profiles",
        "discovery_stages",
    )
    for key in required:
        rows = payload.get(key)
        if not isinstance(rows, list) or not rows:
            raise ValueError(f"BP14 expansion catalogue requires non-empty {key}")
        codes = [row.get("code") for row in rows]
        if any(not isinstance(code, str) or not code for code in codes):
            raise ValueError(f"BP14 expansion catalogue has invalid code in {key}")
        if len(codes) != len(set(codes)):
            raise ValueError(f"BP14 expansion catalogue has duplicate codes in {key}")
    return payload


def generate_expanded_occurrence(
    *,
    occurrence_id: str,
    seed: int,
    occurred_tick: int,
    location: WorldLocation,
    people: tuple[WorldPerson, ...] | list[WorldPerson],
    scenario_type_id: str | None = None,
) -> ExpandedCrimeOccurrence:
    """Generate a complete contextual occurrence from the existing BP14 truth."""
    base = generate_occurrence(
        occurrence_id=occurrence_id,
        seed=seed,
        occurred_tick=occurred_tick,
        location=location,
        people=people,
        scenario_type_id=scenario_type_id,
    )
    catalogue = load_expansion_catalogue()
    rng = random.Random(seed ^ 0x14B014)
    choose = lambda key: dict(rng.choice(catalogue[key]))

    setting = choose("setting_contexts")
    impact = choose("impact_profiles")
    reporting = choose("reporting_paths")
    witness = choose("witness_contexts")
    aftermath = choose("aftermath_profiles")
    recurrence = choose("recurrence_profiles")
    chronology = choose("chronology_profiles")

    # One or two uncertainty factors are selected without replacement.
    uncertainty_pool = [
        row for row in catalogue["uncertainty_factors"]
        if row["code"] != "NO_SPECIAL_UNCERTAINTY_FLAG"
    ]
    uncertainty = tuple(dict(row) for row in rng.sample(uncertainty_pool, k=2))
    relationship = choose("relationship_contexts")

    stages = list(chronology["stages"])
    offsets = [0, 1, 2, 4, 6, 8]
    timeline = tuple(
        {
            "stage": stage,
            "tick": occurred_tick + offsets[index],
            "available_tick": occurred_tick + offsets[index],
            "description": stage.replace("_", " ").capitalize() + " is part of the occurrence chronology.",
        }
        for index, stage in enumerate(stages)
    )
    return ExpandedCrimeOccurrence(
        occurrence=base,
        setting_context=setting,
        impact_profile=impact,
        reporting_path=reporting,
        witness_context=witness,
        uncertainty_factors=uncertainty,
        aftermath_profile=aftermath,
        recurrence_profile=recurrence,
        chronology_profile=chronology,
        contextual_timeline=timeline,
        hidden_relationship_context=relationship,
    )


def expanded_player_occurrence_view(
    expanded: ExpandedCrimeOccurrence, *, current_tick: int
) -> dict[str, Any]:
    """Return contextual information available by tick; never expose hidden truth."""
    if not isinstance(expanded, ExpandedCrimeOccurrence):
        raise TypeError("a trusted expanded BP14 occurrence is required")
    base = expanded.occurrence
    if current_tick < base.occurred_tick:
        raise ValueError("player projection cannot precede the occurrence")
    return {
        **base.player_brief(as_of_tick=current_tick),
        "expansion_version": "SW-BP14-EXPANSION-V1",
        "setting_context": dict(expanded.setting_context),
        "impact_profile": dict(expanded.impact_profile),
        "reporting_path": (
            dict(expanded.reporting_path)
            if current_tick >= base.occurred_tick + 1 else None
        ),
        "witness_context": (
            dict(expanded.witness_context)
            if current_tick >= base.occurred_tick + 2 else None
        ),
        "uncertainty_factors": (
            tuple(dict(row) for row in expanded.uncertainty_factors)
            if current_tick >= base.occurred_tick + 4 else ()
        ),
        "aftermath_profile": (
            dict(expanded.aftermath_profile)
            if current_tick >= base.occurred_tick + 2 else None
        ),
        "recurrence_profile": (
            dict(expanded.recurrence_profile)
            if current_tick >= base.occurred_tick + 8 else None
        ),
        "chronology_profile_code": expanded.chronology_profile["code"],
        "contextual_timeline": tuple(
            dict(item) for item in expanded.contextual_timeline
            if item["available_tick"] <= current_tick
        ),
    }


def expanded_hidden_context_for_authorised_reveal(
    expanded: ExpandedCrimeOccurrence, command: str
) -> dict[str, Any]:
    """Keep the established exact bingo boundary for all hidden context."""
    if command != "bingo":
        raise PermissionError("hidden occurrence context is concealed")
    return {
        "crime_truth": asdict(expanded.occurrence.hidden_truth),
        "relationship_context": dict(expanded.hidden_relationship_context),
    }
