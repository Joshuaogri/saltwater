"""Materialise the controlled 500-person opening staffing allocation in disposable PostgreSQL.

The mapping is a reproducible SHA-256 lottery among candidates who share the same
opening category/rank. It does not infer skills or qualifications from names or
candidate sequence. The runner refuses every database except saltwater_test.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
from typing import Any

import psycopg


ROOT = Path(__file__).resolve().parents[1]
ALLOCATION_PATH = ROOT / "data/people/saltwater-opening-police-initial-staffing-allocation-v1.json"
CATEGORY_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"
PERSON_SOURCE_PREFIX = "SW-OPENING-POLICE-PERSON-SEED-V1:"
ACTOR_REF = "domain:opening-establishment"
AUTHORITY_REF = "BP06:OPENING-STAFFING-ALLOCATION-V1"
METHOD = "SHA256_DETERMINISTIC_LOTTERY_V1"


def sha(salt: str, candidate_ref: str) -> str:
    return hashlib.sha256(f"{salt}|{candidate_ref}".encode("ascii")).hexdigest()


def expected_mapping(category_data: dict[str, Any], salts: dict[str, str]) -> dict[str, dict[str, Any]]:
    categories = {row["candidate_ref"]: row["personnel_category"] for row in category_data["records"]}
    sworn = [ref for ref, category in categories.items() if category == "sworn_officer"]
    civilian = [ref for ref, category in categories.items() if category == "civilian_employee"]
    if (len(categories), len(sworn), len(civilian)) != (500, 418, 82):
        raise SystemExit("Category overlay does not reconcile to 500 (418 sworn, 82 civilian)")

    sworn_order = sorted(sworn, key=lambda ref: (sha(salts["sworn_posts"], ref), ref))
    civilian_order = sorted(civilian, key=lambda ref: (sha(salts["civilian_posts"], ref), ref))
    result: dict[str, dict[str, Any]] = {}

    def assign_posts(candidates: list[str], category: str, groups: list[tuple[str, str, int, str | None]]) -> None:
        offset = 0
        for position_id, unit_id, count, classification_code in groups:
            for slot_no in range(1, count + 1):
                ref = candidates[offset]
                offset += 1
                result[ref] = {
                    "candidate_ref": ref,
                    "personnel_category": category,
                    "allocation_role": "unit_post",
                    "position_id": position_id,
                    "unit_id": unit_id,
                    "slot_no": slot_no,
                    "classification_code": classification_code,
                }
        if offset != len(candidates):
            raise SystemExit("Allocation quota does not consume the candidate group exactly")

    assign_posts(
        sworn_order[:200],
        "sworn_officer",
        [
            ("SWPS-POS-PATROL", "SWPS-UNIT-PATROL", 150, None),
            ("SWPS-POS-TRAFFIC", "SWPS-UNIT-TRAFFIC", 20, None),
            ("SWPS-POS-PORT", "SWPS-UNIT-PORT", 15, None),
            ("SWPS-POS-PUBLICORDER", "SWPS-UNIT-PUBLICORDER", 15, None),
        ],
    )

    remaining = sworn_order[200:]
    reserve_order = sorted(remaining, key=lambda ref: (sha(salts["sworn_reserve"], ref), ref))
    for ref in reserve_order[:20]:
        result[ref] = {
            "candidate_ref": ref, "personnel_category": "sworn_officer",
            "allocation_role": "reserve", "position_id": None, "unit_id": None,
            "slot_no": None, "classification_code": None,
        }
    for ref in reserve_order[20:]:
        result[ref] = {
            "candidate_ref": ref, "personnel_category": "sworn_officer",
            "allocation_role": "progression_pool", "position_id": None, "unit_id": None,
            "slot_no": None, "classification_code": None,
        }

    assign_posts(
        civilian_order,
        "civilian_employee",
        [
            ("SWPS-POS-CALLHANDLER", "SWPS-UNIT-CALLTAKE", 20, "CALL_HANDLER"),
            ("SWPS-POS-DISPATCHER", "SWPS-UNIT-DISPATCH", 20, "DISPATCHER"),
            ("SWPS-POS-ANALYST", "SWPS-UNIT-CRIMEAN", 25, "INTELLIGENCE_ANALYST"),
            ("SWPS-POS-RECRUIT", "SWPS-UNIT-RECRUIT", 5, "RECRUITMENT_OFFICER"),
            ("SWPS-POS-RESOURCE", "SWPS-UNIT-FLEET", 7, "RESOURCE_OFFICER"),
            ("SWPS-POS-RECORDS", "SWPS-UNIT-RECORDS", 5, "RECORDS_OFFICER"),
        ],
    )
    return result


def main() -> None:
    dsn = os.environ.get("DATABASE_URL", "")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")

    allocation = json.loads(ALLOCATION_PATH.read_text(encoding="utf-8"))
    categories = json.loads(CATEGORY_PATH.read_text(encoding="utf-8"))
    if allocation.get("production_import_authorized") is not False:
        raise SystemExit("Opening staffing allocation must remain explicitly disposable-only")
    expected = expected_mapping(categories, allocation["lottery_salts"])
    actual_records = {row["candidate_ref"]: row for row in allocation["records"]}
    if len(actual_records) != 500 or set(actual_records) != set(expected):
        raise SystemExit("Staffing allocation must contain each of the 500 candidate refs exactly once")
    for ref, expected_row in expected.items():
        actual = actual_records[ref]
        if any(actual.get(key) != value for key, value in expected_row.items()):
            raise SystemExit(f"Allocation overlay does not match reproducible SHA-256 lottery for {ref}")

    with psycopg.connect(dsn) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT current_database()")
            database_name = cur.fetchone()[0]
            if database_name != "saltwater_test":
                raise SystemExit(
                    f"Refusing staffing allocation outside disposable saltwater_test; "
                    f"connected database is {database_name!r}"
                )
            cur.execute(
                """
                SELECT state,player_present,bootstrap_open,world_tick
                FROM sw_runtime.state WHERE singleton=1
                """
            )
            runtime = cur.fetchone()
            if runtime != (2, True, False, 0):
                raise SystemExit(f"Expected running/player-present tick-zero runtime, got {runtime}")

            cur.execute(
                """
                SELECT person.source_ref,member.personnel_id,personnel.personnel_category
                FROM sw_police.opening_personnel_cohort_member member
                JOIN sw_police.personnel personnel USING(personnel_id)
                JOIN sw_people.person person ON person.person_id=member.person_id
                WHERE member.cohort_code='OPENING-POLICE-500'
                """
            )
            cohort_rows = cur.fetchall()
            if len(cohort_rows) != 500:
                raise SystemExit(f"Expected 500 opening personnel dossiers, found {len(cohort_rows)}")

            personnel_by_ref: dict[str, tuple[str, str]] = {}
            for source_ref, personnel_id, category in cohort_rows:
                if not source_ref.startswith(PERSON_SOURCE_PREFIX):
                    raise SystemExit(f"Unexpected opening person source_ref: {source_ref}")
                candidate_ref = source_ref[len(PERSON_SOURCE_PREFIX):]
                if candidate_ref in personnel_by_ref:
                    raise SystemExit(f"Duplicate canonical candidate identity: {candidate_ref}")
                personnel_by_ref[candidate_ref] = (str(personnel_id), category)
            if set(personnel_by_ref) != set(expected):
                raise SystemExit("Disposable BP03/BP06 cohort identities do not match the approved candidate set")

            for ref in sorted(expected):
                row = expected[ref]
                personnel_id, category = personnel_by_ref[ref]
                if category != row["personnel_category"]:
                    raise SystemExit(f"Personnel category mismatch for {ref}")

                allocation_hash = (
                    sha(allocation["lottery_salts"]["sworn_posts"], ref)
                    if category == "sworn_officer" and row["allocation_role"] == "unit_post"
                    else sha(allocation["lottery_salts"]["civilian_posts"], ref)
                    if category == "civilian_employee"
                    else sha(allocation["lottery_salts"]["sworn_reserve"], ref)
                )
                allocation_source = f"BP08:OPENING-STAFFING-ALLOCATION-V1:{ref}"
                allocation_key = allocation_source
                post_id = None
                appointment_id = None

                if row["allocation_role"] == "unit_post":
                    cur.execute(
                        """
                        SELECT post_id,post_status
                        FROM sw_police.authorised_post
                        WHERE position_id=%s AND component_id=%s AND slot_no=%s
                        """,
                        (row["position_id"], row["unit_id"], row["slot_no"]),
                    )
                    post = cur.fetchone()
                    if not post:
                        raise SystemExit(
                            f"Authorised post missing for {ref}: "
                            f"{row['position_id']} {row['unit_id']} slot {row['slot_no']}"
                        )
                    post_id, post_status = post
                    cur.execute(
                        """
                        SELECT allocation_role,position_id,unit_id,post_id,classification_code
                        FROM sw_police.opening_personnel_allocation
                        WHERE candidate_ref=%s
                        """,
                        (ref,),
                    )
                    existing_allocation = cur.fetchone()
                    if existing_allocation is None:
                        cur.execute(
                            "SELECT sw_police.authorised_post_occupancy_at_tick(%s,0,NULL)",
                            (post_id,),
                        )
                        if post_status != "vacant" or cur.fetchone()[0] != "vacant":
                            raise SystemExit(f"Opening post is not vacant before allocation: {post_id}")

                    if category == "civilian_employee":
                        class_source = f"BP08:OPENING-CIVILIAN-CLASSIFICATION-V1:{ref}"
                        cur.execute(
                            """
                            SELECT sw_police.record_npc_civilian_classification(
                              %s,%s,0,%s,%s,%s,%s,%s
                            )
                            """,
                            (
                                personnel_id,row["classification_code"],ACTOR_REF,
                                "BP06:OPENING-CIVILIAN-ENTRY-CLASSIFICATION-V1",
                                "Opening civilian entry classification assigned by the approved fair-lottery allocation.",
                                class_source,class_source,
                            ),
                        )
                        cur.fetchone()

                    appointment_source = f"BP08:OPENING-POST-APPOINTMENT-V1:{ref}"
                    cur.execute(
                        """
                        SELECT sw_police.appoint_npc_to_authorised_post(
                          %s,%s,'substantive',0,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            personnel_id,post_id,ACTOR_REF,AUTHORITY_REF,
                            "Opening post appointment under the reproducible SHA-256 staffing allocation.",
                            appointment_source,appointment_source,
                        ),
                    )
                    appointment_id = cur.fetchone()[0]

                cur.execute(
                    """
                    INSERT INTO sw_police.opening_personnel_allocation(
                      cohort_code,candidate_ref,personnel_id,personnel_category,
                      allocation_role,position_id,unit_id,post_id,classification_code,
                      effective_from_tick,allocation_method,allocation_hash,
                      authority_ref,reason,source_ref,idempotency_key
                    ) VALUES (
                      'OPENING-POLICE-500',%s,%s,%s,%s,%s,%s,%s,%s,0,
                      %s,%s,%s,%s,%s,%s
                    )
                    ON CONFLICT(personnel_id) DO NOTHING
                    """,
                    (
                        ref,personnel_id,category,row["allocation_role"],row["position_id"],
                        row["unit_id"],post_id,row["classification_code"],
                        METHOD,allocation_hash,AUTHORITY_REF,
                        "Opening 500-person allocation by reproducible SHA-256 lottery; no seed-order or personal-attribute selection.",
                        allocation_source,allocation_key,
                    ),
                )
                cur.execute(
                    """
                    SELECT allocation_role,position_id,unit_id,post_id,classification_code,
                           allocation_method,allocation_hash,source_ref,idempotency_key
                    FROM sw_police.opening_personnel_allocation
                    WHERE candidate_ref=%s AND personnel_id=%s
                    """,
                    (ref,personnel_id),
                )
                stored = cur.fetchone()
                wanted = (
                    row["allocation_role"],row["position_id"],row["unit_id"],post_id,
                    row["classification_code"],METHOD,allocation_hash,allocation_source,allocation_key,
                )
                if stored != wanted:
                    raise SystemExit(f"Persisted opening allocation differs from approved mapping for {ref}")

            cur.execute(
                """
                SELECT allocation_role,personnel_category,count(*)
                FROM sw_police.opening_personnel_allocation
                GROUP BY allocation_role,personnel_category
                ORDER BY allocation_role,personnel_category
                """
            )
            allocation_counts = cur.fetchall()
            expected_counts = {
                ("unit_post","sworn_officer"):200,
                ("unit_post","civilian_employee"):82,
                ("reserve","sworn_officer"):20,
                ("progression_pool","sworn_officer"):198,
            }
            if {(a,b):n for a,b,n in allocation_counts} != expected_counts:
                raise SystemExit(f"Opening allocation role/category counts mismatch: {allocation_counts}")

            cur.execute(
                """
                SELECT
                  (SELECT count(*) FROM sw_police.opening_personnel_allocation) AS allocated,
                  (SELECT count(*) FROM sw_police.career_post_appointment appointment
                   JOIN sw_police.opening_personnel_allocation allocation
                     ON allocation.personnel_id=appointment.personnel_id
                   WHERE allocation.allocation_role='unit_post') AS appointments,
                  (SELECT count(*) FROM sw_police.unit_membership membership
                   JOIN sw_police.opening_personnel_allocation allocation
                     ON allocation.personnel_id=membership.personnel_id
                   WHERE allocation.allocation_role='unit_post'
                     AND membership.membership_type='primary'
                     AND membership.effective_from_tick=0) AS memberships,
                  (SELECT count(*) FROM sw_police.authorised_post post
                   JOIN sw_police.organisation_component component
                     ON component.component_id=post.component_id
                    AND component.component_type='unit'
                   WHERE sw_police.authorised_post_occupancy_at_tick(post.post_id,0,NULL)='vacant') AS vacant_posts
                """
            )
            allocated,appointments,memberships,vacant_posts=cur.fetchone()
            if (allocated,appointments,memberships,vacant_posts)!=(500,282,282,198):
                raise SystemExit(
                    "Opening staffing reconciliation failed: "
                    f"allocated={allocated}, appointments={appointments}, "
                    f"memberships={memberships}, vacant_posts={vacant_posts}"
                )

            cur.execute(
                """
                SELECT count(*) FROM sw_police.opening_personnel_allocation allocation
                JOIN sw_police.career_rank_assignment rank USING(personnel_id)
                WHERE allocation.personnel_category='sworn_officer'
                  AND rank.rank_code='CONSTABLE'
                  AND rank.assignment_type='substantive'
                  AND rank.effective_from_tick=0
                """
            )
            sworn_ranked=cur.fetchone()[0]
            if sworn_ranked!=418:
                raise SystemExit(f"Expected 418 initial Constable ranks, found {sworn_ranked}")

            cur.execute(
                """
                SELECT count(*) FROM sw_police.opening_personnel_allocation allocation
                JOIN sw_police.personnel_civilian_classification classification USING(personnel_id)
                WHERE allocation.personnel_category='civilian_employee'
                  AND allocation.classification_code=classification.classification_code
                  AND classification.effective_from_tick=0
                """
            )
            civilian_classified=cur.fetchone()[0]
            if civilian_classified!=82:
                raise SystemExit(f"Expected 82 matching civilian classifications, found {civilian_classified}")

            cur.execute(
                """
                SELECT count(*) FROM sw_police.opening_personnel_allocation allocation
                WHERE allocation.allocation_role IN ('reserve','progression_pool')
                  AND (
                    EXISTS(SELECT 1 FROM sw_police.career_post_appointment appointment
                           WHERE appointment.personnel_id=allocation.personnel_id)
                    OR EXISTS(SELECT 1 FROM sw_police.unit_membership membership
                              WHERE membership.personnel_id=allocation.personnel_id
                                AND membership.membership_type='primary')
                  )
                """
            )
            incorrectly_posted=cur.fetchone()[0]
            if incorrectly_posted!=0:
                raise SystemExit(f"Reserve/progression pool includes {incorrectly_posted} posted personnel")

            print(json.dumps({
                "result":"PASS",
                "opening_personnel_accounted_for":allocated,
                "sworn_initial_constable_ranks":sworn_ranked,
                "sworn_unit_post_appointments":200,
                "civilian_unit_post_appointments":82,
                "civilian_classifications":civilian_classified,
                "reserve_unposted":20,
                "progression_pool_unposted":198,
                "authorised_unit_posts":480,
                "filled_unit_posts":appointments,
                "vacant_unit_posts":vacant_posts,
                "primary_unit_memberships":memberships,
                "production_import_authorized":False,
            },sort_keys=True))


if __name__=="__main__":
    main()
