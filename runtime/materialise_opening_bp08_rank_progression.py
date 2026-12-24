"""Create the 500-person opening rank baseline through BP06 controlled writers.

The opening cohort has 400 sworn NPCs at Constable and 18 pre-game progression
records reserved for the command structure: 14 Sergeants, two Assistant Chiefs,
and two Deputy Chiefs. The latter are recorded as ordered background progression
steps at tick zero; no rank-nine candidate is created.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any

import psycopg

try:
    from runtime.assign_opening_police_staffing_allocation import (
        ACTOR_REF,
        OPENING_DECISION_SOURCE,
        ensure_opening_qualification_foundations,
    )
except ModuleNotFoundError:
    from assign_opening_police_staffing_allocation import (
        ACTOR_REF,
        OPENING_DECISION_SOURCE,
        ensure_opening_qualification_foundations,
    )

ROOT = Path(__file__).resolve().parents[1]
ALLOCATION_PATH = ROOT / "data/people/saltwater-opening-police-initial-staffing-allocation-v1.json"
PERSON_PATH = ROOT / "data/people/saltwater-opening-police-person-seed-v1.json"
INITIAL_AUTHORITY = "BP06:OPENING-INITIAL-CONSTABLE-POLICY"
INITIAL_DECISION = "user-directed:opening-constable-rank-policy-2026-12-08"
PROGRESSION_AUTHORITY = "BP06:OPENING-RANK-PROGRESSION-POLICY-V1"
PROGRESSION_POLICY = {
    "SWPSEED-000001": "DEPUTY_CHIEF",   # Maya Priya Bennett — Chief of Police
    "SWPSEED-000003": "DEPUTY_CHIEF",   # Jin Kavi Turner — Deputy Chief
    "SWPSEED-000009": "ASSISTANT_CHIEF",# Joseph Arielle Wright — Assistant Chief
    "SWPSEED-000022": "ASSISTANT_CHIEF",# Adrian Rafi Boateng — Assistant Chief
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
    selected = [r["candidate_ref"] for r in progression_pool[:18]]
    if selected[:4] != list(PROGRESSION_POLICY):
        raise SystemExit(f"Opening command progression candidates changed: {selected[:4]}")
    expected_names = {
        "SWPSEED-000001": ("Maya", "Priya", "Bennett"),
        "SWPSEED-000003": ("Jin", "Kavi", "Turner"),
        "SWPSEED-000009": ("Joseph", "Arielle", "Wright"),
        "SWPSEED-000022": ("Adrian", "Rafi", "Boateng"),
    }
    for ref, expected in expected_names.items():
        p = people.get(ref, {})
        actual = (p.get("given_name"), p.get("middle_name"), p.get("family_name"))
        if actual != expected:
            raise SystemExit(f"Opening command candidate source changed for {ref}: {actual}")

    with psycopg.connect(database_url) as conn:
        with conn.cursor() as cur:
            production = os.environ.get("SALTWATER_PRODUCTION_IMPORT_AUTHORIZED", "false").lower() == "true"
            expected_database = "neondb" if production else "saltwater_test"
            cur.execute("SELECT current_database()")
            if cur.fetchone()[0] != expected_database:
                raise SystemExit(f"Refusing rank materialisation outside {expected_database}")
            cur.execute("SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1")
            state = cur.fetchone()
            expected_state = (0, False, False, 0) if production else (2, True, False, 0)
            if state != expected_state:
                raise SystemExit(f"Opening rank materialisation runtime baseline mismatch: {state} != {expected_state}")

            # Reuse the approved BP30 opening baseline and BP32 qualification foundations.
            ensure_opening_qualification_foundations(cur)

            cur.execute("""
                SELECT candidate_ref,personnel_id,personnel_category
                FROM sw_police.opening_personnel_cohort_member
                WHERE cohort_code='OPENING-POLICE-500'
            """)
            cohort = {row[0]: (row[1], row[2]) for row in cur.fetchall()}
            if len(cohort) != 500:
                raise SystemExit(f"Expected 500 materialised cohort members, found {len(cohort)}")

            selected_set = set(selected)
            sworn = [
                (ref, personnel_id, category)
                for ref, (personnel_id, category) in sorted(cohort.items())
                if category in ("sworn_officer", "reserve")
            ]
            if len(sworn) != 418:
                raise SystemExit(f"Expected 418 sworn/reserve NPCs, found {len(sworn)}")
            if not selected_set.issubset({ref for ref, _, category in sworn if category == "sworn_officer"}):
                raise SystemExit("A selected command progression candidate is not a sworn NPC")

            if production:
                cur.execute("""
                    SELECT count(*),count(DISTINCT rank.personnel_id),
                           count(*) FILTER (WHERE rank.rank_code='CONSTABLE'),
                           count(*) FILTER (WHERE rank.idempotency_key LIKE 'BP06:OPENING-CONSTABLE:%'),
                           count(*) FILTER (WHERE rank.idempotency_key LIKE 'BP06:OPENING-RANK-PROGRESSION:%')
                    FROM sw_police.career_rank_assignment rank
                    JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
                    WHERE member.cohort_code='OPENING-POLICE-500'
                      AND member.personnel_category IN ('sworn_officer','reserve')
                      AND rank.assignment_type='substantive'
                      AND rank.effective_from_tick=0
                      AND (rank.effective_to_tick IS NULL OR rank.effective_to_tick>=0)
                """)
                existing_opening_ranks = cur.fetchone()
                if existing_opening_ranks not in ((418,418,418,418,0),(418,418,400,400,18)):
                    raise SystemExit(
                        "Production opening rank baseline must be either 418 initial Constables or the exact "
                        "400 Constable/18 progressed NPC opening distribution; "
                        f"found {existing_opening_ranks}"
                    )
                if existing_opening_ranks==(418,418,400,400,18):
                    cur.execute("""
                        SELECT count(*) FROM sw_police.career_rank_progression_event event
                        JOIN sw_police.opening_personnel_cohort_member member USING(personnel_id)
                        WHERE member.cohort_code='OPENING-POLICE-500'
                    """)
                    if cur.fetchone()[0]!=40:
                        raise SystemExit("Completed production opening ranks require all 40 ordered progression events")

            # Fail before any rank writes if a cohort member lacks the exact
            # current service engagement required by BP06's controlled writer.
            cur.execute("""
                SELECT member.candidate_ref,member.personnel_id,personnel.personnel_category,
                       engagement.personnel_category,engagement.service_state,
                       engagement.is_primary,engagement.effective_from_tick,
                       engagement.effective_to_tick
                FROM sw_police.opening_personnel_cohort_member member
                JOIN sw_police.personnel personnel USING(personnel_id)
                LEFT JOIN sw_police.personnel_service_engagement engagement
                  ON engagement.personnel_id=member.personnel_id
                 AND engagement.personnel_category=personnel.personnel_category
                 AND engagement.is_primary
                 AND engagement.service_state='active'
                 AND engagement.effective_from_tick<=0
                 AND (engagement.effective_to_tick IS NULL OR engagement.effective_to_tick>=0)
                WHERE member.cohort_code='OPENING-POLICE-500'
                  AND personnel.personnel_category IN ('sworn_officer','reserve')
                  AND engagement.appointment_id IS NULL
                ORDER BY member.candidate_ref
            """)
            missing_engagements = cur.fetchall()
            if missing_engagements:
                raise SystemExit(
                    "Opening rank progression requires 418 current active primary service engagements; "
                    f"missing examples={missing_engagements[:10]!r}; total_missing={len(missing_engagements)}"
                )

            # Create one personnel-scoped BP30 approval for each pre-game progression path.
            for candidate_ref in selected:
                personnel_id, _ = cohort[candidate_ref]
                grant_id = f"BP30:OPENING:GRANT:RANK_PROGRESSION:{candidate_ref}"
                decision_id = f"BP30:OPENING:DECISION:RANK_PROGRESSION:{candidate_ref}"
                rationale = (
                    f"Player-approved pre-game rank progression for the existing NPC {people[candidate_ref]['given_name']} "
                    f"{people[candidate_ref]['family_name']}; effective at opening tick zero and recorded as ordered career history."
                )
                conditions = {
                    "provenance": "opening_background_progression",
                    "player_approved": True,
                    "effective_tick": 0,
                    "personnel_id": str(personnel_id),
                    "target_rank_code": PROGRESSION_POLICY.get(candidate_ref, "SERGEANT"),
                    "rank_nine_assignment_prohibited": True,
                    "command_post_appointment_required": True,
                }
                cur.execute("""
                    INSERT INTO sw_governance.authority_grant(
                      authority_grant_id,grantor_ref,recipient_ref,authority_code,
                      permitted_action,scope_kind,scope_ref,effective_from_tick,
                      effective_to_tick,subdelegation_allowed,source_decision_ref,source_ref
                    ) VALUES (%s,'player:world-creator',%s,'OPENING_WORLD_BASELINE_APPROVAL',
                              'rank_progression','police_personnel',%s,0,NULL,false,%s,%s)
                    ON CONFLICT(authority_grant_id) DO NOTHING
                """, (grant_id, ACTOR_REF, str(personnel_id), OPENING_DECISION_SOURCE, grant_id))
                cur.execute("""
                    INSERT INTO sw_governance.governance_decision(
                      decision_id,decision_class,decision_status,proposer_ref,approver_ref,
                      authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
                      rationale,conditions,source_ref,idempotency_key
                    ) VALUES (%s,'rank_progression','approved','player:world-creator',%s,
                              %s,'police_personnel',%s,0,NULL,%s,%s::jsonb,%s,%s)
                    ON CONFLICT(decision_id) DO NOTHING
                """, (
                    decision_id, ACTOR_REF, grant_id, str(personnel_id), rationale,
                    json.dumps(conditions), decision_id, decision_id,
                ))
                cur.execute("""
                    SELECT sw_governance.decision_authorises(
                      %s,%s,'rank_progression','police_personnel',%s,0
                    )
                """, (decision_id, ACTOR_REF, str(personnel_id)))
                if cur.fetchone()[0] is not True:
                    raise SystemExit(f"BP30 rank progression authority failed for {candidate_ref}")

            cur.execute("SET ROLE sw_game_command")

            # The 400 other sworn/reserve NPCs receive their initial substantive Constable rank.
            for candidate_ref, personnel_id, _category in sworn:
                if candidate_ref in selected_set or production:
                    continue
                source_ref = "BP06:OPENING-POLICE-500:INITIAL-CONSTABLE-RANK-V1"
                idempotency_key = f"BP06:OPENING-CONSTABLE:{candidate_ref}"
                cur.execute("""
                    SELECT sw_police.assign_npc_initial_constable_rank(
                      %s,'CONSTABLE',0,%s,%s,%s,%s,%s,%s
                    )
                """, (
                    personnel_id, ACTOR_REF, INITIAL_AUTHORITY, INITIAL_DECISION,
                    "Player-approved opening substantive Constable rank for this verified non-player sworn NPC.",
                    source_ref, idempotency_key,
                ))
                cur.fetchone()

            # The 18 selected progression-pool NPCs receive a controlled sequential career history.
            for candidate_ref in selected:
                personnel_id, _category = cohort[candidate_ref]
                target_rank = PROGRESSION_POLICY.get(candidate_ref, "SERGEANT")
                decision_id = f"BP30:OPENING:DECISION:RANK_PROGRESSION:{candidate_ref}"
                source_ref = f"BP06:OPENING-RANK-PROGRESSION:{candidate_ref}"
                idempotency_key = f"BP06:OPENING-RANK-PROGRESSION:{candidate_ref}"
                cur.execute("""
                    SELECT sw_police.record_npc_rank_progression(
                      %s,'CONSTABLE',%s,0,%s,%s,%s,%s,%s,%s
                    )
                """, (
                    personnel_id, target_rank, ACTOR_REF, PROGRESSION_AUTHORITY,
                    decision_id,
                    f"Player-approved pre-game sequential career progression from Constable to {target_rank} for the opening command structure.",
                    source_ref, idempotency_key,
                ))
                cur.fetchone()

            cur.execute("RESET ROLE")

            cur.execute("""
                SELECT r.rank_code,count(*)
                FROM sw_police.career_rank_assignment r
                JOIN sw_police.opening_personnel_cohort_member m USING(personnel_id)
                WHERE m.cohort_code='OPENING-POLICE-500'
                  AND r.effective_from_tick<=0
                  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=0)
                GROUP BY r.rank_code ORDER BY r.rank_code
            """)
            distribution = dict(cur.fetchall())
            expected = {
                "CONSTABLE": 400,
                "SERGEANT": 14,
                "ASSISTANT_CHIEF": 2,
                "DEPUTY_CHIEF": 2,
            }
            if distribution != expected:
                raise SystemExit(f"Opening rank distribution mismatch: {distribution} != {expected}")
            cur.execute("""
                SELECT count(*),count(DISTINCT personnel_id)
                FROM sw_police.career_rank_assignment r
                JOIN sw_police.opening_personnel_cohort_member m USING(personnel_id)
                WHERE m.cohort_code='OPENING-POLICE-500'
                  AND r.effective_from_tick<=0
                  AND (r.effective_to_tick IS NULL OR r.effective_to_tick>=0)
            """)
            total, distinct_people = cur.fetchone()
            if total != 418 or distinct_people != 418:
                raise SystemExit(f"Expected 418 unique current sworn ranks, got {total}/{distinct_people}")
            cur.execute("SELECT count(*) FROM sw_police.career_rank_progression_event e JOIN sw_police.opening_personnel_cohort_member m USING(personnel_id) WHERE m.cohort_code='OPENING-POLICE-500'")
            progression_events = cur.fetchone()[0]
            if progression_events != 40:
                raise SystemExit(f"Expected 40 ordered rank progression events, got {progression_events}")

        conn.commit()

    print(json.dumps({
        "status": "passed",
        "opening_sworn_rank_assignments": 418,
        "rank_distribution": expected,
        "rank_progression_events": 40,
        "progression_candidates": selected,
        "world_tick": 0,
        "production_write": production,
    }, sort_keys=True))


if __name__ == "__main__":
    main()
