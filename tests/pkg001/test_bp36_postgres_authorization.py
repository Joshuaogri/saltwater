"""BP36 adapter contract tests for durable BP42 authorization composition."""
import unittest
from unittest.mock import patch
from uuid import uuid4

from runtime.bp36_postgres_authorization import create_bp36_postgres_authorizer


class FakeDecision:
    def __init__(self, allowed):
        self.allowed = allowed


class FakeAuthorizationService:
    instance = None

    def __init__(self, verifier, audit, grants, policy_version):
        self.components = (verifier, audit, grants)
        self.policy_version = policy_version
        self.calls = []
        self.allowed = True
        FakeAuthorizationService.instance = self

    def decide(self, credential, **kwargs):
        self.calls.append((credential, kwargs))
        return FakeDecision(self.allowed)


class BP36PostgresAuthorizationTests(unittest.TestCase):
    def test_player_identity_is_bound_to_verified_bp42_principal(self):
        principal_id = uuid4()
        actor_ref = f"player:{principal_id}"
        with patch("runtime.bp36_postgres_authorization.AuthorizationService",
                   FakeAuthorizationService):
            authorize = create_bp36_postgres_authorizer(
                lambda: None, lambda actor: "opaque-player-token"
            )
            self.assertTrue(authorize(
                "player", actor_ref, "social_context.household.read",
                "household:abc", "social_context_access",
            ))
        auth = FakeAuthorizationService.instance
        credential, args = auth.calls[0]
        self.assertEqual(credential, "opaque-player-token")
        self.assertEqual(args["expected_principal_id"], principal_id)
        self.assertEqual(args["expected_principal_kind"].value, "player")
        self.assertEqual(args["action"], "social_context.household.read")

    def test_npc_director_uses_distinct_trusted_service_principal(self):
        principal_id = uuid4()
        actor_ref = f"npc-director:{principal_id}"
        with patch("runtime.bp36_postgres_authorization.AuthorizationService",
                   FakeAuthorizationService):
            authorize = create_bp36_postgres_authorizer(
                lambda: None,
                lambda actor: "player-token",
                lambda actor: "npc-director-service-token",
            )
            self.assertTrue(authorize(
                "npc_director", actor_ref, "social_context.household.read",
                "household:abc", "social_context_access",
            ))
        credential, args = FakeAuthorizationService.instance.calls[0]
        self.assertEqual(credential, "npc-director-service-token")
        self.assertEqual(args["expected_principal_id"], principal_id)
        self.assertEqual(args["expected_principal_kind"].value, "service")

    def test_wrong_actor_kind_and_malformed_or_noncanonical_refs_fail_closed(self):
        with patch("runtime.bp36_postgres_authorization.AuthorizationService",
                   FakeAuthorizationService):
            authorize = create_bp36_postgres_authorizer(lambda: None, lambda actor: "token")
            self.assertFalse(authorize("npc_director", "npc-director:unit-1", "a", "r", "p"))
            self.assertFalse(authorize("player", "player:not-a-uuid", "a", "r", "p"))
            self.assertFalse(authorize("player", "player:ABC", "a", "r", "p"))
        self.assertEqual(FakeAuthorizationService.instance.calls, [])

    def test_missing_credential_and_bp42_denial_fail_closed(self):
        principal_id = uuid4()
        actor_ref = f"player:{principal_id}"
        with patch("runtime.bp36_postgres_authorization.AuthorizationService",
                   FakeAuthorizationService):
            no_credential = create_bp36_postgres_authorizer(lambda: None, lambda actor: None)
            self.assertFalse(no_credential("player", actor_ref, "a", "r", "p"))
            denied = create_bp36_postgres_authorizer(lambda: None, lambda actor: "token")
            FakeAuthorizationService.instance.allowed = False
            self.assertFalse(denied("player", actor_ref, "a", "r", "p"))
        self.assertEqual(len(FakeAuthorizationService.instance.calls), 1)

    def test_resolver_exception_is_not_converted_to_allow(self):
        principal_id = uuid4()
        actor_ref = f"player:{principal_id}"
        with patch("runtime.bp36_postgres_authorization.AuthorizationService",
                   FakeAuthorizationService):
            authorize = create_bp36_postgres_authorizer(
                lambda: None, lambda actor: (_ for _ in ()).throw(RuntimeError("resolver unavailable"))
            )
            with self.assertRaisesRegex(RuntimeError, "credential resolver failed"):
                authorize("player", actor_ref, "a", "r", "p")


if __name__ == "__main__":
    unittest.main()
