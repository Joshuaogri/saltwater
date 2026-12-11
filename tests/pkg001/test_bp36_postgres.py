"""BP36 PostgreSQL writer boundary tests; no live database is contacted."""
import unittest

from runtime.bp36_postgres import BP36PostgresError, BP36PostgresWriter
from runtime.bp36_social_context import SocialContextError


class Cursor:
    def __init__(self, *, fail_at=None, fetch_results=None, fetchall_results=None):
        self.calls = []
        self.fail_at = fail_at
        self.fetch_results = list(fetch_results or [])
        self.fetchall_results = list(fetchall_results or [])
        self.returned = ("00000000-0000-0000-0000-000000000036",)

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def execute(self, query, params=None):
        self.calls.append((query, params))
        if self.fail_at == len(self.calls):
            raise RuntimeError("simulated database failure")

    def fetchone(self):
        return self.fetch_results.pop(0) if self.fetch_results else self.returned

    def fetchall(self):
        return self.fetchall_results.pop(0) if self.fetchall_results else []


class Connection:
    def __init__(self, cursor):
        self.value = cursor
        self.committed = False
        self.rolled_back = False

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        self.committed = exc_type is None
        self.rolled_back = exc_type is not None
        return False

    def cursor(self):
        return self.value


class BP36PostgresWriterTests(unittest.TestCase):
    def test_household_read_authorizes_each_membership_before_fetching_details(self):
        cursor = Cursor(
            fetch_results=[("household-36", "premises:36", None, "ACTIVE",
                            "source:household:36", 1)],
            fetchall_results=[
                [("membership-36", 101, "source:membership:36")],
                [("membership-36", 101, "resident", "ACTIVE", 2, None)],
            ],
        )
        conn = Connection(cursor)
        decisions = []
        writer = BP36PostgresWriter(
            lambda: conn, lambda *args: decisions.append(args) or True,
        )
        result = writer.get_household(
            "household-36", actor_kind="npc_director",
            actor_ref="npc-director:director",
        )
        self.assertEqual(result["memberships"][0]["membership_id"], "membership-36")
        self.assertEqual([item[2:] for item in decisions], [
            ("social_context.household.read", "household:household-36",
             "social_context_access"),
            ("read", "source:household:36", "social_context_household_source"),
            ("read", "premises:36", "social_context_household_source"),
            ("social_context.membership.read", "membership:membership-36",
             "social_context_access"),
            ("read", "source:membership:36", "social_context_membership_source"),
            ("read", "person:101", "social_context_membership_source"),
        ])
        self.assertEqual(len(cursor.calls), 3)
        self.assertIn("SELECT m.membership_id::text", cursor.calls[1][0])
        self.assertIn("ANY(%s::uuid[])", cursor.calls[2][0])

    def test_household_read_denied_membership_does_not_fetch_or_return_membership_details(self):
        cursor = Cursor(
            fetch_results=[("household-36", "premises:36", None, "ACTIVE",
                            "source:household:36", 1)],
            fetchall_results=[ [("membership-36", 101, "source:membership:36")] ],
        )
        conn = Connection(cursor)
        decisions = []
        def authorize(*args):
            decisions.append(args)
            return args[2] != "social_context.membership.read"
        writer = BP36PostgresWriter(lambda: conn, authorize)
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            writer.get_household(
                "household-36", actor_kind="npc_director",
                actor_ref="npc-director:director",
            )
        self.assertEqual(len(cursor.calls), 2)
        self.assertFalse(conn.committed)
        self.assertTrue(conn.rolled_back)
        self.assertEqual(len(decisions), 4)

    def test_relationship_read_authorizes_before_connection_and_returns_canonical_parties(self):
        cursor = Cursor(
            fetch_results=[("rel-36", "FRIEND", "RECIPROCAL", "ASSERTED",
                            "UNVERIFIED", "MEDIUM", "RESTRICTED", "reported",
                            "source:rel:36", 1, 1)],
            fetchall_results=[[(101, 1), (202, 2)]],
        )
        conn = Connection(cursor)
        opened = []
        decisions = []
        writer = BP36PostgresWriter(
            lambda: opened.append(True) or conn,
            lambda *args: decisions.append(args) or True,
        )
        result = writer.get_relationship(
            "rel-36", actor_kind="player", actor_ref="player:1",
        )
        self.assertEqual(opened, [True])
        self.assertEqual([item[2:] for item in decisions], [
            ("social_context.relationship.read", "relationship:rel-36",
             "social_context_access"),
            ("read", "source:rel:36", "social_context_relationship_source"),
            ("read", "person:101", "social_context_relationship_party"),
            ("read", "person:202", "social_context_relationship_party"),
            ("social_context.relationship.read_classified",
             "relationship:rel-36/visibility:restricted",
             "social_context_classified_access"),
        ])
        self.assertEqual(result["person_ids"], (101, 202))
        self.assertEqual(len(cursor.calls), 2)

    def test_relationship_read_denies_revoked_source_before_returning_projection(self):
        cursor = Cursor(
            fetch_results=[("rel-36", "FRIEND", "RECIPROCAL", "ASSERTED",
                            "UNVERIFIED", "MEDIUM", "RESTRICTED", "reported",
                            "source:rel:36", 1, 1)],
            fetchall_results=[[(101, 1), (202, 2)]],
        )
        conn = Connection(cursor)
        decisions = []
        def authorize(*args):
            decisions.append(args)
            return args[3] != "source:rel:36"
        writer = BP36PostgresWriter(lambda: conn, authorize)
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            writer.get_relationship(
                "rel-36", actor_kind="player", actor_ref="player:1",
            )
        self.assertEqual(decisions[-1][3], "source:rel:36")
        self.assertFalse(conn.committed)

    def test_relationship_read_requires_separate_restricted_classification_grant(self):
        cursor = Cursor(
            fetch_results=[("rel-36", "FRIEND", "RECIPROCAL", "ASSERTED",
                            "UNVERIFIED", "MEDIUM", "RESTRICTED", "reported",
                            "source:rel:36", 1, 1)],
            fetchall_results=[[(101, 1), (202, 2)]],
        )
        conn = Connection(cursor)
        def authorize(actor_kind, actor_ref, action, resource, purpose):
            return action != "social_context.relationship.read_classified"
        writer = BP36PostgresWriter(lambda: conn, authorize)
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            writer.get_relationship(
                "rel-36", actor_kind="player", actor_ref="player:1",
            )
        self.assertFalse(conn.committed)

    def test_relationship_create_requires_person_read_before_database_write(self):
        opened = []
        decisions = []
        def authorize(*args):
            decisions.append(args)
            return args[3] != "person:202"
        writer = BP36PostgresWriter(lambda: opened.append(True), authorize)
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            writer.create_relationship(
                relationship_type="friend", person_ids=(101, 202),
                directionality="RECIPROCAL", source_ref="source:statement:36",
                basis="reported", confidence="LOW", visibility="RESTRICTED",
                actor_kind="player", actor_ref="player:1", tick=1,
                idempotency_key="bp36:person-deny:1",
            )
        self.assertEqual(opened, [])
        self.assertEqual(decisions[-1][3], "person:202")

    def test_denied_durable_social_read_never_opens_database(self):
        opened = []
        writer = BP36PostgresWriter(
            lambda: opened.append(True),
            lambda *args: False,
        )
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            writer.get_household(
                "household-36", actor_kind="player", actor_ref="player:1",
            )
        self.assertEqual(opened, [])

    def test_household_read_returns_only_current_membership_chain_leaves(self):
        cursor = Cursor(
            fetch_results=[("household-36", "bp04:premises:88", None,
                            "ACTIVE", "household:source", 3)],
            fetchall_results=[
                [("membership-current", 202, "source:membership:current"), ("membership-ended", 303, "source:membership:ended")],
                [
                    ("membership-current", 202, "resident", "ACTIVE", 4, None),
                    ("membership-ended", 303, "former", "ENDED", 1, 2),
                ],
            ],
        )
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        result = writer.get_household(
            "household-36", actor_kind="npc_director",
            actor_ref="npc-director:director",
        )
        self.assertEqual(len(result["memberships"]), 2)
        self.assertEqual(result["memberships"][0]["membership_id"], "membership-current")
        self.assertIn("NOT EXISTS", cursor.calls[1][0])

    def test_membership_read_is_scoped_to_exact_membership(self):
        cursor = Cursor(fetch_results=[(
            "membership-36", "household-36", 202, "resident", "ACTIVE",
            "membership:source", None, 4, None,
        )])
        conn = Connection(cursor)
        decisions = []
        writer = BP36PostgresWriter(
            lambda: conn, lambda *args: decisions.append(args) or True,
        )
        result = writer.get_household_membership(
            "membership-36", actor_kind="player", actor_ref="player:1",
        )
        self.assertEqual(result["person_id"], 202)
        self.assertEqual([item[2:] for item in decisions], [
            ("social_context.membership.read", "membership:membership-36",
             "social_context_access"),
            ("read", "source:membership:source", "social_context_membership_source"),
            ("read", "person:202", "social_context_membership_source"),
            ("read", "household:household-36", "social_context_membership_source"),
        ])

    def test_relationship_write_authorizes_before_opening_connection(self):
        opened = []
        cursor = Cursor(fetch_results=[None, ("00000000-0000-0000-0000-000000000036",)])
        conn = Connection(cursor)
        decisions = []

        def connect():
            opened.append(True)
            return conn

        def authorize(*args):
            decisions.append(args)
            return True

        writer = BP36PostgresWriter(connect, authorize)
        result = writer.create_relationship(
            relationship_type="friend",
            person_ids=(101, 202),
            directionality="RECIPROCAL",
            source_ref="source:statement:36",
            basis="reported by participant",
            confidence="MEDIUM",
            visibility="RESTRICTED",
            actor_kind="npc_director",
            actor_ref="npc-director:director",
            tick=12,
            idempotency_key="bp36:relationship:36",
        )
        self.assertEqual(result, "00000000-0000-0000-0000-000000000036")
        self.assertEqual(opened, [True])
        self.assertEqual(len(decisions), 4)
        self.assertEqual(decisions[0][2:], (
            "social_context.relationship.create",
            "social_context:relationships",
            "social_context_recording",
        ))
        self.assertEqual(len(cursor.calls), 7)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertIn("idempotency_key", cursor.calls[1][0])
        self.assertIn("INSERT INTO sw_social.relationship_record", cursor.calls[2][0])
        self.assertEqual(cursor.calls[3][1], (result, 101, 1))
        self.assertEqual(cursor.calls[4][1], (result, 202, 2))
        self.assertIn("INSERT INTO sw_social.relationship_state_version", cursor.calls[5][0])
        self.assertIn("INSERT INTO sw_social.social_context_event", cursor.calls[6][0])
        self.assertTrue(conn.committed)

    def test_denied_relationship_write_never_opens_database(self):
        opened = []
        writer = BP36PostgresWriter(
            lambda: opened.append(True),
            lambda *args: False,
        )
        with self.assertRaisesRegex(SocialContextError, "access denied"):
            writer.create_relationship(
                relationship_type="friend", person_ids=(1, 2),
                directionality="RECIPROCAL", source_ref="s1",
                basis="reported", confidence="LOW", visibility="RESTRICTED",
                actor_kind="player", actor_ref="player:1", tick=1,
                idempotency_key="bp36:deny:1",
            )
        self.assertEqual(opened, [])

    def test_relationship_transaction_rolls_back_when_event_insert_fails(self):
        cursor = Cursor(fail_at=4)
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        with self.assertRaisesRegex(BP36PostgresError, "transaction failed"):
            writer.create_relationship(
                relationship_type="friend", person_ids=(1, 2),
                directionality="RECIPROCAL", source_ref="s2",
                basis="reported", confidence="LOW", visibility="RESTRICTED",
                actor_kind="player", actor_ref="player:1", tick=1,
                idempotency_key="bp36:rollback:1",
            )
        self.assertTrue(conn.rolled_back)

    def test_relationship_exact_replay_returns_existing_id_without_mutation(self):
        event = (
            "RELATIONSHIP_ASSERTED", "relationship-36", "player", "player:1",
            "source:statement:36", 12,
            {"relationship_type": "FRIEND", "person_ids": [101, 202],
             "directionality": "RECIPROCAL", "confidence": "MEDIUM",
             "visibility": "RESTRICTED", "basis": "reported by participant"},
        )
        cursor = Cursor(fetch_results=[event])
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        result = writer.create_relationship(
            relationship_type="friend", person_ids=(101, 202),
            directionality="RECIPROCAL", source_ref="source:statement:36",
            basis="reported by participant", confidence="MEDIUM",
            visibility="RESTRICTED", actor_kind="player", actor_ref="player:1",
            tick=12, idempotency_key="bp36:relationship:36",
        )
        self.assertEqual(result, "relationship-36")
        self.assertEqual(len(cursor.calls), 2)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertTrue(conn.committed)

    def test_household_exact_replay_returns_existing_id_without_mutation(self):
        event = (
            "HOUSEHOLD_CREATED", "household-36", "player", "player:1",
            "household:s2", 3,
            {"premises_ref": "bp04:premises:88", "temporary_basis": None},
        )
        cursor = Cursor(fetch_results=[event])
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        result = writer.create_household(
            source_ref="household:s2", actor_kind="player",
            actor_ref="player:1", tick=3,
            idempotency_key="bp36:household:2",
            premises_ref="bp04:premises:88",
        )
        self.assertEqual(result, "household-36")
        self.assertEqual(len(cursor.calls), 2)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertTrue(conn.committed)

    def test_idempotency_key_reuse_with_different_payload_is_rejected(self):
        event = (
            "HOUSEHOLD_CREATED", "household-36", "player", "player:1",
            "household:s2", 3, {"premises_ref": "bp04:premises:88", "temporary_basis": None},
        )
        cursor = Cursor(fetch_results=[event])
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        with self.assertRaisesRegex(BP36PostgresError, "conflicts"):
            writer.create_household(
                source_ref="household:s2", actor_kind="player",
                actor_ref="player:1", tick=4,
                idempotency_key="bp36:household:2",
                premises_ref="bp04:premises:88",
            )
        self.assertEqual(len(cursor.calls), 2)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertTrue(conn.rolled_back)

    def test_add_household_member_checks_household_and_writes_event(self):
        cursor = Cursor(fetch_results=[None, ("ACTIVE",), None, ("membership-36",)])
        conn = Connection(cursor)
        decisions = []
        writer = BP36PostgresWriter(
            lambda: conn, lambda *args: decisions.append(args) or True,
        )
        result = writer.add_household_member(
            household_id="00000000-0000-0000-0000-000000000036",
            person_id=202, role="resident", source_ref="membership:source:1",
            actor_kind="npc_director", actor_ref="npc-director:director",
            tick=15, idempotency_key="bp36:membership:add:1",
        )
        self.assertEqual(result, "membership-36")
        self.assertEqual(len(decisions), 3)
        self.assertEqual(decisions[0][2:], (
            "social_context.membership.create",
            "household:00000000-0000-0000-0000-000000000036",
            "social_context_recording",
        ))
        self.assertEqual(len(cursor.calls), 7)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertIn("idempotency_key", cursor.calls[1][0])
        self.assertIn("FOR UPDATE", cursor.calls[2][0])
        self.assertIn("pg_advisory_xact_lock", cursor.calls[3][0])
        self.assertIn("NOT EXISTS", cursor.calls[4][0])
        self.assertIn("INSERT INTO sw_social.household_membership", cursor.calls[5][0])
        self.assertIn("HOUSEHOLD_MEMBER_ADDED", cursor.calls[6][0])
        self.assertTrue(conn.committed)

    def test_household_reentry_continues_ended_membership_chain(self):
        cursor = Cursor(fetch_results=[
            None,
            ("ACTIVE",),
            ("membership-ended-36", "ENDED", 10),
            ("membership-rejoined-36",),
        ])
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        result = writer.add_household_member(
            household_id="00000000-0000-0000-0000-000000000036",
            person_id=202, role="resident", source_ref="membership:source:rejoin",
            actor_kind="player", actor_ref="player:1",
            tick=15, idempotency_key="bp36:membership:rejoin:1",
        )
        self.assertEqual(result, "membership-rejoined-36")
        insert = cursor.calls[5]
        self.assertIn("supersedes_membership_id", insert[0])
        self.assertEqual(insert[1], (
            "00000000-0000-0000-0000-000000000036", 202, "resident",
            "membership:source:rejoin", "membership-ended-36", 15,
        ))
        self.assertTrue(conn.committed)

    def test_add_household_member_exact_replay_returns_existing_id_without_mutation(self):
        event = (
            "HOUSEHOLD_MEMBER_ADDED", "membership-36", "npc_director", "npc-director:director",
            "membership:source:1", 15,
            {"household_id": "00000000-0000-0000-0000-000000000036",
             "person_id": 202, "role": "resident"},
        )
        cursor = Cursor(fetch_results=[event])
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        result = writer.add_household_member(
            household_id="00000000-0000-0000-0000-000000000036",
            person_id=202, role="resident", source_ref="membership:source:1",
            actor_kind="npc_director", actor_ref="npc-director:director",
            tick=15, idempotency_key="bp36:membership:add:1",
        )
        self.assertEqual(result, "membership-36")
        self.assertEqual(len(cursor.calls), 2)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertTrue(conn.committed)

    def test_end_membership_appends_successor_instead_of_mutating_history(self):
        cursor = Cursor(fetch_results=[
            None,
            ("household-36", 202, "resident", 10, "ACTIVE"),
            ("membership-ended-36",),
        ])
        conn = Connection(cursor)
        decisions = []
        writer = BP36PostgresWriter(
            lambda: conn, lambda *args: decisions.append(args) or True,
        )
        result = writer.end_household_membership(
            membership_id="membership-active-36",
            source_ref="membership:source:end:1",
            reason="person moved out",
            actor_kind="player", actor_ref="player:1",
            tick=20, idempotency_key="bp36:membership:end:1",
        )
        self.assertEqual(result, "membership-ended-36")
        self.assertEqual(len(decisions), 2)
        self.assertEqual(decisions[0][2:], (
            "social_context.membership.end",
            "membership:membership-active-36",
            "social_context_recording",
        ))
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertIn("idempotency_key", cursor.calls[1][0])
        self.assertIn("FOR UPDATE", cursor.calls[2][0])
        self.assertIn("supersedes_membership_id", cursor.calls[3][0])
        self.assertEqual(cursor.calls[3][1], (
            "household-36", 202, "resident", "membership:source:end:1",
            "membership-active-36", 10, 20,
        ))
        self.assertIn("HOUSEHOLD_MEMBER_ENDED", cursor.calls[4][0])
        self.assertTrue(conn.committed)

    def test_end_household_membership_exact_replay_returns_existing_successor(self):
        event = (
            "HOUSEHOLD_MEMBER_ENDED", "membership-ended-36", "player", "player:1",
            "membership:source:end:1", 20,
            {"membership_id": "membership-active-36", "reason": "person moved out"},
        )
        cursor = Cursor(fetch_results=[event])
        conn = Connection(cursor)
        writer = BP36PostgresWriter(lambda: conn, lambda *args: True)
        result = writer.end_household_membership(
            membership_id="membership-active-36",
            source_ref="membership:source:end:1",
            reason="person moved out",
            actor_kind="player", actor_ref="player:1",
            tick=20, idempotency_key="bp36:membership:end:1",
        )
        self.assertEqual(result, "membership-ended-36")
        self.assertEqual(len(cursor.calls), 2)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertTrue(conn.committed)

    def test_household_write_requires_exactly_one_premises_or_temporary_basis(self):
        opened = []
        writer = BP36PostgresWriter(lambda: opened.append(True), lambda *args: True)
        with self.assertRaisesRegex(SocialContextError, "exactly one"):
            writer.create_household(
                source_ref="household:s1", actor_kind="player",
                actor_ref="player:1", tick=0,
                idempotency_key="bp36:household:1",
            )
        self.assertEqual(opened, [])

    def test_household_write_uses_bp42_and_records_event_atomically(self):
        cursor = Cursor(fetch_results=[None, ("00000000-0000-0000-0000-000000000036",)])
        conn = Connection(cursor)
        decisions = []
        writer = BP36PostgresWriter(
            lambda: conn,
            lambda *args: decisions.append(args) or True,
        )
        result = writer.create_household(
            source_ref="household:s2", actor_kind="player",
            actor_ref="player:1", tick=3,
            idempotency_key="bp36:household:2",
            premises_ref="bp04:premises:88",
        )
        self.assertEqual(result, "00000000-0000-0000-0000-000000000036")
        self.assertEqual(len(decisions), 3)
        self.assertEqual(decisions[0][2:], (
            "social_context.household.create",
            "social_context:households",
            "social_context_recording",
        ))
        self.assertEqual(len(cursor.calls), 4)
        self.assertIn("pg_advisory_xact_lock", cursor.calls[0][0])
        self.assertTrue(conn.committed)


if __name__ == "__main__":
    unittest.main()
