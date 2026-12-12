import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.bp12_incident_service import IncidentServiceError, PostgresIncidentService
from runtime.bp30_governance import record_decision, change_decision_status
from runtime.bp11_emergency_override import EmergencyOverrideError, authorise_emergency_override
from runtime.bp42_game_access import (
    GameAccessError, GameAccessPolicy, GameActor, GameActorKind, GameGrant,
    InMemoryGameAccessAudit,
)
from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink, PrincipalKind,
    PrincipalStatus, SessionStatus, VerifiedSession,
)


class FakeVerifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "officer-session" else None


class FakeCursor:
    def __init__(self, one=None, many=None, one_results=None):
        self.one = one
        self.one_results = list(one_results) if one_results is not None else None
        self.many = many or []
        self.calls = []

    def execute(self, query, params=None):
        self.calls.append((query, params))

    def fetchone(self):
        if self.one_results is not None and self.one_results:
            return self.one_results.pop(0)
        return self.one

    def fetchall(self):
        return self.many

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class FakeConnection:
    def __init__(self, cursor):
        self._cursor = cursor
        self.committed = False

    def cursor(self):
        return self._cursor

    def commit(self):
        self.committed = True

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


def build_service(cursor, *, grants=None, active_person_id=42):
    now = datetime.now(timezone.utc)
    session = VerifiedSession(
        session_id=uuid4(), principal_id=uuid4(),
        principal_kind=PrincipalKind.OFFICER,
        principal_status=PrincipalStatus.ACTIVE,
        session_status=SessionStatus.ACTIVE,
        issued_at=now - timedelta(minutes=1),
        expires_at=now + timedelta(hours=1),
        active_person_id=active_person_id,
        roles=frozenset({"dispatcher"}),
    )
    audit = InMemoryAuditSink()
    default_grants = (
        Grant("bp12.incident.list", "incidents:open", "police_workflow",
              Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.inspect", "incident:*", "police_workflow",
              Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.create", "incidents:intake", "police_workflow",
              Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.transition", "incident:*", "police_workflow",
              Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.assess", "incident:*", "police_workflow",
              Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
        Grant("bp12.incident.read_field", "incident:*", "police_workflow",
              Effect.ALLOW, principal_kind=PrincipalKind.OFFICER),
    )
    authorization = AuthorizationService(
        FakeVerifier(session), audit, default_grants if grants is None else grants
    )
    connection = FakeConnection(cursor)
    service = PostgresIncidentService(
        lambda: connection, authorization, session.principal_id
    )
    return service, audit, connection


class BP12IncidentServiceTests(unittest.TestCase):
    def test_list_open_returns_bounded_canonical_incident_rows(self):
        row = (7, "SWI-0000007", "RECEIVED", "police_call", "unclassified",
               2, "unassessed", None, 3, 3, 3, 1, 1)
        cursor = FakeCursor(many=[row])
        service, audit, _ = build_service(cursor)
        result = service.list_open("officer-session", limit=5)
        self.assertEqual(result[0]["incident_ref"], "SWI-0000007")
        self.assertIn("ORDER BY priority ASC NULLS LAST", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], (5,))
        self.assertTrue(audit.records[-1].allowed)

    def test_inspect_returns_incident_and_ordered_location_history(self):
        incident = (7, "SWI-0000007", 1, "RECEIVED", "police_call", "CALL-7",
                    "anonymous", "Caller reports a disturbance", None,
                    "unclassified", None, "unassessed", None, 3, 3, 3,
                    "communications", None, None, None, None, None, 1, 1)
        location = (10, "primary", "raw", None, None, "outside the terminal",
                    "unverified", 3, 91, "police_call:CALL-7")
        cursor = FakeCursor(one=incident, many=[location])
        service, _, _ = build_service(cursor)
        result = service.inspect("officer-session", 7)
        self.assertEqual(result["incident_id"], 7)
        self.assertEqual(result["locations"][0]["raw_description"], "outside the terminal")
        self.assertEqual(len(cursor.calls), 2)

    def test_inspect_redacts_denied_incident_and_location_fields(self):
        incident = (7, "SWI-0000007", 1, "RECEIVED", "police_call", "CALL-7",
                    "anonymous", "Sensitive report text", "Operational summary",
                    "unclassified", None, "unassessed", None, 3, 3, 3,
                    "communications", None, None, None, None, None, 1, 1)
        location = (10, "primary", "raw", None, None, "sensitive location detail",
                    "unverified", 3, 91, "police_call:CALL-7")
        cursor = FakeCursor(one=incident, many=[location])
        service, audit, _ = build_service(cursor)
        service._authorization._grants += (
            Grant("bp12.incident.read_field", "incident:7/field/original_report_text",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
            Grant("bp12.incident.read_field",
                  "incident:7/location:10/field/raw_description",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        )
        result = service.inspect("officer-session", 7)
        self.assertNotIn("original_report_text", result)
        self.assertEqual(result["operational_summary"], "Operational summary")
        self.assertNotIn("raw_description", result["locations"][0])
        self.assertIn("location_type", result["locations"][0])
        self.assertTrue(any(
            entry.action == "bp12.incident.read_field" and not entry.allowed
            for entry in audit.records
        ))

    def test_list_open_redacts_denied_queue_fields(self):
        row = (7, "SWI-0000007", "RECEIVED", "police_call", "unclassified",
               2, "unassessed", "sensitive priority rationale", 3, 3, 3, 1, 1)
        cursor = FakeCursor(many=[row])
        service, _, _ = build_service(cursor)
        service._authorization._grants += (
            Grant("bp12.incident.read_field", "incident:7/field/priority_rationale",
                  "police_workflow", Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        )
        result = service.list_open("officer-session", limit=5)
        self.assertNotIn("priority_rationale", result[0])
        self.assertEqual(result[0]["incident_ref"], "SWI-0000007")

    def test_create_uses_verified_officer_person_id_and_bp12_function(self):
        cursor = FakeCursor(one_results=[(71,), None, (91, 3), (101,)])
        service, audit, connection = build_service(cursor)
        incident_id = service.create(
            "officer-session", source_type="police_call",
            source_record_id="CALL-71", narrative="Caller reports a disturbance",
            idempotency_key="incident:CALL-71",
            caller_identity_state="anonymous",
            location_raw="outside the terminal",
        )
        self.assertEqual(incident_id, 71)
        query, params = cursor.calls[0]
        self.assertIn("sw_incident.create_incident", query)
        self.assertEqual(params[0:5], (
            "police_call", "CALL-71", "Caller reports a disturbance",
            "officer-person:42", "incident:CALL-71",
        ))
        self.assertEqual(params[8], "unassessed")
        self.assertEqual(params[9], "outside the terminal")
        self.assertTrue(any("sw_runtime.submit_event_work" in query for query, _ in cursor.calls))
        self.assertEqual(
            next(params for query, params in cursor.calls if "sw_runtime.submit_event_work" in query),
            ("INCIDENT_CREATED", "police", "bp12:incident:created", 1, 1, 3, 0,
             "bp12-incident-created:71", "officer-person:42", "bp12", "incident:71",
             91, None, "internal", 5),
        )
        self.assertTrue(connection.committed)
        self.assertTrue(audit.records[-1].allowed)


    def test_list_open_rejects_malformed_or_invalid_identity_rows(self):
        for row in ((7, "too-short"), (0, "SWI-0000000", "RECEIVED", "police_call",
                     "unclassified", 2, "unassessed", None, 3, 3, 3, 1, 1)):
            cursor = FakeCursor(many=[row])
            service, _, _ = build_service(cursor)
            with self.assertRaises(IncidentServiceError):
                service.list_open("officer-session")
            self.assertEqual(len(cursor.calls), 1)

    def test_inspect_rejects_cross_incident_or_malformed_database_record(self):
        valid = (7, "SWI-0000007", 1, "RECEIVED", "police_call", "CALL-7",
                 "anonymous", "Report", None, "unclassified", None, "unassessed",
                 None, 3, 3, 3, "communications", None, None, None, None, None, 0, 1)
        for row in (tuple([8, *valid[1:]]), valid[:-1]):
            cursor = FakeCursor(one=row)
            service, _, _ = build_service(cursor)
            with self.assertRaises(IncidentServiceError):
                service.inspect("officer-session", 7)
            self.assertEqual(len(cursor.calls), 1)

    def test_inspect_rejects_malformed_location_history_record(self):
        incident = (7, "SWI-0000007", 1, "RECEIVED", "police_call", "CALL-7",
                    "anonymous", "Report", None, "unclassified", None, "unassessed",
                    None, 3, 3, 3, "communications", None, None, None, None, None, 0, 1)
        cursor = FakeCursor(one=incident, many=[(10, "primary")])
        service, _, _ = build_service(cursor)
        with self.assertRaises(IncidentServiceError):
            service.inspect("officer-session", 7)
        self.assertEqual(len(cursor.calls), 2)

    def test_create_default_deny_prevents_database_write(self):
        cursor = FakeCursor(one=(71,))
        service, audit, connection = build_service(cursor, grants=())
        with self.assertRaises(PermissionError):
            service.create(
                "officer-session", source_type="police_call",
                source_record_id="CALL-71", narrative="Report",
                idempotency_key="incident:CALL-71",
            )
        self.assertEqual(cursor.calls, [])
        self.assertFalse(connection.committed)
        self.assertFalse(audit.records[-1].allowed)


    def test_create_rejects_untyped_enum_and_location_reference_values(self):
        cursor = FakeCursor(one=(71,))
        service, audit, _ = build_service(cursor)
        invalid_calls = (
            {"source_type": ["police_call"]},
            {"caller_identity_state": ["anonymous"]},
            {"severity_code": ["high"]},
            {"location_raw": "at the station", "location_type": ["raw"]},
            {"location_raw": "at the station", "location_confidence": ["high"]},
            {"location_raw": "at the station", "location_ref": "   "},
        )
        for overrides in invalid_calls:
            with self.subTest(overrides=overrides):
                kwargs = {
                    "source_type": "police_call",
                    "source_record_id": "CALL-71",
                    "narrative": "Report",
                    "idempotency_key": "incident:CALL-71",
                }
                kwargs.update(overrides)
                with self.assertRaises(ValueError):
                    service.create("officer-session", **kwargs)
        self.assertEqual(cursor.calls, [])
        self.assertEqual(audit.records, [])

    def test_create_database_failure_does_not_commit(self):
        class FailingCursor(FakeCursor):
            def execute(self, query, params=None):
                raise RuntimeError("simulated database failure")
        cursor = FailingCursor()
        service, _, connection = build_service(cursor)
        with self.assertRaises(IncidentServiceError):
            service.create(
                "officer-session", source_type="police_call",
                source_record_id="CALL-72", narrative="Report",
                idempotency_key="incident:CALL-72",
            )
        self.assertFalse(connection.committed)

    def test_create_requires_verified_active_person(self):
        cursor = FakeCursor(one=(71,))
        service, _, _ = build_service(cursor, active_person_id=None)
        with self.assertRaises(PermissionError):
            service.create(
                "officer-session", source_type="police_call",
                source_record_id="CALL-71", narrative="Report",
                idempotency_key="incident:CALL-71",
            )
        self.assertEqual(cursor.calls, [])

    def test_default_deny_prevents_database_access(self):
        cursor = FakeCursor(many=[])
        service, audit, _ = build_service(cursor, grants=())
        with self.assertRaises(PermissionError):
            service.list_open("officer-session")
        self.assertEqual(cursor.calls, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_use_officer_incident_service(self):
        cursor = FakeCursor(many=[])
        service, audit, _ = build_service(cursor)
        session = service._authorization._verifier.session
        from dataclasses import replace
        service._authorization._verifier.session = replace(
            session, principal_kind=PrincipalKind.PLAYER
        )
        with self.assertRaises(PermissionError):
            service.list_open("officer-session")
        self.assertEqual(cursor.calls, [])
        self.assertEqual(audit.records[-1].reason, "principal_kind_mismatch")

    def test_invalid_queue_limit_and_incident_id_are_rejected(self):
        cursor = FakeCursor()
        service, _, _ = build_service(cursor)
        with self.assertRaises(ValueError):
            service.list_open("officer-session", limit=101)
        with self.assertRaises(ValueError):
            service.inspect("officer-session", 0)
        self.assertEqual(cursor.calls, [])

    def test_invalid_intake_values_are_rejected_before_authorization_or_write(self):
        cursor = FakeCursor()
        service, audit, _ = build_service(cursor)
        with self.assertRaises(ValueError):
            service.create(
                "officer-session", source_type="unknown_source",
                source_record_id="CALL-1", narrative="Report",
                idempotency_key="incident:CALL-1",
            )
        self.assertEqual(cursor.calls, [])
        self.assertEqual(audit.records, [])




    def _override_inputs(self, *, policy=None, authority=None):
        actor = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        audit = InMemoryGameAccessAudit()
        if policy is None:
            policy = GameAccessPolicy((
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "bp11.emergency_override.invoke",
                    "bp11/emergency_override/*",
                    "priority_override",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "bp11.emergency_override.review",
                    "bp11/emergency_override/*",
                    "post_event_review",
                ),
            ), audit, policy_version="bp42-override-test-1")
        approval = authority or record_decision(
            decision_id="BP30:DECISION:OVERRIDE-7",
            decision_type="BP11_EMERGENCY_OVERRIDE",
            scope_ref="incident:7/priority",
            status="APPROVED",
            authority_ref="BP30:DELEGATION:COMMS-COMMAND",
            effective_tick=10,
            expires_tick=20,
            actor_ref="npc-director:main",
            event_id="BP30:EVENT:OVERRIDE-7",
            reason="Incident-specific emergency priority authority",
        )
        return actor, approval, policy, audit

    def _apply_override(self, service, **changes):
        actor, authority, policy, audit = self._override_inputs()
        values = dict(
            credential="officer-session",
            incident_id=7,
            priority=1,
            category_code="immediate_threat",
            severity_code="critical",
            confidence="high",
            rationale="Immediate threat to life; elevate response priority",
            idempotency_key="incident:7:priority-override:1",
            override_id="BP11:OVERRIDE:7-1",
            actor=actor,
            authority=authority,
            purpose="priority_override",
            tick=11,
            access_policy=policy,
        )
        values.update(changes)
        return service.override_priority(**values), audit

    def test_emergency_priority_override_requires_bp30_and_bp42_then_uses_bp12(self):
        cursor = FakeCursor(one=(777,))
        service, audit, connection = build_service(cursor)
        event_id, game_audit = self._apply_override(service)
        self.assertEqual(event_id, 777)
        query, params = cursor.calls[0]
        self.assertIn("sw_incident.record_incident_assessment", query)
        self.assertEqual(params[0:5], (7, "immediate_threat", 1, "critical", "high"))
        self.assertIn("BP30:DECISION:OVERRIDE-7", params[5])
        self.assertIn("BP11:OVERRIDE:7-1", params[7])
        self.assertEqual(params[6], "npc-director:main")
        self.assertTrue(connection.committed)
        self.assertTrue(audit.records[-1].allowed)
        self.assertTrue(game_audit.records[-1].allowed)
        self.assertIn("INSERT INTO sw_incident.incident_decision", cursor.calls[1][0])
        self.assertEqual(cursor.calls[1][1][0], 7)
        self.assertEqual(cursor.calls[1][1][9], 777)

    def test_emergency_override_review_is_persisted_as_immutable_bp12_decision(self):
        actor, authority, policy, _ = self._override_inputs()
        override = authorise_emergency_override(
            override_id="BP11:OVERRIDE:7-1", actor=actor, authority=authority,
            scope_ref="incident:7/priority", purpose="priority_override",
            reason="Immediate threat to life; elevate response priority",
            tick=11, access_policy=policy,
        )
        cursor = FakeCursor(one=(888,))
        service, audit, connection = build_service(cursor)
        reviewed = service.record_emergency_override_review(
            "officer-session", 7, override,
            review_actor=actor, access_policy=policy,
            reviewed_tick=12, outcome="CONFIRMED",
            reason="The priority change was proportionate and within delegated scope.",
        )
        self.assertEqual(reviewed.review.outcome, "CONFIRMED")
        self.assertEqual(len(cursor.calls), 2)
        self.assertIn("INCIDENT_DECISION_RECORDED", cursor.calls[0][0])
        self.assertIn("EMERGENCY_PRIORITY_OVERRIDE_POST_EVENT_REVIEW", cursor.calls[1][0])
        self.assertEqual(cursor.calls[1][1][0:3], (
            7,
            "BP11:BP11:OVERRIDE:7-1;BP30:BP30:DECISION:OVERRIDE-7:BP30:DELEGATION:COMMS-COMMAND;BP42:bp42-override-test-1;reviewer:person:42",
            12,
        ))
        self.assertEqual(cursor.calls[1][1][7], 888)
        self.assertTrue(connection.committed)
        self.assertTrue(audit.records[-1].allowed)

    def test_emergency_override_review_fails_closed_without_bp42_permission(self):
        actor, authority, policy, _ = self._override_inputs()
        override = authorise_emergency_override(
            override_id="BP11:OVERRIDE:7-1", actor=actor, authority=authority,
            scope_ref="incident:7/priority", purpose="priority_override",
            reason="Immediate threat to life; elevate response priority",
            tick=11, access_policy=policy,
        )
        audit = InMemoryGameAccessAudit()
        denied = GameAccessPolicy((), audit)
        cursor = FakeCursor(one=(888,))
        service, _, connection = build_service(cursor)
        with self.assertRaises(GameAccessError):
            service.record_emergency_override_review(
                "officer-session", 7, override,
                review_actor=actor, access_policy=denied,
                reviewed_tick=12, outcome="CONFIRMED",
                reason="Independent post-event review",
            )
        self.assertEqual(cursor.calls, [])
        self.assertFalse(connection.committed)
        self.assertFalse(audit.records[-1].allowed)

    def test_emergency_override_review_rejects_mismatched_incident_before_database_write(self):
        actor, authority, policy, _ = self._override_inputs()
        override = authorise_emergency_override(
            override_id="BP11:OVERRIDE:7-1", actor=actor, authority=authority,
            scope_ref="incident:7/priority", purpose="priority_override",
            reason="Immediate threat to life; elevate response priority",
            tick=11, access_policy=policy,
        )
        cursor = FakeCursor(one=(888,))
        service, _, connection = build_service(cursor)
        with self.assertRaisesRegex(ValueError, "does not match"):
            service.record_emergency_override_review(
                "officer-session", 8, override,
                review_actor=actor, access_policy=policy,
                reviewed_tick=12, outcome="CONFIRMED",
                reason="Wrong incident scope",
            )
        self.assertEqual(cursor.calls, [])
        self.assertFalse(connection.committed)

    def test_emergency_priority_override_fails_closed_without_bp42_grant(self):
        cursor = FakeCursor(one=(777,))
        service, _, connection = build_service(cursor)
        actor, authority, _, audit = self._override_inputs()
        denied = GameAccessPolicy((), audit)
        with self.assertRaises(GameAccessError):
            self._apply_override(service, actor=actor, authority=authority, access_policy=denied)
        self.assertEqual(cursor.calls, [])
        self.assertFalse(connection.committed)
        self.assertFalse(audit.records[-1].allowed)

    def test_emergency_priority_override_rejects_revoked_or_wrong_scope_bp30_decision(self):
        cursor = FakeCursor(one=(777,))
        service, _, connection = build_service(cursor)
        actor, authority, policy, _ = self._override_inputs()
        revoked = change_decision_status(
            authority, status="REVOKED", authority_ref="BP30:REVOCATION",
            actor_ref="npc-director:main", tick=11,
            event_id="BP30:EVENT:REVOKE-7", reason="Delegation withdrawn",
        )
        with self.assertRaisesRegex(EmergencyOverrideError, "not active"):
            self._apply_override(service, actor=actor, authority=revoked, access_policy=policy)
        wrong_scope = record_decision(
            decision_id="BP30:DECISION:WRONG-SCOPE",
            decision_type="BP11_EMERGENCY_OVERRIDE",
            scope_ref="incident:8/priority", status="APPROVED",
            authority_ref="BP30:DELEGATION:OTHER", effective_tick=10,
            actor_ref="npc-director:main", event_id="BP30:EVENT:WRONG-SCOPE",
            reason="Approval for another incident",
        )
        with self.assertRaisesRegex(EmergencyOverrideError, "exact override scope"):
            self._apply_override(service, actor=actor, authority=wrong_scope, access_policy=policy)
        self.assertEqual(cursor.calls, [])
        self.assertFalse(connection.committed)

    def test_emergency_priority_override_requires_bp12_assessment_permission(self):
        cursor = FakeCursor(one=(777,))
        service, _, connection = build_service(cursor, grants=())
        with self.assertRaises(PermissionError):
            self._apply_override(service)
        self.assertEqual(cursor.calls, [])
        self.assertFalse(connection.committed)

    def test_transition_calls_canonical_lifecycle_function_with_verified_actor(self):
        cursor = FakeCursor(one=(901,))
        service, audit, connection = build_service(cursor)
        event_id = service.transition(
            "officer-session", 7, new_status="AWAITING_TRIAGE",
            reason="Communications review started",
            idempotency_key="incident:7:triage:1",
        )
        query, params = cursor.calls[0]
        self.assertIn("sw_incident.transition_incident", query)
        self.assertEqual(event_id, 901)
        self.assertEqual(params, (
            7, "AWAITING_TRIAGE", "officer-person:42",
            "officer-authority:42", "Communications review started",
            "incident:7:triage:1", None, None,
        ))
        self.assertTrue(connection.committed)
        self.assertTrue(audit.records[-1].allowed)

    def test_transition_default_deny_prevents_database_write(self):
        cursor = FakeCursor(one=(901,))
        service, audit, connection = build_service(cursor, grants=())
        with self.assertRaises(PermissionError):
            service.transition(
                "officer-session", 7, new_status="ASSESSED",
                reason="Assessment completed",
                idempotency_key="incident:7:assess:1",
            )
        self.assertEqual(cursor.calls, [])
        self.assertFalse(connection.committed)
        self.assertFalse(audit.records[-1].allowed)

    def test_transition_rejects_invalid_status_and_duplicate_target_before_access(self):
        cursor = FakeCursor(one=(901,))
        service, audit, _ = build_service(cursor)
        invalid = (
            {"new_status": "UNKNOWN"},
            {"new_status": "DUPLICATE_LINKED"},
            {"new_status": "CLOSED", "duplicate_of_incident_id": 8},
            {"new_status": "DUPLICATE_LINKED", "duplicate_of_incident_id": 7},
            {"new_status": "DUPLICATE_LINKED", "duplicate_of_incident_id": 0},
            {"new_status": "RESOLVED", "reason": "   "},
            {"new_status": "RESOLVED", "idempotency_key": "bad key"},
        )
        for overrides in invalid:
            with self.subTest(overrides=overrides):
                args = {
                    "new_status": "RESOLVED",
                    "reason": "Resolved after review",
                    "idempotency_key": "incident:7:resolve:1",
                }
                args.update(overrides)
                with self.assertRaises(ValueError):
                    service.transition("officer-session", 7, **args)
        self.assertEqual(cursor.calls, [])
        self.assertEqual(audit.records, [])

    def test_transition_rejects_database_failure_without_commit(self):
        class FailingCursor(FakeCursor):
            def execute(self, query, params=None):
                raise RuntimeError("simulated transition failure")
        cursor = FailingCursor()
        service, _, connection = build_service(cursor)
        with self.assertRaises(IncidentServiceError):
            service.transition(
                "officer-session", 7, new_status="RESOLVED",
                reason="Resolved after review",
                idempotency_key="incident:7:resolve:2",
            )
        self.assertFalse(connection.committed)

if __name__ == "__main__":
    unittest.main()
