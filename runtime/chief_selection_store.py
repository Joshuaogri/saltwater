"""Database-backed BP05 Chief selection and frozen interview snapshot.

The selection cycle owns the immutable candidate shortlist. BP07 service-year
readings are revalidated at the cycle tick; current rank changes cannot silently
replace an interviewed candidate.
"""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.chief_selection_integration import select_chief_from_verified_records
from runtime.police_chief_selection import ChiefSelection, ChiefSelectionError


class PostgresChiefSelectionStore:
    """Read one persisted BP05 selection cycle and its candidate assessments."""

    def __init__(self, connect: Callable[[], Any], service_year_reader, runtime):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not callable(getattr(service_year_reader, "read", None)):
            raise TypeError("service_year_reader must provide verified BP07 readings")
        if not callable(getattr(runtime, "status", None)):
            raise TypeError("runtime must provide the committed world tick")
        self._connect = connect
        self._service_year_reader = service_year_reader
        self._runtime = runtime

    def select(self, selection_cycle_id: UUID) -> ChiefSelection:
        if not isinstance(selection_cycle_id, UUID):
            raise TypeError("selection_cycle_id must be a UUID")
        tick = self._runtime.status().world_tick
        if not isinstance(tick, int) or tick < 0:
            raise ChiefSelectionError("committed world tick is invalid")

        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT shortlist,selection_route,cohort_year,opened_tick
                        FROM sw_police.chief_selection_cycle
                        WHERE cycle_id=%s
                        """,
                        (selection_cycle_id,),
                    )
                    cycle_row = cur.fetchone()
                    if cycle_row is None:
                        raise ChiefSelectionError("Chief selection cycle does not exist")
                    shortlist, selection_route, cohort_year, opened_tick = cycle_row
                    if opened_tick != tick:
                        raise ChiefSelectionError(
                            "Chief selection cycle is no longer at its opening tick; create a fresh cycle"
                        )
                    if not isinstance(shortlist, list) or not shortlist:
                        raise ChiefSelectionError("Chief selection cycle has no valid frozen shortlist")
                    candidate_rows = []
                    seen = set()
                    for item in shortlist:
                        if not isinstance(item, dict):
                            raise ChiefSelectionError("frozen shortlist entry is not an object")
                        try:
                            personnel_id = UUID(item["personnel_id"])
                            service_number = item["service_number"]
                            rank_order = item["rank_order"]
                            frozen_service_year = item["service_year"]
                        except (KeyError, TypeError, ValueError) as exc:
                            raise ChiefSelectionError("frozen shortlist entry is incomplete") from exc
                        if personnel_id in seen:
                            raise ChiefSelectionError("frozen shortlist contains a duplicate candidate")
                        seen.add(personnel_id)
                        if (
                            not isinstance(service_number, str) or not service_number.strip()
                            or isinstance(rank_order, bool) or not isinstance(rank_order, int)
                            or not 1 <= rank_order <= 9
                            or isinstance(frozen_service_year, bool)
                            or not isinstance(frozen_service_year, int)
                            or not 1 <= frozen_service_year <= 35
                        ):
                            raise ChiefSelectionError("frozen shortlist entry contains invalid rank or service data")
                        candidate_rows.append(
                            (personnel_id, service_number, rank_order, frozen_service_year)
                        )
                    for personnel_id, _, _, _ in candidate_rows:
                        cur.execute(
                            """
                            SELECT p.person_id,h.life_status,h.scope_status,h.effective_tick
                            FROM sw_police.personnel p
                            CROSS JOIN LATERAL sw_people.population_state_at_tick(
                              p.person_id,%s
                            ) h
                            WHERE p.personnel_id=%s
                            """,
                            (tick, personnel_id),
                        )
                        eligibility = cur.fetchone()
                        if eligibility is None:
                            raise ChiefSelectionError(
                                "frozen candidate has no historical BP03 life/scope state at the selection tick"
                            )
                        if eligibility[1] != 1 or eligibility[2] != 1:
                            raise ChiefSelectionError(
                                "frozen candidate is not living and included in the Saltwater population at the selection tick"
                            )
                        if eligibility[3] > tick:
                            raise ChiefSelectionError("BP03 population history returned a future effective tick")

                    cur.execute(
                        """
                        SELECT personnel_id,metrics
                        FROM sw_police.chief_interview_assessment
                        WHERE selection_cycle_id=%s AND assessed_tick<=%s
                        ORDER BY personnel_id
                        """,
                        (selection_cycle_id, tick),
                    )
                    assessment_rows = cur.fetchall()
        finally:
            conn.close()

        if selection_route == "service_year_interview":
            if isinstance(cohort_year, bool) or not isinstance(cohort_year, int) or not 30 <= cohort_year <= 35:
                raise ChiefSelectionError("selection cycle has an invalid service-year cohort")
        elif selection_route == "highest_rank_below_30_years":
            if cohort_year is not None or len(candidate_rows) != 1:
                raise ChiefSelectionError("below-30 selection cycle has an invalid frozen shortlist")
        else:
            raise ChiefSelectionError("selection cycle has an unsupported selection route")

        records = []
        service_readings = {}
        for personnel_id, service_number, rank_order, frozen_service_year in candidate_rows:
            reading = self._service_year_reader.read(personnel_id, tick)
            if reading.personnel_id != personnel_id:
                raise ChiefSelectionError("BP07 service reading identity does not match frozen candidate")
            if reading.status != "resolved" or reading.projection is None:
                raise ChiefSelectionError("BP07 service-year history for a frozen candidate is unresolved")
            derived_service_year = reading.projection.completed_service_years + 1
            if derived_service_year != frozen_service_year:
                raise ChiefSelectionError("BP07 service-year reading no longer matches the frozen shortlist")
            if selection_route == "service_year_interview" and derived_service_year != cohort_year:
                raise ChiefSelectionError("frozen candidate no longer matches the selection-cycle cohort")
            if selection_route == "highest_rank_below_30_years" and derived_service_year >= 30:
                raise ChiefSelectionError("below-30 fallback candidate no longer qualifies for the route")
            service_readings[personnel_id] = reading
            records.append({
                "personnel_id": personnel_id,
                "service_number": service_number,
                "rank_order": rank_order,
            })

        assessments = {}
        for personnel_id, metrics in assessment_rows:
            if not isinstance(personnel_id, UUID) or personnel_id in assessments:
                raise ChiefSelectionError("interview snapshot contains an invalid or duplicate candidate")
            if personnel_id not in seen:
                raise ChiefSelectionError("interview assessment belongs to someone outside the frozen shortlist")
            if not isinstance(metrics, dict):
                raise ChiefSelectionError("stored interview metrics are not a JSON object")
            assessments[str(personnel_id)] = metrics

        return select_chief_from_verified_records(records, service_readings, assessments)
