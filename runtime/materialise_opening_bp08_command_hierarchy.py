"""Materialise the opening BP08 command hierarchy from existing progression-pool NPCs."""
from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

import psycopg

ROOT = Path(__file__).resolve().parents[1]
ALLOCATION_PATH = ROOT / "data/people/saltwater-opening-police-initial-staffing-allocation-v1.json"
PERSON_PATH = ROOT / "data/people/saltwater-opening-police-person-seed-v1.json"
ACTOR_REF = "domain:opening-establishment"
CHIEF_TERM_ACTOR = "SWPS:BP05:CHIEF-TERM-SYSTEM"
CHIEF_TERM_AUTHORITY = "BP05:OPENING-CHIEF-TERM-POLICY-V1"
PROGRESSION_POLICY = {
    "SWPSEED-000001": "DEPUTY_CHIEF",
    "SWPSEED-000003": "DEPUTY_CHIEF",
    "SWPSEED-000009": "ASSISTANT_CHIEF",
    "SWPSEED-000022": "ASSISTANT_CHIEF",
}


def read_json(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> None:
    database_url = os.environ["DATABASE_URL"]
    allocation = read_json(ALLOCATION_PATH)["records"]
    people = {r["candidate_ref"]: r for r in read_json(PERSON_PATH)["records"]}
    progression_pool = sorted(
        (r for r in allocation if r["allocation_role"] == "progression_pool"),
        key=lambda r: r["candidate_ref"],
    )
    if len(progression_pool) != 110:
        raise SystemExit(f"Expected 110 progression-pool candidates, found {len(progression_pool)}")
    command_refs = [r["candidate_ref"] for r in progression_pool[:18]]
    if command_refs[:4] != list(PROGRESSION_POLICY):
        raise SystemExit(f"Opening command candidate order changed: {command_refs[:4]}")

    with psycopg.connect(database_url) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT current_database()")
            production = os.environ.get("SALTWATER_PRODUCTION_IMPORT_AUTHORIZED", "false").lower() == "true"
            expected_database = "neondb" if production else "saltwater_test"
            if cur.fetchone()[0] != expected_database:
                raise SystemExit(f"Refusing command hierarchy materialisation outside {expected_database}")
            cur.execute("SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1")
            runtime = cur.fetchone()
            expected_runtime = (0, False, False, 0) if production else (2, True, False, 0)
            if runtime != expected_runtime:
                raise SystemExit(f"Opening command hierarchy runtime baseline mismatch: {runtime} != {expected_runtime}")

            cur.execute("""
                SELECT candidate_ref,personnel_id
                FROM sw_police.opening_personnel_cohort_member
                WHERE cohort_code='OPENING-POLICE-500'
            """)
            cohort = {ref: personnel_id for ref, personnel_id in cur.fetchall()}
            if len(cohort) != 500 or not set(command_refs).issubset(cohort):
                raise SystemExit("Opening command candidates do not reconcile to the 500-person cohort")

            ranks: dict[str, tuple[str, str]] = {}
            for ref in command_refs:
                cur.execute("""
                    SELECT rank.rank_code,rank.decision_ref
                    FROM sw_police.career_rank_assignment rank
                    JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
                    WHERE member.candidate_ref=%s
                      AND rank.effective_from_tick<=0
                      AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0)
                    ORDER BY rank.effective_from_tick DESC,rank.career_rank_assignment_id DESC
                    LIMIT 1
                """, (ref,))
                row = cur.fetchone()
                expected_rank = PROGRESSION_POLICY.get(ref, "SERGEANT")
                if not row or row[0] != expected_rank:
                    raise SystemExit(f"Rank progression mismatch for {ref}: expected {expected_rank}, got {row}")
                ranks[ref] = (row[0], row[1])

            cur.execute("SET ROLE sw_police_owner")
            cur.execute("SELECT sw_runtime.anniversary_tick(0::bigint,5)")
            term_end_exclusive = cur.fetchone()[0]
            cur.execute("RESET ROLE")
            if not isinstance(term_end_exclusive, int) or term_end_exclusive <= 0:
                raise SystemExit("Five-calendar-year Chief term boundary could not be resolved")

            # Resolve exactly one canonical Chief, Deputy Chief and two Assistant Chief posts.
            cur.execute("""
                SELECT post.post_id,position.position_code
                FROM sw_police.authorised_post post
                JOIN sw_police.position_definition position USING(position_id)
                WHERE post.component_id='SWPS-DIV-EXEC'
                  AND position.position_code IN (
                    'CHIEF_OF_POLICE','DEPUTY_CHIEF','ASSISTANT_CHIEF'
                  )
                ORDER BY position.position_code,post.post_id
            """)
            exec_rows = cur.fetchall()
            exec_posts: dict[str, list[str]] = {}
            for post_id, code in exec_rows:
                exec_posts.setdefault(code, []).append(post_id)
            if len(exec_posts.get("CHIEF_OF_POLICE", [])) != 1 or len(exec_posts.get("DEPUTY_CHIEF", [])) != 1 or len(exec_posts.get("ASSISTANT_CHIEF", [])) != 2:
                raise SystemExit(f"Executive post set is incomplete or duplicated: {exec_posts}")

            executive_assignments = [
                ("SWPSEED-000001", exec_posts["CHIEF_OF_POLICE"][0], term_end_exclusive - 1),
                ("SWPSEED-000003", exec_posts["DEPUTY_CHIEF"][0], None),
                ("SWPSEED-000009", exec_posts["ASSISTANT_CHIEF"][0], None),
                ("SWPSEED-000022", exec_posts["ASSISTANT_CHIEF"][1], None),
            ]

            # Resolve one substantive Unit Supervisor post for every unit in the 370-post opening allocation.
            cur.execute("""
                SELECT DISTINCT unit_id
                FROM sw_police.opening_personnel_allocation
                WHERE cohort_code='OPENING-POLICE-500'
                  AND allocation_role='unit_post'
                  AND unit_id IS NOT NULL
                ORDER BY unit_id
            """)
            unit_ids = [r[0] for r in cur.fetchall()]
            if len(unit_ids) != 14:
                raise SystemExit(f"Expected 14 staffed opening units, found {len(unit_ids)}")

            supervisor_refs = [r["candidate_ref"] for r in progression_pool[4:18]]
            if len(supervisor_refs) != 14:
                raise SystemExit("Opening unit supervisor progression cohort must contain 14 NPCs")

            # The approved BP05 establishment has supervisor posts in 11 of the 14
            # opening units. The three support units without sworn supervisor posts
            # remain under the Chief's direct command; do not fabricate duplicate posts.
            cur.execute("""
                SELECT post.component_id,post.post_id
                FROM sw_police.authorised_post post
                JOIN sw_police.position_definition position USING(position_id)
                WHERE post.component_id=ANY(%s)
                  AND position.position_code='UNIT_SUPERVISOR'
                  AND (
                    sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant'
                    OR EXISTS(
                      SELECT 1 FROM sw_police.career_post_appointment existing
                      WHERE existing.post_id=post.post_id
                        AND existing.source_ref LIKE 'BP07:OPENING:UNIT-SUPERVISOR:%%'
                        AND existing.appointment_type='substantive'
                        AND existing.effective_from_tick<=0
                        AND (existing.effective_to_tick IS NULL OR existing.effective_to_tick>=0)
                    )
                  )
                ORDER BY post.component_id,post.post_id
            """, (unit_ids,))
            available_supervisor_posts = cur.fetchall()
            posts_by_unit: dict[str, list[str]] = {}
            for unit_id, post_id in available_supervisor_posts:
                posts_by_unit.setdefault(unit_id, []).append(post_id)
            if len(posts_by_unit) != 11:
                raise SystemExit(
                    f"Expected authorised Unit Supervisor posts in 11 opening units; "
                    f"found {len(posts_by_unit)}: {sorted(posts_by_unit)}"
                )

            supervisor_post_assignments: list[tuple[str,str]] = [
                (unit_id, post_ids[0]) for unit_id,post_ids in sorted(posts_by_unit.items())
            ]
            # Three additional supervisors are assigned to the largest staffed
            # units that already have spare authorised supervisor posts.
            for unit_id in ("SWPS-UNIT-PATROL","SWPS-UNIT-GENINV","SWPS-UNIT-CALLTAKE"):
                if len(supervisor_post_assignments) >= 14:
                    break
                post_ids = posts_by_unit.get(unit_id, [])
                for post_id in post_ids[1:]:
                    supervisor_post_assignments.append((unit_id,post_id))
                    if len(supervisor_post_assignments) == 14:
                        break
            if len(supervisor_post_assignments) != 14:
                raise SystemExit(
                    f"Expected 14 vacant authorised Unit Supervisor posts across the 11 commandable units; "
                    f"found {len(supervisor_post_assignments)}"
                )

            cur.execute("SET ROLE sw_game_command")

            appointment_ids: dict[str, str] = {}
            for candidate_ref, post_id, effective_to_tick in executive_assignments:
                personnel_id = cohort[candidate_ref]
                decision_ref = ranks[candidate_ref][1]
                source_ref = f"BP07:OPENING:EXECUTIVE-APPOINTMENT:{candidate_ref}"
                idempotency_key = f"BP07:OPENING:EXECUTIVE-APPOINTMENT:{candidate_ref}"
                reason = (
                    f"Opening command appointment for existing NPC {people[candidate_ref]['given_name']} "
                    f"{people[candidate_ref]['family_name']} following verified sequential rank progression."
                )
                cur.execute("""
                    SELECT sw_police.appoint_npc_to_authorised_post(
                      %s,%s,0,%s,%s,%s,%s,%s,%s
                    )
                """, (
                    personnel_id, post_id, effective_to_tick, ACTOR_REF, decision_ref,
                    reason, source_ref, idempotency_key,
                ))
                appointment_ids[candidate_ref] = cur.fetchone()[0]

            chief_appointment_id = appointment_ids["SWPSEED-000001"]
            cur.execute("""
                SELECT sw_police.record_initial_chief_term(
                  %s,%s,%s,%s,%s,%s,%s
                )
            """, (
                cohort["SWPSEED-000001"], chief_appointment_id, CHIEF_TERM_ACTOR,
                CHIEF_TERM_AUTHORITY,
                "Initial five-calendar-year Chief of Police term for the player-approved opening NPC Chief; one renewal maximum and 35-year service retirement remain enforced.",
                "BP05:OPENING:CHIEF-TERM:MAYA-PRIYA-BENNETT",
                "BP05:OPENING:CHIEF-TERM:MAYA-PRIYA-BENNETT",
            ))
            chief_term_id = cur.fetchone()[0]

            for (unit_id,post_id),candidate_ref in zip(supervisor_post_assignments, supervisor_refs, strict=True):
                personnel_id = cohort[candidate_ref]
                decision_ref = ranks[candidate_ref][1]
                source_ref = f"BP07:OPENING:UNIT-SUPERVISOR:{unit_id}:{candidate_ref}"
                idempotency_key = f"BP07:OPENING:UNIT-SUPERVISOR:{unit_id}:{candidate_ref}"
                reason = f"Opening substantive Unit Supervisor appointment for {unit_id} following verified Sergeant progression."
                cur.execute("""
                    SELECT sw_police.appoint_npc_to_authorised_post(
                      %s,%s,0,NULL,%s,%s,%s,%s,%s
                    )
                """, (
                    personnel_id, post_id, ACTOR_REF, decision_ref, reason,
                    source_ref, idempotency_key,
                ))
                appointment_ids[candidate_ref] = str(cur.fetchone()[0])

            cur.execute("RESET ROLE")

            cur.execute("""
                SELECT count(*) FROM sw_police.career_post_appointment
                WHERE source_ref LIKE 'BP07:OPENING:EXECUTIVE-APPOINTMENT:%'
                   OR source_ref LIKE 'BP07:OPENING:UNIT-SUPERVISOR:%'
            """)
            command_appointments = cur.fetchone()[0]
            if command_appointments != 18:
                raise SystemExit(f"Expected 18 opening command appointments, found {command_appointments}")

            cur.execute("""
                SELECT count(DISTINCT membership.personnel_id)
                FROM sw_police.unit_membership membership
                JOIN sw_police.opening_personnel_cohort_member cohort USING(personnel_id)
                WHERE cohort.cohort_code='OPENING-POLICE-500'
                  AND membership.membership_type='primary'
                  AND membership.effective_from_tick=0
            """)
            memberships = cur.fetchone()[0]
            if memberships != 384:
                raise SystemExit(f"Expected 384 primary unit memberships after 14 supervisor appointments, found {memberships}")

            cur.execute("""
                SELECT count(*) FROM sw_police.unit_command_roles_at_tick(0)
                WHERE unit_id=ANY(%s)
                  AND substantive_holder_personnel_id IS NOT NULL
            """, (unit_ids,))
            unit_command_roles = cur.fetchone()[0]
            if unit_command_roles < 14:
                raise SystemExit(f"Expected at least 14 substantive unit command roles, found {unit_command_roles}")

            cur.execute("""
                SELECT count(*) FROM sw_police.chief_term
                WHERE term_id=%s AND personnel_id=%s
                  AND starts_at_tick=0 AND ends_at_tick_exclusive=%s
                  AND term_number=1 AND renewal_of_term_id IS NULL
            """, (chief_term_id, cohort["SWPSEED-000001"], term_end_exclusive))
            if cur.fetchone()[0] != 1:
                raise SystemExit("Initial Chief term did not persist with the exact five-calendar-year boundary")

            cur.execute("""
                SELECT count(*) FROM sw_police.career_post_appointment a
                JOIN sw_police.opening_personnel_cohort_member c USING(personnel_id)
                WHERE c.cohort_code='OPENING-POLICE-500'
                  AND a.appointment_type='substantive'
                  AND a.effective_from_tick<=0
                  AND (a.effective_to_tick IS NULL OR a.effective_to_tick>=0)
                  AND a.personnel_id IN (SELECT personnel_id FROM sw_police.opening_personnel_cohort_member WHERE candidate_ref=ANY(%s))
            """, (command_refs,))
            if cur.fetchone()[0] != 18:
                raise SystemExit("Opening command cohort does not have exactly one substantive post appointment per selected NPC")

        conn.commit()

    print(json.dumps({
        "status": "passed",
        "command_appointments": 18,
        "unit_supervisor_appointments": 14,
        "executive_appointments": 4,
        "chief": "Maya Priya Bennett",
        "deputy_chief": "Jin Kavi Turner",
        "assistant_chiefs": ["Joseph Arielle Wright", "Adrian Rafi Boateng"],
        "chief_term_years": 5,
        "chief_term_end_tick_exclusive": term_end_exclusive,
        "chief_term_id": str(chief_term_id),
        "primary_unit_memberships": 384,
        "world_tick": 0,
        "production_write": production,
    }, sort_keys=True))


if __name__ == "__main__":
    main()
