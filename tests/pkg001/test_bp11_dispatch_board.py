import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.bp11_dispatch_board import PostgresDispatchBoard
from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink, PrincipalKind,
    PrincipalStatus, SessionStatus, VerifiedSession,
)


class Verifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "dispatcher-session" else None


class Cursor:
    def __init__(self, rows=(), row_sets=None):
        self.rows = list(rows)
        self.row_sets = [list(rows) for rows in (row_sets or [])]
        self.calls = []

    def execute(self, query, params=None):
        self.calls.append((query, params))

    def fetchall(self):
        if self.row_sets:
            return self.row_sets.pop(0)
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class Connection:
    def __init__(self, cursor):
        self._cursor = cursor

    def cursor(self):
        return self._cursor

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


def make_board(cursor, *, grants=None, principal_kind=PrincipalKind.OFFICER, field_activity_reader=None):
    now = datetime.now(timezone.utc)
    principal_id = uuid4()
    session = VerifiedSession(
        session_id=uuid4(), principal_id=principal_id,
        principal_kind=principal_kind, principal_status=PrincipalStatus.ACTIVE,
        session_status=SessionStatus.ACTIVE,
        issued_at=now - timedelta(minutes=1),
        expires_at=now + timedelta(hours=1),
        active_person_id=19, roles=frozenset({"dispatcher"}),
    )
    allowed = (
        Grant("bp11.dispatch.board.read", "dispatch-board:incidents",
              "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("bp11.dispatch.units.read", "dispatch-board:units",
              "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("bp11.dispatch.read_field", "dispatch-board:incident:*",
              "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("bp11.dispatch.read_field", "dispatch-board:unit:*",
              "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("read", "incident:*", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("read", "unit:*", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("read", "deployment:*", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("read", "route-assessment:*", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("read", "location:*", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
        Grant("read", "policy:*", "police_workflow", Effect.ALLOW,
              principal_kind=PrincipalKind.OFFICER),
    )
    audit = InMemoryAuditSink()
    auth = AuthorizationService(
        Verifier(session), audit, allowed if grants is None else grants
    )
    board = PostgresDispatchBoard(
        lambda: Connection(cursor), auth, principal_id,
        field_activity_reader=field_activity_reader,
    )
    return board, audit


class FieldActivityReader:
    def __init__(self, rows):
        self.rows = rows
        self.calls = []
    def read_current(self, credential):
        self.calls.append(credential)
        return self.rows


class BP11DispatchBoardTests(unittest.TestCase):
    def test_incident_queue_reads_canonical_bp12_queue_bounded(self):
        row = (4, "SWI-0000004", "ASSESSED", "police_call", "assault",
               1, "high", "Immediate threat reported", 8, 8, 8, 1, 2,
               None, "communications")
        cursor = Cursor([row])
        board, audit = make_board(cursor)
        queue = board.incident_queue("dispatcher-session", limit=10)
        self.assertEqual(queue[0]["incident_ref"], "SWI-0000004")
        self.assertEqual(cursor.calls[0][1], (10,))
        query = cursor.calls[0][0].casefold()
        self.assertIn("from sw_incident.incident_current", query)
        # BP11's dispatcher read model is an explicit operational-field
        # allowlist; concealed culprit/truth records never enter the query.
        for forbidden in (
            "hidden_truth", "culprit_ref", "true_offender",
            "concealed_culprit", "guilt_finding", "sw_crime_occurrence",
        ):
            self.assertNotIn(forbidden, query)
        self.assertTrue(set(queue[0]).issubset({
            "incident_id", "incident_ref", "status", "source_type",
            "category_code", "priority", "severity_code", "priority_rationale",
            "received_tick", "created_tick", "updated_tick", "location_count",
            "source_count", "lead_unit_id", "owning_function",
        }))
        self.assertTrue(audit.records[-1].allowed)

    def test_incident_row_is_omitted_when_its_record_read_is_denied(self):
        row = (4, "SWI-0000004", "ASSESSED", "police_call", "assault",
               1, "high", "Rationale", 8, 8, 8, 1, 2, None, "communications")
        board, audit = make_board(Cursor([row]))
        board._authorization._grants += (
            Grant("read", "incident:4", "police_workflow", Effect.DENY,
                  principal_kind=PrincipalKind.OFFICER),
        )
        self.assertEqual(board.incident_queue("dispatcher-session"), [])
        self.assertTrue(any(
            item.resource == "incident:4" and not item.allowed for item in audit.records
        ))

    def test_unit_readiness_uses_bp08_projection_and_preserves_reason(self):
        row = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
               "frontline", True, 2, 6, 12, 5, "available", True,
               False, "resource_shortage_or_unverified", False,
               ["patrol", "first_response"], 0, [], False)
        cursor = Cursor([row])
        board, audit = make_board(cursor)
        units = board.unit_readiness("dispatcher-session")
        self.assertEqual(units[0]["unit_id"], "SWPS-UNIT-PATROL")
        self.assertTrue(units[0]["staffing_eligible"])
        self.assertFalse(units[0]["dispatch_eligible"])
        self.assertEqual(units[0]["readiness_reason"],
                         "resource_shortage_or_unverified")
        self.assertFalse(units[0]["resources_ready"])
        self.assertEqual(units[0]["commitment_state"], "available")
        self.assertTrue(audit.records[-1].allowed)

    def test_unit_row_is_omitted_when_its_record_read_is_denied(self):
        row = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
               "frontline", True, 2, 6, 12, 5, "available", True,
               True, "ready", True, ["patrol"], 0, [], False)
        board, audit = make_board(Cursor([row]))
        board._authorization._grants += (
            Grant("read", "unit:SWPS-UNIT-PATROL", "police_workflow",
                  Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        )
        self.assertEqual(board.unit_readiness("dispatcher-session"), [])
        self.assertTrue(any(
            item.resource == "unit:SWPS-UNIT-PATROL" and not item.allowed
            for item in audit.records
        ))

    def test_unit_commitment_state_distinguishes_committed_and_deployed(self):
        for status, expected in (
            ("committed", "committed"),
            ("deployed", "deployed"),
            ("out_of_service", "restricted_or_unavailable"),
        ):
            with self.subTest(status=status):
                row = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
                       "frontline", True, 2, 6, 12, 5, status, True,
                       False, "not_dispatch_eligible", True, ["patrol"], 0, [], False)
                board, _ = make_board(Cursor([row]))
                unit = board.unit_readiness("dispatcher-session")[0]
                self.assertEqual(unit["commitment_state"], expected)

    def test_active_deployment_overrides_stale_available_status(self):
        row = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
               "frontline", True, 2, 6, 12, 5, "available", True,
               True, "ready", True, ["patrol"], 1,
               ["00000000-0000-0000-0000-000000000001"], False)
        board, _ = make_board(Cursor([row]))
        unit = board.unit_readiness("dispatcher-session")[0]
        self.assertEqual(unit["commitment_state"], "committed")
        self.assertFalse(unit["dispatch_eligible"])
        self.assertEqual(unit["readiness_reason"], "active_deployment_commitment")

    def test_mobilised_deployment_overrides_stale_available_status(self):
        row = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
               "frontline", True, 2, 6, 12, 5, "available", True,
               True, "ready", True, ["patrol"], 1,
               ["00000000-0000-0000-0000-000000000002"], True)
        board, _ = make_board(Cursor([row]))
        unit = board.unit_readiness("dispatcher-session")[0]
        self.assertEqual(unit["commitment_state"], "deployed")
        self.assertFalse(unit["dispatch_eligible"])

    def test_incident_queue_omits_individually_denied_fields(self):
        row = (4, "SWI-0000004", "ASSESSED", "police_call", "assault",
               1, "high", "Sensitive rationale", 8, 8, 8, 1, 2,
               None, "communications")
        cursor = Cursor([row])
        board, audit = make_board(cursor)
        board._authorization._grants += (
            Grant("bp11.dispatch.read_field",
                  "dispatch-board:incident:4/field/priority_rationale",
                  "police_workflow", Effect.DENY,
                  principal_kind=PrincipalKind.OFFICER),
        )
        queue = board.incident_queue("dispatcher-session")
        self.assertNotIn("priority_rationale", queue[0])
        self.assertEqual(queue[0]["incident_ref"], "SWI-0000004")
        self.assertTrue(any(
            item.action == "bp11.dispatch.read_field" and not item.allowed
            for item in audit.records
        ))

    def test_unit_readiness_omits_denied_capabilities_and_snapshot_handles_it(self):
        row = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
               "frontline", True, 2, 6, 12, 5, "available", True,
               True, "ready", True, ["patrol", "first_response"], 0, [], False)
        cursor = Cursor(row_sets=[[], [row]])
        board, _ = make_board(cursor)
        board._authorization._grants += (
            Grant("bp11.dispatch.read_field",
                  "dispatch-board:unit:SWPS-UNIT-PATROL/field/capability_codes",
                  "police_workflow", Effect.DENY,
                  principal_kind=PrincipalKind.OFFICER),
            Grant("bp11.dispatch.read_field",
                  "dispatch-board:unit:SWPS-UNIT-PATROL/field/dispatch_eligible",
                  "police_workflow", Effect.DENY,
                  principal_kind=PrincipalKind.OFFICER),
        )
        result = board.snapshot("dispatcher-session")
        unit = result["dispatchable_unit_profiles"][0]
        self.assertNotIn("capability_codes", unit)
        self.assertNotIn("dispatch_eligible", unit)
        self.assertEqual(result["eligible_unit_count"], 0)

    def test_route_update_is_omitted_when_linked_deployment_read_is_denied(self):
        assessment_id, deployment_id = uuid4(), uuid4()
        row = (
            assessment_id, deployment_id, "SWPS-UNIT-PATROL",
            "SWI-0000004", "bp02:node:corrected", 54, 3,
            "BP02-GRAPH-V2", "BP10-ROUTE-POLICY-V1",
        )
        board, audit = make_board(Cursor([row]))
        board._authorization._grants += (
            Grant("read", f"deployment:{deployment_id}", "police_workflow",
                  Effect.DENY, principal_kind=PrincipalKind.OFFICER),
        )
        self.assertEqual(board.route_update_queue("dispatcher-session"), [])
        self.assertTrue(any(
            item.resource == f"deployment:{deployment_id}" and not item.allowed
            for item in audit.records
        ))

    def test_snapshot_reports_zero_assignments_and_eligible_count(self):
        incident = (4, "SWI-0000004", "ASSESSED", "police_call", "assault",
                    1, "high", "Urgent", 8, 8, 8, 1, 1, None, "communications")
        unit = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
                "frontline", True, 2, 6, 12, 5, "available", True,
                False, "resource_shortage_or_unverified", False, ["patrol"], 0, [], False)
        cursor = Cursor(row_sets=[[incident], [unit]])
        board, _ = make_board(cursor)
        result = board.snapshot("dispatcher-session", incident_limit=5)
        self.assertEqual(result["incident_count"], 1)
        self.assertEqual(result["unit_profile_count"], 1)
        self.assertEqual(result["eligible_unit_count"], 0)
        self.assertEqual(result["assignments_created"], 0)
        self.assertTrue(result["snapshot_is_read_only"])
        self.assertEqual(len(cursor.calls), 3)

    def test_route_update_queue_reads_pending_corrected_routes(self):
        assessment_id = uuid4()
        deployment_id = uuid4()
        row = (
            assessment_id, deployment_id, "SWPS-UNIT-PATROL",
            "SWI-0000004", "bp02:node:corrected", 54, 3,
            "BP02-GRAPH-V2", "BP10-ROUTE-POLICY-V1",
        )
        cursor = Cursor([row])
        board, _ = make_board(cursor)

        updates = board.route_update_queue("dispatcher-session", limit=5)

        self.assertEqual(len(updates), 1)
        self.assertEqual(updates[0]["assessment_id"], assessment_id)
        self.assertEqual(updates[0]["destination_node_ref"], "bp02:node:corrected")
        self.assertIn("sw_police.dispatch_route_update_queue", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1], (5,))

    def test_snapshot_includes_authorised_bp10_current_field_activities(self):
        incident = (4, "SWI-0000004", "ASSESSED", "police_call", "assault",
                    1, "high", "Urgent", 8, 8, 8, 1, 1, None, "communications")
        unit = ("SWPS-UNIT-PATROL", "General Patrol", "general_patrol",
                "frontline", True, 2, 6, 12, 5, "available", True,
                True, "ready", True, ["patrol"], 0, [], False)
        activity = {"field_activity_id": uuid4(), "status": "on_scene",
                    "unit_id": "SWPS-UNIT-PATROL"}
        field_reader = FieldActivityReader([activity])
        cursor = Cursor(row_sets=[[incident], [unit]])
        board, _ = make_board(cursor, field_activity_reader=field_reader)
        result = board.snapshot("dispatcher-session")
        self.assertEqual(result["field_activities"], [activity])
        self.assertEqual(result["field_activity_count"], 1)
        self.assertEqual(field_reader.calls, ["dispatcher-session"])

    def test_default_deny_blocks_database_reads(self):
        cursor = Cursor()
        board, audit = make_board(cursor, grants=())
        with self.assertRaises(PermissionError):
            board.incident_queue("dispatcher-session")
        self.assertEqual(cursor.calls, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_read_officer_dispatch_board(self):
        cursor = Cursor()
        board, audit = make_board(cursor, principal_kind=PrincipalKind.PLAYER)
        with self.assertRaises(PermissionError):
            board.unit_readiness("dispatcher-session")
        self.assertEqual(cursor.calls, [])
        self.assertEqual(audit.records[-1].reason, "principal_kind_mismatch")

    def test_invalid_limit_rejected_before_database_access(self):
        cursor = Cursor()
        board, _ = make_board(cursor)
        for value in (0, 101, True, 1.5):
            with self.subTest(value=value), self.assertRaises(ValueError):
                board.incident_queue("dispatcher-session", limit=value)
        self.assertEqual(cursor.calls, [])


if __name__ == "__main__":
    unittest.main()
