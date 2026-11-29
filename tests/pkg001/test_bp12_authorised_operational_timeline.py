import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.bp12_incident_operational_events import (
    PostgresAuthorisedIncidentOperationalTimelineReader,
)
from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink, PrincipalKind,
    PrincipalStatus, SessionStatus, VerifiedSession,
)


class Verifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "officer-session" else None


class Reader:
    def __init__(self, rows):
        self.rows = rows
        self.calls = []

    def read(self, incident_id):
        self.calls.append(incident_id)
        return self.rows


def build(rows, *, grants=None):
    now = datetime.now(timezone.utc)
    session = VerifiedSession(
        session_id=uuid4(), principal_id=uuid4(),
        principal_kind=PrincipalKind.OFFICER,
        principal_status=PrincipalStatus.ACTIVE,
        session_status=SessionStatus.ACTIVE,
        issued_at=now - timedelta(minutes=1),
        expires_at=now + timedelta(hours=1),
        roles=frozenset({"dispatcher"}),
    )
    audit = InMemoryAuditSink()
    defaults = (
        Grant("bp12.incident.timeline.read", "incident:7/timeline",
              "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.timeline.read_field", "incident:7/event:*",
              "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
    )
    authorization = AuthorizationService(
        Verifier(session), audit, defaults if grants is None else grants
    )
    reader = Reader(rows)
    service = PostgresAuthorisedIncidentOperationalTimelineReader(
        reader, authorization, session.principal_id
    )
    return service, reader, audit, authorization


class BP12AuthorisedTimelineTests(unittest.TestCase):
    def setUp(self):
        self.rows = [{
            "event_id": 91, "incident_id": 7,
            "event_code": "DISPATCH_ACKNOWLEDGED",
            "occurred_at": "2026-11-29T12:00:00Z", "world_tick": 12,
            "source_ref": "bp11:dispatch:4",
            "attributes": {
                "source_ref": "bp11:dispatch:4",
                "actor_ref": "officer-person:42",
                "authority_ref": "dispatch-command:4",
                "dispatch_ref": "SWD-4",
                "unit_ref": "SWPS-UNIT-PATROL",
                "assignment_ref": "SWDA-4",
                "field_activity_ref": "SWFA-4",
                "unapproved_extra": "must not leak",
            },
        }]

    def test_authorised_read_returns_allowlisted_timeline(self):
        service, reader, audit, _ = build(self.rows)
        result = service.read("officer-session", 7)
        self.assertEqual(reader.calls, [7])
        self.assertEqual(result[0]["event_code"], "DISPATCH_ACKNOWLEDGED")
        self.assertEqual(result[0]["attributes"]["dispatch_ref"], "SWD-4")
        self.assertNotIn("unapproved_extra", result[0]["attributes"])
        self.assertTrue(all(item.allowed for item in audit.records))

    def test_denied_top_level_and_nested_fields_are_omitted(self):
        service, _, audit, authorization = build(self.rows)
        authorization._grants += (
            Grant("bp12.incident.timeline.read_field",
                  "incident:7/event:91/field/source_ref",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
            Grant("bp12.incident.timeline.read_field",
                  "incident:7/event:91/attribute/actor_ref",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        )
        result = service.read("officer-session", 7)
        self.assertNotIn("source_ref", result[0])
        self.assertNotIn("actor_ref", result[0]["attributes"])
        self.assertIn("dispatch_ref", result[0]["attributes"])
        self.assertTrue(any(not item.allowed for item in audit.records))

    def test_default_deny_blocks_database_reader(self):
        service, reader, audit, _ = build(self.rows, grants=())
        with self.assertRaises(PermissionError):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_read_officer_timeline(self):
        service, reader, audit, authorization = build(self.rows)
        from dataclasses import replace
        authorization._verifier.session = replace(
            authorization._verifier.session,
            principal_kind=PrincipalKind.PLAYER,
        )
        with self.assertRaises(PermissionError):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [])
        self.assertEqual(audit.records[-1].reason, "principal_kind_mismatch")

    def test_cross_incident_event_is_rejected(self):
        service, reader, _, _ = build([dict(self.rows[0], incident_id=8)])
        with self.assertRaisesRegex(ValueError, "conflicting incident identity"):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [7])

    def test_non_dictionary_event_is_rejected(self):
        service, _, _, _ = build([None])
        with self.assertRaisesRegex(ValueError, "invalid row"):
            service.read("officer-session", 7)

    def test_unsupported_event_code_is_rejected(self):
        service, _, _, _ = build([dict(self.rows[0], event_code="SECRET_CASE_TRUTH")])
        with self.assertRaisesRegex(ValueError, "unsupported event"):
            service.read("officer-session", 7)

    def test_invalid_incident_id_is_rejected_before_authorization(self):
        service, reader, audit, _ = build(self.rows)
        with self.assertRaises(ValueError):
            service.read("officer-session", 0)
        self.assertEqual(reader.calls, [])
        self.assertEqual(audit.records, [])


if __name__ == "__main__":
    unittest.main()
