"""Attest and issue the opening 14-unit NPC deployment set using exact SQL writer types."""
from __future__ import annotations

import json
import os
import uuid

import psycopg

PACKAGE_REF = "SWPS-UNIT-BASELINE-OPERATIONAL-V1"
ACTOR_PREFIX = "officer-person:"
DEPLOYMENT_STATES = (
    ("proposed", "awaiting_approval"),
    ("awaiting_approval", "authorised"),
    ("authorised", "issued"),
    ("issued", "acknowledged"),
    ("acknowledged", "mobilising"),
    ("mobilising", "active"),
)


def main() -> None:
    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT current_database()")
            production = os.environ.get("SALTWATER_PRODUCTION_IMPORT_AUTHORIZED", "false").lower() == "true"
            expected_database = "neondb" if production else "saltwater_test"
            if cur.fetchone()[0] != expected_database:
                raise SystemExit(f"Refusing unit deployment materialisation outside {expected_database}")
            cur.execute("SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1")
            runtime = cur.fetchone()
            expected_runtime = (0, False, False, 0) if production else (2, True, False, 0)
            if runtime != expected_runtime:
                raise SystemExit(f"Opening unit deployment runtime baseline mismatch: {runtime} != {expected_runtime}")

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
                       role.substantive_position_appointment_id,person.person_id
                FROM sw_police.unit_command_roles_at_tick(0) role
                JOIN sw_police.personnel person
                  ON person.personnel_id=role.substantive_holder_personnel_id
                WHERE role.unit_id=ANY(%s)
                  AND role.command_role_code='UNIT_SUPERVISOR'
                  AND role.substantive_holder_personnel_id IS NOT NULL
                ORDER BY role.unit_id,role.substantive_position_appointment_id
            """, (unit_ids,))
            command_rows = cur.fetchall()
            commanders = {}
            for unit_id, personnel_id, appointment_id, person_id in command_rows:
                commanders.setdefault(unit_id, (personnel_id, appointment_id, person_id))

            # The Chief is the global command authority for support units that
            # have no dedicated sworn supervisor post in the approved establishment.
            cur.execute("""
                SELECT personnel.personnel_id,personnel.person_id,
                       appointment.position_appointment_id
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
                commanders.setdefault(unit_id, chief_row)
            if set(commanders) != set(unit_ids):
                raise SystemExit(f"Opening unit command authority does not cover all staffed units: {sorted(set(unit_ids)-set(commanders))}")

            cur.execute("""
                SELECT readiness.unit_id,readiness.dispatchable,
                       readiness.minimum_crew_size,profile.capability_codes
                FROM sw_police.unit_readiness readiness
                JOIN sw_police.unit_profile profile USING(unit_id)
                WHERE readiness.unit_id=ANY(%s)
                  AND profile.lifecycle_state='active'
                ORDER BY readiness.unit_id
            """, (unit_ids,))
            units = {row[0]: row[1:] for row in cur.fetchall()}
            if set(units) != set(unit_ids):
                raise SystemExit("Opening unit profile catalogue does not reconcile to the 14 staffed units")

            # Unit memberships are owned by the police domain owner. Capture the
            # authorised primary-member snapshot before switching to the command role.
            memberships_by_unit = {}
            for unit_id in unit_ids:
                cur.execute("""
                    SELECT membership_id
                    FROM sw_police.unit_membership
                    WHERE unit_id=%s
                      AND membership_type='primary'
                      AND effective_from_tick<=0
                      AND (planned_end_tick IS NULL OR planned_end_tick>=0)
                      AND (actual_end_tick IS NULL OR actual_end_tick>0)
                    ORDER BY membership_id
                """, (unit_id,))
                membership_ids = [row[0] for row in cur.fetchall()]
                if len(membership_ids) < units[unit_id][1]:
                    raise SystemExit(
                        f"{unit_id} has {len(membership_ids)} primary NPC members; "
                        f"minimum is {units[unit_id][1]}"
                    )
                memberships_by_unit[unit_id] = membership_ids

            cur.execute("SET ROLE sw_game_command")
            # Determine the five units whose staffing, supervision and capabilities
            # already pass, then record their opening available status through the
            # controlled unit-status writer before resource readiness is attested.
            cur.execute("""
                SELECT unit_id,minimum_crew_size,active_members,supervisory_members,
                       capability_qualification_readiness
                FROM sw_police.unit_readiness
                WHERE unit_id=ANY(%s) AND dispatchable=true
                ORDER BY unit_id
            """, (unit_ids,))
            candidate_readiness = cur.fetchall()
            readiness_candidates = [
                row[0] for row in candidate_readiness
                if row[2] >= row[1] and row[3] >= 1 and row[4] == "verified"
            ]
            if len(readiness_candidates) != 5:
                raise SystemExit(
                    "Expected five staffed and qualification-ready dispatch units before availability, "
                    f"found {readiness_candidates}"
                )

            for unit_id in readiness_candidates:
                personnel_id,appointment_id,person_id = commanders[unit_id]
                actor_ref = f"{ACTOR_PREFIX}{person_id}"
                source_ref = f"BP08:OPENING:UNIT-STATUS:{unit_id}:AVAILABLE"
                cur.execute("""
                    SELECT sw_police.record_unit_operational_status(
                        %s,'available',%s,%s,%s,0,%s,%s
                    )
                """, (
                    unit_id,actor_ref,str(appointment_id),
                    "Opening NPC staffing, supervision and capability checks passed; unit placed available.",
                    source_ref,source_ref
                ))
                cur.fetchone()

            cur.execute("""
                SELECT unit_id
                FROM sw_police.unit_readiness
                WHERE unit_id=ANY(%s)
                  AND dispatchable=true
                  AND staffing_eligible=true
                  AND operational_status='available'
                  AND capability_qualification_readiness='verified'
                ORDER BY unit_id
            """, (unit_ids,))
            readiness_units = [row[0] for row in cur.fetchall()]
            if len(readiness_units) != 5:
                raise SystemExit(f"Expected five available and qualification-ready dispatch units, found {readiness_units}")

            for unit_id in readiness_units:
                personnel_id, appointment_id, person_id = commanders[unit_id]
                actor_ref = f"{ACTOR_PREFIX}{person_id}"
                authority_ref = str(appointment_id)
                source_ref = f"BP08:OPENING:RESOURCE-READINESS:{unit_id}"
                idempotency_key = source_ref
                reason = (
                    "Opening baseline operational support package attested for this staffed dispatchable NPC unit; "
                    "the package is a simulation readiness flag, not an itemised real-world asset inventory."
                )
                cur.execute("""
                    SELECT sw_police.record_unit_resource_readiness(
                      %s,%s,%s,%s,%s,0,%s,%s
                    )
                """, (
                    unit_id, PACKAGE_REF, actor_ref, authority_ref, reason,
                    source_ref, idempotency_key,
                ))
                cur.fetchone()

            # The canonical unit profile is owned by the police domain owner.
            # Its read-only attributes were captured before SET ROLE sw_game_command;
            # do not broaden command-role table privileges just to re-read them here.
            for unit_id in unit_ids:
                dispatchable, minimum_crew, capabilities = units[unit_id]
                membership_ids = memberships_by_unit[unit_id]
                personnel_capabilities = list(capabilities) if unit_id in readiness_units else []
                personnel_id, appointment_id, person_id = commanders[unit_id]
                actor_ref = f"{ACTOR_PREFIX}{person_id}"
                authority_ref = str(appointment_id)
                deployment_type = "shift" if unit_id in readiness_units else "training_exercise"
                task_ref = f"BP08:OPENING:{'SHIFT' if dispatchable else 'SUPPORT-EXERCISE'}:{unit_id}"
                objective = (
                    f"Opening 8-hour operational shift for {unit_id}."
                    if dispatchable
                    else f"Opening support readiness exercise for {unit_id}."
                )
                deployment_id = uuid.uuid5(uuid.NAMESPACE_URL, f"saltwater:bp08:opening-deployment:{unit_id}")
                source_ref = f"BP08:OPENING:DEPLOYMENT:{unit_id}"
                idempotency_key = source_ref
                cur.execute("""
                    SELECT deployment_id,status,assigned_members,event_id
                    FROM sw_police.propose_unit_deployment_order(
                      %s,%s,%s,%s,NULL,%s,3::smallint,%s,%s,%s,%s,0::bigint,480::bigint,%s,%s
                    )
                """, (
                    deployment_id, unit_id, deployment_type, task_ref, objective,
                    membership_ids, personnel_capabilities, actor_ref, authority_ref,
                    source_ref, idempotency_key,
                ))
                created = cur.fetchone()
                if not created or created[1] not in ("proposed","active") or created[2] != len(membership_ids):
                    raise SystemExit(f"Deployment proposal did not reconcile for {unit_id}: {created}")

                for expected_status, resulting_status in DEPLOYMENT_STATES:
                    transition_source = f"{source_ref}:TRANSITION:{resulting_status.upper()}"
                    transition_key = transition_source
                    cur.execute("""
                        SELECT deployment_id,status,event_id
                        FROM sw_police.transition_bp08_unit_deployment_order(
                          %s,%s,%s,%s,%s,%s,%s,%s,0
                        )
                    """, (
                        deployment_id, expected_status, resulting_status,
                        actor_ref, authority_ref,
                        f"Opening command-authorised {deployment_type} deployment for {unit_id}.",
                        transition_source, transition_key,
                    ))
                    transitioned = cur.fetchone()
                    if not transitioned or transitioned[1] != resulting_status:
                        raise SystemExit(f"Deployment transition {expected_status}->{resulting_status} failed for {unit_id}: {transitioned}")

            cur.execute("RESET ROLE")

            cur.execute("""
                SELECT count(*),count(DISTINCT unit_id)
                FROM sw_police.unit_resource_readiness
                WHERE resource_package_ref=%s
                  AND source_ref LIKE 'BP08:OPENING:RESOURCE-READINESS:%%'
                  AND effective_from_tick=0
                  AND readiness_state='verified_ready'
            """, (PACKAGE_REF,))
            resource_count, resource_units = cur.fetchone()
            if resource_count != 5 or resource_units != 5:
                raise SystemExit(f"Expected five unique dispatch-unit readiness attestations, found {resource_count}/{resource_units}")

            cur.execute("""
                SELECT count(*),count(*) FILTER (WHERE status='active'),
                       count(DISTINCT unit_id)
                FROM sw_police.unit_deployment
                WHERE source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%'
            """)
            deployment_count, active_count, deployed_units = cur.fetchone()
            if (deployment_count, active_count, deployed_units) != (14,14,14):
                raise SystemExit(f"Expected 14 unique active opening deployments, got {deployment_count}/{active_count}/{deployed_units}")

            cur.execute("""
                SELECT count(*),count(DISTINCT member.membership_id)
                FROM sw_police.unit_deployment_member member
                JOIN sw_police.unit_deployment deployment USING(deployment_id)
                WHERE deployment.source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%'
            """)
            deployment_members, distinct_members = cur.fetchone()
            if deployment_members != 384 or distinct_members != 384:
                raise SystemExit(f"Expected 384 unique primary members deployed, got {deployment_members}/{distinct_members}")

            cur.execute("""
                SELECT count(*) FROM sw_police.unit_readiness
                WHERE unit_id=ANY(%s) AND dispatchable=true AND dispatch_eligible=true
            """, (unit_ids,))
            dispatch_eligible = cur.fetchone()[0]
            if dispatch_eligible != 5:
                raise SystemExit(f"Expected five fully dispatch-eligible staffed units, found {dispatch_eligible}")

        conn.commit()

    print(json.dumps({
        "status": "passed",
        "opening_units": 14,
        "resource_readiness_attestations": 5,
        "active_deployments": 14,
        "dispatchable_shift_deployments": 5,
        "support_training_deployments": 9,
        "deployed_primary_members": 384,
        "world_tick": 0,
        "production_write": production,
    }, sort_keys=True))


if __name__ == "__main__":
    main()
