"""Materialise BP33 employment and Chief-approved work/rest for the 500 opening NPCs."""
from __future__ import annotations

import json
import os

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
                raise SystemExit(f"Refusing BP33 opening HR materialisation outside {expected_database}: {database_name}")
            cur.execute("SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1")
            runtime = cur.fetchone()
            if runtime != expected_runtime:
                raise SystemExit(f"BP33 opening HR runtime baseline mismatch: {runtime} != {expected_runtime}")

            cur.execute("SET ROLE sw_hr_owner")
            cur.execute("""
                SELECT personnel_id FROM sw_police.opening_personnel_cohort_member
                WHERE cohort_code='OPENING-POLICE-500' AND candidate_ref='SWPSEED-000001'
            """)
            row = cur.fetchone()
            if not row:
                raise SystemExit("The opening Chief NPC is missing from the canonical 500-person cohort")
            chief_personnel_id = row[0]

            cur.execute("SET ROLE sw_game_command")
            cur.execute("""
                SELECT sw_hr.materialise_opening_police_employment(
                  %s,
                  'Opening BP33 employment baseline for the existing 500 verified fictional police NPCs.',
                  'BP33:OPENING:POLICE-EMPLOYMENT:V1',
                  'BP33:OPENING:POLICE-EMPLOYMENT:V1'
                )
            """, (chief_personnel_id,))
            employment_count = cur.fetchone()[0]
            cur.execute("SET ROLE sw_hr_owner")
            cur.execute("""
                SELECT count(*)
                FROM sw_hr.employment e
                JOIN sw_police.personnel p ON p.person_id=e.person_id
                WHERE p.personnel_id=%s
                  AND e.employer_organisation_id='SWPS-DEP-001'
                  AND e.employment_status='active'
                  AND e.effective_from_tick=0
            """, (chief_personnel_id,))
            chief_employment_count = cur.fetchone()[0]
            if employment_count != 500 or chief_employment_count != 1:
                raise SystemExit(f"BP33 employment baseline must commit 500 records including the initial Chief: count={employment_count}, chief={chief_employment_count}")
            # Commit the 500 NPC employment baseline before recording the Chief policy.
            # This keeps the policy writer's prerequisite rows visible across its security-definer boundary.
            cur.execute("RESET ROLE")
            conn.commit()

            cur.execute("SET ROLE sw_game_command")
            cur.execute("""
                SELECT sw_hr.materialise_opening_police_work_rest_policy(
                  %s,
                  'Initial Chief-approved fictional police duty standard: eight-hour shifts, eleven-hour minimum inter-shift rest and 96 hours maximum in a fourteen-day rolling window.'
                )
            """, (chief_personnel_id,))
            policy_ref = cur.fetchone()[0]
            cur.execute("RESET ROLE")
            conn.commit()

            cur.execute("""
                SELECT count(*),
                       count(DISTINCT person_id),
                       count(*) FILTER (WHERE employment_status='active'),
                       count(*) FILTER (WHERE evidence_class='generated_fictional_canon')
                FROM sw_hr.employment
                WHERE source_ref LIKE 'BP33:OPENING:POLICE-EMPLOYMENT:V1:%'
                  AND employer_organisation_id='SWPS-DEP-001'
                  AND effective_from_tick=0
            """)
            employment_rows = cur.fetchone()
            cur.execute("""
                SELECT count(*),count(*) FILTER (WHERE lifecycle_state='approved'),
                       count(*) FILTER (WHERE maximum_consecutive_work_ticks=480
                         AND minimum_rest_between_shifts_ticks=660
                         AND rolling_window_ticks=20160
                         AND maximum_work_in_rolling_window_ticks=5760)
                FROM sw_hr.work_rest_policy_version
                WHERE policy_ref='SWPS-POLICE-OPENING-8H' AND policy_version=1
            """)
            policy_rows = cur.fetchone()
            cur.execute("""
                SELECT count(*) FILTER (WHERE personnel_category='sworn_officer'),
                       count(*) FILTER (WHERE personnel_category='reserve'),
                       count(*) FILTER (WHERE personnel_category='civilian_employee')
                FROM sw_police.personnel
            """)
            categories = cur.fetchone()

            if employment_count != 500 or employment_rows != (500,500,500,500):
                raise SystemExit(f"BP33 employment baseline mismatch: function={employment_count}, rows={employment_rows}")
            if policy_ref != 'SWPS-POLICE-OPENING-8H' or policy_rows != (1,1,1):
                raise SystemExit(f"BP33 work/rest policy mismatch: ref={policy_ref}, rows={policy_rows}")
            if categories != (398,20,82):
                raise SystemExit(f"Opening NPC categories changed unexpectedly: {categories}")

        conn.commit()

    print(json.dumps({
        "status": "passed",
        "active_npc_employment_records": employment_count,
        "work_rest_policy": policy_ref,
        "shift_length_ticks": 480,
        "minimum_rest_ticks": 660,
        "rolling_window_ticks": 20160,
        "maximum_work_ticks_per_rolling_window": 5760,
        "personnel_categories": {"sworn_officer": 398, "reserve": 20, "civilian_employee": 82},
        "world_tick": 0,
        "production_write": production,
    }, sort_keys=True))


if __name__ == "__main__":
    main()
