"""Full disposable PostgreSQL BP33 hiring acceptance.

Exercises BP03 claims -> BP33 verified evidence -> requisition matching ->
controlled employment writer -> vacancy fill. Never targets production Neon.
"""
from __future__ import annotations

import os

import psycopg

from runtime.bp33_civilian_candidate_profiles import PostgresBP33CandidateProfileProvider
from runtime.bp33_civilian_employment_postgres import (
    create_postgres_bp33_civilian_employment_service,
)
from runtime.bp33_civilian_requisition_matcher import BP33CivilianRequisitionMatcher
from runtime.bp33_civilian_requisition_postgres import (
    PostgresBP33CivilianQualificationVerifier,
    PostgresBP33CivilianRequisitionLifecycleWriter,
    PostgresBP33CivilianRequisitionProvider,
)
from runtime.bp33_civilian_employment_supervisor import BP33CivilianEmploymentSupervisor


def seed_candidate(cur, *, given_name: str, source_ref: str, suffix: str) -> int:
    cur.execute(
        """
        SELECT sw_people.create_person(
          %s,'Candidate',%s,'npc-director:main',
          'disposable BP33 candidate profile acceptance'
        )
        """,
        (given_name, source_ref),
    )
    person_id = cur.fetchone()[0]
    cur.execute(
        "INSERT INTO sw_people.population_state(person_id,life_status) VALUES (%s,1) ON CONFLICT (person_id) DO NOTHING",
        (person_id,),
    )
    cur.execute(
        "INSERT INTO sw_people.person_residence_current(person_id,allocation_ref) VALUES (%s,%s)",
        (person_id, f"BP33-TEST-RESIDENCE-{suffix}"),
    )
    cur.execute(
        "SELECT last_event_id FROM sw_people.person WHERE person_id=%s",
        (person_id,),
    )
    source_event_id = cur.fetchone()[0]
    for code, value, label in (
        ("occupation_ref", '"OCC-RET-001"', "occupation"),
        ("skill_ref", '"communication"', "skill-communication"),
        ("skill_ref", '"customer_service"', "skill-customer-service"),
        ("skill_ref", '"teamwork"', "skill-teamwork"),
        ("skill_ref", '"food_safety"', "skill-food-safety"),
    ):
        cur.execute(
            """
            SELECT sw_people.record_person_attribute_claim(
              %s,%s,%s::jsonb,'confirmed',0.99,0,%s,NULL,%s,
              'npc-director:main','disposable verified candidate profile'
            )
            """,
            (person_id, code, value, source_event_id,
             f"bp33:hiring:{suffix}:claim:{label}"),
        )
    cur.execute(
        """
        SELECT * FROM sw_hr.record_civilian_candidate_evidence(
          %s,%s,'OCC-RET-001','experience',1.0,NULL,'verified',%s,
          'generated_fictional_canon',0,'npc-director:main',
          0,'npc-director:main','disposable verified occupation experience',
          NULL,%s
        )
        """,
        (f"BP33-HIRE-EXP-{suffix}", person_id,
         f"fixture:bp33:hiring:{suffix}:experience",
         f"bp33:hiring:{suffix}:evidence:experience"),
    )
    cur.execute(
        """
        SELECT * FROM sw_hr.record_civilian_candidate_evidence(
          %s,%s,'OCC-RET-001','qualification',NULL,'CERT-RETAIL-OPS',
          'verified',%s,'generated_fictional_canon',0,'npc-director:main',
          0,'npc-director:main','disposable verified civilian qualification',
          NULL,%s
        )
        """,
        (f"BP33-HIRE-QUAL-{suffix}", person_id,
         f"fixture:bp33:hiring:{suffix}:qualification",
         f"bp33:hiring:{suffix}:evidence:qualification"),
    )
    return person_id


