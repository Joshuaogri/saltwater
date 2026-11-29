"""BP05/BP07 bridge: derive Chief candidates from verified service readings.

The bridge accepts an authoritative personnel/rank snapshot plus recorded
interview assessments. It never estimates service years from ticks and never
substitutes acting rank for substantive rank.
"""
from __future__ import annotations

from typing import Mapping, Sequence
from uuid import UUID

from runtime.bp07_service_year import ServiceYearReading
from runtime.police_chief_selection import (
    ChiefCandidate,
    ChiefSelection,
    ChiefSelectionError,
    select_chief,
)

SERVING_STATES = frozenset({"active", "probationary", "leave", "notice"})
NON_SERVING_STATES = frozenset({
    "suspended", "secondment_out", "secondment_in", "separated",
    "retired", "deceased", "rescinded",
})


def select_chief_from_verified_records(
    records: Sequence[Mapping[str, object]],
    service_readings: Mapping[UUID, ServiceYearReading],
    interview_assessments: Mapping[str, Mapping[str, float]],
) -> ChiefSelection:
    """Build and select the first eligible service-year cohort.

    Each record must contain personnel_id (UUID), service_number, and the
    current substantive rank_order. Service-year cohort is derived from BP07's
    verified projection: completed years + 1, before the 35-year anniversary.
    """
    candidates: list[ChiefCandidate] = []
    seen: set[UUID] = set()

    for record in records:
        personnel_id = record.get("personnel_id")
        if not isinstance(personnel_id, UUID):
            raise ChiefSelectionError("candidate personnel_id must be a UUID")
        if personnel_id in seen:
            raise ChiefSelectionError("duplicate personnel identity in candidate snapshot")
        seen.add(personnel_id)

        service_number = record.get("service_number")
        rank_order = record.get("rank_order")
        if not isinstance(service_number, str) or not service_number.strip():
            raise ChiefSelectionError(f"{personnel_id}: canonical service number is missing")
        if isinstance(rank_order, bool) or not isinstance(rank_order, int) or not 1 <= rank_order <= 9:
            raise ChiefSelectionError(f"{personnel_id}: substantive rank order is invalid")

        reading = service_readings.get(personnel_id)
        if reading is None:
            raise ChiefSelectionError(f"{personnel_id}: BP07 service-year reading is missing")
        if reading.personnel_id != personnel_id:
            raise ChiefSelectionError(f"{personnel_id}: BP07 reading identity mismatch")

        # Known non-serving states are excluded from selection. Unknown or
        # unresolved states fail closed because they could change cohort choice.
        if reading.service_state in NON_SERVING_STATES:
            continue
        if reading.service_state not in SERVING_STATES:
            raise ChiefSelectionError(
                f"{personnel_id}: service state is not eligible or is unresolved"
            )
        if reading.status != "resolved" or reading.projection is None:
            raise ChiefSelectionError(
                f"{personnel_id}: BP07 service-year history is unresolved: {reading.reason}"
            )
        if reading.projection.retirement_due:
            continue

        completed = reading.projection.completed_service_years
        if completed is None:
            raise ChiefSelectionError(f"{personnel_id}: completed service years are missing")
        cohort = completed + 1
        if not 1 <= cohort <= 35:
            raise ChiefSelectionError(f"{personnel_id}: service-year cohort is outside 1–35")

        candidates.append(ChiefCandidate(
            personnel_id=str(personnel_id),
            service_number=service_number,
            service_year=cohort,
            rank_order=rank_order,
            interview_metrics=interview_assessments.get(str(personnel_id)),
            serving=True,
        ))

    return select_chief(candidates)
