"""Atomically appoint an eligible officer and create the Chief five-year term."""
from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any, Callable
from uuid import UUID, uuid4

from runtime.police_chief_selection import ChiefSelection, ChiefSelectionError


class ChiefAppointmentError(ChiefSelectionError):
    """The selected NPC cannot be appointed to the canonical Chief post."""


@dataclass(frozen=True, slots=True)
class ChiefAppointmentResult:
    selection: ChiefSelection
    selection_cycle_id: UUID | None
    post_id: str
    position_appointment_id: UUID
    event_id: int
    effective_tick: int
    renewal_of_term_id: UUID | None = None


class PostgresChiefAppointmentService:
    """Select and appoint the NPC Chief in one guarded database transaction."""

    CHIEF_POSITION_ID = "SWPS-POS-CHIEF"
    CHIEF_COMPONENT_ID = "SWPS-DIV-EXEC"
    AUTHORITY_REF = "BP05:service-year-chief-selection"

    def __init__(
        self,
        connect: Callable[[], Any],
        selection_store,
        service_year_reader,
        runtime,
        temporal_configuration_store,
    ):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        if not callable(getattr(selection_store, "select", None)):
            raise TypeError("selection_store must provide authoritative Chief selection")
        if not callable(getattr(service_year_reader, "read", None)):
            raise TypeError("service_year_reader must provide BP07 service verification")
        if not callable(getattr(runtime, "status", None)):
            raise TypeError("runtime must provide the committed world tick")
        if not callable(getattr(temporal_configuration_store, "load_active", None)):
            raise TypeError("temporal_configuration_store must provide the active BP37 calendar")
        self._connect = connect
        self._selection_store = selection_store
        self._service_year_reader = service_year_reader
        self._runtime = runtime
        self._temporal_configuration_store = temporal_configuration_store

    def appoint(
        self,
        selection_cycle_id: UUID | None = None,
        *,
        renewal_of_term_id: UUID | None = None,
        opening_initialisation: bool = False,
    ) -> ChiefAppointmentResult:
        if type(opening_initialisation) is not bool:
            raise TypeError("opening_initialisation must be a boolean")
        if opening_initialisation and (selection_cycle_id is not None or renewal_of_term_id is not None):
            raise TypeError("opening Chief initialisation cannot use a selection cycle or renewal term")
        preloaded_reading = None
        if opening_initialisation:
            if not callable(getattr(self._selection_store, "select_opening", None)):
                raise TypeError("selection_store must provide authoritative tick-zero opening selection")
            selection = self._selection_store.select_opening()
            try:
                winner_id = UUID(selection.selected_personnel_id)
            except (TypeError, ValueError) as exc:
                raise ChiefAppointmentError("opening Chief selector returned an invalid personnel identity") from exc
            renewal_prior_post_id = None
        elif renewal_of_term_id is None:
            if not isinstance(selection_cycle_id, UUID):
                raise TypeError("selection_cycle_id must be a UUID")
            selection = self._selection_store.select(selection_cycle_id)
            try:
                winner_id = UUID(selection.selected_personnel_id)
            except (TypeError, ValueError) as exc:
                raise ChiefAppointmentError("Chief selector returned an invalid personnel identity") from exc
            renewal_prior_post_id = None
        else:
            if selection_cycle_id is not None or not isinstance(renewal_of_term_id, UUID):
                raise TypeError("renewal appointment requires only a valid renewal_of_term_id")
            tick_for_prior = self._runtime.status().world_tick
            conn = self._connect()
            try:
                with conn:
                    with conn.cursor() as cur:
                        cur.execute(
                            """
                            SELECT t.personnel_id,t.post_id,t.term_number,t.ends_at_tick_exclusive,
                                   sn.service_number
                            FROM sw_police.chief_term t
                            JOIN sw_police.chief_term_event e
                              ON e.term_id=t.term_id
                             AND e.event_kind='renewal_accepted'
                             AND e.effective_tick=t.ends_at_tick_exclusive-1
                            JOIN LATERAL (
                              SELECT h.service_number,h.event_kind
                              FROM sw_police.service_number_history h
                              WHERE h.personnel_id=t.personnel_id
                                AND h.effective_tick<=%s
                              ORDER BY h.effective_tick DESC,h.service_number_event_id DESC
                              LIMIT 1
                            ) sn ON sn.event_kind IN ('issued','changed')
                            WHERE t.term_id=%s
                            """,
                            (tick_for_prior, renewal_of_term_id),
                        )
                        prior_rows = cur.fetchall()
            finally:
                conn.close()
            if len(prior_rows) != 1:
                raise ChiefAppointmentError("accepted Chief renewal term is missing or ambiguous")
            prior_personnel_id, renewal_prior_post_id, _prior_term_number, prior_end, service_number = prior_rows[0]
            if int(prior_end) != tick_for_prior:
                raise ChiefAppointmentError("accepted Chief renewal can only be appointed at the next term's exact start boundary")
            winner_id = UUID(str(prior_personnel_id))
            preloaded_reading = self._service_year_reader.read(winner_id, tick_for_prior)
            if (
                preloaded_reading.status != "resolved"
                or preloaded_reading.projection is None
                or preloaded_reading.projection.completed_service_years is None
            ):
                raise ChiefAppointmentError("incumbent service history is unresolved at the renewal boundary")
            selection = ChiefSelection(
                selected_personnel_id=str(winner_id),
                selected_service_number=str(service_number),
                selected_service_year=preloaded_reading.projection.completed_service_years + 1,
                selection_route="renewal",
                cohort_year=None,
                shortlist_personnel_ids=(str(winner_id),),
                interview_scores=(),
            )

        tick = self._runtime.status().world_tick
        if not isinstance(tick, int) or tick < 0:
            raise ChiefAppointmentError("committed world tick is invalid")
        active_temporal = self._temporal_configuration_store.load_active()
        configuration = active_temporal.configuration
        try:
            five_year_boundary = configuration.anniversary_tick(tick, 5)
        except Exception as exc:
            raise ChiefAppointmentError(f"five-year Chief term boundary is unresolved in the active BP37 calendar: {exc}") from exc
        reading = preloaded_reading or self._service_year_reader.read(winner_id, tick)
        if (
            reading.configuration_id != configuration.configuration_id
            or reading.configuration_version != configuration.version
        ):
            raise ChiefAppointmentError("BP07 service-year reading and Chief term calculation use different BP37 calendar versions")
        if (
            reading.status != "resolved"
            or reading.projection is None
            or reading.projection.retirement_due
            or reading.service_state not in {"active", "probationary", "leave", "notice"}
        ):
            raise ChiefAppointmentError("selected officer is no longer eligible at the committed world tick")
        retirement_tick = reading.projection.thirty_fifth_anniversary_tick
        if not isinstance(retirement_tick, int) or retirement_tick <= tick:
            raise ChiefAppointmentError("selected officer's exact 35-year retirement tick is unresolved or already due")

        term_end_exclusive = min(retirement_tick, five_year_boundary)
        if term_end_exclusive <= tick:
            raise ChiefAppointmentError("Chief term has no valid interval before the retirement boundary")
        position_appointment_id = uuid4()
        term_id = uuid4()
        appointment_reference = (
            None if opening_initialisation
            else selection_cycle_id if renewal_of_term_id is None
            else renewal_of_term_id
        )
        idempotency_key = (
            "BP05:chief-opening-initialisation:v1"
            if opening_initialisation
            else f"BP05:chief-appointment:{selection_cycle_id}"
            if renewal_of_term_id is None
            else f"BP05:chief-renewal-appointment:{renewal_of_term_id}"
        )
        source_ref = (
            "BP05:chief-opening-initialisation:v1"
            if opening_initialisation
            else f"BP05:chief-selection:{selection_cycle_id}"
            if renewal_of_term_id is None
            else f"BP05:chief-renewal:{renewal_of_term_id}"
        )

        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    # Serialise appointment attempts against the same committed
                    # game tick and reject a stale selection snapshot.
                    cur.execute(
                        """
                        SELECT world_tick,state,player_present
                        FROM sw_runtime.state
                        WHERE singleton=1
                        FOR UPDATE
                        """
                    )
                    runtime_row = cur.fetchone()
                    if runtime_row is None:
                        raise ChiefAppointmentError("runtime state singleton is missing")
                    committed_tick, runtime_state, player_present = runtime_row
                    if committed_tick != tick:
                        raise ChiefAppointmentError("world tick changed after Chief selection; rerun the selection cycle")
                    if opening_initialisation:
                        if committed_tick != 0 or player_present:
                            raise ChiefAppointmentError("opening Chief initialisation requires tick zero before player entry")
                    elif runtime_state != 2 or not player_present:
                        raise ChiefAppointmentError("Chief appointment requires the running, player-present game")
                    cur.execute(
                        """
                        SELECT configuration_id,configuration_version
                        FROM sw_runtime.active_temporal_configuration
                        WHERE singleton=1
                        FOR SHARE
                        """
                    )
                    active_row = cur.fetchone()
                    if active_row is None or active_row != (
                        configuration.configuration_id, configuration.version
                    ):
                        raise ChiefAppointmentError("active BP37 calendar changed after Chief term calculation; retry selection")

                    cur.execute(
                        """
                        SELECT event_id,attributes
                        FROM sw_core.simulation_event
                        WHERE idempotency_key=%s
                        """,
                        (idempotency_key,),
                    )
                    existing_event = cur.fetchone()
                    if existing_event is not None:
                        event_id, attributes = existing_event
                        if not isinstance(attributes, dict):
                            raise ChiefAppointmentError("existing selection event has invalid attributes")
                        if attributes.get("selected_personnel_id") != str(winner_id):
                            raise ChiefAppointmentError("selection cycle or renewal term was already used for a different Chief")
                        if renewal_of_term_id is not None and attributes.get("renewal_of_term_id") != str(renewal_of_term_id):
                            raise ChiefAppointmentError("renewal appointment idempotency record references a different prior term")
                        cur.execute(
                            """
                            SELECT position_appointment_id,post_id,effective_from_tick
                            FROM sw_police.career_post_appointment
                            WHERE source_event_id=%s
                            """,
                            (event_id,),
                        )
                        existing_appointment = cur.fetchone()
                        if existing_appointment is None:
                            raise ChiefAppointmentError("selection event exists without its Chief post appointment")
                        appointment_id, post_id, effective_tick = existing_appointment
                        cur.execute(
                            "SELECT term_id,renewal_of_term_id FROM sw_police.chief_term WHERE position_appointment_id=%s",
                            (appointment_id,),
                        )
                        existing_term = cur.fetchone()
                        if existing_term is None:
                            raise ChiefAppointmentError("existing Chief appointment has no atomic five-year term ledger record")
                        if existing_term[1] != renewal_of_term_id:
                            raise ChiefAppointmentError("existing Chief appointment has a different renewal lineage")
                        return ChiefAppointmentResult(
                            selection, selection_cycle_id, post_id, appointment_id,
                            event_id, effective_tick, renewal_of_term_id,
                        )

                    cur.execute(
                        """
                        SELECT personnel_category,service_state
                        FROM sw_police.personnel_service_at_tick(%s,%s::bigint)
                        """,
                        (winner_id, tick),
                    )
                    service_row = cur.fetchone()
                    if service_row is None or service_row[0] != 'sworn_officer' or service_row[1] not in {"active", "probationary", "leave", "notice"}:
                        raise ChiefAppointmentError("selected officer's BP06 service state changed before appointment")

                    cur.execute(
                        """
                        SELECT ce.career_id,rd.rank_order,pd.minimum_rank_order,pd.maximum_rank_order
                        FROM sw_police.career_episode ce
                        JOIN sw_police.career_rank_assignment ra
                          ON ra.career_id=ce.career_id AND ra.personnel_id=ce.personnel_id
                         AND ra.assignment_type='substantive'
                         AND ra.effective_from_tick<=%s
                         AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>%s)
                        JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
                        JOIN sw_police.position_definition pd
                          ON pd.position_id=%s
                        WHERE ce.personnel_id=%s
                          AND ce.career_status='active'
                          AND ce.started_tick<=%s
                        ORDER BY ce.started_tick DESC,ce.career_id
                        """,
                        (tick, tick, self.CHIEF_POSITION_ID, winner_id, tick),
                    )
                    careers = cur.fetchall()
                    if len(careers) != 1:
                        raise ChiefAppointmentError("selected officer must have exactly one active career and substantive rank")
                    career_id, rank_order, minimum_rank, maximum_rank = careers[0]
                    if not minimum_rank <= rank_order <= maximum_rank:
                        raise ChiefAppointmentError("selected officer's substantive rank is outside the Chief post range")

                    cur.execute(
                        """
                        SELECT post_id,position_id,post_status
                        FROM sw_police.authorised_post
                        WHERE position_id=%s AND component_id=%s AND slot_no=1
                        FOR UPDATE
                        """,
                        (self.CHIEF_POSITION_ID, self.CHIEF_COMPONENT_ID),
                    )
                    posts = cur.fetchall()
                    if len(posts) != 1:
                        raise ChiefAppointmentError("canonical Chief of Police authorised post is missing or duplicated")
                    post_id, position_id, post_status = posts[0]
                    if position_id != self.CHIEF_POSITION_ID or post_status in {"frozen", "abolished"}:
                        raise ChiefAppointmentError("canonical Chief post is not available")
                    if renewal_prior_post_id is not None and post_id != renewal_prior_post_id:
                        raise ChiefAppointmentError("accepted Chief renewal must retain the same canonical authorised post")
                    cur.execute(
                        "SELECT sw_police.authorised_post_occupancy_at_tick(%s,%s,NULL)",
                        (post_id, tick),
                    )
                    occupancy = cur.fetchone()[0]
                    if occupancy != "vacant":
                        raise ChiefAppointmentError("Chief post is occupied; the incumbent handover must be completed first")

                    cur.execute(
                        "SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_POST_APPOINTED'"
                    )
                    event_type = cur.fetchone()
                    if event_type is None:
                        raise ChiefAppointmentError("CAREER_POST_APPOINTED event type is missing")

                    attributes = {
                        "selection_cycle_id": str(selection_cycle_id) if selection_cycle_id is not None else None,
                        "opening_initialisation": opening_initialisation,
                        "renewal_of_term_id": str(renewal_of_term_id) if renewal_of_term_id is not None else None,
                        "selected_personnel_id": str(winner_id),
                        "selected_service_number": selection.selected_service_number,
                        "selected_service_year": selection.selected_service_year,
                        "selection_route": selection.selection_route,
                        "cohort_year": selection.cohort_year,
                        "shortlist_personnel_ids": list(selection.shortlist_personnel_ids),
                        "interview_scores": [
                            {"personnel_id": person_id, "mean_score": score}
                            for person_id, score in selection.interview_scores
                        ],
                        "post_id": post_id,
                        "retirement_tick": retirement_tick,
                        "chief_term_end_exclusive": term_end_exclusive,
                        "temporal_configuration_id": configuration.configuration_id,
                        "temporal_configuration_version": configuration.version,
                    }
                    cur.execute(
                        """
                        INSERT INTO sw_core.simulation_event(
                          event_type_id,occurred_at,world_tick,subject_kind,
                          source_ref,attributes,correlation_id,idempotency_key
                        ) VALUES (%s,now(),%s,'personnel',%s,%s::jsonb,%s,%s)
                        RETURNING event_id
                        """,
                        (
                            event_type[0], tick, source_ref, json.dumps(attributes),
                            appointment_reference, idempotency_key,
                        ),
                    )
                    event_id = cur.fetchone()[0]
                    cur.execute(
                        """
                        INSERT INTO sw_police.career_post_appointment(
                          position_appointment_id,career_id,personnel_id,post_id,
                          position_id,appointment_type,effective_from_tick,effective_to_tick,
                          source_event_id,authority_ref,idempotency_key
                        ) VALUES (%s,%s,%s,%s,%s,'substantive',%s,%s,%s,%s,%s)
                        """,
                        (
                            position_appointment_id, career_id, winner_id, post_id,
                            position_id, tick, term_end_exclusive - 1, event_id,
                            self.AUTHORITY_REF, idempotency_key,
                        ),
                    )
                    cur.execute(
                        "SELECT COALESCE(max(term_number),0)+1 FROM sw_police.chief_term WHERE post_id=%s",
                        (post_id,),
                    )
                    term_number = cur.fetchone()[0]
                    if opening_initialisation and term_number != 1:
                        raise ChiefAppointmentError("opening Chief initialisation is permitted only before any Chief term has ever been recorded")
                    cur.execute(
                        """
                        INSERT INTO sw_police.chief_term(
                          term_id,personnel_id,position_appointment_id,post_id,
                          term_number,renewal_of_term_id,starts_at_tick,
                          ends_at_tick_exclusive,temporal_configuration_id,
                          temporal_configuration_version,source_event_id,source_ref
                        ) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
                        """,
                        (
                            term_id, winner_id, position_appointment_id, post_id,
                            term_number, renewal_of_term_id, tick, term_end_exclusive,
                            configuration.configuration_id, configuration.version,
                            event_id, f"BP05:chief-term-start:{appointment_reference}",
                        ),
                    )
            return ChiefAppointmentResult(
                selection, selection_cycle_id, post_id,
                position_appointment_id, event_id, tick, renewal_of_term_id,
            )
        finally:
            conn.close()

    def renew(self, term_id: UUID) -> ChiefAppointmentResult:
        """Continue the same incumbent at the accepted prior term's exclusive boundary."""
        return self.appoint(renewal_of_term_id=term_id)
