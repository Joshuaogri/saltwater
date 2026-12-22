"""Disposable PostgreSQL end-to-end test for trusted officer tool authentication.

Requires PGHOST/PGPORT/PGUSER/PGPASSWORD/PGDATABASE and a migrated disposable
Saltwater schema. Never point this test at production.
"""
from __future__ import annotations

import os
import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import psycopg
from psycopg.types.json import Jsonb

from runtime.officer_application import create_postgres_officer_tool_application
from runtime.bp10_npc_patrol_postgres import PostgresNPCPatrolInputReader
from runtime.player_host_adapter import TrustedHostContext
from runtime.postgres_sessions import PostgresSessionLifecycle
from runtime.security import PrincipalKind


class Provider:
    def __init__(self, credential: str):
        self.credential = credential

    def resolve(self, context: TrustedHostContext) -> str:
        if not isinstance(context, TrustedHostContext):
            raise PermissionError("trusted context required")
        return self.credential


def connect():
    return psycopg.connect(
        host=os.environ["PGHOST"],
        port=os.environ.get("PGPORT", "5432"),
        user=os.environ["PGUSER"],
        password=os.environ["PGPASSWORD"],
        dbname=os.environ["PGDATABASE"],
    )


@unittest.skipUnless(os.environ.get("PGHOST"), "requires disposable PostgreSQL")
class PostgresOfficerApplicationIntegrationTests(unittest.TestCase):
    def test_bp10_npc_patrol_reader_executes_against_authoritative_disposable_schema(self):
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT world_tick FROM sw_runtime.state WHERE singleton=1")
                world_tick = cur.fetchone()[0]
                cur.execute(
                    "SELECT count(*) FROM sw_police.field_activity WHERE source_ref LIKE 'bp10:npc-patrol:%'"
                )
                before = cur.fetchone()[0]

        # Exercise the real BP08/BP09/BP32/BP33/BP37 SQL reader against the
        # disposable schema. Route feasibility is deliberately false here:
        # this verifies the live query and fail-closed no-route path without
        # creating an NPC activity or relying on invented geography.
        reader = PostgresNPCPatrolInputReader(
            connect,
            lambda origin, checkpoints, tick, unit_type: False,
        )
        # This test isolates the authoritative PostgreSQL eligibility query;
        # BP42 policy enforcement is covered by its dedicated adapter tests.
        # Supply the trusted authorizer dependency explicitly rather than
        # leaving the reader unbound and failing before the SQL is exercised.
        reader.bind_bp42(lambda action, resource, purpose: True)
        snapshot = reader(world_tick)
        self.assertIsInstance(snapshot, dict)
        self.assertIsInstance(snapshot.get("opportunities"), list)
        for field in ("officer_present", "officer_qualified", "unit_available", "resources_ready"):
            self.assertIs(type(snapshot.get(field)), bool, field)
        self.assertEqual(snapshot.get("known_information_refs"), ())

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT count(*) FROM sw_police.field_activity WHERE source_ref LIKE 'bp10:npc-patrol:%'"
                )
                after = cur.fetchone()[0]
        self.assertEqual(after, before, "read-only NPC eligibility evaluation must not start patrol work")

    def test_persisted_officer_session_tool_boundary_and_durable_audit(self):
        principal_id = uuid4()
        action = "officer.integration_probe"
        resource = f"officer:integration-probe:{principal_id}"
        now = datetime.now(timezone.utc)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT world_tick FROM sw_runtime.state WHERE singleton=1")
                runtime_tick = cur.fetchone()[0]
                cur.execute("SELECT policy_version FROM sw_auth.policy_version WHERE active=true LIMIT 1")
                policy = cur.fetchone()
                if policy is None:
                    cur.execute(
                        "INSERT INTO sw_auth.policy_version(policy_version,description,active) VALUES (%s,%s,true)",
                        (f"officer-integration-{principal_id}", "Disposable officer tool integration policy"),
                    )
                # Bootstrap is permanently closed by earlier acceptance tests.
                # Create disposable canonical identities only while the runtime
                # is active, using the committed tick; never reopen bootstrap.
                cur.execute(
                    "UPDATE sw_runtime.state SET state=2,player_present=true WHERE singleton=1"
                )
                cur.execute("SELECT world_tick FROM sw_runtime.state WHERE singleton=1")
                runtime_tick = cur.fetchone()[0]
                cur.execute("SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSON_CREATED'")
                person_event_type = cur.fetchone()[0]
                cur.execute("SELECT event_type_id FROM sw_core.event_type WHERE event_code='POPULATION_STATE_CHANGED'")
                population_event_type = cur.fetchone()[0]
                cur.execute("SELECT event_type_id FROM sw_core.event_type WHERE event_code='PERSONNEL_APPOINTED'")
                personnel_event_type = cur.fetchone()[0]
                admin_principal_id = uuid4()
                cur.execute(
                    """
                    INSERT INTO sw_auth.principal
                      (principal_id,issuer,subject,principal_kind,status)
                    VALUES (%s,%s,%s,'administrator','active')
                    """,
                    (admin_principal_id, "saltwater-disposable-test", str(admin_principal_id)),
                )
                cur.execute(
                    "INSERT INTO sw_auth.principal_role(principal_id,role_code,assigned_by) VALUES (%s,'recruitment_approver',%s)",
                    (admin_principal_id, admin_principal_id),
                )
                test_people = []
                for index in range(2):
                    suffix = uuid4().hex
                    source = f"OFFICER-TOOL-TEST:{suffix}"
                    cur.execute(
                        """
                        INSERT INTO sw_core.simulation_event
                          (event_type_id,occurred_at,world_tick,subject_kind,source_ref,attributes,idempotency_key)
                        VALUES (%s,clock_timestamp(),%s,'person',%s,%s,%s)
                        RETURNING event_id
                        """,
                        (person_event_type, runtime_tick, source + ":person", Jsonb({"fixture": True}), source + ":person"),
                    )
                    person_event = cur.fetchone()[0]
                    cur.execute(
                        """
                        INSERT INTO sw_people.person
                          (given_name,family_name,created_tick,source_ref,last_event_id)
                        VALUES (%s,%s,%s,%s,%s)
                        RETURNING person_id
                        """,
                        ("OfficerTest", f"Fixture-{suffix[:12]}", runtime_tick, source + ":person", person_event),
                    )
                    person_id = cur.fetchone()[0]
                    cur.execute(
                        """
                        INSERT INTO sw_core.simulation_event
                          (event_type_id,occurred_at,world_tick,subject_kind,subject_id,
                           source_ref,attributes,idempotency_key)
                        VALUES (%s,clock_timestamp(),%s,'person',%s,%s,%s,%s)
                        RETURNING event_id
                        """,
                        (population_event_type, runtime_tick, person_id, source + ":population",
                         Jsonb({"life_status": 1, "scope_status": 1}), source + ":population"),
                    )
                    population_event = cur.fetchone()[0]
                    cur.execute(
                        """
                        INSERT INTO sw_people.population_state
                          (person_id,life_status,scope_status,effective_tick,last_event_id,active_police_service)
                        VALUES (%s,1,1,%s,%s,true)
                        """,
                        (person_id, runtime_tick, population_event),
                    )
                    cur.execute(
                        """
                        INSERT INTO sw_core.simulation_event
                          (event_type_id,occurred_at,world_tick,subject_kind,subject_id,
                           source_ref,attributes,idempotency_key)
                        VALUES (%s,clock_timestamp(),%s,'person',%s,%s,%s,%s)
                        RETURNING event_id
                        """,
                        (personnel_event_type, runtime_tick, person_id, source + ":appointment",
                         Jsonb({"personnel_category": "sworn_officer", "service_standing": "established",
                                 "authorised_by_principal_id": str(admin_principal_id)}),
                         source + ":appointment"),
                    )
                    appointment_event = cur.fetchone()[0]
                    personnel_id = uuid4()
                    cur.execute(
                        """
                        INSERT INTO sw_police.personnel
                          (personnel_id,person_id,service_number,service_standing,service_status,
                           personnel_category,supervisor_person_id,appointment_tick,
                           appointment_source,appointment_event_id)
                        VALUES (%s,%s,%s,'established','active','sworn_officer',NULL,%s,%s,%s)
                        """,
                        (personnel_id, person_id, "SWP-TEST-" + suffix[:12], runtime_tick,
                         source + ":appointment", appointment_event),
                    )
                    test_people.append(person_id)
                active_person_id, other_person_id = test_people
                cur.execute(
                    """
                    INSERT INTO sw_auth.principal
                      (principal_id,issuer,subject,principal_kind,status,person_id)
                    VALUES (%s,%s,%s,'officer','active',%s)
                    """,
                    (principal_id, "saltwater-disposable-test", str(principal_id), active_person_id),
                )
                cur.execute(
                    "INSERT INTO sw_auth.principal_role(principal_id,role_code) VALUES (%s,'officer')",
                    (principal_id,),
                )

        issued = PostgresSessionLifecycle(connect).issue(
            principal_id,
            lifetime=timedelta(minutes=10),
            active_person_id=active_person_id,
            now=now,
        )
        try:
            app = create_postgres_officer_tool_application(
                connect, Provider(issued.credential)
            )
            verified = app.verifier.verify(issued.credential)
            self.assertIsNotNone(verified)
            self.assertEqual(verified.principal_id, principal_id)
            self.assertEqual(verified.principal_kind, PrincipalKind.OFFICER)
            self.assertEqual(verified.active_person_id, active_person_id)
            self.assertIn("officer", verified.roles)

            context = TrustedHostContext(
                f"disposable-host-{principal_id}",
                datetime.now(timezone.utc) + timedelta(minutes=2),
            )
            response = app.handle({"command_text": "help"}, context)
            self.assertTrue(response["ok"], response)
            self.assertIn("patrol start", response["message"])
            self.assertNotIn(issued.credential, response["message"])
            self.assertNotIn(context.host_session_ref, response["message"])

            decision = app.authorization.decide(
                issued.credential,
                action=action,
                resource=resource,
                purpose="active_play",
                expected_principal_id=principal_id,
                expected_principal_kind=PrincipalKind.OFFICER,
            )
            self.assertFalse(decision.allowed, "ungranted probe must default-deny")
            with connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT allowed,reason FROM sw_auth.audit
                        WHERE principal_id=%s AND session_id=%s AND action=%s
                        ORDER BY audit_id DESC LIMIT 1
                        """,
                        (principal_id, issued.session_id, action),
                    )
                    audit = cur.fetchone()
            self.assertIsNotNone(audit, "authorization decision must be durably audited")
            self.assertFalse(audit[0])

            # A principal cannot switch its active session onto another
            # otherwise-valid officer's BP06 dossier.
            switched_principal_id = uuid4()
            with connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        INSERT INTO sw_auth.principal
                          (principal_id,issuer,subject,principal_kind,status,person_id)
                        VALUES (%s,%s,%s,'officer','active',%s)
                        """,
                        (switched_principal_id, "saltwater-disposable-test",
                         str(switched_principal_id), active_person_id),
                    )
                    cur.execute(
                        "INSERT INTO sw_auth.principal_role(principal_id,role_code) VALUES (%s,'officer')",
                        (switched_principal_id,),
                    )
            switched = PostgresSessionLifecycle(connect).issue(
                switched_principal_id,
                lifetime=timedelta(minutes=10),
                active_person_id=other_person_id,
                now=now,
            )
            try:
                self.assertIsNone(
                    app.verifier.verify(switched.credential),
                    "officer session must not switch away from its principal's canonical person",
                )
            finally:
                PostgresSessionLifecycle(connect).revoke(
                    switched.session_id, principal_id=switched_principal_id
                )
        finally:
            PostgresSessionLifecycle(connect).revoke(
                issued.session_id, principal_id=principal_id
            )


if __name__ == "__main__":
    unittest.main()
