"""BP05 player-operated Chief succession cycle and interview service."""
# Cycle IDs are deterministic so the boundary scheduler can retry safely.
# The frozen cohort is reopened only at the exclusive vacancy boundary.
# Rejected-renewal events are recorded one tick before that boundary.
from __future__ import annotations
import json
from typing import Any, Callable
from uuid import UUID, uuid5, NAMESPACE_URL
from runtime.chief_selection_integration import SERVING_STATES
from runtime.police_chief_selection import ChiefSelectionError, INTERVIEW_METRICS

class ChiefSelectionCycleError(ChiefSelectionError):
    """The current Chief succession cycle cannot be opened or completed."""

class PostgresChiefSelectionCycleService:
    """Freeze the first eligible service-year cohort and persist player interviews."""
    def __init__(self, connect: Callable[[], Any], service_year_reader, runtime, assessor_ref: str):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not callable(getattr(service_year_reader, "read", None)):
            raise TypeError("service_year_reader must provide BP07 service verification")
        if not callable(getattr(runtime, "status", None)):
            raise TypeError("runtime must provide the committed world tick")
        if not isinstance(assessor_ref, str) or not assessor_ref.strip():
            raise ValueError("assessor_ref is required")
        self._connect = connect
        self._service_year_reader = service_year_reader
        self._runtime = runtime
        self._assessor_ref = assessor_ref

    def open_for_current_outgoing_term(self) -> UUID:
        tick = self._runtime.status().world_tick
        if isinstance(tick, bool) or not isinstance(tick, int) or tick < 0:
            raise ChiefSelectionCycleError("committed world tick is invalid")
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute("""
                        SELECT t.term_id,t.ends_at_tick_exclusive,c.cycle_id,c.opened_tick,
                               CASE WHEN EXISTS (
                                 SELECT 1 FROM sw_police.chief_term_event e
                                 WHERE e.term_id=t.term_id
                                   AND e.effective_tick=t.ends_at_tick_exclusive-1
                                   AND e.event_kind='renewal_rejected'
                               ) THEN 'renewal_rejected' ELSE 'term_ended_retirement' END
                        FROM sw_police.chief_term t
                        LEFT JOIN sw_police.chief_selection_cycle c ON c.outgoing_term_id=t.term_id
                        WHERE t.ends_at_tick_exclusive=%s
                          AND (
                            EXISTS (
                              SELECT 1 FROM sw_police.chief_term_event e
                              WHERE e.term_id=t.term_id
                                AND e.effective_tick=t.ends_at_tick_exclusive-1
                                AND e.event_kind='renewal_rejected'
                            )
                            OR EXISTS (
                              SELECT 1 FROM sw_police.chief_term_event e
                              WHERE e.term_id=t.term_id
                                AND e.effective_tick=t.ends_at_tick_exclusive
                                AND e.event_kind='term_ended_retirement'
                            )
                          )
                        ORDER BY t.term_id
                    """, (tick,))
                    rows = cur.fetchall()
                    if len(rows) != 1:
                        raise ChiefSelectionCycleError(
                            "There must be exactly one outgoing Chief term rejected or retired at this tick."
                        )
                    term_id, ends_at, existing_cycle_id, opened_tick, terminal_kind = rows[0]
                    term_id = UUID(str(term_id))
                    if int(ends_at) != tick:
                        raise ChiefSelectionCycleError("Chief succession cycle is not at the outgoing term exclusive boundary.")
                    if existing_cycle_id is not None:
                        if int(opened_tick) != tick:
                            raise ChiefSelectionCycleError("An earlier Chief selection cycle already exists for this term.")
                        return UUID(str(existing_cycle_id))
                    cur.execute("""
                        SELECT DISTINCT ra.personnel_id,sn.service_number,rd.rank_order
                        FROM sw_police.career_rank_assignment ra
                        JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
                        JOIN sw_police.personnel_service_engagement se
                          ON se.personnel_id=ra.personnel_id
                         AND se.personnel_category='sworn_officer'
                         AND se.is_primary
                         AND se.effective_from_tick<=%s
                         AND (se.effective_to_tick IS NULL OR se.effective_to_tick>%s)
                        JOIN sw_police.career_episode ce
                          ON ce.career_id=ra.career_id AND ce.personnel_id=ra.personnel_id
                        JOIN LATERAL (
                          SELECT h.service_number,h.event_kind
                          FROM sw_police.service_number_history h
                          WHERE h.personnel_id=ra.personnel_id AND h.effective_tick<=%s
                          ORDER BY h.effective_tick DESC,h.service_number_event_id DESC
                          LIMIT 1
                        ) sn ON sn.event_kind IN ('issued','changed')
                        WHERE ra.assignment_type='substantive'
                          AND rd.rank_order BETWEEN 6 AND 8
                          AND ra.effective_from_tick<=%s
                          AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>%s)
                          AND ce.career_status='active'
                          AND ce.started_tick<=%s
                          AND NOT EXISTS (
                            SELECT 1 FROM sw_police.chief_term capped
                            WHERE capped.personnel_id=ra.personnel_id
                            GROUP BY capped.personnel_id
                            HAVING count(*)>=2
                          )
                        ORDER BY ra.personnel_id
                    """, (tick,tick,tick,tick,tick,tick))
                    candidates = cur.fetchall()
                    records = []
                    for personnel_id, service_number, rank_order in candidates:
                        personnel_id = UUID(str(personnel_id))
                        reading = self._service_year_reader.read(personnel_id, tick)
                        if reading.personnel_id != personnel_id:
                            raise ChiefSelectionCycleError("BP07 service reading identity mismatch.")
                        if reading.service_state not in SERVING_STATES:
                            continue
                        if reading.status != "resolved" or reading.projection is None:
                            raise ChiefSelectionCycleError(
                                f"BP07 service-year history for serving officer {personnel_id} is unresolved."
                            )
                        if reading.projection.retirement_due:
                            continue
                        completed = reading.projection.completed_service_years
                        if isinstance(completed, bool) or not isinstance(completed, int):
                            raise ChiefSelectionCycleError(
                                f"BP07 service-year history for {personnel_id} is unresolved."
                            )
                        service_year = completed + 1
                        if not 1 <= service_year <= 35:
                            raise ChiefSelectionCycleError("BP07 returned a service year outside the valid range.")
                        records.append({
                            "personnel_id": personnel_id, "service_number": str(service_number),
                            "rank_order": int(rank_order), "service_year": service_year,
                        })
                    if not records:
                        raise ChiefSelectionCycleError("No eligible serving sworn officers are available for Chief succession.")
                    cohort = next((year for year in range(35, 29, -1)
                                   if any(row["service_year"] == year for row in records)), None)
                    if cohort is not None:
                        shortlist_rows = sorted(
                            (row for row in records if row["service_year"] == cohort),
                            key=lambda row: (-row["rank_order"], str(row["personnel_id"])),
                        )[:3]
                        route = "service_year_interview"
                    else:
                        shortlist_rows = [sorted(
                            records, key=lambda row: (-row["rank_order"], str(row["personnel_id"]))
                        )[0]]
                        route, cohort = "highest_rank_below_30_years", None
                    shortlist = [{
                        "personnel_id": str(row["personnel_id"]), "service_number": row["service_number"],
                        "rank_order": row["rank_order"], "service_year": row["service_year"],
                    } for row in shortlist_rows]
                    source_ref = f"bp05:chief-selection-cycle:{term_id}"
                    cycle_id = uuid5(NAMESPACE_URL, source_ref)
                    cur.execute("""
                        SELECT sw_police.record_chief_selection_cycle(
                          %s,%s,%s,%s,%s::jsonb,%s
                        )
                    """, (cycle_id,term_id,route,cohort,json.dumps(shortlist),source_ref))
                    return UUID(str(cur.fetchone()[0]))
        except ChiefSelectionCycleError:
            raise
        except Exception as exc:
            raise ChiefSelectionCycleError(
                "Chief succession cycle could not be opened; no shortlist was recorded."
            ) from exc
        finally:
            conn.close()

    def current_cycle(self):
        tick = self._runtime.status().world_tick
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute("""
                        SELECT cycle_id,shortlist,selection_route FROM sw_police.chief_selection_cycle
                        WHERE opened_tick=%s ORDER BY created_at DESC,cycle_id
                    """, (tick,))
                    rows = cur.fetchall()
        finally:
            conn.close()
        if len(rows) > 1:
            raise ChiefSelectionCycleError("More than one Chief selection cycle is open at this tick.")
        if not rows:
            return None
        cycle_id, shortlist, selection_route = rows[0]
        return UUID(str(cycle_id)), shortlist, selection_route

    def record_interview(self, personnel_id: UUID, scores: tuple[int, ...]) -> UUID:
        if not isinstance(personnel_id, UUID):
            raise TypeError("personnel_id must be a UUID")
        if len(scores) != len(INTERVIEW_METRICS):
            raise ValueError("exactly six interview scores are required")
        if any(isinstance(score, bool) or not isinstance(score, int) or not 0 <= score <= 100 for score in scores):
            raise ValueError("each interview score must be a whole number from 0 to 100")
        current = self.current_cycle()
        if current is None:
            raise ChiefSelectionCycleError("No Chief selection cycle is open at the current tick.")
        cycle_id, shortlist, _selection_route = current
        if not any(str(row.get("personnel_id")) == str(personnel_id) for row in shortlist):
            raise ChiefSelectionCycleError("That officer is not on the frozen Chief shortlist.")
        metrics = dict(zip(INTERVIEW_METRICS, scores))
        source_ref = f"bp05:chief-interview:{cycle_id}:{personnel_id}:{self._assessor_ref}"
        assessment_id = uuid5(NAMESPACE_URL, source_ref)
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute("""
                        SELECT sw_police.record_chief_interview_assessment(
                          %s,%s,%s,%s,%s::jsonb,%s
                        )
                    """, (assessment_id,cycle_id,personnel_id,self._assessor_ref,
                          json.dumps(metrics),source_ref))
                    return UUID(str(cur.fetchone()[0]))
        except Exception as exc:
            raise ChiefSelectionCycleError(
                "Interview assessment was not recorded; check the scores and retry."
            ) from exc
        finally:
            conn.close()

    def render_current_cycle(self) -> str:
        current = self.current_cycle()
        if current is None:
            return "No Chief succession selection cycle is open at the current tick."
        cycle_id, shortlist, selection_route = current
        lines = [f"Chief selection cycle: {cycle_id}", "Frozen shortlist:"]
        for row in shortlist:
            lines.append(
                f"{row['personnel_id']} | service {row['service_number']} | "
                f"substantive rank order {row['rank_order']} | service year {row['service_year']}"
            )
        if selection_route == "highest_rank_below_30_years":
            lines.append("Below-30 fallback: no interview scoring is required. Use: chief appoint")
        else:
            lines.append("Interview each shortlisted officer with: chief interview <personnel-id> <six scores from 0 to 100>")
            lines.append("When every shortlisted officer has an interview, use: chief appoint")
        return "\n".join(lines)
