"""BP36 real PostgreSQL acceptance; run only against disposable PostgreSQL."""
import hashlib
import os
import unittest

import psycopg

from runtime.bp36_postgres import BP36PostgresError, BP36PostgresWriter
from runtime.bp36_social_context import (
    SocialContextError, bp36_social_context_restore_validator,
)
from runtime.bp36_postgres_authorization import create_bp36_postgres_authorizer
from runtime.postgres_security import PostgresSessionVerifier


class BP36PostgresIntegrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        database_url = os.environ.get("DATABASE_URL")
        if not database_url:
            raise unittest.SkipTest("DATABASE_URL is required for disposable PostgreSQL acceptance")
        cls.database_url = database_url

    def connect(self):
        return psycopg.connect(self.database_url)

    def test_transactional_lifecycle_replay_reads_and_fail_closed_authorization(self):
        suffix = __import__("uuid").uuid4().hex
        actor_ref = f"player:bp36-integration:{suffix}"
        with self.connect() as conn:
            conn.execute(
                """
                UPDATE sw_runtime.state
                SET state=1,player_present=false
                WHERE singleton=1 AND state=0 AND bootstrap_open=true AND world_tick=0
                """
            )
            first_person = conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s)",
                ("BP36", f"First-{suffix[:12]}",
                 f"BP36:INTEGRATION:PERSON:1:{suffix}", actor_ref,
                 "Disposable BP36 PostgreSQL acceptance fixture"),
            ).fetchone()[0]
            second_person = conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s)",
                ("BP36", f"Second-{suffix[:12]}",
                 f"BP36:INTEGRATION:PERSON:2:{suffix}", actor_ref,
                 "Disposable BP36 PostgreSQL acceptance fixture"),
            ).fetchone()[0]
        person_ids = (int(first_person), int(second_person))

        actions = (
            ("social_context.household.create", "social_context:households", "social_context_recording"),
            ("social_context.membership.create", "household:*", "social_context_recording"),
            ("social_context.membership.end", "membership:*", "social_context_recording"),
            ("social_context.household.read", "household:*", "social_context_access"),
            ("social_context.membership.read", "membership:*", "social_context_access"),
            ("social_context.relationship.create", "social_context:relationships", "social_context_recording"),
            ("social_context.relationship.transition", "relationship:*", "social_context_recording"),
            ("social_context.relationship.read", "relationship:*", "social_context_access"),
        )
        from uuid import uuid4
        principal_id = uuid4()
        actor_ref = f"player:{principal_id}"
        session_id = uuid4()
        token = f"bp36-disposable-token:{suffix}"
        service_principal_id = uuid4()
        service_session_id = uuid4()
        service_actor_ref = f"npc-director:{service_principal_id}"
        service_token = f"bp36-disposable-director-token:{suffix}"
        policy_version = f"bp36-disposable-{suffix}"
        with self.connect() as conn:
            conn.execute("UPDATE sw_auth.policy_version SET active=false WHERE active")
            conn.execute(
                "INSERT INTO sw_auth.policy_version(policy_version,description,active) VALUES (%s,%s,true)",
                (policy_version, "Disposable BP36 integration policy"),
            )
            conn.execute(
                """
                INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
                VALUES (%s,%s,%s,'player','active')
                """,
                (principal_id, "saltwater-bp36-integration", str(principal_id)),
            )
            conn.execute(
                """
                INSERT INTO sw_auth.session
                  (session_id,principal_id,credential_digest,status,issued_at,expires_at,policy_version)
                VALUES (%s,%s,%s,'active',now()-interval '1 minute',
                        now()+interval '1 hour',%s)
                """,
                (session_id, principal_id, hashlib.sha256(token.encode("utf-8")).digest(), policy_version),
            )
            for action, resource, purpose in actions:
                conn.execute(
                    """
                    INSERT INTO sw_auth.permission_grant
                      (action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from)
                    VALUES (%s,%s,%s,'allow',%s,%s,now()-interval '1 minute')
                    """,
                    (action, resource, purpose, principal_id, policy_version),
                )
            # BP36 linked-record reads are separately authorised by BP42.
            # Seed only the exact disposable source/person/household references
            # exercised by this integration lifecycle; recording grants do not
            # implicitly confer permission to read linked identities.
            linked_reads = [
                (f"source:bp36:integration:household-source:{suffix}", "social_context_household_source"),
                (f"source:bp36:integration:membership-source:{suffix}", "social_context_membership_source"),
                (f"source:bp36:integration:membership-end-source:{suffix}", "social_context_membership_source"),
                (f"source:bp36:integration:membership-rejoin-source:{suffix}", "social_context_membership_source"),
                (f"source:bp36:integration:relationship-source:{suffix}", "social_context_relationship_source"),
                (f"source:bp36:integration:relationship-verify-source:{suffix}", "social_context_relationship_source"),
                (f"source:bp36:integration:relationship-dispute-source:{suffix}", "social_context_relationship_source"),
                (f"person:{person_ids[0]}", "social_context_membership_source"),
                (f"person:{person_ids[0]}", "social_context_relationship_party"),
                (f"person:{person_ids[1]}", "social_context_relationship_party"),
                ("household:*", "social_context_membership_source"),
            ]
            for resource, purpose in linked_reads:
                conn.execute(
                    """
                    INSERT INTO sw_auth.permission_grant
                      (action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from)
                    VALUES ('read',%s,%s,'allow',%s,%s,now()-interval '1 minute')
                    """,
                    (resource, purpose, principal_id, policy_version),
                )
            conn.execute(
                """
                INSERT INTO sw_auth.permission_grant
                  (action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from)
                VALUES ('social_context.relationship.read_classified',
                        'relationship:*/visibility:restricted',
                        'social_context_classified_access','allow',%s,%s,
                        now()-interval '1 minute')
                """,
                (principal_id, policy_version),
            )
            conn.execute(
                """
                INSERT INTO sw_auth.principal(principal_id,issuer,subject,principal_kind,status)
                VALUES (%s,%s,%s,'service','active')
                """,
                (service_principal_id, "saltwater-bp36-integration", str(service_principal_id)),
            )
            conn.execute(
                """
                INSERT INTO sw_auth.session
                  (session_id,principal_id,credential_digest,status,issued_at,expires_at,policy_version)
                VALUES (%s,%s,%s,'active',now()-interval '1 minute',
                        now()+interval '1 hour',%s)
                """,
                (service_session_id, service_principal_id,
                 hashlib.sha256(service_token.encode("utf-8")).digest(), policy_version),
            )
            conn.execute(
                """
                INSERT INTO sw_auth.permission_grant
                  (action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from)
                VALUES ('social_context.household.read','household:*','social_context_access',
                        'allow',%s,%s,now()-interval '1 minute')
                """,
                (service_principal_id, policy_version),
            )
            matching = conn.execute(
                """
                SELECT grant_id,effect,principal_id,policy_version
                FROM sw_auth.matching_permission_grants(
                  %s,%s,%s,%s,now()
                )
                """,
                (session_id, actions[0][0], actions[0][1], actions[0][2]),
            ).fetchall()
        self.assertEqual(len(matching), 1, f"BP42 matching-grant function returned {matching!r}")
        with self.connect() as conn:
            source_matching = conn.execute(
                """
                SELECT grant_id,effect,principal_id,policy_version
                FROM sw_auth.matching_permission_grants(
                  %s,'read',%s,'social_context_household_source',now()
                )
                """,
                (session_id, f"source:bp36:integration:household-source:{suffix}"),
            ).fetchall()
        self.assertEqual(
            len(source_matching), 1,
            f"BP42 linked household-source grant did not match: {source_matching!r}",
        )
        verified = PostgresSessionVerifier(self.connect).verify(token)
        self.assertIsNotNone(verified, "BP42 PostgreSQL session verifier rejected the seeded player session")
        self.assertEqual(verified.principal_id, principal_id)
        self.assertEqual(verified.policy_version, policy_version)
        authorize = create_bp36_postgres_authorizer(
            self.connect,
            lambda actor: token if actor == actor_ref else None,
            lambda actor: service_token if actor == service_actor_ref else None,
        )
        if not authorize("player", actor_ref, actions[0][0], actions[0][1], actions[0][2]):
            with self.connect() as conn:
                diagnostic = conn.execute(
                    """
                    SELECT allowed,reason,action,resource,purpose,policy_version
                    FROM sw_auth.audit WHERE session_id=%s ORDER BY audit_id DESC LIMIT 1
                    """,
                    (session_id,),
                ).fetchone()
            self.fail(f"BP42 durable authorization denied the seeded grant: {diagnostic!r}")
        writer = BP36PostgresWriter(self.connect, authorize)
        self.assertTrue(authorize(
            "npc_director", service_actor_ref,
            "social_context.household.read", "household:bp36-service-check",
            "social_context_access",
        ))

        household_key = f"bp36:integration:household:{suffix}"
        household_id = writer.create_household(
            source_ref=f"bp36:integration:household-source:{suffix}",
            actor_kind="player", actor_ref=actor_ref, tick=100,
            idempotency_key=household_key,
            temporary_basis="Disposable PostgreSQL integration fixture",
        )
        self.assertEqual(writer.create_household(
            source_ref=f"bp36:integration:household-source:{suffix}",
            actor_kind="player", actor_ref=actor_ref, tick=100,
            idempotency_key=household_key,
            temporary_basis="Disposable PostgreSQL integration fixture",
        ), household_id)

        add_key = f"bp36:integration:membership-add:{suffix}"
        membership_id = writer.add_household_member(
            household_id=household_id, person_id=person_ids[0], role="resident",
            source_ref=f"bp36:integration:membership-source:{suffix}",
            actor_kind="player", actor_ref=actor_ref, tick=101,
            idempotency_key=add_key,
        )
        self.assertEqual(writer.add_household_member(
            household_id=household_id, person_id=person_ids[0], role="resident",
            source_ref=f"bp36:integration:membership-source:{suffix}",
            actor_kind="player", actor_ref=actor_ref, tick=101,
            idempotency_key=add_key,
        ), membership_id)

        end_key = f"bp36:integration:membership-end:{suffix}"
        ended_id = writer.end_household_membership(
            membership_id=membership_id,
            source_ref=f"bp36:integration:membership-end-source:{suffix}",
            reason="disposable acceptance lifecycle",
            actor_kind="player", actor_ref=actor_ref, tick=102,
            idempotency_key=end_key,
        )
        self.assertEqual(writer.end_household_membership(
            membership_id=membership_id,
            source_ref=f"bp36:integration:membership-end-source:{suffix}",
            reason="disposable acceptance lifecycle",
            actor_kind="player", actor_ref=actor_ref, tick=102,
            idempotency_key=end_key,
        ), ended_id)

        rejoined_id = writer.add_household_member(
            household_id=household_id, person_id=person_ids[0], role="resident",
            source_ref=f"bp36:integration:membership-rejoin-source:{suffix}",
            actor_kind="player", actor_ref=actor_ref, tick=103,
            idempotency_key=f"bp36:integration:membership-rejoin:{suffix}",
        )
        self.assertNotEqual(rejoined_id, membership_id)
        with self.connect() as conn:
            conn.execute(
                """
                INSERT INTO sw_auth.permission_grant
                  (action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from)
                VALUES ('social_context.membership.read',%s,'social_context_membership_history',
                        'allow',%s,%s,now()-interval '1 minute')
                """,
                (f"membership:{membership_id}", principal_id, policy_version),
            )
        current = writer.get_household(household_id, actor_kind="player", actor_ref=actor_ref)
        self.assertEqual(len(current["memberships"]), 1)
        self.assertEqual(current["memberships"][0]["membership_id"], rejoined_id)
        self.assertEqual(current["memberships"][0]["status"], "ACTIVE")
        historical = writer.get_household_membership(
            ended_id, actor_kind="player", actor_ref=actor_ref,
        )
        self.assertEqual(historical["status"], "ENDED")
        self.assertEqual(historical["supersedes_membership_id"], membership_id)

        relationship_key = f"bp36:integration:relationship:{suffix}"
        relationship_source = f"bp36:integration:relationship-source:{suffix}"
        relationship_id = writer.create_relationship(
            relationship_type="friend", person_ids=person_ids,
            directionality="RECIPROCAL", source_ref=relationship_source,
            basis="Disposable PostgreSQL integration fixture",
            confidence="MEDIUM", visibility="RESTRICTED",
            actor_kind="player", actor_ref=actor_ref, tick=104,
            idempotency_key=relationship_key,
        )
        self.assertEqual(writer.create_relationship(
            relationship_type="friend", person_ids=person_ids,
            directionality="RECIPROCAL", source_ref=relationship_source,
            basis="Disposable PostgreSQL integration fixture",
            confidence="MEDIUM", visibility="RESTRICTED",
            actor_kind="player", actor_ref=actor_ref, tick=104,
            idempotency_key=relationship_key,
        ), relationship_id)
        with self.connect() as conn:
            conn.execute(
                """
                INSERT INTO sw_auth.permission_grant
                  (action,resource_pattern,purpose,effect,principal_id,policy_version,valid_from)
                VALUES
                  ('social_context.relationship.read',%s,'social_context_access',
                   'allow',%s,%s,now()-interval '1 minute'),
                  ('social_context.relationship.read_classified',%s,'social_context_classified_access',
                   'allow',%s,%s,now()-interval '1 minute')
                """,
                (f"relationship:{relationship_id}", principal_id, policy_version,
                 f"relationship:{relationship_id}/visibility:restricted", principal_id, policy_version),
            )
        relationship = writer.get_relationship(
            relationship_id, actor_kind="player", actor_ref=actor_ref,
        )
        self.assertEqual(relationship["person_ids"], person_ids)
        self.assertEqual(relationship["status"], "ASSERTED")
        self.assertEqual(relationship["verification"], "UNVERIFIED")

        verify_key = f"bp36:integration:relationship-verify:{suffix}"
        self.assertEqual(writer.transition_relationship(
            relationship_id=relationship_id, status="ACTIVE", verification="VERIFIED",
            source_ref=f"bp36:integration:relationship-verify-source:{suffix}",
            reason="independent source review completed", actor_kind="player",
            actor_ref=actor_ref, tick=105, idempotency_key=verify_key,
        ), relationship_id)
        self.assertEqual(writer.transition_relationship(
            relationship_id=relationship_id, status="ACTIVE", verification="VERIFIED",
            source_ref=f"bp36:integration:relationship-verify-source:{suffix}",
            reason="independent source review completed", actor_kind="player",
            actor_ref=actor_ref, tick=105, idempotency_key=verify_key,
        ), relationship_id)
        verified_relationship = writer.get_relationship(
            relationship_id, actor_kind="player", actor_ref=actor_ref,
        )
        self.assertEqual(verified_relationship["status"], "ACTIVE")
        self.assertEqual(verified_relationship["verification"], "VERIFIED")
        dispute_key = f"bp36:integration:relationship-dispute:{suffix}"
        writer.transition_relationship(
            relationship_id=relationship_id, status="DISPUTED", verification="DISPUTED",
            source_ref=f"bp36:integration:relationship-dispute-source:{suffix}",
            reason="a party contests the asserted connection", actor_kind="player",
            actor_ref=actor_ref, tick=106, idempotency_key=dispute_key,
        )
        disputed_relationship = writer.get_relationship(
            relationship_id, actor_kind="player", actor_ref=actor_ref,
        )
        self.assertEqual(disputed_relationship["status"], "DISPUTED")
        self.assertEqual(disputed_relationship["verification"], "DISPUTED")

        restore_gate = bp36_social_context_restore_validator(self.connect, 106)(
            {"checkpoint_id": "disposable:bp39:bp36"}
        )
        self.assertEqual(restore_gate["status"], "pass", restore_gate)
        self.assertEqual(restore_gate["relationship_count"], 1)
        self.assertEqual(restore_gate["relationship_state_version_count"], 3)
        self.assertEqual(restore_gate["household_count"], 1)
        self.assertEqual(restore_gate["household_membership_count"], 3)
        earlier_gate = bp36_social_context_restore_validator(self.connect, 105)(
            {"checkpoint_id": "disposable:bp39:bp36:earlier"}
        )
        self.assertEqual(earlier_gate["status"], "fail", earlier_gate)
        with self.connect() as conn:
            state_versions = conn.execute(
                "SELECT status,verification FROM sw_social.relationship_state_version "
                "WHERE relationship_id=%s::uuid ORDER BY effective_tick,created_at",
                (relationship_id,),
            ).fetchall()
            self.assertEqual(state_versions, [
                ("ASSERTED", "UNVERIFIED"), ("ACTIVE", "VERIFIED"),
                ("DISPUTED", "DISPUTED"),
            ])
            with self.assertRaises(psycopg.errors.RaiseException):
                conn.execute(
                    "UPDATE sw_social.relationship_state_version SET reason='tampered' "
                    "WHERE relationship_id=%s::uuid",
                    (relationship_id,),
                )
                conn.commit()

        with self.assertRaisesRegex(BP36PostgresError, "conflicts"):
            writer.create_relationship(
                relationship_type="friend", person_ids=person_ids,
                directionality="RECIPROCAL", source_ref=relationship_source,
                basis="different basis", confidence="MEDIUM",
                visibility="RESTRICTED", actor_kind="player",
                actor_ref=actor_ref, tick=104,
                idempotency_key=relationship_key,
            )

        denied_connects = []
        denied = BP36PostgresWriter(
            lambda: denied_connects.append(True),
            create_bp36_postgres_authorizer(
                lambda: denied_connects.append(True), lambda actor: None,
            ),
        )
        with self.assertRaises(SocialContextError):
            denied.get_household(household_id, actor_kind="player", actor_ref=actor_ref)
        self.assertEqual(denied_connects, [])

        with self.connect() as conn:
            counts = conn.execute(
                """
                SELECT
                  (SELECT count(*) FROM sw_social.household_record WHERE household_id=%s::uuid),
                  (SELECT count(*) FROM sw_social.relationship_record WHERE relationship_id=%s::uuid),
                  (SELECT count(*) FROM sw_social.social_context_event
                   WHERE idempotency_key IN (%s,%s,%s)),
                  (SELECT count(*) FROM sw_auth.audit WHERE session_id IN (%s,%s))
                """,
                (household_id, relationship_id, household_key, add_key, end_key, session_id, service_session_id),
            ).fetchone()
        self.assertEqual(counts[:3], (1, 1, 3))
        self.assertGreaterEqual(counts[3], 10)


if __name__ == "__main__":
    unittest.main()
