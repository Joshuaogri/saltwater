"""BP36 real PostgreSQL acceptance; run only against disposable PostgreSQL."""
import os
import unittest

import psycopg

from runtime.bp36_postgres import BP36PostgresError, BP36PostgresWriter
from runtime.bp36_social_context import (
    SocialContextError,
    bp42_social_context_authorizer,
)
from runtime.bp42_game_access import (
    GameAccessPolicy,
    InMemoryGameAccessAudit,
    GameGrant,
    GameActorKind,
)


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
            ("social_context.relationship.read", "relationship:*", "social_context_access"),
        )
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy(
            tuple(GameGrant(GameActorKind.PLAYER, action, resource, purpose)
                  for action, resource, purpose in actions),
            audit,
            policy_version="bp36-disposable-integration-v1",
        )
        authorize = bp42_social_context_authorizer(policy)
        writer = BP36PostgresWriter(self.connect, authorize)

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
        relationship = writer.get_relationship(
            relationship_id, actor_kind="player", actor_ref=actor_ref,
        )
        self.assertEqual(relationship["person_ids"], person_ids)
        self.assertEqual(relationship["status"], "ASSERTED")

        with self.assertRaisesRegex(BP36PostgresError, "conflicts"):
            writer.create_relationship(
                relationship_type="friend", person_ids=person_ids,
                directionality="RECIPROCAL", source_ref=relationship_source,
                basis="different basis", confidence="MEDIUM",
                visibility="RESTRICTED", actor_kind="player",
                actor_ref=actor_ref, tick=104,
                idempotency_key=relationship_key,
            )

        self.assertGreaterEqual(len(audit.records), 10)
        denied_connects = []
        denied_policy = GameAccessPolicy(
            (),
            InMemoryGameAccessAudit(),
            policy_version="bp36-disposable-default-deny-v1",
        )
        denied = BP36PostgresWriter(
            lambda: denied_connects.append(True),
            bp42_social_context_authorizer(denied_policy),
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
                   WHERE idempotency_key IN (%s,%s,%s))
                """,
                (household_id, relationship_id, household_key, add_key, end_key),
            ).fetchone()
        self.assertEqual(counts, (1, 1, 3))


if __name__ == "__main__":
    unittest.main()
