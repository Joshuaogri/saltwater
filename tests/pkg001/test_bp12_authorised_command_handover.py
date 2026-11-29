import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.bp12_incident_operational_events import (
    PostgresAuthorisedIncidentCommandHandoverHistoryReader,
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


def persisted_row(incident_id=7):
    document = {
        "handover_ref": "HANDOVER-1",
        "incident_id": incident_id,
        "outgoing_commander_ref": "commander:out",
        "incoming_commander_ref": "commander:in",
        "prepared_by_ref": "supervisor:1",
        "authority_ref": "command:authority",
        "source_ref": "command-room:1",
        "effective_world_tick": 10,
        "handover_ready": True,
        "record_status": "PERSISTED",
        "read_only": True,
        "commander_decisions": [{"rationale": "restricted rationale"}],
        "outstanding_actions": [{"action": "restricted action"}],
    }
    return {
        "command_handover_id": 41,
        "handover_ref": "HANDOVER-1",
        "incident_id": incident_id,
        "outgoing_commander_ref": "commander:out",
        "incoming_commander_ref": "commander:in",
        "prepared_by_ref": "supervisor:1",
        "authority_ref": "command:authority",
        "source_ref": "command-room:1",
        "effective_world_tick": 10,
        "handover_document": document,
        "source_event_id": 91,
        "occurred_at": datetime(2026, 11, 29, 12, 0, tzinfo=timezone.utc),
        "event_world_tick": 10,
    }


def build(rows, *, grants=None):
    now = datetime.now(timezone.utc)
    session = VerifiedSession(
        session_id=uuid4(), principal_id=uuid4(),
        principal_kind=PrincipalKind.OFFICER,
        principal_status=PrincipalStatus.ACTIVE,
        session_status=SessionStatus.ACTIVE,
        issued_at=now - timedelta(minutes=1),
        expires_at=now + timedelta(hours=1),
        roles=frozenset({"incident_commander"}),
    )
    audit = InMemoryAuditSink()
    defaults = (
        Grant("bp12.incident.command_handover.read",
              "incident:7/command-handovers", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.command_handover.read_field",
              "incident:7/command-handover:*", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
    )
    authorization = AuthorizationService(
        Verifier(session), audit, defaults if grants is None else grants
    )
    reader = Reader(rows)
    service = PostgresAuthorisedIncidentCommandHandoverHistoryReader(
        reader, authorization, session.principal_id
    )
    return service, reader, audit, authorization


class BP12AuthorisedCommandHandoverTests(unittest.TestCase):
    def test_authorised_read_returns_allowlisted_handover_chronology(self):
        service, reader, audit, _ = build([persisted_row()])
        result = service.read("officer-session", 7)
        self.assertEqual(reader.calls, [7])
        self.assertEqual(result[0]["handover_ref"], "HANDOVER-1")
        self.assertEqual(result[0]["handover_document"]["record_status"], "PERSISTED")
        self.assertTrue(result[0]["handover_document"]["handover_ready"])
        self.assertNotIn("commander_decisions", result[0]["handover_document"])
        self.assertNotIn("outstanding_actions", result[0]["handover_document"])
        self.assertTrue(all(item.allowed for item in audit.records))

    def test_field_denial_omits_only_the_denied_handover_field(self):
        service, _, audit, authorization = build([persisted_row()])
        authorization._grants += (
            Grant(
                "bp12.incident.command_handover.read_field",
                "incident:7/command-handover:41/document/outgoing_commander_ref",
                "police_workflow", Effect.DENY,
                principal_kind=PrincipalKind.OFFICER,
            ),
        )
        result = service.read("officer-session", 7)
        doc = result[0]["handover_document"]
        self.assertNotIn("outgoing_commander_ref", doc)
        self.assertIn("incoming_commander_ref", doc)
        self.assertTrue(any(not item.allowed for item in audit.records))

    def test_default_deny_blocks_database_reader(self):
        service, reader, audit, _ = build([persisted_row()], grants=())
        with self.assertRaises(PermissionError):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_read_officer_handover_history(self):
        service, reader, audit, authorization = build([persisted_row()])
        from dataclasses import replace
        authorization._verifier.session = replace(
            authorization._verifier.session, principal_kind=PrincipalKind.PLAYER
        )
        with self.assertRaises(PermissionError):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [])
        self.assertEqual(audit.records[-1].reason, "principal_kind_mismatch")

    def test_cross_incident_result_is_rejected(self):
        service, reader, _, _ = build([persisted_row(incident_id=8)])
        with self.assertRaisesRegex(ValueError, "conflicting incident identity"):
            service.read("officer-session", 7)
        self.assertEqual(reader.calls, [7])

    def test_document_provenance_mismatch_is_rejected(self):
        row = persisted_row()
        row["handover_document"]["source_ref"] = "untrusted:source"
        service, _, _, _ = build([row])
        with self.assertRaisesRegex(ValueError, "provenance do not reconcile"):
            service.read("officer-session", 7)

    def test_malformed_row_is_rejected(self):
        service, _, _, _ = build([None])
        with self.assertRaisesRegex(ValueError, "invalid row"):
            service.read("officer-session", 7)

    def test_invalid_incident_id_is_rejected_before_authorization(self):
        service, reader, audit, _ = build([persisted_row()])
        with self.assertRaises(ValueError):
            service.read("officer-session", 0)
        self.assertEqual(reader.calls, [])
        self.assertEqual(audit.records, [])


if __name__ == "__main__":
    unittest.main()
