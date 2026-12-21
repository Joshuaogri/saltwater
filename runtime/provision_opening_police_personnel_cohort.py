"""Provision the approved 500-person BP06 opening cohort from canonical BP03 IDs.

This command is intended for disposable acceptance environments. It never creates
BP03 people; it resolves the immutable seed candidate refs to existing person IDs,
then calls the BP06-owned cohort provisioner.
"""
from __future__ import annotations

import json
import os
from collections import Counter
from pathlib import Path

import psycopg


ROOT = Path(__file__).resolve().parents[1]
SEED_PATH = ROOT / "data/people/saltwater-opening-police-person-seed-v1.json"
ALLOCATION_PATH = ROOT / "data/people/saltwater-opening-police-person-category-allocation-v1.json"
SOURCE_PREFIX = "SW-OPENING-POLICE-PERSON-SEED-V1:"
COHORT_SOURCE = "SW-OPENING-POLICE-COHORT-V1:BP03-CANONICAL-IDENTITIES"


def main() -> None:
    seed = json.loads(SEED_PATH.read_text(encoding="utf-8"))
    allocation = json.loads(ALLOCATION_PATH.read_text(encoding="utf-8"))
    if seed.get("target_count") != 500 or len(seed.get("records", [])) != 500:
        raise SystemExit("BP03 opening seed must contain exactly 500 candidates")
    if len(allocation.get("records", [])) != 500:
        raise SystemExit("BP06 allocation overlay must contain exactly 500 assignments")

    seed_by_ref = {row["candidate_ref"]: row for row in seed["records"]}
    category_by_ref = {row["candidate_ref"]: row["personnel_category"] for row in allocation["records"]}
    if len(seed_by_ref) != 500 or len(category_by_ref) != 500 or seed_by_ref.keys() != category_by_ref.keys():
        raise SystemExit("Candidate references do not reconcile exactly between seed and category overlay")

    totals = Counter(category_by_ref.values())
    if totals != Counter({"sworn_officer": 398, "reserve": 20, "civilian_employee": 82}):
        raise SystemExit(f"Approved personnel category totals mismatch: {dict(totals)}")

    dsn = os.environ.get("DATABASE_URL", "")
    authorised_by = os.environ.get("OPENING_COHORT_AUTHORISED_BY_PRINCIPAL_ID", "").strip()
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    if not authorised_by:
        raise SystemExit(
            "OPENING_COHORT_AUTHORISED_BY_PRINCIPAL_ID is required; "
            "the BP06 provisioner requires an explicit active authorised principal"
        )

    with psycopg.connect(dsn) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT person_id, source_ref, given_name, middle_name, family_name
                FROM sw_people.person
                WHERE source_ref LIKE %s
                """,
                (SOURCE_PREFIX + "SWPSEED-%",),
            )
            identities = {row[1].rsplit(":", 1)[-1]: row for row in cur.fetchall()}
            if len(identities) != 500 or identities.keys() != seed_by_ref.keys():
                raise SystemExit("Expected exactly 500 canonical BP03 identities matching the seed refs")

            members = []
            for candidate_ref, seed_row in seed_by_ref.items():
                person_id, source_ref, given, middle, family = identities[candidate_ref]
                if (given, middle, family) != (
                    seed_row["given_name"], seed_row["middle_name"], seed_row["family_name"]
                ):
                    raise SystemExit(f"Canonical BP03 name mismatch for {candidate_ref}")
                members.append({
                    "person_id": person_id,
                    "personnel_category": category_by_ref[candidate_ref],
                })

            cur.execute(
                "SELECT sw_police.provision_opening_personnel_cohort(%s::jsonb, %s, %s::uuid)",
                (json.dumps(members), COHORT_SOURCE, authorised_by),
            )
            provisioned = cur.fetchone()[0]
            if provisioned != 500:
                raise SystemExit(f"BP06 provisioner returned {provisioned}, expected 500")

            cur.execute(
                """
                SELECT p.personnel_category, count(*)
                FROM sw_police.opening_personnel_cohort_member m
                JOIN sw_police.personnel p USING (personnel_id)
                WHERE m.cohort_code='OPENING-POLICE-500'
                GROUP BY p.personnel_category
                """
            )
            actual = dict(cur.fetchall())
            if actual != {"sworn_officer": 398, "reserve": 20, "civilian_employee": 82}:
                raise SystemExit(f"BP06 dossier category totals mismatch: {actual}")

            cur.execute(
                """
                SELECT
                  (SELECT count(*) FROM sw_police.personnel) AS dossiers,
                  (SELECT count(*) FROM sw_police.personnel_service_engagement) AS engagements,
                  (SELECT count(*) FROM sw_police.personnel_service_event WHERE event_kind='appointed') AS appointment_events,
                  (SELECT count(*) FROM sw_police.opening_personnel_cohort_member) AS cohort_links,
                  (SELECT count(*) FROM sw_people.person) AS canonical_people,
                  (SELECT living_included FROM sw_people.population_counter WHERE singleton=1) AS included_population
                """
            )
            dossiers, engagements, appointment_events, links, people, population = cur.fetchone()
            expected = (500, 500, 500, 500, 500, 500)
            actual_counts = (dossiers, engagements, appointment_events, links, people, population)
            if actual_counts != expected:
                raise SystemExit(f"BP03/BP06 acceptance counts mismatch: {actual_counts} != {expected}")

            print(json.dumps({
                "result": "PASS",
                "bp03_canonical_people": people,
                "bp06_personnel_dossiers": dossiers,
                "bp06_service_engagements": engagements,
                "bp06_appointment_events": appointment_events,
                "cohort_links": links,
                "personnel_categories": actual,
                "included_population": population,
                "production_import_authorized": False,
            }, sort_keys=True))


if __name__ == "__main__":
    main()
