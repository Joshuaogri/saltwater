import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.bp12_incident_location_history import (
    PostgresAuthorisedIncidentLocationHistoryReader,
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
        Grant("bp12.incident.location_history.read", "incident:7/location_history",
              "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.location_history.read_field", "incident:7/location:*",
              "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
    )
    authorization = AuthorizationService(
        Verifier(session), audit, defaults if grants is None else grants
    )
    reader = Reader(rows)
    service = PostgresAuthorisedIncidentLocationHistoryReader(
        reader, authorization, session.principal_id
    )
    return service, reader, audit, authorization


class BP12AuthorisedLocationHistoryTests(unittest.TestCase):
    def setUp(self):
        self.rows = [{
            "incident_location_id": 10, "incident_id": 7,
            "location_role": "primary", "location_type": "spatial",
            "spatial_id": 91, "location_ref": "terminal:west",
            "raw_description": "Caller says meet at the west entrance",
            "confidence": "unverified", "effective_tick": 3,
            "source_event_id": 44, "source_ref": "police_call:CALL-7",
            "event_occurred_at": "2026-11-29T12:00:00Z",
            "event_source_ref": "police_call:CALL-7",
            "event_attributes": {
                "location_role": "primary", "location_type": "spatial",
                "location_ref": "terminal:west", "spatial_id": 91,
                "confidence": "unverified", "authority_ref": "dispatch:1",
                "source_ref": "police_call:CALL-7",
                "address_source_ref": "address:terminal-west",
                "private_extra": "must not leak",
            },
        }]

    def test_authorised_read_returns_allowlisted_location_history(self):
        service, reader, audit, _ = build(self.rows)
        result = service.read("officer-session", 7)
        self.assertEqual(reader.calls, [7])
        self.assertEqual(result[0]["location_ref"], "terminal:west")
        self.assertEqual(result[0]["event_attributes"]["authority_ref"], "dispatch:1")
        self.assertNotIn("private_extra", result[0]["event_attributes"])
        self.assertTrue(all(item.allowed for item in audit.records))

    def test_denied_sensitive_fields_are_omitted_independently(self):
        service, _, audit, authorization = build(self.rows)
        authorization._grants += (
            Grant("bp12.incident.location_history.read_field",
                  "incident:7/location:10/field/raw_description",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
            Grant("bp12.incident.location_history.read_field",
                  "incident:7/location:10/attribute/address_source_ref",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        )
        result = service.read("officer-session", 7)
        self.assertNotIn("raw_description", result[0])
        self.assertNotIn("address_source_ref", result[0]["event_attributes"])
        self.assertIn("location_ref", result[0])
        self.assertTrue(any(not item.allowed for item in audit.records))

    def test_default_deny_blocks_database_reader(self):
        service, reader, audit, _ = build(self.rows, grants=())
        with self.assertRaises(PermissionError):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_read_officer_location_history(self):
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

    def test_cross_incident_location_row_is_rejected(self):
        mismatched = [dict(self.rows[0], incident_id=8)]
        service, reader, _, _ = build(mismatched)
        with self.assertRaisesRegex(ValueError, "conflicting incident identity"):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [7])

    def test_non_dictionary_location_row_is_rejected(self):
        service, _, _, _ = build([None])
        with self.assertRaisesRegex(ValueError, "invalid row"):
            service.read("officer-session", 7)

    def test_invalid_incident_id_is_rejected_before_authorization(self):
        service, reader, audit, _ = build(self.rows)
        with self.assertRaises(ValueError):
            service.read("officer-session", 0)
        self.assertEqual(reader.calls, [])
        self.assertEqual(audit.records, [])


if __name__ == "__main__":
    unittest.main()
