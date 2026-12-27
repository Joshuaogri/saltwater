import unittest
from datetime import datetime, timezone
from unittest.mock import patch

from runtime.bp42_game_access import (
    GameAccessDecision, GameAccessError, GameAccessPolicy, GameActor, GameActorKind, GameGrant,
    InMemoryGameAccessAudit, NPC_DIRECTOR_AUDIT_PRINCIPAL_ID,
    PostgresGameAccessAuditSink, prepare_authorized_projection,
)


class BP42GameAccessTests(unittest.TestCase):
    def setUp(self):
        self.player = GameActor("player:primary", GameActorKind.PLAYER)
        self.director = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        self.audit = InMemoryGameAccessAudit()
        self.policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "case.inspect", "case/*", "active_play"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "npc.act", "npc/*", "simulation_cycle"),
            GameGrant(GameActorKind.PLAYER, "case.inspect", "case/restricted", "active_play", False),
            GameGrant(GameActorKind.PLAYER, "reveal_hidden_truth", "case/*", "player_requested_reveal"),
        ), self.audit)

    def test_durable_director_audit_rejects_non_director_actor_before_database(self):
        sink = PostgresGameAccessAuditSink(lambda: self.fail("database must not be opened"))
        decision = GameAccessDecision(
            "player:primary", "read", "case:CASE-1", "active_play",
            True, "test", "bp42-test", datetime.now(timezone.utc),
        )
        with self.assertRaisesRegex(ValueError, "non-director"):
            sink.append(decision)
        self.assertEqual(sink.records, ())

    def test_durable_director_audit_accepts_canonical_bp03_service_actor(self):
        with patch("runtime.bp42_game_access.PostgresAuditSink") as postgres_sink:
            sink = PostgresGameAccessAuditSink(lambda: None)
            decision = GameAccessDecision(
                f"npc-director:{NPC_DIRECTOR_AUDIT_PRINCIPAL_ID}",
                "social_context.person_knowledge.read",
                "person:17",
                "npc_knowledge_projection",
                True,
                "explicit_allow",
                "bp42-director-baseline-6",
                datetime.now(timezone.utc),
            )
            sink.append(decision)
            postgres_sink.return_value.append.assert_called_once()
            self.assertTrue(sink.verify())

    def test_durable_audit_failure_prevents_in_memory_acceptance(self):
        def unavailable():
            raise RuntimeError("audit database unavailable")
        sink = PostgresGameAccessAuditSink(unavailable)
        decision = GameAccessDecision(
            "npc-director:main", "read", "unit:SWPS-1", "npc_patrol_input",
            True, "test", "bp42-director-baseline-3", datetime.now(timezone.utc),
        )
        with self.assertRaisesRegex(RuntimeError, "unavailable"):
            sink.append(decision)
        self.assertEqual(sink.records, ())

    def test_only_canonical_player_and_director_actor_shapes_are_accepted(self):
        with self.assertRaises(GameAccessError):
            GameActor("officer:17", GameActorKind.PLAYER)
        with self.assertRaises(GameAccessError):
            GameActor("npc:17", GameActorKind.NPC_DIRECTOR)
        for malformed in ("player:", "player: ", "player:\\nadmin", "player:officer/17",
                          "npc-director:", "npc-director: ", "npc-director:main\\n"):
            kind = GameActorKind.NPC_DIRECTOR if malformed.startswith("npc-director:") else GameActorKind.PLAYER
            with self.subTest(actor_ref=malformed), self.assertRaises(GameAccessError):
                GameActor(malformed, kind)
        with self.assertRaises(GameAccessError):
            GameActor("player:primary", "unregistered")

    def test_common_projection_requires_record_source_and_field_grants(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "record:R1", "review"),
            GameGrant(GameActorKind.PLAYER, "read", "source:S1", "review:source"),
            GameGrant(GameActorKind.PLAYER, "read_field", "record:R1/field/title", "review"),
        ), InMemoryGameAccessAudit())
        view = prepare_authorized_projection(
            policy, self.player, action="read", resource="record:R1",
            purpose="review", source_refs=("S1",),
            payload={"title": "Restricted record", "secret": "not requested"},
            fields=("title",),
        )
        self.assertEqual(view, {"title": "Restricted record"})
        with self.assertRaises(GameAccessError):
            prepare_authorized_projection(
                policy, self.player, action="export", resource="record:R1",
                purpose="review", source_refs=("S1",),
                payload={"title": "Restricted record"}, fields=("title",),
            )

    def test_academy_director_record_grant_requires_pending_queue_scope(self):
        policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.NPC_DIRECTOR, "read",
                "record:police_personnel:personnel.file:*/academy-queue/pending*",
                "canonical_record_read",
            ),
        ), InMemoryGameAccessAudit())
        queued = "record:police_personnel:personnel.file:7a9f/academy-queue/pending"
        self.assertTrue(policy.decide(
            self.director, action="read", resource=queued,
            purpose="canonical_record_read",
        ).allowed)
        self.assertTrue(policy.decide(
            self.director, action="read",
            resource=queued + "/field/applications",
            purpose="canonical_record_read",
        ).allowed)
        self.assertFalse(policy.decide(
            self.director, action="read",
            resource="record:police_personnel:personnel.file:7a9f",
            purpose="canonical_record_read",
        ).allowed)

    def test_explicit_player_and_director_grants(self):
        self.assertTrue(self.policy.decide(self.player, action="case.inspect",
                                           resource="case/12", purpose="active_play").allowed)
        self.assertTrue(self.policy.decide(self.director, action="npc.act",
                                           resource="npc/officer/17", purpose="simulation_cycle").allowed)

    def test_default_deny_and_actor_separation(self):
        denied = self.policy.decide(self.director, action="case.inspect",
                                    resource="case/12", purpose="active_play")
        self.assertFalse(denied.allowed)
        self.assertEqual(denied.reason, "default_deny")
        self.assertFalse(self.policy.decide(self.player, action="npc.act",
                                            resource="npc/officer/17", purpose="simulation_cycle").allowed)

    def test_explicit_deny_overrides_allow(self):
        denied = self.policy.decide(self.player, action="case.inspect",
                                    resource="case/restricted", purpose="active_play")
        self.assertFalse(denied.allowed)
        self.assertEqual(denied.reason, "explicit_deny")

    def test_hidden_truth_is_player_only_and_exact_bingo(self):
        for trigger in ("Bingo", " bingo", "bingo ", "bingo!", "not bingo", None):
            self.assertFalse(self.policy.decide(self.player, action="reveal_hidden_truth",
                resource="case/12", purpose="player_requested_reveal",
                reveal_trigger=trigger).allowed)
        self.assertTrue(self.policy.decide(self.player, action="reveal_hidden_truth",
            resource="case/12", purpose="player_requested_reveal", reveal_trigger="bingo").allowed)
        self.assertFalse(self.policy.decide(self.director, action="reveal_hidden_truth",
            resource="case/12", purpose="player_requested_reveal", reveal_trigger="bingo").allowed)

    def test_broad_grants_cannot_override_hidden_truth_resource_deny(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "hidden_truth/*", "ordinary_gameplay"),
            GameGrant(GameActorKind.PLAYER, "read_hidden_truth", "hidden_truth/*", "ordinary_gameplay"),
            GameGrant(GameActorKind.PLAYER, "reveal_hidden_truth", "hidden_truth/*", "player_requested_reveal"),
        ), InMemoryGameAccessAudit(), policy_version="hidden-truth-hard-deny-1")
        for action in ("read", "read_hidden_truth", "search"):
            decision = policy.decide(
                self.player, action=action, resource="hidden_truth/checkpoint",
                purpose="ordinary_gameplay",
            )
            self.assertFalse(decision.allowed, action)
            self.assertEqual(decision.reason, "hidden_truth_requires_exact_player_trigger")
        self.assertFalse(policy.decide(
            self.player, action="reveal_hidden_truth",
            resource="hidden_truth/checkpoint", purpose="player_requested_reveal",
            reveal_trigger="Bingo",
        ).allowed)
        self.assertTrue(policy.decide(
            self.player, action="reveal_hidden_truth",
            resource="hidden_truth/checkpoint", purpose="player_requested_reveal",
            reveal_trigger="bingo",
        ).allowed)

    def test_require_raises_and_every_decision_is_audited(self):
        with self.assertRaises(GameAccessError):
            self.policy.require(self.player, action="finance.post", resource="ledger/main",
                                purpose="active_play")
        self.assertEqual(len(self.audit.records), 1)
        self.assertFalse(self.audit.records[0].allowed)

    def test_personal_health_and_care_resources_are_default_deny(self):
        for resource in ("person/profile/private/17", "person/health/17",
                         "person/care/17", "person/education/private/17"):
            for actor in (self.player, self.director):
                decision = self.policy.decide(actor, action="person.read",
                    resource=resource, purpose="personal_record_access")
                self.assertFalse(decision.allowed, resource)
                self.assertEqual(decision.reason, "default_deny")

    def test_bp03_person_profile_read_matrix_obeys_bp42_grants(self):
        # A player may read an explicitly public profile; NPCs have no implicit player grant.
        public_player = self.policy.decide(self.player, action="person.read",
            resource="person/profile/public/17", purpose="personal_record_access")
        public_director = self.policy.decide(self.director, action="person.read",
            resource="person/profile/public/17", purpose="personal_record_access")
        self.assertFalse(public_player.allowed)  # no profile grant is configured by default
        self.assertFalse(public_director.allowed)

        # Private person, health, care and education records remain denied to both game actors.
        private_resources = (
            "person/profile/private/17", "person/health/17",
            "person/care/17", "person/education/private/17",
        )
        for resource in private_resources:
            for actor in (self.player, self.director):
                decision = self.policy.decide(actor, action="person.read",
                    resource=resource, purpose="personal_record_access")
                self.assertFalse(decision.allowed, resource)
                self.assertEqual(decision.reason, "default_deny")

        # An explicit public-profile grant is scoped to the player and cannot expose private data.
        public_only = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "person.read",
                     "person/profile/public/*", "personal_record_access"),
        ), self.audit, policy_version="bp03-profile-matrix-1")
        self.assertTrue(public_only.decide(self.player, action="person.read",
            resource="person/profile/public/17", purpose="personal_record_access").allowed)
        for actor in (self.player, self.director):
            for resource in private_resources:
                denied = public_only.decide(actor, action="person.read",
                    resource=resource, purpose="personal_record_access")
                self.assertFalse(denied.allowed, (actor.ref, resource))
                self.assertEqual(denied.reason, "default_deny")

    def test_policy_version_and_decision_records_are_explicit(self):
        decision = self.policy.decide(self.player, action="case.inspect",
                                      resource="case/12", purpose="active_play")
        self.assertEqual(decision.policy_version, "game-1")
        self.assertEqual(decision.actor_ref, "player:primary")
        self.assertTrue(decision.decided_at.tzinfo)

    def test_audit_chain_verifies_and_public_records_are_immutable(self):
        self.policy.decide(self.player, action="case.inspect",
                           resource="case/12", purpose="active_play")
        self.policy.decide(self.player, action="case.inspect",
                           resource="case/restricted", purpose="active_play")
        self.assertTrue(self.audit.verify())
        self.assertEqual(len(self.audit.records), 2)
        self.assertIsInstance(self.audit.records, tuple)
        with self.assertRaises(AttributeError):
            self.audit.records.append(self.audit.records[0])

    def test_audit_chain_detects_record_tampering(self):
        self.policy.decide(self.player, action="case.inspect",
                           resource="case/12", purpose="active_play")
        self.assertTrue(self.audit.verify())
        original = self.audit._records[0]
        from dataclasses import replace
        self.audit._records[0] = replace(original, resource="case/secret")
        self.assertFalse(self.audit.verify())

    def test_bp41_authorizer_adapter_preserves_player_npc_director_boundary(self):
        authorize = self.policy.authorizer()
        self.assertTrue(authorize("player:primary", "case.inspect", "case/12", "active_play"))
        self.assertTrue(authorize("npc-director:main", "npc.act", "npc/officer/17", "simulation_cycle"))
        self.assertFalse(authorize("npc:officer:17", "case.inspect", "case/12", "active_play"))
        self.assertFalse(authorize("service:reports", "case.inspect", "case/12", "active_play"))
        self.assertFalse(authorize("player:primary", "case.inspect", "case/restricted", "active_play"))
        self.assertFalse(authorize("player:primary", "case.inspect", "case/12", "wrong-purpose"))
        self.assertFalse(authorize("player:bad\\nadmin", "case.inspect", "case/12", "active_play"))


    def test_field_projection_authorizes_each_field_and_omits_denied_values(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read_field",
                      "case/12/field/summary", "case_view"),
            GameGrant(GameActorKind.PLAYER, "read_field",
                      "case/12/field/private_notes", "case_view", False),
        ), self.audit, policy_version="bp42-field-projection-1")
        visible = policy.filter_fields(
            self.player,
            {"summary": "public", "private_notes": "secret"},
            action="read_field", resource="case/12", purpose="case_view",
        )
        self.assertEqual(visible, {"summary": "public"})
        self.assertEqual([item.resource for item in self.audit.records[-2:]],
                         ["case/12/field/summary", "case/12/field/private_notes"])
        self.assertEqual([item.allowed for item in self.audit.records[-2:]],
                         [True, False])

    def test_field_projection_defaults_to_deny_and_rejects_malformed_field_names(self):
        self.assertEqual(self.policy.filter_fields(
            self.player, {"summary": "public"},
            action="read_field", resource="case/12", purpose="case_view",
        ), {})
        with self.assertRaises(GameAccessError):
            self.policy.filter_fields(
                self.player, {"private/notes": "secret"},
                action="read_field", resource="case/12", purpose="case_view",
            )
        with self.assertRaises(GameAccessError):
            self.policy.filter_fields(
                self.player, ["not", "a", "mapping"],
                action="read_field", resource="case/12", purpose="case_view",
            )

    def test_require_fields_rejects_partial_field_access(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read_field",
                      "case/12/field/summary", "case_view"),
        ), self.audit, policy_version="bp42-required-fields-1")
        self.assertEqual(policy.require_fields(
            self.player, ("summary",), action="read_field",
            resource="case/12", purpose="case_view",
        ), ("summary",))
        with self.assertRaises(GameAccessError):
            policy.require_fields(
                self.player, ("summary", "private_notes"),
                action="read_field", resource="case/12", purpose="case_view",
            )
        with self.assertRaises(GameAccessError):
            policy.require_fields(
                self.player, (), action="read_field",
                resource="case/12", purpose="case_view",
            )


    def test_delegator_cannot_grant_an_action_they_do_not_hold(self):
        from datetime import datetime, timedelta, timezone
        now = datetime(2026, 12, 9, 12, 0, tzinfo=timezone.utc)
        issuer = GameActor("npc-director:limited-supervisor", GameActorKind.NPC_DIRECTOR)
        recipient = GameActor("npc-director:investigator", GameActorKind.NPC_DIRECTOR)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "delegate_authority",
                      "case/12", "investigation"),
        ), self.audit)
        with self.assertRaises(GameAccessError):
            policy.delegate_authority(
                issuer, recipient, authority_id="DEL-NO-POWER-001",
                action="case.read", resource_pattern="case/12",
                purpose="investigation", starts_at=now,
                expires_at=now + timedelta(hours=1),
            )
        self.assertFalse(policy.decide(
            issuer, action="case.read", resource="case/12",
            purpose="investigation", now=now,
        ).allowed)
        self.assertEqual(self.audit.records[-1].reason, "default_deny")

    def test_subdelegation_requires_explicit_delegate_authority(self):
        from datetime import datetime, timedelta, timezone
        now = datetime.now(timezone.utc)
        issuer = GameActor("player:primary-delegator", GameActorKind.PLAYER)
        delegate = GameActor("npc-director:delegated-investigator", GameActorKind.NPC_DIRECTOR)
        final_recipient = GameActor("npc-director:final-investigator", GameActorKind.NPC_DIRECTOR)

        restricted = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "delegate_authority",
                      "case/12", "investigation"),
            GameGrant(GameActorKind.PLAYER, "case.read",
                      "case/12", "investigation"),
        ), InMemoryGameAccessAudit())
        restricted.delegate_authority(
            issuer, delegate, authority_id="DEL-SUBDENY-001",
            action="case.read", resource_pattern="case/12",
            purpose="investigation", starts_at=now,
            expires_at=now + timedelta(hours=1),
        )
        with self.assertRaises(GameAccessError):
            restricted.delegate_authority(
                delegate, final_recipient, authority_id="DEL-SUBDENY-002",
                action="case.read", resource_pattern="case/12",
                purpose="investigation", starts_at=now,
                expires_at=now + timedelta(minutes=30),
            )

        explicitly_authorised = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "delegate_authority",
                      "case/12", "investigation"),
            GameGrant(GameActorKind.PLAYER, "case.read",
                      "case/12", "investigation"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "delegate_authority",
                      "case/12", "investigation"),
        ), InMemoryGameAccessAudit())
        explicitly_authorised.delegate_authority(
            issuer, delegate, authority_id="DEL-SUBALLOW-001",
            action="case.read", resource_pattern="case/12",
            purpose="investigation", starts_at=now,
            expires_at=now + timedelta(hours=1),
        )
        explicitly_authorised.delegate_authority(
            delegate, final_recipient, authority_id="DEL-SUBALLOW-002",
            action="case.read", resource_pattern="case/12",
            purpose="investigation", starts_at=now,
            expires_at=now + timedelta(minutes=30),
        )
        self.assertTrue(explicitly_authorised.decide(
            final_recipient, action="case.read", resource="case/12",
            purpose="investigation", now=now + timedelta(minutes=1),
        ).allowed)

    def test_delegation_is_scoped_time_bounded_and_audited(self):
        from datetime import datetime, timedelta, timezone
        now = datetime(2026, 12, 9, 12, 0, tzinfo=timezone.utc)
        officer = GameActor("player:supervisor", GameActorKind.PLAYER)
        assignee = GameActor("npc-director:investigator", GameActorKind.NPC_DIRECTOR)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "delegate_authority",
                      "case/12", "investigation"),
            GameGrant(GameActorKind.PLAYER, "case.read",
                      "case/12", "investigation"),
            GameGrant(GameActorKind.PLAYER, "revoke_authority",
                      "delegation:*", "delegation_administration"),
        ), self.audit)
        policy.delegate_authority(
            officer, assignee, authority_id="DEL-TEST-001",
            action="case.read", resource_pattern="case/12",
            purpose="investigation", starts_at=now,
            expires_at=now + timedelta(hours=1),
        )
        self.assertTrue(policy.decide(
            assignee, action="case.read", resource="case/12",
            purpose="investigation", now=now + timedelta(minutes=5),
        ).allowed)
        self.assertFalse(policy.decide(
            assignee, action="case.read", resource="case/13",
            purpose="investigation", now=now + timedelta(minutes=5),
        ).allowed)
        self.assertFalse(policy.decide(
            assignee, action="case.read", resource="case/12",
            purpose="investigation", now=now + timedelta(hours=1),
        ).allowed)
        self.assertEqual(self.audit.records[-1].reason, "default_deny")

    def test_delegation_rejects_self_reuse_and_revocation_takes_effect(self):
        from datetime import datetime, timedelta, timezone
        now = datetime(2026, 12, 9, 12, 0, tzinfo=timezone.utc)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "delegate_authority",
                      "case/12", "investigation"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "case.read",
                      "case/12", "investigation"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "revoke_authority",
                      "delegation:*", "delegation_administration"),
        ), self.audit)
        with self.assertRaises(GameAccessError):
            policy.delegate_authority(
                self.director, self.director, authority_id="DEL-SELF-001",
                action="case.read", resource_pattern="case/12",
                purpose="investigation", starts_at=now,
                expires_at=now + timedelta(hours=1),
            )
        policy.delegate_authority(
            self.director, self.player, authority_id="DEL-REVOKE-001",
            action="case.read", resource_pattern="case/12",
            purpose="investigation", starts_at=now,
            expires_at=now + timedelta(hours=1),
        )
        self.assertTrue(policy.decide(
            self.player, action="case.read", resource="case/12",
            purpose="investigation", now=now,
        ).allowed)
        policy.revoke_authority(self.director, "DEL-REVOKE-001", now=now)
        self.assertFalse(policy.decide(
            self.player, action="case.read", resource="case/12",
            purpose="investigation", now=now,
        ).allowed)
        with self.assertRaises(GameAccessError):
            policy.delegate_authority(
                self.director, self.player, authority_id="DEL-REVOKE-001",
                action="case.read", resource_pattern="case/12",
                purpose="investigation", starts_at=now,
                expires_at=now + timedelta(hours=1),
            )

    def test_shared_source_gate_hard_denies_hidden_truth_even_with_broad_source_grant(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "source:*",
                      "investigation_output_source:dialogue"),
        ), self.audit)
        for source_ref in (
            "hidden_truth:case-1", "source:hidden-truth/case-2",
            "BP14:HIDDEN-TRUTH",
        ):
            with self.subTest(source_ref=source_ref):
                with self.assertRaises(GameAccessError):
                    policy.require_sources(
                        self.player, (source_ref,), action="read",
                        purpose="investigation_output_source:dialogue",
                    )

    def test_shared_source_gate_does_not_double_prefix_namespaced_references(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "source:BP19:INTERVIEW-1",
                      "interview_output"),
        ), self.audit)
        self.assertEqual(policy.require_sources(
            self.player, ("source:BP19:INTERVIEW-1",), action="read",
            purpose="interview_output",
        ), ("source:BP19:INTERVIEW-1",))

    def test_shared_source_gate_checks_every_reference_and_rejects_duplicates(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "export", "source:CASE-1",
                      "approved_export"),
        ), self.audit)
        self.assertEqual(policy.require_sources(
            self.player, ("CASE-1",), action="export",
            purpose="approved_export",
        ), ("CASE-1",))
        with self.assertRaises(GameAccessError):
            policy.require_sources(
                self.player, ("CASE-1", "CASE-2"), action="export",
                purpose="approved_export",
            )
        with self.assertRaises(GameAccessError):
            policy.require_sources(
                self.player, ("CASE-1", "CASE-1"), action="export",
                purpose="approved_export",
            )


if __name__ == "__main__":
    unittest.main()
