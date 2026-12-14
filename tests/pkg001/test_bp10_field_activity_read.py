import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4
from runtime.bp10_field_activity_read import (
    FieldActivityReadError, PostgresAuthorisedFieldActivityReader,
    PostgresFieldActivityReadPort, PostgresFieldActivityMovementReadPort,
    PostgresAuthorisedFieldActivityMovementReader,
    PostgresFieldActivityObservationReadPort,
    PostgresAuthorisedFieldActivityObservationReader,
)
from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink, PrincipalKind,
    PrincipalStatus, SessionStatus, VerifiedSession,
)

class Verifier:
    def __init__(self, session): self.session = session
    def verify(self, credential): return self.session if credential == "officer-session" else None

class Cursor:
    def __init__(self, rows): self.rows, self.query, self.params = rows, None, None
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def execute(self, query, params): self.query, self.params = query, params
    def fetchall(self): return self.rows

class Connection:
    def __init__(self, rows): self.cursor_value = Cursor(rows)
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def cursor(self): return self.cursor_value

class Reader:
    def __init__(self, rows): self.rows, self.calls = rows, []
    def read_current(self, *, limit=50): self.calls.append(limit); return self.rows
    def read_one(self, field_activity_id):
        return next((row for row in self.rows if row.get("field_activity_id") == field_activity_id), None)

def activity_row():
    return {
        "field_activity_id": uuid4(), "deployment_id": uuid4(),
        "unit_id": "UNIT-OPS-01", "activity_type": "incident_response",
        "status": "on_scene", "started_tick": 20, "arrived_tick": 24,
        "start_location_ref": "SWGEO:STATION",
        "arrival_location_ref": "SWGEO:INCIDENT-SITE",
        "actor_ref": "officer-person:27", "authority_ref": "command:dispatch", "paused_tick": None,
    }

