"""BP04 hidden-truth boundary regression across common information surfaces.

This verifies the central reveal policy, not production integration of every
route. Protected payloads are deliberately never included in decision/audit data.
"""
import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink, PrincipalKind,
    PrincipalStatus, SessionStatus, VerifiedSession,
)


class StaticVerifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "test-session" else None


class HiddenTruthFirewallTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime.now(timezone.utc)
        self.payload = {
            "perpetrator_person_id": "PERSON-SECRET-001",
            "accomplice_person_ids": ["PERSON-SECRET-002"],
            "causal_truth": "protected generator-side occurrence truth",
        }

    def service(self, kind=PrincipalKind.PLAYER, grants=None, audit=None):
        session = VerifiedSession(
            session_id=uuid4(), principal_id=uuid4(), principal_kind=kind,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=self.now-timedelta(minutes=1), expires_at=self.now+timedelta(hours=1),
            roles=frozenset({kind.value}), policy_version="hidden-truth-test",
        )
        sink = audit or InMemoryAuditSink()
        return AuthorizationService(StaticVerifier(session), sink, tuple(grants or ())), sink

    def test_only_exact_player_bingo_can_pass_reveal_gate(self):
        allow = Grant("reveal_hidden_truth", "hidden_truth/*", "player_reveal",
                      Effect.ALLOW, principal_kind=PrincipalKind.PLAYER)
        service, audit = self.service(grants=(allow,))
        for trigger in ("Bingo", "BINGO", " bingo", "bingo ", "bingo!", "not bingo", None):
            with self.subTest(trigger=trigger):
                result = service.decide(
                    "test-session", action="reveal_hidden_truth",
                    resource="hidden_truth/case/CASE-001", purpose="player_reveal",
                    now=self.now, reveal_trigger=trigger,
                )
                self.assertFalse(result.allowed)
                self.assertEqual(result.reason, "hidden_truth_requires_exact_player_trigger")
        exact = service.decide(
            "test-session", action="reveal_hidden_truth",
            resource="hidden_truth/case/CASE-001", purpose="player_reveal",
            now=self.now, reveal_trigger="bingo",
        )
        self.assertTrue(exact.allowed)
        self.assertEqual(exact.reason, "explicit_allow")
        self.assertEqual(len(audit.records), 8)

    def test_non_player_principals_cannot_reveal_even_with_exact_trigger(self):
        allow = Grant("reveal_hidden_truth", "hidden_truth/*", "player_reveal",
                      Effect.ALLOW, principal_kind=PrincipalKind.PLAYER)
        for kind in (
            PrincipalKind.OFFICER, PrincipalKind.ADMINISTRATOR, PrincipalKind.OPERATOR,
            PrincipalKind.DEVELOPER, PrincipalKind.SERVICE, PrincipalKind.SYSTEM,
            PrincipalKind.TEST,
        ):
            with self.subTest(kind=kind):
                service, _ = self.service(kind=kind, grants=(allow,))
                result = service.decide(
                    "test-session", action="reveal_hidden_truth",
                    resource="hidden_truth/case/CASE-001", purpose="player_reveal",
                    now=self.now, reveal_trigger="bingo",
                )
                self.assertFalse(result.allowed)
                self.assertEqual(result.reason, "hidden_truth_requires_exact_player_trigger")

    def test_default_denies_all_ordinary_information_surfaces(self):
        service, audit = self.service()
        surfaces = (
            "case_view", "person_profile", "person_demographic_profile", "investigation_lead", "suspect_record", "search_index",
            "map_layer", "notification", "report", "export", "analytics",
            "application_log", "npc_dialogue", "ai_context", "error_message",
        )
        for surface in surfaces:
            with self.subTest(surface=surface):
                result = service.decide(
                    "test-session", action="read_hidden_truth",
                    resource=f"{surface}/CASE-001", purpose="ordinary_gameplay",
                    now=self.now,
                )
                self.assertFalse(result.allowed)
                self.assertEqual(result.reason, "no_matching_grant")
        self.assertEqual(len(audit.records), len(surfaces))
        self.assertNotIn("PERSON-SECRET-001", repr(audit.records))
        self.assertNotIn("PERSON-SECRET-002", repr(audit.records))
        self.assertNotIn("protected generator-side occurrence truth", repr(audit.records))

    def test_reveal_audit_contains_decision_metadata_not_truth_payload(self):
        allow = Grant("reveal_hidden_truth", "hidden_truth/*", "player_reveal",
                      Effect.ALLOW, principal_kind=PrincipalKind.PLAYER)
        service, audit = self.service(grants=(allow,))
        result = service.decide(
            "test-session", action="reveal_hidden_truth",
            resource="hidden_truth/case/CASE-001", purpose="player_reveal",
            now=self.now, reveal_trigger="bingo",
        )
        self.assertTrue(result.allowed)
        record = audit.records[-1]
        self.assertEqual(record.action, "reveal_hidden_truth")
        self.assertEqual(record.resource, "hidden_truth/case/CASE-001")
        self.assertNotIn("PERSON-SECRET-001", repr(record))
        self.assertNotIn("PERSON-SECRET-002", repr(record))
        self.assertNotIn("protected generator-side occurrence truth", repr(record))


if __name__ == "__main__":
    unittest.main()
