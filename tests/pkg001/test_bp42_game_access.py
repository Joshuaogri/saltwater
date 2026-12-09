import unittest

from runtime.bp42_game_access import (
    GameAccessError, GameAccessPolicy, GameActor, GameActorKind, GameGrant,
    InMemoryGameAccessAudit,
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

    def test_bp41_authorizer_adapter_preserves_player_npc_director_boundary(self):
        authorize = self.policy.authorizer()
        self.assertTrue(authorize("player:primary", "case.inspect", "case/12", "active_play"))
        self.assertTrue(authorize("npc-director:main", "npc.act", "npc/officer/17", "simulation_cycle"))
        self.assertFalse(authorize("npc:officer:17", "case.inspect", "case/12", "active_play"))
        self.assertFalse(authorize("service:reports", "case.inspect", "case/12", "active_play"))
        self.assertFalse(authorize("player:primary", "case.inspect", "case/restricted", "active_play"))
        self.assertFalse(authorize("player:primary", "case.inspect", "case/12", "wrong-purpose"))
        self.assertFalse(authorize("player:bad\\nadmin", "case.inspect", "case/12", "active_play"))


if __name__ == "__main__":
    unittest.main()
