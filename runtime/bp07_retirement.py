"""BP07 mandatory retirement execution over verified BP37/BP06 service history."""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable
from uuid import UUID

from runtime.police_chief_selection import ChiefSelectionError


class RetirementNotDueError(ChiefSelectionError):
    """The exact 35-year anniversary has not arrived."""


class RetirementBoundaryMissedError(ChiefSelectionError):
    """The exact retirement tick has passed and must not be silently backdated."""


@dataclass(frozen=True, slots=True)
class RetirementResult:
    personnel_id: UUID
    event_id: int
    retirement_tick: int
    temporal_configuration_id: str
    temporal_configuration_version: int
    source_ref: str


class PostgresMandatoryRetirementService:
    """Coordinate BP06 service termination and BP07 career end at one exact tick."""

    _SERVING_STATES = frozenset({"active", "probationary", "leave", "notice"})

    def __init__(self, connect: Callable[[], Any], service_year_reader, runtime):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not callable(getattr(service_year_reader, "read", None)):
            raise TypeError("service_year_reader must provide BP07 verified projections")
        if not callable(getattr(runtime, "status", None)):
            raise TypeError("runtime must provide the committed world tick")
        self._connect = connect
        self._service_year_reader = service_year_reader
        self._runtime = runtime

    def retire(self, personnel_id: UUID) -> RetirementResult:
        if not isinstance(personnel_id, UUID):
            raise TypeError("personnel_id must be a UUID")
        tick = self._runtime.status().world_tick
        if not isinstance(tick, int) or tick < 0:
            raise ChiefSelectionError("committed world tick is invalid")

        source_ref = f"BP07:mandatory-retirement:{personnel_id}:{tick}"
        idempotency_key = f"SW-BP07:RETIREMENT:{source_ref}"

        # A completed retirement remains readable even though BP07 correctly
        # treats the terminal BP06 service state as unsupported for projection.
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT event_id,world_tick,attributes
                        FROM sw_core.simulation_event
                        WHERE idempotency_key=%s
                        """,
                        (idempotency_key,),
                    )
                    existing = cur.fetchone()
        finally:
            conn.close()

        if existing is not None:
            event_id, event_tick, attributes = existing
            if (
                event_tick != tick
                or not isinstance(attributes, dict)
                or attributes.get("personnel_id") != str(personnel_id)
                or attributes.get("retirement_tick") != tick
            ):
                raise ChiefSelectionError("retirement idempotency record does not match this personnel/tick")
            return RetirementResult(
                personnel_id, event_id, tick,
                str(attributes["temporal_configuration_id"]),
                int(attributes["temporal_configuration_version"]), source_ref,
            )

        reading = self._service_year_reader.read(personnel_id, tick)
        if reading.personnel_id != personnel_id:
            raise ChiefSelectionError("BP07 service reading identity mismatch")
        if reading.status != "resolved" or reading.projection is None:
            raise ChiefSelectionError(
                f"mandatory retirement is unresolved: {reading.reason or 'service history is incomplete'}"
            )
        if reading.service_state not in self._SERVING_STATES:
            raise ChiefSelectionError("mandatory retirement requires a serving sworn officer")
        anniversary_tick = reading.projection.thirty_fifth_anniversary_tick
        if not isinstance(anniversary_tick, int):
            raise ChiefSelectionError("exact 35-year anniversary tick is unresolved")
        if tick < anniversary_tick:
            raise RetirementNotDueError("mandatory retirement is not due yet")
        if tick > anniversary_tick:
            raise RetirementBoundaryMissedError(
                "the exact 35-year retirement tick was missed; no late or backdated transition was made"
            )
        if not reading.projection.retirement_due:
            raise ChiefSelectionError("BP07 projection disagrees with the exact retirement boundary")
        if not reading.configuration_id or reading.configuration_version < 1:
            raise ChiefSelectionError("active BP37 temporal configuration identity is missing")

        reason = "Mandatory retirement at the exact 35-year anniversary of uninterrupted credited sworn service."
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT sw_police.retire_career_at_tick(%s,%s,%s,%s,%s,%s)
                        """,
                        (
                            personnel_id, tick, reading.configuration_id,
                            reading.configuration_version, source_ref, reason,
                        ),
                    )
                    row = cur.fetchone()
                    if row is None or row[0] is None:
                        raise ChiefSelectionError("BP06/BP07 retirement writer returned no event identity")
                    event_id = row[0]
        finally:
            conn.close()

        return RetirementResult(
            personnel_id, event_id, tick, reading.configuration_id,
            reading.configuration_version, source_ref,
        )
