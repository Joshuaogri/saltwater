"""Bounded BP14 occurrence persistence handoff for the shared NPC Director."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Iterable, Mapping


class BP14CrimeGenerationSupervisorError(RuntimeError):
    """A BP14 candidate could not be safely persisted."""


@dataclass(frozen=True, slots=True)
class BP14CrimeGenerationCycleResult:
    world_tick: int
    candidates_seen: int
    occurrences_persisted: tuple[object, ...]


class BP14CrimeGenerationSupervisor:
    """Persist a bounded number of trusted expanded occurrences per simulation tick."""

    def __init__(self, *, candidate_provider: Callable[[int], Iterable[Mapping[str, Any]]],
                 persistence: Any, max_occurrences_per_cycle: int = 1) -> None:
        if not callable(candidate_provider):
            raise TypeError("candidate_provider must be callable")
        if not callable(getattr(persistence, "persist", None)):
            raise TypeError("persistence must expose persist")
        if type(max_occurrences_per_cycle) is not int or not 1 <= max_occurrences_per_cycle <= 10:
            raise ValueError("max_occurrences_per_cycle must be from 1 to 10")
        self._candidate_provider = candidate_provider
        self._persistence = persistence
        self._max_occurrences_per_cycle = max_occurrences_per_cycle

    def run_cycle(self, *, world_tick: int) -> BP14CrimeGenerationCycleResult:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        candidates = self._candidate_provider(world_tick) or ()
        persisted, seen = [], 0
        for candidate in candidates:
            if len(persisted) >= self._max_occurrences_per_cycle:
                break
            seen += 1
            if not isinstance(candidate, Mapping) or any(
                key not in candidate for key in ("occurrence", "person_id_map", "location_identity")
            ):
                raise BP14CrimeGenerationSupervisorError(
                    "candidate must include occurrence, person_id_map and location_identity"
                )
            try:
                result = self._persistence.persist(
                    candidate["occurrence"], person_id_map=candidate["person_id_map"],
                    location_identity=candidate["location_identity"], as_of_tick=world_tick,
                )
            except Exception as exc:
                raise BP14CrimeGenerationSupervisorError(
                    "BP14 occurrence could not be persisted"
                ) from exc
            persisted.append(result)
        return BP14CrimeGenerationCycleResult(
            world_tick=world_tick, candidates_seen=seen,
            occurrences_persisted=tuple(persisted),
        )
