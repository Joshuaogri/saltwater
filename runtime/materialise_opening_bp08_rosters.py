"""Create and publish the 14 opening NPC unit rosters with full eligible coverage."""
from __future__ import annotations

import json
import os
import uuid

import psycopg


def main() -> None:
    production = os.environ.get("SALTWATER_PRODUCTION_IMPORT_AUTHORIZED", "false").lower() == "true"
    expected_database = "neondb" if production else "saltwater_test"
    expected_runtime = (0, False, False, 0) if production else (2, True, False, 0)

    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT current_database()")
            database_name = cur.fetchone()[0]
            if database_name != expected_database:
                raise SystemExit(f"Refusing BP08 roster materialisation outside {expected_database}: {database_name}")
            cur.execute("SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1")
            runtime = cur.fetchone()
            if runtime != expected_runtime:
                raise SystemExit(f"BP08 roster runtime baseline mismatch: {runtime} != {expected_runtime}")

            cur.execute("""
                SELECT personnel_id FROM sw_police.opening_personnel_cohort_member
                WHERE cohort_code='OPENING-POLICE-500' AND candidate_ref='SWPSEED-000001'
            """)
            chief_row = cur.fetchone()
            if not chief_row:
                raise SystemExit("Opening Chief NPC is missing from the canonical 500-person cohort")
            chief_personnel_id = chief_row[0]

            cur.execute("""
                SELECT DISTINCT unit_id
                FROM sw_police.opening_personnel_allocation
                WHERE cohort_code='OPENING-POLICE-500'
                  AND allocation_role='unit_post'
                  AND unit_id IS NOT NULL
                ORDER BY unit_id
            """)
            unit_ids = [row[0] for row in cur.fetchall()]
            if len(unit_ids) != 14:
                raise SystemExit(f"Expected 14 staffed opening units, found {len(unit_ids)}")

            cur.execute("""
                SELECT role.unit_id,role.substantive_holder_personnel_id,
                       role.substantive_position_appointment_id::text
                FROM sw_police.unit_command_roles_at_tick(0) role
                WHERE role.unit_id=ANY(%s)
                  AND role.command_role_code='UNIT_SUPERVISOR'
                  AND role.substantive_holder_personnel_id IS NOT NULL
                ORDER BY role.unit_id,role.command_post_id
            """, (unit_ids,))
            local_command_rows = cur.fetchall()
            commanders = {}
            for unit_id,personnel_id,authority_ref in local_command_rows:
                commanders.setdefault(unit_id,(personnel_id,authority_ref))

            # Custody, Records and Recruitment have no dedicated sworn supervisor
            # post in the approved BP05 establishment. The Chief retains direct
            # executive oversight for those units.
            cur.execute("""
                SELECT personnel.personnel_id,appointment.position_appointment_id::text
                FROM sw_police.opening_personnel_cohort_member member
                JOIN sw_police.personnel personnel USING(personnel_id)
                JOIN sw_police.career_post_appointment appointment
                  ON appointment.personnel_id=personnel.personnel_id
                WHERE member.cohort_code='OPENING-POLICE-500'
                  AND member.candidate_ref='SWPSEED-000001'
                  AND appointment.source_ref='BP07:OPENING:EXECUTIVE-APPOINTMENT:SWPSEED-000001'
                  AND appointment.appointment_type='substantive'
                  AND appointment.effective_from_tick<=0
                  AND (appointment.effective_to_tick IS NULL OR appointment.effective_to_tick>=0)
            """)
            chief_row = cur.fetchone()
            if not chief_row:
                raise SystemExit("The appointed opening Chief has no current substantive executive appointment")
            for unit_id in unit_ids:
                commanders.setdefault(unit_id,(chief_row[0],chief_row[1]))

            if set(commanders) != set(unit_ids):
                raise SystemExit(f"Opening unit command authority does not cover all 14 staffed units: {sorted(set(unit_ids)-set(commanders))}")
            command_rows = [(unit_id,commanders[unit_id][0],commanders[unit_id][1]) for unit_id in unit_ids]

            cur.execute("SET ROLE sw_game_command")
            cur.execute("""
                SELECT DISTINCT personnel_id
                FROM sw_police.duty_roster_assignment
                WHERE assignment_state='assigned'
                  AND effective_from_tick<480
                  AND effective_to_tick>0
            """)
            assigned_personnel = {row[0] for row in cur.fetchall()}
            total_required = 0
            total_assigned = 0
            published = 0

            for unit_id, actor_personnel_id, authority_ref in command_rows:
                source_ref = f"BP08:OPENING:ROSTER:{unit_id}"
                plan_id = cur.execute("""
                    SELECT sw_police.create_bp08_opening_roster_plan(
                      %s,%s,%s,'SWPS-POLICE-OPENING-8H',1,%s,%s
                    )
                """, (unit_id, actor_personnel_id, authority_ref, source_ref, source_ref)).fetchone()[0]

                cur.execute("""
                    SELECT sw_police.transition_duty_roster_plan(
                      %s,'submit',%s,%s,NULL,%s,%s,%s
                    )
                """, (
                    plan_id, actor_personnel_id, authority_ref,
                    f"Submit opening eight-hour NPC duty roster for {unit_id}.",
                    f"{source_ref}:SUBMIT", f"{source_ref}:SUBMIT",
                ))
                cur.execute("""
                    SELECT sw_police.transition_duty_roster_plan(
                      %s,'authorise',%s,%s,%s,%s,%s,%s
                    )
                """, (
                    plan_id, actor_personnel_id, authority_ref,
                    f"BP08:OPENING:ROSTER:APPROVAL:{unit_id}",
                    f"Authorise opening eight-hour NPC duty roster for {unit_id} under the Chief-approved BP33 work/rest policy.",
                    f"{source_ref}:AUTHORISE", f"{source_ref}:AUTHORISE",
                ))

                cur.execute("""
                    SELECT shift.shift_instance_id,shift.start_tick,shift.end_tick,
                           slot.coverage_slot_id,slot.required_count
                    FROM sw_police.duty_shift_instance shift
                    JOIN sw_police.duty_roster_coverage_slot slot USING(shift_instance_id)
                    WHERE shift.roster_plan_id=%s
                    ORDER BY slot.coverage_slot_id
                """, (plan_id,))
                slots = cur.fetchall()
                if not slots:
                    raise SystemExit(f"Opening roster {unit_id} has no coverage slots")
                shift_id, start_tick, end_tick = slots[0][:3]
                if any(row[0] != shift_id or row[1] != start_tick or row[2] != end_tick for row in slots):
                    raise SystemExit(f"Opening roster {unit_id} must have one consistent opening shift")

                slot_ids = [row[3] for row in slots]
                cur.execute("""
                    SELECT coverage_slot_id,count(*)::integer
                    FROM sw_police.duty_roster_assignment
                    WHERE coverage_slot_id=ANY(%s)
                      AND assignment_state='assigned'
                      AND effective_from_tick<=%s AND effective_to_tick>=%s
                    GROUP BY coverage_slot_id
                """, (slot_ids,start_tick,end_tick))
                already_assigned_by_slot = dict(cur.fetchall())

                cur.execute("""
                    SELECT coverage_slot_id,personnel_id
                    FROM sw_police.roster_slot_eligibility_at_tick(0)
                    WHERE shift_instance_id=%s
                      AND eligibility_state='eligible_for_controlled_assignment_only'
                    ORDER BY coverage_slot_id,personnel_id
                """, (shift_id,))
                eligible_by_slot = {}
                for eligible_slot_id,eligible_personnel_id in cur.fetchall():
                    eligible_by_slot.setdefault(eligible_slot_id,[]).append(eligible_personnel_id)

                for shift_id, start_tick, end_tick, slot_id, required_count in slots:
                    already_assigned = already_assigned_by_slot.get(slot_id,0)
                    if already_assigned > required_count:
                        raise SystemExit(f"Roster slot {slot_id} is overfilled: {already_assigned}/{required_count}")
                    needed = required_count - already_assigned
                    if needed:
                        candidates = [
                            personnel_id for personnel_id in eligible_by_slot.get(slot_id,[])
                            if personnel_id not in assigned_personnel
                        ][:needed]
                        if len(candidates) != needed:
                            cur.execute("""
                                SELECT slot.slot_ref,shift.unit_id,slot.position_id,
                                       slot.duty_function_code,slot.required_count
                                FROM sw_police.duty_roster_coverage_slot slot
                                JOIN sw_police.duty_shift_instance shift USING(shift_instance_id)
                                WHERE slot.coverage_slot_id=%s
                            """, (slot_id,))
                            slot_detail = cur.fetchone()
                            cur.execute("""
                                SELECT personnel_id,qualification_state,membership_state,
                                       employment_availability_state,leave_coverage_state,
                                       work_rest_state,eligibility_state,blocker_codes
                                FROM sw_police.roster_slot_eligibility_at_tick(0)
                                WHERE coverage_slot_id=%s
                                ORDER BY personnel_id
                            """, (slot_id,))
                            eligibility_detail = cur.fetchall()
                            cur.execute("""
                                SELECT personnel_id,position_code,rank_order,qualification_state,
                                       membership_state,employment_availability_state,candidate_state
                                FROM sw_police.roster_slot_npc_candidates_at_tick(0)
                                WHERE coverage_slot_id=%s
                                ORDER BY personnel_id
                            """, (slot_id,))
                            candidate_detail = cur.fetchall()

                            raw_post_detail = []
                            assigned_post_candidates = []
                            if os.environ.get("SALTWATER_ENV") == "saltwater_test":
                                # Inspect the underlying assigned posts and effective records
                                # with the owner role so a blocked projection can be diagnosed.
                                cur.execute("SET ROLE sw_police_owner")
                                cur.execute("""
                                SELECT post.post_id,post.post_status,
                                       sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL),
                                       appointment.personnel_id,personnel.dossier_state,
                                       personnel.identity_link_state,career.career_status,career.started_tick,
                                       service.service_state,membership.membership_type,
                                       membership.effective_from_tick,membership.planned_end_tick,
                                       membership.actual_end_tick,rank_data.rank_count,
                                       rank_data.rank_code,rank_data.rank_order
                                FROM sw_police.authorised_post post
                                JOIN sw_police.position_definition position
                                  ON position.position_id=post.position_id
                                LEFT JOIN LATERAL (
                                  SELECT a.* FROM sw_police.career_post_appointment a
                                  WHERE a.post_id=post.post_id AND a.appointment_type='substantive'
                                    AND a.effective_from_tick<=0
                                    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=0)
                                  ORDER BY a.effective_from_tick DESC,a.position_appointment_id
                                  LIMIT 1
                                ) appointment ON true
                                LEFT JOIN sw_police.personnel personnel
                                  ON personnel.personnel_id=appointment.personnel_id
                                LEFT JOIN sw_police.career_episode career
                                  ON career.career_id=appointment.career_id
                                 AND career.personnel_id=appointment.personnel_id
                                LEFT JOIN LATERAL sw_police.personnel_service_at_tick(personnel.personnel_id,0) service
                                  ON true
                                LEFT JOIN sw_police.unit_membership membership
                                  ON membership.position_appointment_id=appointment.position_appointment_id
                                 AND membership.unit_id=%s
                                 AND membership.effective_from_tick<=0
                                 AND (membership.planned_end_tick IS NULL OR membership.planned_end_tick>=0)
                                 AND (membership.actual_end_tick IS NULL OR membership.actual_end_tick>0)
                                LEFT JOIN LATERAL (
                                  SELECT count(*)::integer AS rank_count,
                                         (array_agg(a.rank_code ORDER BY a.effective_from_tick DESC))[1] AS rank_code,
                                         (array_agg(r.rank_order ORDER BY a.effective_from_tick DESC))[1]::smallint AS rank_order
                                  FROM sw_police.career_rank_assignment a
                                  JOIN sw_police.rank_definition r ON r.rank_code=a.rank_code
                                  WHERE a.personnel_id=appointment.personnel_id
                                    AND a.career_id=appointment.career_id
                                    AND a.assignment_type='substantive'
                                    AND a.effective_from_tick<=0
                                    AND (a.effective_to_tick IS NULL OR a.effective_to_tick>0)
                                ) rank_data ON true
                                WHERE post.component_id=%s AND post.position_id=%s
                                ORDER BY post.post_id
                                """, (slot_detail[1],slot_detail[1],slot_detail[2]))
                                raw_post_detail = cur.fetchall()
                                cur.execute("""
                                    SELECT * FROM sw_police.unit_assigned_post_qualification_candidates_at_tick(0)
                                    WHERE unit_id=%s
                                      AND post_id IN (
                                        SELECT post_id FROM sw_police.authorised_post
                                        WHERE component_id=%s AND position_id=%s
                                      )
                                    ORDER BY post_id
                                """, (slot_detail[1],slot_detail[1],slot_detail[2]))
                                assigned_post_candidates = cur.fetchall()
                            raise SystemExit(
                                f"Roster slot {slot_id} ({slot_detail}) cannot be fully covered: "
                                f"needed {needed}, eligible unique NPCs {len(candidates)}; "
                                f"eligibility={eligibility_detail}; candidates={candidate_detail}; "
                                f"raw_posts={raw_post_detail}; assigned_post_candidates={assigned_post_candidates}"
                            )
                        for personnel_id in candidates:
                            assignment_ref = f"BP08:OPENING:ROSTER-ASSIGNMENT:{unit_id}:{slot_id}:{personnel_id}"
                            assignment_key = f"BP08:ROSTER-ASSIGNMENT:{uuid.uuid5(uuid.NAMESPACE_URL, assignment_ref)}"
                            cur.execute("""
                                SELECT sw_police.assign_npc_to_roster_slot(
                                  %s,%s,%s,%s,%s,%s,%s,%s
                                )
                            """, (
                                shift_id, slot_id, personnel_id, actor_personnel_id,
                                authority_ref,
                                f"Opening eight-hour NPC duty assignment for {unit_id}; verified full-shift eligibility and work/rest compliance.",
                                assignment_ref, assignment_key,
                            ))
                            cur.fetchone()
                            assigned_personnel.add(personnel_id)
                            already_assigned_by_slot[slot_id] = already_assigned_by_slot.get(slot_id,0)+1
                    total_required += required_count

                cur.execute("""
                    SELECT sw_police.transition_duty_roster_plan(
                      %s,'publish',%s,%s,NULL,%s,%s,%s
                    )
                """, (
                    plan_id, actor_personnel_id, authority_ref,
                    f"Publish fully covered opening NPC duty roster for {unit_id}.",
                    f"{source_ref}:PUBLISH", f"{source_ref}:PUBLISH",
                ))
                published += 1

            cur.execute("RESET ROLE")
            cur.execute("""
                SELECT count(*),count(DISTINCT unit_id)
                FROM sw_police.duty_roster_plan
                WHERE source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
                  AND lifecycle_state='published'
            """)
            published_plans, published_units = cur.fetchone()
            cur.execute("""
                SELECT count(*),count(DISTINCT personnel_id),
                       count(*) FILTER (WHERE assignment_state='assigned')
                FROM sw_police.duty_roster_assignment
                WHERE source_ref LIKE 'BP08:OPENING:ROSTER-ASSIGNMENT:%'
            """)
            total_assignments, distinct_people, active_assignments = cur.fetchone()
            cur.execute("""
                SELECT COALESCE(sum(slot.required_count),0),
                       count(*) FILTER (WHERE slot_filled.assigned_count=slot.required_count)
                FROM sw_police.duty_roster_coverage_slot slot
                JOIN sw_police.duty_shift_instance shift USING(shift_instance_id)
                JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
                LEFT JOIN LATERAL (
                  SELECT count(*)::integer AS assigned_count
                  FROM sw_police.duty_roster_assignment assignment
                  WHERE assignment.coverage_slot_id=slot.coverage_slot_id
                    AND assignment.assignment_state='assigned'
                    AND assignment.effective_from_tick<=shift.start_tick
                    AND assignment.effective_to_tick>=shift.end_tick
                ) slot_filled ON true
                WHERE plan.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
                  AND plan.lifecycle_state='published'
            """)
            verified_required, fully_covered_slots = cur.fetchone()
            cur.execute("""
                SELECT count(*) FROM sw_police.duty_roster_coverage_slot slot
                JOIN sw_police.duty_shift_instance shift USING(shift_instance_id)
                JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
                WHERE plan.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
                  AND plan.lifecycle_state='published'
            """)
            slot_count = cur.fetchone()[0]
            cur.execute("""
                SELECT count(*) FROM sw_police.duty_roster_coverage_slot slot
                JOIN sw_police.duty_shift_instance shift USING(shift_instance_id)
                JOIN sw_police.duty_roster_plan plan USING(roster_plan_id)
                WHERE plan.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%'
                  AND plan.lifecycle_state='published'
                  AND (SELECT count(*) FROM sw_police.duty_roster_assignment assignment
                       WHERE assignment.coverage_slot_id=slot.coverage_slot_id
                         AND assignment.assignment_state='assigned'
                         AND assignment.effective_from_tick<=shift.start_tick
                         AND assignment.effective_to_tick>=shift.end_tick)=slot.required_count
            """)
            fully_covered_slots = cur.fetchone()[0]

            if (published, published_plans, published_units) != (14,14,14):
                raise SystemExit(f"Expected 14 published opening rosters, got {published}/{published_plans}/{published_units}")
            if total_assignments != verified_required or active_assignments != verified_required or distinct_people != verified_required:
                raise SystemExit(
                    f"Opening roster assignment reconciliation mismatch: "
                    f"assignments={total_assignments}, active={active_assignments}, people={distinct_people}, "
                    f"required={verified_required}"
                )
            if slot_count == 0 or fully_covered_slots != slot_count:
                raise SystemExit(f"Opening roster has unfilled coverage slots: {fully_covered_slots}/{slot_count}")

        conn.commit()

    print(json.dumps({
        "status": "passed",
        "published_opening_unit_rosters": 14,
        "fully_covered_slots": slot_count,
        "npc_roster_assignments": total_assignments,
        "unique_assigned_npcs": distinct_people,
        "required_coverage": verified_required,
        "chief_personnel_id": str(chief_personnel_id),
        "world_tick": 0,
        "production_write": production,
    }, sort_keys=True))


if __name__ == "__main__":
    main()
