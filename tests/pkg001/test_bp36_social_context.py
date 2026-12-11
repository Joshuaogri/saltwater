"""BP36 compact relationship and household acceptance tests."""
import unittest
from dataclasses import FrozenInstanceError

from runtime.bp36_social_context import (
    SocialContextError, add_household_member, create_household,
    create_relationship, end_household_membership, transition_relationship,
    read_relationship, read_household, read_household_membership,
    bp36_bp03_knowledge_restore_validator, bp36_social_context_restore_validator, bp36_social_context_restore_gate,
    bp42_social_context_authorizer,
    PostgresBP03PersonKnowledgeReader,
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

    def test_membership_read_authorizes_exact_membership_not_entire_household(self):
        household = create_household(
            source_ref="source:household:scope", actor_kind="player",
            actor_ref="player:1", tick=1, premises_ref="premises:scope",
        )
        membership = add_household_member(
            household, person_ref="bp03:person:scope", role="resident",
            source_ref="source:membership:scope", actor_kind="player",
            actor_ref="player:1", tick=2,
        )
        calls = []
        result = read_household_membership(
            membership, actor_kind="npc_director",
            actor_ref="npc-director:director",
            authorize=lambda *args: calls.append(args) or True,
        )
        self.assertIs(result, membership)
        self.assertEqual(calls[0][2:], (
            "social_context.membership.read",
            f"membership:{membership.membership_id}",
            "social_context_access",
        ))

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
        self.assertEqual(calls[0], (
            "npc_director", "npc-director:7",
            "social_context.relationship.read",
            f"relationship:{relationship.relationship_id}",
            "social_context_access",
        ))
        self.assertIn(("npc_director", "npc-director:7", "read",
                       "source:statement:1", "social_context_relationship_source"), calls)
        self.assertIn(("npc_director", "npc-director:7", "read",
                       "person:1", "social_context_relationship_source"), calls)
        self.assertIn(("npc_director", "npc-director:7", "social_context.relationship.read_classified",
                       f"relationship:{relationship.relationship_id}/visibility:restricted",
                       "social_context_classified_access"), calls)

    def test_relationship_read_fails_closed_when_source_or_linked_person_is_denied(self):
        relationship = self.relationship()
        for denied in ("source:statement:1", "person:2"):
            with self.subTest(denied=denied):
                def authorize(actor_kind, actor_ref, action, resource, purpose):
                    return resource != denied
                with self.assertRaises(SocialContextError):
                    read_relationship(
                        relationship, actor_kind="player", actor_ref="player:1",
                        authorize=authorize,
                    )

    def test_relationship_read_requires_separate_classified_visibility_grant(self):
        relationship = self.relationship()
        def authorize(actor_kind, actor_ref, action, resource, purpose):
            if action == "social_context.relationship.read_classified":
                return False
            return True
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            read_relationship(
                relationship, actor_kind="player", actor_ref="player:1",
                authorize=authorize,
            )

    def test_public_relationship_does_not_require_classified_visibility_grant(self):
        relationship = create_relationship(
            relationship_type="friend", party_refs=("person:1", "person:2"),
            source_ref="source:statement:1", basis="publicly recorded",
            actor_kind="npc_director", actor_ref="npc-director:1", tick=3,
            visibility="PUBLIC",
        )
        calls = []
        result = read_relationship(
            relationship, actor_kind="player", actor_ref="player:1",
            authorize=lambda *args: calls.append(args) or True,
        )
        self.assertIs(result, relationship)
        self.assertFalse(any(call[2] == "social_context.relationship.read_classified"
                             for call in calls))

    def test_household_read_requires_premises_and_source_access(self):
        household = create_household(
            source_ref="source:household:restricted", actor_kind="player",
            actor_ref="player:1", tick=1, premises_ref="premises:42",
        )
        for denied in ("source:household:restricted", "premises:42"):
            with self.subTest(denied=denied):
                with self.assertRaises(SocialContextError):
                    read_household(
                        household, actor_kind="player", actor_ref="player:1",
                        authorize=lambda a, b, c, resource, p: resource != denied,
                    )

    def test_membership_read_requires_person_and_source_access(self):
        household = create_household(
            source_ref="source:household:42", actor_kind="player",
            actor_ref="player:1", tick=1, premises_ref="premises:42",
        )
        membership = add_household_member(
            household, person_ref="bp03:person:42", role="resident",
            source_ref="source:membership:42", actor_kind="player",
            actor_ref="player:1", tick=2,
        )
        for denied in ("source:membership:42", "bp03:person:42"):
            with self.subTest(denied=denied):
                with self.assertRaises(SocialContextError):
                    read_household_membership(
                        membership, actor_kind="player", actor_ref="player:1",
                        authorize=lambda a, b, c, resource, p: resource != denied,
                    )

    def test_bp42_authorizer_exception_fails_closed(self):
        relationship = self.relationship()
        def unavailable(*args):
            raise RuntimeError("policy provider unavailable")
        with self.assertRaisesRegex(SocialContextError, "authorization is unavailable"):
            read_relationship(
                relationship, actor_kind="player", actor_ref="player:1",
                authorize=unavailable,
            )


    def test_bp36_reads_existing_bp03_knowledge_with_bp42_and_as_of_tick(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        class Cursor:
            def __init__(self):
                self.query = None
                self.params = None
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params):
                self.query, self.params = query, params
            def fetchall(self):
                return [(17, 42, "received", "SW-INFO:STATEMENT-17",
                         901, 12, 6, 0.85, "BP03-KNOWLEDGE:17")]
        class Connection:
            def __init__(self, cursor): self.cursor_value = cursor
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return self.cursor_value

        cursor = Cursor()
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.NPC_DIRECTOR,
                "social_context.person_knowledge.read",
                "person:42",
                "npc_knowledge_projection",
            ),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "SW-INFO:STATEMENT-17",
                      "npc_knowledge_projection:information"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "source:BP03-KNOWLEDGE:17",
                      "npc_knowledge_projection:source"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "event:901",
                      "npc_knowledge_projection:source"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "person:12",
                      "npc_knowledge_projection:source_person"),
        ), audit, policy_version="bp42-bp03-knowledge-1")
        reader = PostgresBP03PersonKnowledgeReader(
            lambda: Connection(cursor), bp42_social_context_authorizer(policy),
        )
        items = reader.read_for_person(
            42, actor_kind="npc_director", actor_ref="npc-director:director",
            as_of_tick=8,
        )
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0].information_ref, "SW-INFO:STATEMENT-17")
        self.assertEqual(items[0].source_person_id, 12)
        self.assertEqual(cursor.params, (42, 8, 8))
        self.assertIn("acquired_tick<=%s", cursor.query)
        self.assertIn("recorded_tick<=%s", cursor.query)
        self.assertIn("FROM sw_people.person_knowledge_item", cursor.query)
        self.assertEqual(len(audit.records), 5)
        self.assertTrue(all(item.allowed for item in audit.records))

    def test_bp36_denied_knowledge_read_does_not_open_database(self):
        from runtime.bp42_game_access import GameAccessPolicy, InMemoryGameAccessAudit
        opened = []
        reader = PostgresBP03PersonKnowledgeReader(
            lambda: opened.append(True),
            bp42_social_context_authorizer(
                GameAccessPolicy((), InMemoryGameAccessAudit())
            ),
        )
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            reader.read_for_person(
                42, actor_kind="npc_director", actor_ref="npc-director:director",
                as_of_tick=8,
            )
        self.assertEqual(opened, [])

    def test_bp36_knowledge_reader_rejects_invalid_person_and_tick_before_query(self):
        opened = []
        reader = PostgresBP03PersonKnowledgeReader(
            lambda: opened.append(True),
            authorize=lambda *args: True,
        )
        for person_id, tick in ((0, 1), (42, -1), (True, 1)):
            with self.subTest(person_id=person_id, tick=tick):
                with self.assertRaises(SocialContextError):
                    reader.read_for_person(
                        person_id, actor_kind="npc_director",
                        actor_ref="npc-director:director", as_of_tick=tick,
                    )
        self.assertEqual(opened, [])


    def test_bp36_adapter_uses_real_bp42_policy_and_audits_npc_director_read(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        relationship = self.relationship()
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.NPC_DIRECTOR,
                "social_context.relationship.read",
                "relationship:*",
                "social_context_access",
            ),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "source:*",
                      "social_context_relationship_source"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "person:*",
                      "social_context_relationship_source"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "social_context.relationship.read_classified",
                      "relationship:*", "social_context_classified_access"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "source:*",
                      "social_context_relationship_history"),
        ), audit, policy_version="bp42-bp36-read-1")
        authorize = bp42_social_context_authorizer(policy)
        result = read_relationship(
            relationship, actor_kind="npc_director",
            actor_ref="npc-director:director", authorize=authorize,
        )
        self.assertIs(result, relationship)
        self.assertEqual(len(audit.records), 6)
        self.assertTrue(all(item.allowed for item in audit.records))
        self.assertEqual(audit.records[0].resource, f"relationship:{relationship.relationship_id}")
        self.assertEqual(audit.records[1].resource, "source:statement:1")
        self.assertEqual(audit.records[2].resource, "person:1")
        self.assertEqual(audit.records[3].resource, "person:2")
        self.assertEqual(audit.records[4].resource,
                         f"relationship:{relationship.relationship_id}/visibility:restricted")

    def test_bp36_real_bp42_policy_default_denies_player_without_grant(self):
        from runtime.bp42_game_access import GameAccessPolicy, InMemoryGameAccessAudit
        relationship = self.relationship()
        policy = GameAccessPolicy((), InMemoryGameAccessAudit())
        authorize = bp42_social_context_authorizer(policy)
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            read_relationship(
                relationship, actor_kind="player", actor_ref="player:1",
                authorize=authorize,
            )


    def test_bp39_restore_validator_checks_bp03_knowledge_chronology_read_only(self):
        class Cursor:
            def __init__(self): self.calls = []
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params):
                self.calls.append((query, params))
            def fetchone(self): return (27, 0)
        class Connection:
            def __init__(self): self.cursor_value = Cursor(); self.closed = False
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return self.cursor_value
            def close(self): self.closed = True
        conn = Connection()
        validate = bp36_bp03_knowledge_restore_validator(lambda: conn, 120)
        gate = validate({"checkpoint_id": "checkpoint:1"})
        self.assertEqual(gate["status"], "pass")
        self.assertEqual(gate["record_count"], 27)
        self.assertEqual(gate["checkpoint_tick"], 120)
        self.assertEqual(conn.cursor_value.calls[0][1], (120, 120))
        self.assertIn("sw_people.person_knowledge_item", conn.cursor_value.calls[0][0])
        self.assertIn("sw_core.simulation_event", conn.cursor_value.calls[0][0])
        self.assertTrue(conn.closed)

    def test_bp39_restore_validator_fails_on_future_or_invalid_knowledge_rows(self):
        class Cursor:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params): pass
            def fetchone(self): return (27, 2)
        class Connection:
            def __init__(self): self.closed = False
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor()
            def close(self): self.closed = True
        conn = Connection()
        gate = bp36_bp03_knowledge_restore_validator(lambda: conn, 120)({})
        self.assertEqual(gate["status"], "fail")
        self.assertEqual(gate["invalid_chronology_or_source_count"], 2)
        self.assertTrue(conn.closed)


    def test_bp39_social_context_restore_validator_passes_consistent_owner_history(self):
        class Cursor:
            def __init__(self): self.calls = []
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params): self.calls.append((query, params))
            def fetchone(self): return (3, 3, 4, 1, 2, 7, 0, {})
        class Connection:
            def __init__(self): self.cursor_value = Cursor(); self.closed = False
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return self.cursor_value
            def close(self): self.closed = True
        conn = Connection()
        validate = bp36_social_context_restore_validator(lambda: conn, 106)
        gate = validate({"checkpoint_id": "checkpoint:bp39"})
        self.assertEqual(gate["status"], "pass")
        self.assertEqual(gate["relationship_state_version_count"], 3)
        self.assertEqual(gate["household_membership_count"], 2)
        self.assertEqual(gate["invalid_record_count"], 0)
        self.assertEqual(len(conn.cursor_value.calls[0][1]), 6)
        self.assertIn("relationship_state_version", conn.cursor_value.calls[0][0])
        self.assertIn("household_membership", conn.cursor_value.calls[0][0])
        self.assertTrue(conn.closed)

    def test_bp39_social_context_restore_validator_fails_on_invalid_history(self):
        class Cursor:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params): pass
            def fetchone(self): return (3, 3, 4, 1, 2, 7, 2, {"membership_event": 2})
        class Connection:
            def __init__(self): self.closed = False
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor()
            def close(self): self.closed = True
        conn = Connection()
        gate = bp36_social_context_restore_validator(lambda: conn, 106)({"checkpoint_id": "checkpoint:bp39"})
        self.assertEqual(gate["status"], "fail")
        self.assertEqual(gate["invalid_record_count"], 2)
        self.assertEqual(gate["invalid_issue_counts"], {"membership_event": 2})
        self.assertTrue(conn.closed)

    def test_bp39_domain_gate_uses_exact_checkpoint_manifest_tick(self):
        from uuid import uuid4
        checkpoint_id = uuid4()
        opened = []
        class Cursor:
            def __init__(self, response): self.response = response; self.query = None; self.params = None
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params):
                self.query, self.params = query, params
            def fetchone(self): return self.response
        class Connection:
            def __init__(self, response):
                self.cursor_value = Cursor(response); self.closed = False
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return self.cursor_value
            def close(self): self.closed = True
        responses = [(106,), (3, 3, 4, 1, 2, 7, 0, {})]
        def connect():
            conn = Connection(responses.pop(0))
            opened.append(conn)
            return conn
        gate = bp36_social_context_restore_gate(connect)({"checkpoint_id": str(checkpoint_id)})
        self.assertEqual(gate["status"], "pass")
        self.assertEqual(gate["checkpoint_tick"], 106)
        self.assertEqual(opened[0].cursor_value.params, (checkpoint_id,))
        self.assertEqual(opened[1].cursor_value.params, (106, 106, 106, 106, 106, 106))
        self.assertTrue(all(conn.closed for conn in opened))

    def test_bp39_social_context_restore_validator_fails_closed_on_query_error(self):
        class Cursor:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params): raise RuntimeError("restore target unavailable")
        class Connection:
            def __init__(self): self.closed = False
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor()
            def close(self): self.closed = True
        conn = Connection()
        gate = bp36_social_context_restore_validator(lambda: conn, 106)({"checkpoint_id": "checkpoint:bp39"})
        self.assertEqual(gate["status"], "fail")
        self.assertEqual(gate["reason"], "bp36_social_context_restore_validation_failed")
        self.assertTrue(conn.closed)


if __name__ == "__main__":
    unittest.main()
