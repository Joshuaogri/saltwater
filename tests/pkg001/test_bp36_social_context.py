"""BP36 compact relationship and household acceptance tests."""
import unittest
from dataclasses import FrozenInstanceError

from runtime.bp36_social_context import (
    SocialContextError, add_household_member, create_household,
    create_relationship, end_household_membership, transition_relationship,
    read_relationship, read_household, read_household_membership,
)


class BP36SocialContextTests(unittest.TestCase):
    def relationship(self):
        return create_relationship(
            relationship_type="friend", party_refs=("person:1", "person:2"),
            source_ref="source:statement:1", basis="reported by participant",
            actor_kind="npc_director", actor_ref="npc-director:1", tick=3,
        )

    def test_relationship_is_sourced_and_unverified_by_default(self):
        r = self.relationship()
        self.assertEqual(r.status, "ASSERTED")
        self.assertEqual(r.verification, "UNVERIFIED")
        self.assertEqual(r.events[0].source_ref, "source:statement:1")

    def test_duplicate_parties_and_missing_source_are_rejected(self):
        with self.assertRaises(SocialContextError):
            create_relationship(relationship_type="friend", party_refs=("p1", "p1"),
                source_ref="s1", basis="reported", actor_kind="player",
                actor_ref="player:1", tick=0)
        with self.assertRaises(SocialContextError):
            create_relationship(relationship_type="friend", party_refs=("p1", "p2"),
                source_ref="", basis="reported", actor_kind="player",
                actor_ref="player:1", tick=0)

    def test_verification_is_explicit_and_audited(self):
        r = self.relationship()
        with self.assertRaises(SocialContextError):
            transition_relationship(r, status="ACTIVE", source_ref="s2",
                reason="confirmed", actor_kind="player", actor_ref="player:1", tick=4)
        verified = transition_relationship(r, status="ACTIVE", verification="VERIFIED",
            source_ref="s2", reason="reviewed source", actor_kind="player",
            actor_ref="player:1", tick=4)
        self.assertEqual(verified.status, "ACTIVE")
        self.assertEqual(len(verified.events), 2)

    def test_dispute_preserves_prior_assertion(self):
        r = self.relationship()
        disputed = transition_relationship(r, status="DISPUTED", verification="DISPUTED",
            source_ref="s3", reason="participant disputes type", actor_kind="npc_director",
            actor_ref="npc-director:2", tick=5)
        self.assertEqual(len(disputed.events), 2)
        self.assertEqual(disputed.events[0], r.events[0])

    def test_relationship_history_is_immutable(self):
        r = self.relationship()
        with self.assertRaises(FrozenInstanceError):
            r.status = "ACTIVE"

    def test_household_requires_real_or_temporary_basis(self):
        with self.assertRaises(SocialContextError):
            create_household(source_ref="s1", actor_kind="player", actor_ref="player:1", tick=0)
        h = create_household(source_ref="s1", actor_kind="player", actor_ref="player:1",
                             tick=0, temporary_basis="temporary accommodation")
        self.assertEqual(h.status, "ACTIVE")

    def test_membership_add_end_and_population_separation(self):
        h = create_household(source_ref="s1", actor_kind="npc_director",
            actor_ref="npc-director:1", tick=1, premises_ref="premises:1")
        m = add_household_member(h, person_ref="bp03:person:1", role="adult",
            source_ref="s2", actor_kind="npc_director", actor_ref="npc-director:1", tick=2)
        with self.assertRaises(SocialContextError):
            add_household_member(h, person_ref="bp03:person:1", role="adult",
                source_ref="s2", actor_kind="npc_director", actor_ref="npc-director:1",
                tick=3, existing_memberships=(m,))
        ended = end_household_membership(m, source_ref="s3", reason="moved out",
            actor_kind="player", actor_ref="player:1", tick=4)
        self.assertEqual(ended.status, "ENDED")
        self.assertEqual(ended.person_ref, m.person_ref)

    def test_membership_cannot_end_before_start(self):
        h = create_household(source_ref="s1", actor_kind="player", actor_ref="player:1",
            tick=5, premises_ref="premises:1")
        m = add_household_member(h, person_ref="p1", role="housemate", source_ref="s2",
            actor_kind="player", actor_ref="player:1", tick=6)
        with self.assertRaises(SocialContextError):
            end_household_membership(m, source_ref="s3", reason="invalid",
                actor_kind="player", actor_ref="player:1", tick=4)


    def test_bp42_authorization_required_for_relationship_and_household_reads(self):
        relationship = self.relationship()
        household = create_household(
            source_ref="source:household:1", actor_kind="npc_director",
            actor_ref="npc-director:1", tick=1, premises_ref="premises:1",
        )
        membership = add_household_member(
            household, person_ref="bp03:person:1", role="adult",
            source_ref="source:membership:1", actor_kind="npc_director",
            actor_ref="npc-director:1", tick=2,
        )
        with self.assertRaises(SocialContextError):
            read_relationship(
                relationship, actor_kind="player", actor_ref="player:1",
                authorize=None,
            )
        with self.assertRaises(SocialContextError):
            read_household(
                household, actor_kind="player", actor_ref="player:1",
                authorize=lambda *args: False,
            )
        with self.assertRaises(SocialContextError):
            read_household_membership(
                membership, actor_kind="npc_director", actor_ref="npc-director:1",
                authorize=lambda *args: None,
            )

    def test_bp42_read_authorizer_receives_actor_action_resource_and_purpose(self):
        relationship = self.relationship()
        calls = []
        def authorize(actor_kind, actor_ref, action, resource, purpose):
            calls.append((actor_kind, actor_ref, action, resource, purpose))
            return True

        result = read_relationship(
            relationship, actor_kind="npc_director", actor_ref="npc-director:7",
            authorize=authorize,
        )
        self.assertIs(result, relationship)
        self.assertEqual(calls, [(
            "npc_director", "npc-director:7",
            "social_context.relationship.read",
            f"relationship:{relationship.relationship_id}",
            "social_context_access",
        )])

    def test_bp42_authorizer_exception_fails_closed(self):
        relationship = self.relationship()
        def unavailable(*args):
            raise RuntimeError("policy provider unavailable")
        with self.assertRaisesRegex(SocialContextError, "authorization is unavailable"):
            read_relationship(
                relationship, actor_kind="player", actor_ref="player:1",
                authorize=unavailable,
            )


if __name__ == "__main__":
    unittest.main()