def main() -> None:
    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        raise RuntimeError("DATABASE_URL is required for disposable BP33 hiring acceptance")

    person_source = "bp33:hiring:integration:person"
    person_id: int
    requisition_id = "CIVREQ-BP33-HIRING-INTEGRATION"

    with psycopg.connect(database_url) as conn:
        with conn.cursor() as cur:
            cur.execute(
                "UPDATE sw_runtime.state SET state=1,player_present=false WHERE singleton=1"
            )
            cur.execute(
                "UPDATE sw_runtime.state SET bootstrap_open=false WHERE singleton=1 AND state=1 AND world_tick=0"
            )
            cur.execute(
                "UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1 AND state=1 AND bootstrap_open=false"
            )
            deceased_person_id = seed_candidate(
                cur, given_name="Dara",
                source_ref="bp33:hiring:integration:deceased-person",
                suffix="DECEASED",
            )
            cur.execute(
                """
                SELECT sw_people.record_person_death(
                  %s,%s,'npc-director:main','deceased NPC exclusion fixture'
                )
                """,
                (deceased_person_id, "bp33:hiring:integration:deceased-person:death"),
            )
            stale_person_id = seed_candidate(
                cur, given_name="Mika",
                source_ref="bp33:hiring:integration:superseded-evidence-person",
                suffix="STALE",
            )
            cur.execute(
                """
                SELECT * FROM sw_hr.record_civilian_candidate_evidence(
                  'BP33-HIRE-QUAL-STALE-REPLACEMENT',%s,'OCC-RET-001',
                  'qualification',NULL,'CERT-RETAIL-OPS','rejected',
                  'fixture:bp33:hiring:stale:qualification-replacement',
                  'generated_fictional_canon',0,'npc-director:main',
                  0,'npc-director:main','qualification evidence rejected by NPC HR',
                  'BP33-HIRE-QUAL-STALE','bp33:hiring:stale:evidence:qualification-replacement'
                )
                """,
                (stale_person_id,),
            )
            person_id = seed_candidate(
                cur, given_name="Nora",
                source_ref="bp33:hiring:integration:person",
                suffix="LIVING",
            )

            # Employer identity is supplied by the BP04 archive lookup below; no typed business row is created.

            cur.execute(
                """
                SELECT * FROM sw_hr.open_civilian_requisition(
                  %s,%s,NULL,NULL,%s,%s,%s,%s,%s,%s,%s,%s,
                  0,0,'npc-director:main','bp33:hiring:requisition',
                  'generated_fictional_canon','bp33:hiring:requisition:idempotency'
                )
                """,
                (
                    requisition_id, "BP33-HIRING-EMPLOYER",
                    "Retail Assistant", "OCC-RET-001", "customer service", "entry",
                    ["communication", "customer_service", "teamwork", "food_safety"],
                    ["CERT-RETAIL-OPS"],
                    "standard_day", 40,
                ),
            )

    connect = lambda: psycopg.connect(database_url)
    verifier = PostgresBP33CivilianQualificationVerifier(connect)
    requisitions = PostgresBP33CivilianRequisitionProvider(connect)
    profiles = PostgresBP33CandidateProfileProvider(connect)
    candidate_profiles = profiles.candidates_for(
        requisition_id=requisition_id, occupation_id="OCC-RET-001", world_tick=0
    )
    profiles_by_person = {item["person_ref"]: item for item in candidate_profiles}
    assert set(profiles_by_person) == {str(person_id), str(stale_person_id)}, candidate_profiles
    assert profiles_by_person[str(person_id)]["qualification_refs"] == ("CERT-RETAIL-OPS",)
    assert profiles_by_person[str(stale_person_id)]["qualification_refs"] == (), candidate_profiles
    assert verifier(stale_person_id, "OCC-RET-001", ("CERT-RETAIL-OPS",)) is False
    assert verifier(person_id, "OCC-RET-001", ("CERT-RETAIL-OPS",)) is True
    matcher = BP33CivilianRequisitionMatcher(
        next_open_requisition=requisitions.next_open_requisition,
        candidates_for=profiles.candidates_for,
        verify_qualifications=verifier,
    )
    class ArchiveLookup:
        def get(self, kind, identity):
            if kind == "business" and identity == "BP33-HIRING-EMPLOYER":
                return {
                    "business_id": identity,
                    "primary_establishment_id": "BP33-HIRING-ESTABLISHMENT",
                }
            if kind == "establishment" and identity == "BP33-HIRING-ESTABLISHMENT":
                return {
                    "establishment_id": identity,
                    "business_id": "BP33-HIRING-EMPLOYER",
                }
            return None

    employment_service = create_postgres_bp33_civilian_employment_service(
        connect,
        bp04_lookup=ArchiveLookup(),
        authorize=lambda action, resource, purpose: (
            purpose == "bp33_civilian_hiring"
            and (
                (action == "npc.employment.assign" and resource in {
                    f"person:{person_id}", "employer:BP33-HIRING-EMPLOYER"
                })
                or (action == "npc.employment.persist" and resource.startswith("employment:CIV-"))
            )
        ),
        verify_qualifications=verifier,
    )
    lifecycle = PostgresBP33CivilianRequisitionLifecycleWriter(connect)

    def complete_assignment(*, candidate, result, world_tick):
        lifecycle.fill(
            requisition_id=candidate["requisition_id"],
            employment_id=result.employment_id,
            world_tick=world_tick,
            actor_ref="npc-director:main",
            idempotency_key=candidate["idempotency_key"] + ":fill",
        )

    supervisor = BP33CivilianEmploymentSupervisor(
        employment_service=employment_service,
        next_assignment=matcher.next_assignment,
        director_actor_ref="npc-director:main",
        complete_assignment=complete_assignment,
    )
    result = supervisor.run_cycle(world_tick=0)
    assert result["status"] == "assigned" and result["assigned"] == 1, result
    employment_result = result["result"]
    assert employment_result.employment_status == "active", employment_result
    assert employment_result.replayed is False, employment_result

    with psycopg.connect(database_url) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT e.person_id,e.employer_business_id,e.occupation_id,
                       e.employment_status,e.schedule_template_id,e.weekly_hours,
                       r.requisition_status,r.filled_employment_id
                FROM sw_hr.employment e
                JOIN sw_hr.civilian_requisition r
                  ON r.requisition_id=%s
                WHERE e.employment_id=r.filled_employment_id
                """,
                (requisition_id,),
            )
            row = cur.fetchone()
            cur.execute(
                "SELECT count(*) FROM sw_hr.employment WHERE person_id=%s AND employment_status='active'",
                (person_id,),
            )
            active_jobs = cur.fetchone()[0]
    assert row == (
        person_id, "BP33-HIRING-EMPLOYER", "OCC-RET-001",
        "active", "standard_day", 40,
        "filled", employment_result.employment_id,
    ), row
    assert active_jobs == 1, active_jobs

    idle = supervisor.run_cycle(world_tick=1)
    assert idle["status"] == "idle" and idle["assigned"] == 0, idle
    print(
        "PASS: BP03 canonical NPC + sourced occupation/skills + current BP33 experience/"
        "qualification -> deceased and superseded-evidence exclusions -> persisted employment -> filled vacancy; "
        "second cycle idle, no duplicate hiring"
    )


if __name__ == "__main__":
    main()
