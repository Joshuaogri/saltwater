"""Small BP14 entry point over the existing occurrence generator.

The scenario catalogue and hidden-truth generator are shared canonical code.
This module adds the BP14-to-BP13 contract without duplicating either system.
Only trusted simulation/NPC Director code should retain the returned occurrence.
"""
from __future__ import annotations

from typing import Iterable

from runtime.bp13_crime_classification import CRIME_CATEGORIES
from runtime.crime_occurrence import (
    CrimeOccurrence,
    WorldLocation,
    WorldPerson,
    generate_crime_occurrence,
)


class BP14GenerationError(ValueError):
    """A generated scenario does not satisfy the BP13 taxonomy contract."""


def generate_occurrence(
    *,
    occurrence_id: str,
    seed: int,
    occurred_tick: int,
    location: WorldLocation,
    people: Iterable[WorldPerson],
    scenario_type_id: str | None = None,
    detailed_archetype: dict[str, object] | None = None,
) -> CrimeOccurrence:
    """Generate one deterministic hidden occurrence for the NPC Director."""
    occurrence = generate_crime_occurrence(
        occurrence_id=occurrence_id,
        seed=seed,
        occurred_tick=occurred_tick,
        location=location,
        people=people,
        scenario_type_id=scenario_type_id,
        detailed_archetype=detailed_archetype,
    )
    category = CRIME_CATEGORIES.get(occurrence.offence_family_code)
    if category is None or category["offence_concept_code"] != occurrence.offence_concept_code:
        raise BP14GenerationError(
            "scenario offence family does not match the active BP13 classification catalogue"
        )
    return occurrence


def player_occurrence_view(
    occurrence: CrimeOccurrence, *, current_tick: int
) -> dict[str, object]:
    """Return discovered facts only; the hidden solution is never included."""
    if not isinstance(occurrence, CrimeOccurrence):
        raise TypeError("a trusted generated occurrence is required")
    return occurrence.player_brief(as_of_tick=current_tick)


def generate_expanded_occurrence(**kwargs):
    """Generate the full BP14 occurrence with contextual expansion layers."""
    from runtime.bp14_occurrence_expansion import generate_expanded_occurrence as generate
    return generate(**kwargs)


def expanded_player_occurrence_view(occurrence, *, current_tick: int):
    """Project the expanded BP14 occurrence without disclosing hidden truth."""
    from runtime.bp14_occurrence_expansion import expanded_player_occurrence_view as project
    return project(occurrence, current_tick=current_tick)


def expanded_hidden_context_for_authorised_reveal(occurrence, command: str, *, actor, policy):
    """Apply the central BP42 player-only exact bingo decision to all hidden context."""
    from runtime.bp14_occurrence_expansion import expanded_hidden_context_for_authorised_reveal as reveal
    return reveal(occurrence, command, actor=actor, policy=policy)
