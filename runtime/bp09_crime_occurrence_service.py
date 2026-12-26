"""Trusted BP09 persistence service for deterministic crime occurrences.

This is an internal simulation-engine boundary, not a player-facing command.
The complete solution exists only in the bound SQL payload and is never
returned from this service.
"""
from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any, Callable, Mapping

from runtime.crime_occurrence import CrimeOccurrence
from runtime.crime_occurrence_persistence import (
    build_crime_persistence_payload, build_expanded_crime_persistence_payload,
)


class CrimeOccurrencePersistenceServiceError(RuntimeError):
    """A crime occurrence could not be committed through the trusted writer."""


@dataclass(frozen=True, slots=True)
class PersistedCrimeOccurrence:
    occurrence_id: str
    incident_id: int
    player_brief: Mapping[str, object]


class PostgresCrimeOccurrencePersistenceService:
    """Call the atomic BP09 writer using a trusted simulation database role.

    Only the simulation engine should hold this service. Its connection must
    authenticate as the dedicated command role; player credentials are never
    accepted here. The SQL function remains the single transaction boundary.
    """

    def __init__(self, connect: Callable[[], Any], *, current_tick: Callable[[], int]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        if not callable(current_tick):
            raise TypeError("current_tick must be a trusted simulation-clock provider")
        self._connect = connect
        self._current_tick = current_tick

    def persist(
        self,
        occurrence: CrimeOccurrence,
        *,
        person_id_map: Mapping[str, int],
        location_identity: Mapping[str, object],
        as_of_tick: int | None = None,
    ) -> PersistedCrimeOccurrence:
        """Persist one occurrence and return only its safe player projection."""
        from runtime.bp14_occurrence_expansion import (
            ExpandedCrimeOccurrence, expanded_player_occurrence_view,
        )
        expanded = occurrence if isinstance(occurrence, ExpandedCrimeOccurrence) else None
        base_occurrence = expanded.occurrence if expanded is not None else occurrence
        payload = (
            build_expanded_crime_persistence_payload(
                expanded, person_id_map=person_id_map,
                location_identity=location_identity,
            )
            if expanded is not None else build_crime_persistence_payload(
                base_occurrence, person_id_map=person_id_map,
                location_identity=location_identity,
            )
        )
        # Never trust a caller-supplied projection tick: the in-memory occurrence
        # contains future facts, so the simulation clock is the read boundary.
        current_tick = self._current_tick()
        if type(current_tick) is not int or current_tick < base_occurrence.occurred_tick:
            raise ValueError("trusted simulation clock is invalid for this occurrence")
        if as_of_tick is None:
            as_of_tick = current_tick
        if (type(as_of_tick) is not int or as_of_tick < base_occurrence.occurred_tick
                or as_of_tick > current_tick):
            raise ValueError("player projection tick must be between occurrence and current simulation time")

        # The payload contains the hidden solution. Keep it local to this call;
        # never attach it to the result, log it, or expose it to the player.
        encoded_payload = json.dumps(
            payload, ensure_ascii=False, separators=(",", ":"), sort_keys=True
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cursor:
                    cursor.execute(
                        "SELECT sw_crime.create_occurrence(%s::jsonb)",
                        (encoded_payload,),
                    )
                    row = cursor.fetchone()
                    if (not isinstance(row, (tuple, list)) or len(row) != 1
                            or type(row[0]) is not int or row[0] < 1):
                        raise ValueError("BP09 writer returned an invalid incident identity")
                    incident_id = row[0]
                conn.commit()
            player_brief = (
                expanded_player_occurrence_view(expanded, current_tick=as_of_tick)
                if expanded is not None else base_occurrence.player_brief(as_of_tick)
            )
            # Public identity references must use canonical BP03 person IDs,
            # never the generator's temporary source identifiers.
            player_brief["affected_person_ids"] = tuple(
                person_id_map[source_person_id]
                for source_person_id in player_brief["affected_person_ids"]
            )
            return PersistedCrimeOccurrence(
                occurrence_id=base_occurrence.occurrence_id,
                incident_id=incident_id,
                player_brief=player_brief,
            )
        except Exception as exc:
            raise CrimeOccurrencePersistenceServiceError(
                "Crime occurrence persistence is unavailable."
            ) from exc
