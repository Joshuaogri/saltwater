"""BP36 durable social-context acceptance over BP38 canonical records."""
from __future__ import annotations

import os
import unittest
from uuid import uuid4

import psycopg

from runtime.bp36_canonical_records import BP36CanonicalRecordWriter
from runtime.bp36_social_context import SocialContextError
from runtime.bp38_record_store import PostgresRecordStore


class BP36CanonicalRecordTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.database_url = os.environ.get("DATABASE_URL")
        if not cls.database_url:
            raise unittest.SkipTest("DATABASE_URL is required for disposable BP36 acceptance")

    def connect(self):
        return psycopg.connect(self.database_url)

    def writer(self, authorize=None):
        storage_authorize = lambda *_args: True
        records = PostgresRecordStore(self.connect, storage_authorize)
        return BP36CanonicalRecordWriter(
            records, authorize or (lambda *_args: True), "npc-director:main",
        )

    def test_relationship_and_household_lifecycles_are_durable_and_idempotent(self):
        suffix = uuid4().hex
        actor = f"player:{uuid4()}"
        writer = self.writer()
        relationship = writer.create_relationship(
            relationship_type="FRIEND", person_ids=(101, 202),
            directionality="RECIPROCAL", source_ref=f"bp36:relationship-source:{suffix}",
            basis="Disposable relationship assertion", confidence="MEDIUM",
            visibility="RESTRICTED", actor_kind="player", actor_ref=actor,
            tick=1, idempotency_key=f"relationship-create-{suffix}",
        )
        self.assertEqual(writer.create_relationship(
            relationship_type="FRIEND", person_ids=(101, 202),
            directionality="RECIPROCAL", source_ref=f"bp36:relationship-source:{suffix}",
            basis="Disposable relationship assertion", confidence="MEDIUM",
            visibility="RESTRICTED", actor_kind="player", actor_ref=actor,
            tick=1, idempotency_key=f"relationship-create-{suffix}",
        ), relationship)
        with self.assertRaises(SocialContextError):
            writer.transition_relationship(
                relationship_id=relationship, status="ACTIVE",
                source_ref=f"bp36:relationship-verify:{suffix}",
                reason="No verification supplied", actor_kind="player",
                actor_ref=actor, tick=2,
                idempotency_key=f"relationship-unverified-{suffix}",
            )
        writer.transition_relationship(
            relationship_id=relationship, status="ACTIVE",
            source_ref=f"bp36:relationship-verify:{suffix}",
            reason="Both parties verified", actor_kind="player",
            actor_ref=actor, tick=2,
            idempotency_key=f"relationship-verified-{suffix}",
            verification="VERIFIED",
        )
        self.assertEqual(writer.transition_relationship(
            relationship_id=relationship, status="ACTIVE",
            source_ref=f"bp36:relationship-verify:{suffix}",
            reason="Both parties verified", actor_kind="player",
            actor_ref=actor, tick=2,
            idempotency_key=f"relationship-verified-{suffix}",
            verification="VERIFIED",
        ), relationship)
        current = writer.get_relationship(relationship, actor_kind="player", actor_ref=actor)
        self.assertEqual(current["status"], "ACTIVE")
        self.assertEqual(current["person_ids"], (101, 202))
        self.assertEqual(len(current["transition_history"]), 1)

        household = writer.create_household(
            source_ref=f"bp36:household-source:{suffix}",
            premises_ref=f"BP04-PREMISES-{suffix}",
            actor_kind="player", actor_ref=actor, tick=3,
            idempotency_key=f"household-create-{suffix}",
        )
        membership = writer.add_household_member(
            household_id=household, person_id=101, role="resident",
            source_ref=f"bp36:membership-source:{suffix}",
            actor_kind="player", actor_ref=actor, tick=4,
            idempotency_key=f"membership-create-{suffix}",
        )
        self.assertEqual(writer.add_household_member(
            household_id=household, person_id=101, role="resident",
            source_ref=f"bp36:membership-source:{suffix}",
            actor_kind="player", actor_ref=actor, tick=4,
            idempotency_key=f"membership-create-{suffix}",
        ), membership)
        self.assertEqual(len(writer.get_household(
            household, actor_kind="player", actor_ref=actor,
        )["memberships"]), 1)
        writer.end_household_membership(
            membership_id=membership, source_ref=f"bp36:membership-end:{suffix}",
            reason="NPC moved residence", actor_kind="player",
            actor_ref=actor, tick=5,
            idempotency_key=f"membership-end-{suffix}",
        )
        ended = writer.get_household_membership(
            membership, actor_kind="player", actor_ref=actor,
        )
        self.assertEqual(ended["status"], "ENDED")
        self.assertEqual(ended["end_tick"], 5)

        with self.connect() as conn:
            contracts = conn.execute(
                "SELECT count(*) FROM sw_core.record_schema_contract "
                "WHERE owner_domain='social_context' AND owning_blueprint='BP-36' AND schema_version=1"
            ).fetchone()[0]
            self.assertEqual(contracts, 3)
            counts = conn.execute(
                "SELECT record_type,count(*) FROM sw_core.canonical_record "
                "WHERE owner_domain='social_context' AND payload_json::text LIKE %s "
                "GROUP BY record_type",
                (f"%{suffix}%",),
            ).fetchall()
            self.assertTrue(counts)

    def test_restricted_relationship_disclosure_fails_closed(self):
        suffix = uuid4().hex
        actor = f"player:{uuid4()}"
        writer = self.writer()
        relationship = writer.create_relationship(
            relationship_type="FAMILY", person_ids=(303, 404),
            directionality="RECIPROCAL", source_ref=f"bp36:restricted-source:{suffix}",
            basis="Restricted test relationship", confidence="LOW",
            visibility="RESTRICTED", actor_kind="player", actor_ref=actor,
            tick=1, idempotency_key=f"restricted-create-{suffix}",
        )
        denied = self.writer(
            lambda _kind, _actor, action, _resource, _purpose:
                action != "social_context.relationship.read_classified"
        )
        with self.assertRaises(SocialContextError):
            denied.get_relationship(relationship, actor_kind="player", actor_ref=actor)


if __name__ == "__main__":
    unittest.main()
