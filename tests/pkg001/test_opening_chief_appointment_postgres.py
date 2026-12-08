"""Disposable PostgreSQL end-to-end acceptance for the approved opening BP05 Chief route."""
from __future__ import annotations

import hashlib
import os
import unittest
from uuid import UUID, uuid5, NAMESPACE_URL

import psycopg

from runtime.chief_appointment import PostgresChiefAppointmentService
from runtime.chief_selection_store import PostgresChiefSelectionStore
from runtime.bp07_service_year import PostgresServiceYearReader
from runtime.kernel import Lifecycle, PostgresRuntimeStore, RuntimeKernel
from runtime.temporal import PostgresTemporalConfigurationStore


def connect():
    url = os.environ.get("DATABASE_URL")
    if not url:
        raise RuntimeError("DATABASE_URL is required for disposable opening Chief acceptance")
    if "saltwater_test" not in url:
        raise RuntimeError("opening Chief acceptance refuses databases other than saltwater_test")
    return psycopg.connect(url)


class OpeningChiefPostgresAcceptance(unittest.TestCase):
    def test_npc_director_opening_selection_and_appointment_use_actual_418_person_cohort(self):
        runtime = RuntimeKernel(PostgresRuntimeStore(connect))
        temporal = PostgresTemporalConfigurationStore(connect)
        service_years = PostgresServiceYearReader(connect, temporal, runtime)
        selection = PostgresChiefSelectionStore(connect, service_years, runtime)
        appointment = PostgresChiefAppointmentService(
            connect, selection, service_years, runtime, temporal
        )

        state = runtime.status()
        if state.player_present:
            runtime.transition(Lifecycle.PAUSED, player_present=False)
        state = runtime.status()
        self.assertEqual(state.world_tick, 0)
        self.assertFalse(state.player_present)
        self.assertFalse(state.bootstrap_open)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.personnel p
                    JOIN sw_police.personnel_service_at_tick(p.personnel_id,0::bigint) s
                      ON s.personnel_category='sworn_officer'
                     AND s.service_state='active'
                    JOIN sw_police.career_episode ce
                      ON ce.personnel_id=p.personnel_id
                     AND ce.player_id IS NULL
                     AND ce.career_status='active'
                    JOIN sw_police.career_rank_assignment ra
                      ON ra.personnel_id=p.personnel_id
                     AND ra.assignment_type='substantive'
                     AND ra.effective_from_tick<=0
                     AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                    JOIN sw_police.rank_definition rd
                      ON rd.rank_code=ra.rank_code AND rd.rank_order=1
                """)
                self.assertEqual(cur.fetchone()[0], 418)
                cur.execute("SELECT count(*) FROM sw_police.chief_term")
                self.assertEqual(cur.fetchone()[0], 0)
                cur.execute("""
                    SELECT policy_status
                    FROM sw_police.position_qualification_policy
                    WHERE position_id='SWPS-POS-CHIEF'
                      AND effective_from_tick=0
                      AND effective_to_tick IS NULL
                """)
                self.assertEqual(cur.fetchone()[0], "not_required")

        result = appointment.appoint(opening_initialisation=True)
        self.assertIsNone(result.selection_cycle_id)
        self.assertEqual(result.effective_tick, 0)
        self.assertEqual(result.selection.selection_route, "highest_rank_below_30_years")
        self.assertEqual(result.selection.selected_service_year, 1)
        self.assertEqual(len(result.selection.shortlist_personnel_ids), 1)
        selected_id = UUID(result.selection.selected_personnel_id)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT t.term_number,t.starts_at_tick,t.ends_at_tick_exclusive,
                           t.temporal_configuration_id,t.temporal_configuration_version,
                           a.personnel_id,rd.rank_order
                    FROM sw_police.chief_term t
                    JOIN sw_police.career_post_appointment a
                      ON a.position_appointment_id=t.position_appointment_id
                    JOIN sw_police.career_rank_assignment ra
                      ON ra.personnel_id=a.personnel_id
                     AND ra.assignment_type='substantive'
                     AND ra.effective_from_tick<=0
                     AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
                """)
                row = cur.fetchone()
                self.assertIsNotNone(row)
                self.assertEqual(row[0], 1)
                self.assertEqual(row[1], 0)
                self.assertGreater(row[2], 0)
                self.assertEqual(row[3], "saltwater-gregorian")
                self.assertEqual(row[4], 1)
                self.assertEqual(row[5], selected_id)
                self.assertEqual(row[6], 1)
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.career_rank_assignment ra
                    JOIN sw_police.personnel_service_at_tick(ra.personnel_id,0::bigint) s
                      ON s.personnel_category='sworn_officer'
                    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
                    WHERE ra.assignment_type='substantive'
                      AND ra.effective_from_tick<=0
                      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                      AND rd.rank_order=1
                """)
                self.assertEqual(cur.fetchone()[0], 418)
                cur.execute("SELECT count(*) FROM sw_police.chief_term")
                self.assertEqual(cur.fetchone()[0], 1)

        
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT count(*) FROM sw_police.bp08_opening_command_delegation")
                self.assertEqual(cur.fetchone()[0], 0)
                cur.execute("""
                    SELECT t.personnel_id
                    FROM sw_police.chief_term t
                    WHERE t.term_number=1 AND t.starts_at_tick=0
                """)
                chief_row = cur.fetchone()
                self.assertIsNotNone(chief_row)
                chief_id = chief_row[0]
                cur.execute("""
                    SELECT unit_id
                    FROM sw_police.unit_profile
                    WHERE lifecycle_state='active'
                    ORDER BY unit_id
                """)
                units = [row[0] for row in cur.fetchall()]
                cur.execute("""
                    SELECT DISTINCT p.personnel_id
                    FROM sw_police.personnel p
                    JOIN sw_police.personnel_service_at_tick(p.personnel_id,0) s
                      ON s.personnel_category='sworn_officer'
                     AND s.service_state='active'
                    JOIN sw_police.career_episode ce
                      ON ce.personnel_id=p.personnel_id
                     AND ce.player_id IS NULL
                     AND ce.career_status='active'
                    JOIN sw_police.career_rank_assignment ra
                      ON ra.personnel_id=p.personnel_id
                     AND ra.assignment_type='substantive'
                     AND ra.effective_from_tick<=0
                     AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                    JOIN sw_police.rank_definition rd
                      ON rd.rank_code=ra.rank_code AND rd.rank_order=1
                    WHERE p.service_status='active'
                      AND NOT EXISTS (
                        SELECT 1 FROM sw_player.identity_binding b
                        WHERE b.person_id=p.person_id
                      )
                    ORDER BY p.personnel_id
                """)
                candidates = [row[0] for row in cur.fetchall() if row[0] != chief_id]
                self.assertGreaterEqual(len(candidates), len(units))
                self.assertEqual(len(units), 31)
                cur.execute("""
                    SELECT unit_id
                    FROM sw_police.unit_establishment
                    WHERE filled_posts>0
                    ORDER BY unit_id
                """)
                staffed_units = [row[0] for row in cur.fetchall()]
                unstaffed_units = [unit_id for unit_id in units if unit_id not in set(staffed_units)]
                self.assertEqual(len(staffed_units), 14)
                self.assertEqual(len(unstaffed_units), 17)
                cur.execute("""
                    SELECT COALESCE(sum(authorised_posts),0),
                           COALESCE(sum(filled_posts),0),
                           COALESCE(sum(vacant_posts),0)
                    FROM sw_police.unit_establishment
                """)
                self.assertEqual(cur.fetchone(), (480, 370, 110))

                authority_codes = (
                    "roster_submit",
                    "roster_authorise",
                    "roster_publish",
                    "geographic_responsibility_assign",
                )
                used = set()
                delegates_by_unit = {}
                for unit_id in units:
                    ordered = sorted(
                        (candidate for candidate in candidates if candidate not in used),
                        key=lambda candidate: (
                            hashlib.sha256(f"{unit_id}|{candidate}".encode("utf-8")).hexdigest(),
                            str(candidate),
                        ),
                    )
                    delegate_id = ordered[0]
                    used.add(delegate_id)
                    delegates_by_unit[unit_id] = delegate_id
                    for authority_code in authority_codes:
                        identity = f"{unit_id}|{delegate_id}|{authority_code}"
                        delegation_id = uuid5(NAMESPACE_URL, f"saltwater:bp08:opening:{identity}")
                        source_ref = f"NPC-DIRECTOR:BP08-OPENING:{identity}"
                        idempotency_key = f"BP08:OPENING:{identity}"
                        cur.execute("""
                            SELECT sw_police.record_bp08_opening_command_delegation(
                              %s,%s,%s,%s,%s,%s,%s,%s,%s
                            )
                        """, (
                            delegation_id, unit_id, delegate_id, chief_id,
                            authority_code, f"unit:{unit_id}",
                            "NPC Director allocation under the player-approved tick-zero opening delegation.",
                            source_ref, idempotency_key,
                        ))
                        self.assertEqual(cur.fetchone()[0], delegation_id)
                        cur.execute("""
                            SELECT sw_police.bp08_opening_command_authority_at_tick(
                              %s,%s,%s,0
                            )
                        """, (unit_id, delegate_id, authority_code))
                        self.assertIs(cur.fetchone()[0], True)
                        cur.execute("""
                            SELECT count(*)
                            FROM sw_police.unit_command_roles_at_tick(0) r
                            WHERE r.unit_id=%s
                              AND r.command_role_code='OPENING_DELEGATION'
                              AND r.acting_command_holder_personnel_id=%s
                              AND r.acting_command_authority_ref=%s
                        """, (
                            unit_id, delegate_id,
                            f"BP08-OPENING:{unit_id}:{authority_code}",
                        ))
                        self.assertEqual(cur.fetchone()[0], 1)
                        cur.execute("""
                            SELECT sw_police.bp08_opening_command_authority_at_tick(
                              %s,%s,'ordinary_unit_command',0
                            )
                        """, (unit_id, delegate_id))
                        self.assertIs(cur.fetchone()[0], False)
                        cur.execute("""
                            SELECT sw_police.bp08_opening_command_authority_at_tick(
                              %s,%s,%s,1
                            )
                        """, (unit_id, delegate_id, authority_code))
                        self.assertIs(cur.fetchone()[0], False)

                cur.execute("SELECT count(*) FROM sw_police.bp08_opening_command_delegation")
                self.assertEqual(cur.fetchone()[0], len(units) * len(authority_codes))
                cur.execute("""
                    SELECT count(DISTINCT delegate_personnel_id)
                    FROM sw_police.bp08_opening_command_delegation
                """)
                self.assertEqual(cur.fetchone()[0], len(units))
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.bp08_opening_command_delegation d
                    JOIN sw_police.career_rank_assignment ra
                      ON ra.personnel_id=d.delegate_personnel_id
                     AND ra.assignment_type='substantive'
                     AND ra.effective_from_tick<=0
                     AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                    JOIN sw_police.rank_definition rd
                      ON rd.rank_code=ra.rank_code AND rd.rank_order=1
                """)
                self.assertEqual(cur.fetchone()[0], len(units) * len(authority_codes))

        # Replay the same selection and immutable delegation identities.
        replay = appointment.appoint(opening_initialisation=True)
        self.assertEqual(replay.position_appointment_id, result.position_appointment_id)
        self.assertEqual(replay.event_id, result.event_id)
        replay = appointment.appoint(opening_initialisation=True)
        self.assertEqual(replay.position_appointment_id, result.position_appointment_id)
        self.assertEqual(replay.event_id, result.event_id)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT count(*) FROM sw_police.chief_term")
                self.assertEqual(cur.fetchone()[0], 1)

        # The opening Chief and four scoped delegates are now authoritative.
        # Enter the playable tick-zero runtime only after those records exist.
        runtime.transition(Lifecycle.RUNNING, player_present=True)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT sw_hr.materialise_opening_police_employment(
                      %s,%s,%s,%s
                    )
                """, (
                    chief_id,
                    "NPC Director establishes the approved 500-person opening police employment baseline.",
                    "BP33:OPENING:POLICE:EMPLOYMENT:V1",
                    "BP33:OPENING:POLICE:EMPLOYMENT:V1",
                ))
                self.assertEqual(cur.fetchone()[0], 500)
                cur.execute("""
                    SELECT sw_hr.materialise_opening_police_work_rest_policy(%s,%s)
                """, (
                    chief_id,
                    "Initial Chief approval of the opening eight-hour duty shift and BP33 work/rest limits.",
                ))
                self.assertEqual(cur.fetchone()[0], "SWPS-POLICE-OPENING-8H")
                cur.execute("""
                    SELECT count(*)
                    FROM sw_hr.work_rest_policy_version policy
                    JOIN sw_core.simulation_event event
                      ON event.source_ref=policy.source_ref
                    JOIN sw_core.event_type event_type
                      ON event_type.event_type_id=event.event_type_id
                    WHERE policy.policy_ref='SWPS-POLICE-OPENING-8H'
                      AND event_type.event_code='HR_WORK_REST_POLICY_VERSION_RECORDED'
                      AND event.subject_kind='employment'
                      AND event.subject_id=policy.approved_by_person_id
                """)
                self.assertEqual(cur.fetchone()[0], 1)

                published = []
                expected_assignments = 0
                for unit_id in staffed_units:
                    delegate_id = delegates_by_unit[unit_id]
                    source_ref = f"BP08:OPENING:ROSTER:{unit_id}"
                    idempotency_key = source_ref
                    cur.execute("""
                        SELECT sw_police.create_bp08_opening_roster_plan(
                          %s,%s,%s,%s,%s,%s
                        )
                    """, (
                        unit_id,
                        delegate_id,
                        f"BP08-OPENING:{unit_id}:roster_submit",
                        "NPC Director creates the opening eight-hour roster from existing staffed substantive posts.",
                        source_ref,
                        idempotency_key,
                    ))
                    plan_id = cur.fetchone()[0]
                    cur.execute("""
                        SELECT COALESCE(sum(slot.required_count),0)
                        FROM sw_police.duty_roster_coverage_slot slot
                        JOIN sw_police.duty_shift_instance shift
                          ON shift.shift_instance_id=slot.shift_instance_id
                        WHERE shift.roster_plan_id=%s
                    """, (plan_id,))
                    expected_assignments += int(cur.fetchone()[0])
                    cur.execute("""
                        SELECT sw_police.publish_duty_roster_plan_automatically(
                          %s,%s,%s,%s,%s,%s,%s
                        )
                    """, (
                        plan_id,
                        delegate_id,
                        f"BP08-OPENING:{unit_id}:roster_submit",
                        f"BP08-OPENING:{unit_id}:roster_authorise",
                        f"BP08-OPENING:{unit_id}:roster_publish",
                        source_ref,
                        idempotency_key,
                    ))
                    published_plan_id = cur.fetchone()[0]
                    if published_plan_id is None:
                        cur.execute("""
                            SELECT slot.slot_ref,slot.required_count,
                                   count(candidate.personnel_id) AS candidate_count,
                                   count(candidate.personnel_id) FILTER (
                                     WHERE candidate.eligibility_state='eligible_for_controlled_assignment_only'
                                       AND NOT EXISTS (
                                         SELECT 1
                                         FROM sw_police.duty_roster_assignment existing_assignment
                                         JOIN sw_police.duty_shift_instance existing_shift
                                           ON existing_shift.shift_instance_id=existing_assignment.shift_instance_id
                                         WHERE existing_assignment.personnel_id=candidate.personnel_id
                                           AND existing_assignment.assignment_state='assigned'
                                           AND existing_assignment.effective_from_tick<shift.end_tick
                                           AND existing_assignment.effective_to_tick>shift.start_tick
                                       )
                                   ) AS eligible_unassigned_count,
                                   jsonb_agg(jsonb_build_object(
                                     'personnel_id',candidate.personnel_id,
                                     'qualification',candidate.qualification_state,
                                     'availability',candidate.employment_availability_state,
                                     'leave',candidate.leave_coverage_state,
                                     'work_rest',candidate.work_rest_state,
                                     'blockers',candidate.blocker_codes
                                   )) FILTER (WHERE candidate.personnel_id IS NOT NULL) AS candidate_diagnostics
                            FROM sw_police.duty_shift_instance shift
                            JOIN sw_police.duty_roster_coverage_slot slot
                              ON slot.shift_instance_id=shift.shift_instance_id
                            LEFT JOIN LATERAL sw_police.roster_slot_eligibility_at_tick(0) candidate
                              ON candidate.shift_instance_id=shift.shift_instance_id
                             AND candidate.coverage_slot_id=slot.coverage_slot_id
                            WHERE shift.roster_plan_id=%s
                            GROUP BY slot.coverage_slot_id,slot.slot_ref,slot.required_count,
                                     shift.start_tick,shift.end_tick
                            HAVING count(candidate.personnel_id) FILTER (
                              WHERE candidate.eligibility_state='eligible_for_controlled_assignment_only'
                                AND NOT EXISTS (
                                  SELECT 1
                                  FROM sw_police.duty_roster_assignment existing_assignment
                                  JOIN sw_police.duty_shift_instance existing_shift
                                    ON existing_shift.shift_instance_id=existing_assignment.shift_instance_id
                                  WHERE existing_assignment.personnel_id=candidate.personnel_id
                                    AND existing_assignment.assignment_state='assigned'
                                    AND existing_assignment.effective_from_tick<shift.end_tick
                                    AND existing_assignment.effective_to_tick>shift.start_tick
                                )
                            ) < slot.required_count
                            ORDER BY slot.slot_ref
                        """, (plan_id,))
                        blocked_slots = cur.fetchall()
                        self.fail(
                            f"NPC Director could not publish opening roster for {unit_id}; "
                            f"unfilled slots and eligibility blockers: {blocked_slots}"
                        )
                    self.assertEqual(published_plan_id, plan_id)
                    cur.execute("""
                        SELECT lifecycle_state
                        FROM sw_police.duty_roster_plan
                        WHERE roster_plan_id=%s
                    """, (plan_id,))
                    self.assertEqual(cur.fetchone()[0], "published")
                    cur.execute("""
                        SELECT count(*)
                        FROM sw_police.duty_roster_assignment assignment
                        JOIN sw_police.duty_shift_instance shift
                          ON shift.shift_instance_id=assignment.shift_instance_id
                        WHERE shift.roster_plan_id=%s
                          AND assignment.assignment_state='assigned'
                          AND assignment.effective_from_tick<=shift.start_tick
                          AND assignment.effective_to_tick>=shift.end_tick
                    """, (plan_id,))
                    assigned = int(cur.fetchone()[0])
                    self.assertGreater(assigned, 0)
                    published.append((unit_id, plan_id, assigned))

                self.assertEqual(len(published), len(staffed_units))
                self.assertEqual(len(published), 14)
                self.assertEqual(sum(row[2] for row in published), expected_assignments)
                self.assertEqual(expected_assignments, 370)
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.duty_roster_plan
                    WHERE plan_ref LIKE 'BP08-OPENING-%%'
                      AND unit_id = ANY(%s)
                """, (unstaffed_units,))
                self.assertEqual(cur.fetchone()[0], 0)

                cur.execute("""
                    SELECT sw_police.materialise_bp08_opening_geographic_responsibilities(
                      %s,%s,%s,%s
                    )
                """, (
                    chief_id,
                    "NPC Director allocates every active unit against the eight approved BP02 district boundaries.",
                    "BP08:OPENING:GEOGRAPHY:SW-GEO-V1",
                    "BP08:OPENING:GEOGRAPHY:SW-GEO-V1",
                ))
                self.assertEqual(cur.fetchone()[0], 236)
                cur.execute("""
                    SELECT count(*),
                           count(*) FILTER (WHERE responsibility_type='primary'),
                           count(*) FILTER (WHERE responsibility_type='support'),
                           count(DISTINCT unit_id),
                           count(DISTINCT canonical_area_ref)
                    FROM sw_police.unit_geographic_responsibility
                    WHERE lifecycle_state='active'
                      AND effective_from_tick=0
                      AND boundary_version='SW-GEO-V1'
                """)
                geography = cur.fetchone()
                self.assertEqual(geography, (236, 8, 228, 31, 8))
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.unit_geographic_responsibility
                    WHERE responsibility_type='primary'
                      AND unit_id='SWPS-UNIT-PATROL'
                      AND canonical_area_ref LIKE 'bp02:bp02_district:%'
                """)
                self.assertEqual(cur.fetchone()[0], 8)
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.unit_geographic_responsibility
                    WHERE unit_id IN ('SWPS-UNIT-PORT','SWPS-UNIT-MARITIME')
                      AND canonical_area_ref NOT IN (
                        'bp02:bp02_district:SW-D04',
                        'bp02:bp02_district:SW-D08'
                      )
                """)
                self.assertEqual(cur.fetchone()[0], 0)


if __name__ == "__main__":
    unittest.main()
