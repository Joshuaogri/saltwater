import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.redaction import FieldAccessRule, redact_record
from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink,
    PrincipalKind, PrincipalStatus, SessionStatus, VerifiedSession,
)


class FakeVerifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "opaque-valid-session" else None


class FieldRedactionTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime(2026, 11, 29, 12, 0, tzinfo=timezone.utc)
        self.person = uuid4()
        self.session = VerifiedSession(
            session_id=uuid4(),
            principal_id=self.person,
            principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE,
            session_status=SessionStatus.ACTIVE,
            issued_at=self.now - timedelta(minutes=1),
            expires_at=self.now + timedelta(hours=1),
            roles=frozenset({"case_reader"}),
            policy_version="redaction-test",
        )
        self.audit = InMemoryAuditSink()
        self.grants = (
            Grant("read_field", "case/CASE-1/field/name", "casework", Effect.ALLOW,
                  principal_id=self.person),
            Grant("read_field", "case/CASE-1/field/status", "casework", Effect.ALLOW,
                  role="case_reader"),
            Grant("read_field", "case/CASE-1/field/witness_contact", "casework", Effect.DENY,
                  principal_id=self.person),
        )
        self.auth = AuthorizationService(
            FakeVerifier(self.session), self.audit, self.grants, policy_version="redaction-test"
        )
        self.source = {
            "name": "Fictional Person",
            "status": "open",
            "witness_contact": "private@example.invalid",
            "unclassified_extra": "must not leak",
        }
        self.rules = {
            "name": FieldAccessRule(purpose="casework"),
            "status": FieldAccessRule(purpose="casework"),
            "witness_contact": FieldAccessRule(purpose="casework"),
            "unconfigured": FieldAccessRule(purpose="casework"),
        }

    def test_recipient_receives_only_individually_authorized_fields(self):
        result = redact_record(
            self.source, credential="opaque-valid-session", resource="case/CASE-1",
            purpose="casework", authorization=self.auth, field_rules=self.rules, now=self.now,
        )
        self.assertEqual(result, {"name": "Fictional Person", "status": "open"})
        self.assertEqual(len(self.audit.records), 3)
        self.assertFalse(self.audit.records[2].allowed)

    def test_unknown_fields_are_omitted_and_source_is_not_mutated(self):
        original = dict(self.source)
        result = redact_record(
            self.source, credential="opaque-valid-session", resource="case/CASE-1",
            purpose="casework", authorization=self.auth,
            field_rules={"name": FieldAccessRule(purpose="casework")}, now=self.now,
        )
        self.assertEqual(result, {"name": "Fictional Person"})
        self.assertEqual(self.source, original)

    def test_invalid_or_missing_credential_fails_closed(self):
        result = redact_record(
            self.source, credential="invalid", resource="case/CASE-1",
            purpose="casework", authorization=self.auth, field_rules=self.rules, now=self.now,
        )
        self.assertEqual(result, {})
        self.assertEqual(len(self.audit.records), 0)

    def test_unsafe_resource_suffix_is_rejected(self):
        with self.assertRaises(ValueError):
            FieldAccessRule(resource_suffix="../private")

    def test_non_rule_entries_do_not_copy_fields(self):
        result = redact_record(
            self.source, credential="opaque-valid-session", resource="case/CASE-1",
            purpose="casework", authorization=self.auth,
            field_rules={"name": "allow", "status": None}, now=self.now,
        )
        self.assertEqual(result, {})


if __name__ == "__main__":
    unittest.main()