def build(rows, *, grants=None, kind=PrincipalKind.OFFICER):
    now = datetime.now(timezone.utc)
    principal_id = uuid4()
    session = VerifiedSession(
        session_id=uuid4(), principal_id=principal_id, principal_kind=kind,
        principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
        issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
        active_person_id=27, roles=frozenset({"officer"}),
    )
    default_grants = [
        Grant("bp10.field_activity.board.read", "field-activities:current",
              "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp10.field_activity.read_field", "field-activity:*",
              "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
    ]
    audit = InMemoryAuditSink()
    auth = AuthorizationService(Verifier(session), audit,
                                default_grants if grants is None else grants)
    reader = Reader(rows)
    service = PostgresAuthorisedFieldActivityReader(reader, auth, principal_id)
    return service, reader, audit, auth

class BP10FieldActivityReadTests(unittest.TestCase):
    def test_authorised_reader_returns_current_activity_projection(self):
        source = activity_row()
        service, reader, audit, _ = build([source])
        result = service.read_current("officer-session", limit=12)
        self.assertEqual(reader.calls, [12])
        self.assertEqual(result[0]["field_activity_id"], source["field_activity_id"])
        self.assertEqual(result[0]["status"], "on_scene")
        self.assertTrue(all(item.allowed for item in audit.records))

    def test_paused_activity_is_visible_with_its_actual_pause_tick(self):
        source = activity_row()
        source["status"] = "paused"
        source["paused_tick"] = 29
        service, _, _, _ = build([source])
        result = service.read_current("officer-session")
        self.assertEqual(result[0]["status"], "paused")
        self.assertEqual(result[0]["paused_tick"], 29)

    def test_field_denial_omits_only_restricted_location(self):
        source = activity_row()
        service, _, audit, auth = build([source])
        auth._grants += (Grant(
            "bp10.field_activity.read_field",
            f"field-activity:{source['field_activity_id']}/field/arrival_location_ref",
            "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER,
        ),)
        result = service.read_current("officer-session")
        self.assertNotIn("arrival_location_ref", result[0])
        self.assertIn("status", result[0])
        self.assertTrue(any(not item.allowed for item in audit.records))

    def test_authorised_single_activity_review_redacts_completion_tick(self):
        activity_id = uuid4()
        source = {
            "field_activity_id": activity_id, "deployment_id": uuid4(),
            "unit_id": "UNIT-OPS-01", "activity_type": "directed_patrol",
            "status": "completed", "started_tick": 20, "arrived_tick": 24,
            "completed_tick": 31, "start_location_ref": "SWGEO:STATION",
            "arrival_location_ref": "SWGEO:MARKET",
            "actor_ref": "officer-person:27", "authority_ref": "command:dispatch",
        }
        now = datetime.now(timezone.utc)
        principal_id = uuid4()
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id,
            principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        grants = [
            Grant("bp10.field_activity.review.read",
                  f"field-activity:{activity_id}/review", "police_workflow",
                  Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.read_field", "field-activity:*",
                  "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.read_field",
                  f"field-activity:{activity_id}/field/completed_tick",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        ]
        class SingleReader:
            def read_current(self, *, limit=50): return []
            def read_one(self, requested_id): return source if requested_id == activity_id else None
        audit = InMemoryAuditSink()
        auth = AuthorizationService(Verifier(session), audit, grants)
        service = PostgresAuthorisedFieldActivityReader(SingleReader(), auth, principal_id)
        result = service.read_one("officer-session", activity_id)
        self.assertEqual(result["status"], "completed")
        self.assertNotIn("completed_tick", result)
        self.assertTrue(any(not item.allowed for item in audit.records))

    def test_single_activity_review_default_deny_prevents_database_read(self):
        activity_id = uuid4()
        class SingleReader:
            def __init__(self): self.called = False
            def read_current(self, *, limit=50): return []
            def read_one(self, requested_id):
                self.called = True
                return None
        now = datetime.now(timezone.utc)
        principal_id = uuid4()
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id,
            principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        reader = SingleReader()
        auth = AuthorizationService(Verifier(session), InMemoryAuditSink(), ())
        service = PostgresAuthorisedFieldActivityReader(reader, auth, principal_id)
        with self.assertRaises(PermissionError):
            service.read_one("officer-session", activity_id)
        self.assertFalse(reader.called)

    def test_default_deny_prevents_reader_call(self):
        service, reader, audit, _ = build([activity_row()], grants=())
        with self.assertRaises(PermissionError): service.read_current("officer-session")
        self.assertEqual(reader.calls, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_read_operational_activity(self):
        service, reader, audit, _ = build([activity_row()], kind=PrincipalKind.PLAYER)
        with self.assertRaises(PermissionError): service.read_current("officer-session")
        self.assertEqual(reader.calls, [])
        self.assertEqual(audit.records[-1].reason, "principal_kind_mismatch")

    def test_malformed_identity_fails_closed(self):
        service, _, _, _ = build([{"field_activity_id": "not-a-uuid"}])
        with self.assertRaises(ValueError): service.read_current("officer-session")

    def test_postgres_port_uses_bounded_function_not_table(self):
        source = activity_row()
        keys = ("field_activity_id","deployment_id","unit_id","activity_type","status",
                "started_tick","arrived_tick","start_location_ref","arrival_location_ref",
                "actor_ref","authority_ref","paused_tick")
        conn = Connection([tuple(source[key] for key in keys)])
        result = PostgresFieldActivityReadPort(lambda: conn).read_current(limit=9)
        self.assertEqual(result[0]["field_activity_id"], source["field_activity_id"])
        self.assertIn("sw_police.current_field_activities", conn.cursor_value.query)
        self.assertNotIn("FROM sw_police.field_activity ", conn.cursor_value.query)
        self.assertEqual(conn.cursor_value.params, (9,))

    def test_postgres_port_rejects_malformed_rows(self):
        with self.assertRaises(FieldActivityReadError):
            PostgresFieldActivityReadPort(lambda: Connection([("bad",)])).read_current()

    def test_postgres_port_reads_single_completed_activity_projection(self):
        activity_id, deployment_id = uuid4(), uuid4()
        row = (activity_id, deployment_id, "UNIT-OPS-01", "directed_patrol",
               "completed", 20, 24, 31, "SWGEO:STATION", "SWGEO:MARKET",
               "officer-person:27", "command:dispatch")
        conn = Connection([row])
        result = PostgresFieldActivityReadPort(lambda: conn).read_one(activity_id)
        self.assertEqual(result["status"], "completed")
        self.assertEqual(result["completed_tick"], 31)
        self.assertIn("sw_police.field_activity_review", conn.cursor_value.query)
        self.assertEqual(conn.cursor_value.params, (activity_id,))

    def test_postgres_port_returns_none_for_unknown_activity(self):
        conn = Connection([])
        self.assertIsNone(PostgresFieldActivityReadPort(lambda: conn).read_one(uuid4()))

    def test_postgres_port_rejects_cross_activity_review_row(self):
        requested_id = uuid4()
        row = (uuid4(), uuid4(), "UNIT-01", "directed_patrol", "completed",
               1, 2, 3, None, None, "officer-person:27", "command:dispatch")
        with self.assertRaises(FieldActivityReadError):
            PostgresFieldActivityReadPort(lambda: Connection([row])).read_one(requested_id)

    def test_invalid_limit_rejected_before_database_call(self):
        conn = Connection([])
        with self.assertRaises(ValueError):
            PostgresFieldActivityReadPort(lambda: conn).read_current(limit=True)
        self.assertIsNone(conn.cursor_value.query)


class BP10FieldActivityMovementReadTests(unittest.TestCase):
    def test_port_reads_bounded_projection_and_validates_activity_identity(self):
        activity_id = uuid4()
        row = (301, activity_id, 2, "SWGEO:STATION", "SWGEO:CHECKPOINT-1",
               42, "officer-person:27", "command:dispatch", "Checkpoint", "CAD:1")
        conn = Connection([row])
        result = PostgresFieldActivityMovementReadPort(lambda: conn).read_history(activity_id, limit=8)
        self.assertEqual(result[0]["sequence_no"], 2)
        self.assertIn("sw_police.current_field_activity_movements", conn.cursor_value.query)
        self.assertEqual(conn.cursor_value.params, (activity_id, 8))

    def test_authorised_movement_reader_redacts_each_field(self):
        activity_id = uuid4()
        row = {
            "movement_event_id": 301, "field_activity_id": activity_id,
            "sequence_no": 2, "from_location_ref": "SWGEO:STATION",
            "to_location_ref": "SWGEO:CHECKPOINT-1", "effective_tick": 42,
            "actor_ref": "officer-person:27", "authority_ref": "command:dispatch",
            "reason": "Checkpoint", "source_ref": "CAD:1",
        }
        now = datetime.now(timezone.utc)
        principal_id = uuid4()
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id, principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        grants = [
            Grant("bp10.field_activity.movement.read",
                  f"field-activity:{activity_id}/movement", "police_workflow",
                  Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.movement.read_field",
                  f"field-activity:{activity_id}/movement-event:301/field/reason",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.movement.read_field", "field-activity:*",
                  "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
                  Grant("read", "source:CAD:1", "police_workflow:source", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        ]
        audit = InMemoryAuditSink()
        auth = AuthorizationService(Verifier(session), audit, grants)
        class MovementReader:
            def read_history(self, requested_id, *, limit=50):
                self.requested = requested_id
                return [row]
        reader = MovementReader()
        service = PostgresAuthorisedFieldActivityMovementReader(reader, auth, principal_id)
        result = service.read_history("officer-session", activity_id)
        self.assertNotIn("reason", result[0])
        self.assertIn("to_location_ref", result[0])
        self.assertEqual(reader.requested, activity_id)
        self.assertTrue(any(not item.allowed for item in audit.records))

    def test_movement_item_is_omitted_when_its_source_access_is_revoked(self):
        activity_id = uuid4()
        row = {
            "movement_event_id": 301, "field_activity_id": activity_id,
            "sequence_no": 2, "from_location_ref": "SWGEO:STATION",
            "to_location_ref": "SWGEO:CHECKPOINT-1", "effective_tick": 42,
            "actor_ref": "officer-person:27", "authority_ref": "command:dispatch",
            "reason": "Checkpoint", "source_ref": "CAD:1",
        }
        now = datetime.now(timezone.utc)
        principal_id = uuid4()
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id, principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        grants = [
            Grant("bp10.field_activity.movement.read",
                  f"field-activity:{activity_id}/movement", "police_workflow",
                  Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.movement.read_field", "field-activity:*",
                  "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("read", "source:CAD:1", "police_workflow:source",
                  Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        ]
        class MovementReader:
            def read_history(self, requested_id, *, limit=50): return [row]
        audit = InMemoryAuditSink()
        service = PostgresAuthorisedFieldActivityMovementReader(
            MovementReader(), AuthorizationService(Verifier(session), audit, grants), principal_id
        )
        self.assertEqual(service.read_history("officer-session", activity_id), [])
        self.assertTrue(any(
            item.resource == "source:CAD:1" and not item.allowed for item in audit.records
        ))

    def test_denied_movement_history_does_not_call_reader(self):
        activity_id = uuid4()
        now = datetime.now(timezone.utc)
        principal_id = uuid4()
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id, principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        class MovementReader:
            def read_history(self, requested_id, *, limit=50):
                raise AssertionError("denied request must not call movement reader")
        reader = MovementReader()
        auth = AuthorizationService(Verifier(session), InMemoryAuditSink(), ())
        service = PostgresAuthorisedFieldActivityMovementReader(reader, auth, principal_id)
        with self.assertRaises(PermissionError):
            service.read_history("officer-session", activity_id)
        self.assertFalse(hasattr(reader, "called"))




class BP10FieldObservationReadTests(unittest.TestCase):
    def test_port_reads_bounded_observation_projection_and_validates_identity(self):
        activity_id, observation_id = uuid4(), uuid4()
        row = (observation_id, activity_id, "road_hazard",
               "Damaged traffic signal", "asset:SW-SIGNAL-01", "SWGEO:JUNCTION",
               42, "officer-person:27", "command:dispatch", "Record hazard",
               "patrol:source-1", 501)
        conn = Connection([row])
        result = PostgresFieldActivityObservationReadPort(lambda: conn).read_history(activity_id, limit=8)
        self.assertEqual(result[0]["observation_id"], observation_id)
        self.assertIn("sw_police.field_activity_observation_history", conn.cursor_value.query)
        self.assertNotIn("FROM sw_police.field_activity_observation ", conn.cursor_value.query)
        self.assertEqual(conn.cursor_value.params, (activity_id, 8))

    def test_port_rejects_cross_activity(self):
        activity_id = uuid4()
        row = (uuid4(), uuid4(), "road_hazard", "Damaged signal", None,
               "SWGEO:JUNCTION", 42, "officer-person:27", "command:dispatch",
               "Record hazard", "patrol:source-1", 501)
        with self.assertRaises(FieldActivityReadError):
            PostgresFieldActivityObservationReadPort(lambda: Connection([row])).read_history(activity_id)

    def test_authorised_reader_redacts_sensitive_fields_per_observation(self):
        activity_id, observation_id = uuid4(), uuid4()
        row = {
            "observation_id": observation_id, "field_activity_id": activity_id,
            "observation_type": "road_hazard", "description": "Damaged signal",
            "subject_ref": "asset:SW-SIGNAL-01", "location_ref": "SWGEO:JUNCTION",
            "observed_tick": 42, "actor_ref": "officer-person:27",
            "authority_ref": "command:dispatch", "reason": "Sensitive source detail",
            "source_ref": "patrol:source-1", "source_event_id": 501,
        }
        now = datetime.now(timezone.utc)
        principal_id = uuid4()
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id, principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        grants = [
            Grant("bp10.field_activity.observation.read",
                  f"field-activity:{activity_id}/observations", "police_workflow",
                  Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.observation.read_field",
                  f"field-activity:{activity_id}/observation:{observation_id}/field/reason",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.observation.read_field", "field-activity:*",
                  "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
                  Grant("read", "source:patrol:source-1", "police_workflow:source", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        ]
        audit = InMemoryAuditSink()
        auth = AuthorizationService(Verifier(session), audit, grants)
        class ObservationReader:
            def read_history(self, requested_id, *, limit=50):
                self.requested = requested_id
                return [row]
        reader = ObservationReader()
        service = PostgresAuthorisedFieldActivityObservationReader(reader, auth, principal_id)
        result = service.read_history("officer-session", activity_id)
        self.assertNotIn("reason", result[0])
        self.assertIn("description", result[0])
        self.assertEqual(reader.requested, activity_id)
        self.assertTrue(any(not item.allowed for item in audit.records))

    def test_observation_item_is_omitted_when_its_source_access_is_revoked(self):
        activity_id, observation_id, principal_id = uuid4(), uuid4(), uuid4()
        row = {
            "observation_id": observation_id, "field_activity_id": activity_id,
            "observation_type": "road_hazard", "description": "Damaged signal",
            "subject_ref": "asset:SW-SIGNAL-01", "location_ref": "SWGEO:JUNCTION",
            "observed_tick": 42, "actor_ref": "officer-person:27",
            "authority_ref": "command:dispatch", "reason": "Sensitive source detail",
            "source_ref": "patrol:source-1", "source_event_id": 501,
        }
        now = datetime.now(timezone.utc)
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id, principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        grants = [
            Grant("bp10.field_activity.observation.read",
                  f"field-activity:{activity_id}/observations", "police_workflow",
                  Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("bp10.field_activity.observation.read_field", "field-activity:*",
                  "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
            Grant("read", "source:patrol:source-1", "police_workflow:source",
                  Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        ]
        class ObservationReader:
            def read_history(self, requested_id, *, limit=50): return [row]
        audit = InMemoryAuditSink()
        service = PostgresAuthorisedFieldActivityObservationReader(
            ObservationReader(), AuthorizationService(Verifier(session), audit, grants), principal_id
        )
        self.assertEqual(service.read_history("officer-session", activity_id), [])
        self.assertTrue(any(
            item.resource == "source:patrol:source-1" and not item.allowed
            for item in audit.records
        ))

    def test_denied_observation_history_does_not_call_reader(self):
        activity_id, principal_id = uuid4(), uuid4()
        now = datetime.now(timezone.utc)
        session = VerifiedSession(
            session_id=uuid4(), principal_id=principal_id, principal_kind=PrincipalKind.OFFICER,
            principal_status=PrincipalStatus.ACTIVE, session_status=SessionStatus.ACTIVE,
            issued_at=now-timedelta(minutes=1), expires_at=now+timedelta(hours=1),
            active_person_id=27, roles=frozenset({"officer"}),
        )
        class ObservationReader:
            def read_history(self, requested_id, *, limit=50):
                raise AssertionError("denied request must not call observation reader")
        auth = AuthorizationService(Verifier(session), InMemoryAuditSink(), ())
        service = PostgresAuthorisedFieldActivityObservationReader(ObservationReader(), auth, principal_id)
        with self.assertRaises(PermissionError):
            service.read_history("officer-session", activity_id)


if __name__ == "__main__": unittest.main()
