"""Open BP07 NPC career episodes for the established BP06 opening cohort.

This creates career-history episodes only. It intentionally assigns no rank,
authorised post or BP08 unit membership.
"""
from __future__ import annotations

import json
import os

import psycopg


SOURCE_REF = "SW-BP07:OPENING-POLICE-500:NPC-CAREER-EPISODES-V1"


def main() -> None:
    dsn = os.environ.get("DATABASE_URL", "")
    with psycopg.connect(dsn) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT m.personnel_id
                FROM sw_police.opening_personnel_cohort_member m
                WHERE m.cohort_code='OPENING-POLICE-500'
                ORDER BY m.person_id
                """
            )
            personnel_ids = [row[0] for row in cur.fetchall()]
            if len(personnel_ids) != 500 or len(set(personnel_ids)) != 500:
                raise SystemExit("Expected 500 unique BP06 personnel IDs for BP07 career opening")

            career_ids = []
            for personnel_id in personnel_ids:
                cur.execute(
                    "SELECT sw_police.open_npc_career_episode(%s,%s)",
                    (personnel_id, SOURCE_REF),
                )
                career_ids.append(cur.fetchone()[0])

            if len(set(career_ids)) != 500:
                raise SystemExit("BP07 career episode IDs are not unique")

            cur.execute(
                """
                SELECT
                  (SELECT count(*) FROM sw_police.career_episode
                   WHERE player_id IS NULL AND career_stage='established'
                     AND career_status='active') AS active_npc_careers,
                  (SELECT count(*) FROM sw_police.career_event
                   WHERE event_kind='career_opened'
                     AND authority_ref='BP06:opening-police-cohort') AS opening_events,
                  (SELECT count(*) FROM sw_police.career_rank_assignment) AS rank_assignments,
                  (SELECT count(*) FROM sw_police.career_post_appointment) AS post_appointments
                """
            )
            careers, events, ranks, posts = cur.fetchone()
            if (careers, events, ranks, posts) != (500, 500, 0, 0):
                raise SystemExit(
                    f"BP07 opening career counts mismatch: "
                    f"{(careers, events, ranks, posts)} != (500, 500, 0, 0)"
                )

            print(json.dumps({
                "result": "PASS",
                "bp07_active_npc_career_episodes": careers,
                "bp07_career_opening_events": events,
                "rank_assignments": ranks,
                "post_appointments": posts,
                "bp08_unit_memberships_created": 0,
                "production_import_authorized": False,
            }, sort_keys=True))


if __name__ == "__main__":
    main()
