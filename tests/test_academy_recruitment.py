from __future__ import annotations

import unittest
from datetime import datetime, timezone
from types import SimpleNamespace

from runtime.academy_recruitment import (
    AcademyRecruitmentWorkflow, HRRecommendation, HeadDecision,
    PostgresAcademyStaffDirectory,
)


class Repository:
    def __init__(self):
        self.application = {
            "decision_status": "pending",
            "submitted_at": "2027-01-04T09:00:00+00:00",
            "academy_workflow_status": "awaiting_hr",
        }
        self.enqueued = []
        self.hr_records = []
        self.head_records = []

    def get_submitted_application(self, _application_id):
        return dict(self.application)

    def enqueue_for_hr(self, application_id, *, due_at, idempotency_key):
        self.enqueued.append((application_id, due_at, idempotency_key))

    def record_hr_recommendation(self, application_id, *, npc_ref, recommendation, recorded_at):
        self.hr_records.append((application_id, npc_ref, recommendation, recorded_at))
        self.application["academy_hr_recommendation"] = recommendation
        self.application["academy_workflow_status"] = "awaiting_academy_head"

    def record_head_decision(self, application_id, *, npc_ref, decision, recorded_at):
        self.head_records.append((application_id, npc_ref, decision, recorded_at))
        self.application["academy_head_decision"] = decision
        self.application["academy_head_npc_ref"] = npc_ref
        self.application["academy_workflow_status"] = (
            "accepted" if decision.outcome == "accept" else "rejected"
        )


class Staff:
    def __init__(self, roles=None):
        self.roles = roles or {
            "academy_hr_officer": "person:101",
            "academy_head": "person:102",
        }

    def resolve_active_npc(self, role):
        return self.roles.get(role)


class HR:
    def __init__(self, outcome="recommend_accept"):
        self.outcome = outcome
        self.calls = []

    def review(self, application, *, npc_ref):
        self.calls.append((application, npc_ref))
        return HRRecommendation(self.outcome, "Evidence reviewed.")


class Head:
    def __init__(self, outcome="accept"):
        self.outcome = outcome
        self.calls = []

    def decide(self, application, recommendation, *, npc_ref):
        self.calls.append((application, recommendation, npc_ref))
        return HeadDecision(self.outcome, "Final Academy decision.")


class Appointment:
    def __init__(self, fail_once=False):
        self.calls = []
        self.fail_once = fail_once

    def appoint_after_academy_approval(self, application_id, *, academy_head_ref, idempotency_key):
        self.calls.append((application_id, academy_head_ref, idempotency_key))
        if self.fail_once:
            self.fail_once = False
            raise RuntimeError("temporary appointment service failure")



class _Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.sql = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def execute(self, sql, params):
        self.sql = sql
        self.params = params

    def fetchall(self):
        return self.rows


class _Connection:
    def __init__(self, rows):
        self.cursor_instance = _Cursor(rows)
        self.closed = False

    def cursor(self):
        return self.cursor_instance

    def close(self):
        self.closed = True


class PostgresAcademyStaffDirectoryTests(unittest.TestCase):
    def _directory(self, rows):
        connection = _Connection(rows)
        directory = PostgresAcademyStaffDirectory(
            lambda: connection,
            academy_component_id="COMP-ACADEMY-01",
            role_position_codes={
                "academy_hr_officer": "ACADEMY_HR_OFFICER",
                "academy_head": "ACADEMY_HEAD",
            },
        )
        return directory, connection

    def test_resolves_only_one_active_npc_from_authorised_academy_post(self):
        directory, connection = self._directory([(501,)])
        self.assertEqual(directory.resolve_active_npc("academy_hr_officer"), "person:501")
        self.assertEqual(
            connection.cursor_instance.params,
            ("ACADEMY_HR_OFFICER", "COMP-ACADEMY-01"),
        )
        self.assertIn("authorised_post_component_owner_at", connection.cursor_instance.sql)
        self.assertIn("career.player_id IS NULL", connection.cursor_instance.sql)
        self.assertIn("sw_player.identity_binding", connection.cursor_instance.sql)
        self.assertTrue(connection.closed)

    def test_vacant_or_ambiguous_academy_post_is_not_assigned_arbitrarily(self):
        directory, _ = self._directory([])
        self.assertIsNone(directory.resolve_active_npc("academy_head"))
        directory, _ = self._directory([(501,), (502,)])
        self.assertIsNone(directory.resolve_active_npc("academy_head"))

    def test_unknown_role_is_not_resolved(self):
        directory, _ = self._directory([(501,)])
        self.assertIsNone(directory.resolve_active_npc("ordinary_officer"))

    def test_configuration_requires_distinct_verified_position_codes(self):
        with self.assertRaises(ValueError):
            PostgresAcademyStaffDirectory(
                lambda: _Connection([]),
                academy_component_id="COMP-ACADEMY-01",
                role_position_codes={
                    "academy_hr_officer": "ACADEMY_HEAD",
                    "academy_head": "ACADEMY_HEAD",
                },
            )


class AcademyRecruitmentWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.repo = Repository()
        self.hr = HR()
        self.head = Head()
        self.appointment = Appointment()
        self.workflow = AcademyRecruitmentWorkflow(
            self.repo, Staff(), self.hr, self.head, self.appointment
        )

    def test_submission_routes_saved_application_to_hr_with_24_hour_deadline(self):
        due = self.workflow.application_submitted(
            "application-1",
            submitted_at=datetime(2027, 1, 4, 9, tzinfo=timezone.utc),
        )
        self.assertEqual(due, datetime(2027, 1, 5, 9, tzinfo=timezone.utc))
        self.assertEqual(self.repo.enqueued[0][0], "application-1")
        self.assertEqual(self.repo.enqueued[0][2], "academy-hr-intake:application-1")

    def test_head_makes_final_decision_before_guarded_appointment(self):
        result = self.workflow.process_application(
            "application-1", now=datetime(2027, 1, 4, 10, tzinfo=timezone.utc)
        )
        self.assertEqual(result, "appointed")
        self.assertEqual(self.hr.calls[0][1], "person:101")
        self.assertEqual(self.head.calls[0][2], "person:102")
        self.assertEqual(self.appointment.calls[0][1], "person:102")

    def test_head_rejection_never_appoints(self):
        self.head.outcome = "reject"
        result = self.workflow.process_application("application-2")
        self.assertEqual(result, "rejected")
        self.assertEqual(self.repo.application["academy_workflow_status"], "rejected")
        self.assertEqual(self.appointment.calls, [])

    def test_missing_hr_staff_leaves_application_waiting(self):
        workflow = AcademyRecruitmentWorkflow(
            self.repo, Staff({"academy_head": "person:102"}),
            self.hr, self.head, self.appointment,
        )
        self.assertEqual(workflow.process_application("application-3"), "awaiting_hr_staff")
        self.assertEqual(self.hr.calls, [])
        self.assertEqual(self.appointment.calls, [])

    def test_hr_referral_does_not_go_to_head_or_appoint(self):
        self.hr.outcome = "refer"
        self.assertEqual(self.workflow.process_application("application-4"), "awaiting_hr_follow_up")
        self.assertEqual(self.head.calls, [])
        self.assertEqual(self.appointment.calls, [])

    def test_missing_head_does_not_repeat_completed_hr_review(self):
        workflow = AcademyRecruitmentWorkflow(
            self.repo, Staff({"academy_hr_officer": "person:101"}),
            self.hr, self.head, self.appointment,
        )
        self.assertEqual(workflow.process_application("application-6"), "awaiting_academy_head")
        self.assertEqual(len(self.hr.calls), 1)
        self.assertEqual(workflow.process_application("application-6"), "awaiting_academy_head")
        self.assertEqual(len(self.hr.calls), 1)

    def test_appointment_retry_does_not_repeat_either_npc_decision(self):
        appointment = Appointment(fail_once=True)
        workflow = AcademyRecruitmentWorkflow(
            self.repo, Staff(), self.hr, self.head, appointment,
        )
        with self.assertRaises(RuntimeError):
            workflow.process_application("application-7")
        self.assertEqual(self.repo.application["academy_workflow_status"], "accepted")
        self.assertEqual(workflow.process_application("application-7"), "appointed")
        self.assertEqual(len(self.hr.calls), 1)
        self.assertEqual(len(self.head.calls), 1)
        self.assertEqual(len(appointment.calls), 2)
        self.assertEqual(appointment.calls[0][2], appointment.calls[1][2])

    def test_naive_timestamps_are_rejected(self):
        with self.assertRaises(ValueError):
            self.workflow.application_submitted(
                "application-5", submitted_at=datetime(2027, 1, 4, 9)
            )


if __name__ == "__main__":
    unittest.main()
