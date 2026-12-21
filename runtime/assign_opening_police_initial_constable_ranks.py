"""Assign the user-approved initial Constable rank to 418 sworn-service NPCs: 398 sworn officers plus 20 reserves.

This runner is disposable-only. It never creates people, qualifications or post
appointments, and refuses to run unless the connected database is saltwater_test.
"""
from __future__ import annotations

import json
import os

import psycopg


ACTOR_REF = "domain:opening-establishment"
AUTHORITY_REF = "BP06:OPENING-INITIAL-CONSTABLE-POLICY"
DECISION_REF = "user-directed:opening-constable-rank-policy-2026-12-08"
REASON = (
    "Initial substantive Constable rank for the opening sworn cohort under the "
    "user-directed opening policy; this is not a promotion or specialist qualification."
)
SOURCE_REF = "BP06:OPENING-POLICE-500:INITIAL-CONSTABLE-RANK-V1"


def main() -> None:
    dsn = os.environ.get("DATABASE_URL", "")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")

    with psycopg.connect(dsn) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT current_database()")
            database_name = cur.fetchone()[0]
            if database_name != "saltwater_test":
                raise SystemExit(
                    f"Refusing opening-rank assignment outside disposable saltwater_test; "
                    f"connected database is {database_name!r}"
                )

            cur.execute(
                """
                SELECT state, player_present, bootstrap_open, world_tick
                FROM sw_runtime.state WHERE singleton=1
                """
            )
            runtime = cur.fetchone()
            if runtime != (2, True, False, 0):
                raise SystemExit(
                    f"Expected disposable running/player-present tick-zero runtime, got {runtime}"
                )

            cur.execute(
                """
                SELECT member.personnel_id, personnel.personnel_category
                FROM sw_police.opening_personnel_cohort_member member
                JOIN sw_police.personnel personnel USING(personnel_id)
                WHERE member.cohort_code='OPENING-POLICE-500'
                ORDER BY member.person_id
                """
            )
            members = cur.fetchall()
            if len(members) != 500 or len({row[0] for row in members}) != 500:
                raise SystemExit("Expected exactly 500 unique opening personnel dossiers")

            sworn = [personnel_id for personnel_id, category in members if category == "sworn_officer"]
            reserves = [personnel_id for personnel_id, category in members if category == "reserve"]
            civilian = [personnel_id for personnel_id, category in members if category == "civilian_employee"]
            if (len(sworn), len(reserves), len(civilian)) != (398, 20, 82):
                raise SystemExit(
                    f"Opening category totals mismatch: sworn={len(sworn)}, reserve={len(reserves)}, civilian={len(civilian)}"
                )
            sworn_service = sworn + reserves

            for personnel_id in sworn_service:
                cur.execute(
                    """
                    SELECT sw_police.assign_npc_initial_constable_rank(
                      %s,'CONSTABLE',0,%s,%s,%s,%s,%s,%s
                    )
                    """,
                    (
                        personnel_id, ACTOR_REF, AUTHORITY_REF, DECISION_REF,
                        REASON, SOURCE_REF,
                        "BP06:OPENING-CONSTABLE:" + str(personnel_id),
                    ),
                )
                cur.fetchone()

            cur.execute(
                """
                SELECT
                  count(*) FILTER(WHERE rank.rank_code='CONSTABLE'
                    AND rank.assignment_type='substantive'
                    AND rank.effective_from_tick=0) AS correct_constables,
                  count(*) FILTER(WHERE rank.rank_code<>'CONSTABLE'
                    OR rank.assignment_type<>'substantive') AS incorrect_ranks
                FROM sw_police.opening_personnel_cohort_member member
                JOIN sw_police.career_rank_assignment rank USING(personnel_id)
                WHERE member.cohort_code='OPENING-POLICE-500'
                  AND member.personnel_category IN ('sworn_officer','reserve')
                """
            )
            correct_constables, incorrect_ranks = cur.fetchone()
            if (correct_constables, incorrect_ranks) != (418, 0):
                raise SystemExit(
                    f"Opening substantive rank reconciliation failed: "
                    f"{(correct_constables, incorrect_ranks)}"
                )

            cur.execute(
                """
                SELECT count(*)
                FROM sw_police.opening_personnel_cohort_member member
                JOIN sw_police.career_rank_assignment rank USING(personnel_id)
                WHERE member.cohort_code='OPENING-POLICE-500'
                  AND member.personnel_category='civilian_employee'
                """
            )
            civilian_ranks = cur.fetchone()[0]
            if civilian_ranks != 0:
                raise SystemExit("Civilian employees must not receive sworn substantive ranks")

            cur.execute(
                """
                SELECT
                  (SELECT count(*) FROM sw_police.career_post_appointment) AS post_appointments,
                  (SELECT count(*) FROM sw_police.unit_membership) AS unit_memberships,
                  (SELECT count(*) FROM sw_police.authorised_post post
                   JOIN sw_police.organisation_component component
                     ON component.component_id=post.component_id
                   WHERE component.component_type='unit') AS unit_posts
                """
            )
            post_appointments, unit_memberships, unit_posts = cur.fetchone()
            if (post_appointments, unit_memberships, unit_posts) != (0, 0, 480):
                raise SystemExit(
                    "Opening rank stage must leave post assignment untouched and reconcile "
                    f"480 unit posts; got {(post_appointments, unit_memberships, unit_posts)}"
                )

            print(json.dumps({
                "result": "PASS",
                "opening_personnel": 500,
                "sworn_service_initial_constable_ranks": correct_constables,
                "reserve_initial_constable_ranks": 20,
                "civilian_sworn_rank_assignments": civilian_ranks,
                "bp08_authorised_unit_posts": unit_posts,
                "post_appointments": post_appointments,
                "unit_memberships": unit_memberships,
                "production_import_authorized": False,
            }, sort_keys=True))


if __name__ == "__main__":
    main()
