"""Database-backed BP05 Chief candidate and interview snapshot.

Reads committed rank, service-number and interview records at one world tick,
then delegates service-year verification and the existing BP05 selection rules.
"""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.chief_selection_integration import select_chief_from_verified_records
from runtime.police_chief_selection import ChiefSelection, ChiefSelectionError


class PostgresChiefSelectionStore:
    """Read one selection-cycle snapshot from BP05/BP06/BP07 PostgreSQL records."""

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
                        SELECT DISTINCT ra.personnel_id, sn.service_number, rd.rank_order
                        FROM sw_police.career_rank_assignment ra
                        JOIN sw_police.rank_definition rd
                          ON rd.rank_code=ra.rank_code
                        JOIN sw_police.personnel_service_engagement se
                          ON se.personnel_id=ra.personnel_id
                         AND se.personnel_category='sworn_officer'
                         AND se.is_primary
                         AND se.effective_from_tick<=%s
                         AND (se.effective_to_tick IS NULL OR se.effective_to_tick>%s)
                        JOIN sw_police.career_episode ce
                          ON ce.career_id=ra.career_id
                         AND ce.personnel_id=ra.personnel_id
                        JOIN LATERAL (
                          SELECT h.service_number,h.event_kind
                          FROM sw_police.service_number_history h
                          WHERE h.personnel_id=ra.personnel_id
                            AND h.effective_tick<=%s
                          ORDER BY h.effective_tick DESC,h.service_number_event_id DESC
                          LIMIT 1
                        ) sn ON sn.event_kind IN ('issued','changed')
                        WHERE ra.assignment_type='substantive'
                          AND ra.effective_from_tick<=%s
                          AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>%s)
                          AND ce.career_status='active'
                          AND ce.started_tick<=%s
                        ORDER BY ra.personnel_id
                        """,
                        (tick, tick, tick, tick, tick, tick),
                    )
                    candidate_rows = cur.fetchall()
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

        records = []
        service_readings = {}
        seen = set()
        for personnel_id, service_number, rank_order in candidate_rows:
            if not isinstance(personnel_id, UUID) or personnel_id in seen:
                raise ChiefSelectionError("candidate snapshot contains an invalid or duplicate personnel identity")
            seen.add(personnel_id)
            reading = self._service_year_reader.read(personnel_id, tick)
            if reading.personnel_id != personnel_id:
                raise ChiefSelectionError("BP07 service reading identity does not match candidate")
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
            if not isinstance(metrics, dict):
                raise ChiefSelectionError("stored interview metrics are not a JSON object")
            assessments[str(personnel_id)] = metrics

        return select_chief_from_verified_records(records, service_readings, assessments)
