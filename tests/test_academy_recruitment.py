from __future__ import annotations

import unittest
from datetime import datetime, timezone
from types import SimpleNamespace

from runtime.academy_recruitment import (
    AcademyRecruitmentWorkflow, Bp32AcademyStaffDirectory, HRRecommendation, HeadDecision,
    ACADEMY_HR_QUEUE_REFERENCE, academy_application_reference,
    academy_application_record_references, initial_academy_review_fields,
)
from runtime.bp32_academy_programmes import (
    ACADEMY_PERSONNEL, ACADEMY_STAFF, ACADEMY_PERSONNEL_BY_POST,
    academy_staff_organization_chart,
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
        self.due_ids = []

    def list_due_application_ids(self, *, now, limit):
        return tuple(self.due_ids[:limit])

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
            "academy_registrar": "person:101",
            "academy_commandant": "person:102",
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



class AcademyReviewIntakeMetadataTests(unittest.TestCase):
    def test_submission_persists_idempotent_hr_queue_and_24_hour_deadline(self):
        submitted = datetime(2027, 1, 4, 9, tzinfo=timezone.utc)
        fields = initial_academy_review_fields("recruit-application:player:2027", submitted)
        self.assertEqual(fields["academy_workflow_status"], "awaiting_hr")
        self.assertEqual(fields["academy_dispatch_status"], "queued")
        self.assertEqual(fields["academy_hr_role"], "academy_registrar")
        self.assertEqual(fields["academy_head_role"], "academy_commandant")
        self.assertEqual(
            fields["academy_review_due_at"], "2027-01-05T09:00:00+00:00"
        )
        self.assertEqual(
            fields["academy_queue_idempotency_key"],
            "academy-hr-intake:recruit-application:player:2027",
        )

    def test_application_and_pending_queue_refs_are_stored_on_same_personnel_file(self):
        refs = academy_application_record_references(
            "person:42", "recruit-application:42:2027",
            ("person:42", "case:CASE-1"),
        )
        self.assertEqual(refs, (
            "person:42", "case:CASE-1",
            "academy-application:recruit-application:42:2027",
            ACADEMY_HR_QUEUE_REFERENCE,
        ))
        self.assertEqual(
            academy_application_reference("recruit-application:42:2027"),
            "academy-application:recruit-application:42:2027",
        )

    def test_application_reference_rejects_invalid_identifier(self):
        with self.assertRaises(ValueError):
            academy_application_reference("")

    def test_intake_metadata_rejects_naive_submission_time(self):
        with self.assertRaises(ValueError):
            initial_academy_review_fields(
                "recruit-application:player:2027", datetime(2027, 1, 4, 9)
            )


class Bp32AcademyStaffDirectoryTests(unittest.TestCase):
    def test_all_academy_posts_have_one_named_npc_and_unique_identity(self):
        self.assertEqual(len(ACADEMY_PERSONNEL), len(ACADEMY_STAFF))
        self.assertEqual(len({person.npc_ref for person in ACADEMY_PERSONNEL}), len(ACADEMY_PERSONNEL))
        self.assertEqual(len({person.display_name for person in ACADEMY_PERSONNEL}), len(ACADEMY_PERSONNEL))
        self.assertEqual(
            {person.staff_ref for person in ACADEMY_PERSONNEL},
            {staff_ref for staff_ref, _title in ACADEMY_STAFF},
        )
        self.assertTrue(all(person.npc_ref.startswith("npc:academy:") for person in ACADEMY_PERSONNEL))
        self.assertTrue(all(person.active and not person.player_controlled for person in ACADEMY_PERSONNEL))
        self.assertTrue(all(person.department and person.remit for person in ACADEMY_PERSONNEL))

    def test_every_academy_npc_has_reporting_line_and_delegated_scope(self):
        self.assertEqual(
            {person.staff_ref for person in ACADEMY_PERSONNEL if person.reports_to is None},
            {"NPC-ACADEMY-COMMANDANT"},
        )
        for person in ACADEMY_PERSONNEL:
            if person.reports_to is not None:
                self.assertIn(person.reports_to, ACADEMY_PERSONNEL_BY_POST)
            self.assertTrue(person.decision_scope)
            self.assertTrue(person.authority_limits)
        registrar = ACADEMY_PERSONNEL_BY_POST["NPC-ACADEMY-REGISTRAR"]
        commandant = ACADEMY_PERSONNEL_BY_POST["NPC-ACADEMY-COMMANDANT"]
        self.assertIn("hr_recommendation", registrar.decision_scope)
        self.assertTrue(any("cannot make the final admissions decision" in x for x in registrar.authority_limits))
        self.assertIn("final_academy_admissions_decision", commandant.decision_scope)
        self.assertTrue(any("No police appointment" in x for x in commandant.authority_limits))

    def test_academy_organization_chart_contains_only_academy_staff(self):
        chart = academy_staff_organization_chart()
        self.assertIn("SALTWATER POLICE ACADEMY", chart)
        self.assertIn("Dr. Evelyn Hart", chart)
        self.assertIn("Rachel Morgan", chart)
        self.assertIn("Jordan Blake", chart)
        self.assertIn("no police powers", chart.lower())
        for person in ACADEMY_PERSONNEL:
            self.assertIn(person.display_name, chart)

    def test_academy_hr_and_head_resolve_to_named_academy_npcs(self):
        directory = Bp32AcademyStaffDirectory()
        self.assertEqual(
            directory.resolve_active_npc("academy_registrar"),
            "npc:academy:academy-registrar",
        )
        self.assertEqual(
            directory.resolve_active_npc("academy_commandant"),
            "npc:academy:academy-commandant",
        )

    def test_unrecognised_roles_are_not_resolved(self):
        directory = Bp32AcademyStaffDirectory()
        self.assertIsNone(directory.resolve_active_npc("academy_hr_officer"))
        self.assertIsNone(directory.resolve_active_npc("ordinary_officer"))


class AcademyRecruitmentWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.repo = Repository()
        self.hr = HR()
        self.head = Head()
        self.appointment = Appointment()
        self.workflow = AcademyRecruitmentWorkflow(
            self.repo, Staff(), self.hr, self.head, self.appointment
        )

    def test_director_cycle_processes_only_persisted_due_queue_items(self):
        self.repo.due_ids = ["application-1", "application-2"]
        result = self.workflow.run_cycle(
            world_tick=17,
            now=datetime(2027, 1, 4, 10, tzinfo=timezone.utc),
            max_applications=1,
        )
        self.assertEqual(result["status"], "PROCESSED")
        self.assertEqual(result["world_tick"], 17)
        self.assertEqual(result["processed_count"], 1)
        self.assertEqual(result["applications"][0]["application_id"], "application-1")
        self.assertEqual(len(self.hr.calls), 1)
        self.assertEqual(len(self.head.calls), 1)

    def test_submission_routes_saved_application_to_hr_with_24_hour_deadline(self):
        due = self.workflow.application_submitted(
            "application-1",
            submitted_at=datetime(2027, 1, 4, 9, tzinfo=timezone.utc),
        )
        self.assertEqual(due, datetime(2027, 1, 5, 9, tzinfo=timezone.utc))
        self.assertEqual(self.repo.enqueued[0][0], "application-1")
        self.assertEqual(self.repo.enqueued[0][2], "academy-hr-intake:application-1")

    def test_named_academy_staff_complete_hr_head_and_appointment_sequence(self):
        workflow = AcademyRecruitmentWorkflow(
            self.repo, Bp32AcademyStaffDirectory(), self.hr, self.head,
            self.appointment,
        )
        result = workflow.process_application(
            "application-bp32-staff",
            now=datetime(2027, 1, 4, 10, tzinfo=timezone.utc),
        )
        self.assertEqual(result, "appointed")
        self.assertEqual(self.hr.calls[0][1], "npc:academy:academy-registrar")
        self.assertEqual(self.head.calls[0][2], "npc:academy:academy-commandant")
        self.assertEqual(self.appointment.calls[0][1], "npc:academy:academy-commandant")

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
            self.repo, Staff({"academy_commandant": "person:102"}),
            self.hr, self.head, self.appointment,
        )
        self.assertEqual(workflow.process_application("application-3"), "awaiting_hr_staff")
        self.assertEqual(self.hr.calls, [])
        self.assertEqual(self.appointment.calls, [])

    def test_hr_referral_is_resolved_by_commandant_final_decision(self):
        self.hr.outcome = "refer"
        self.head.outcome = "reject"
        result = self.workflow.process_application("application-4")
        self.assertEqual(result, "rejected")
        self.assertEqual(len(self.repo.hr_records), 1)
        self.assertEqual(self.repo.hr_records[0][2].outcome, "recommend_reject")
        self.assertEqual(len(self.head.calls), 1)
        self.assertEqual(self.head.calls[0][1].outcome, "recommend_reject")
        self.assertEqual(self.repo.head_records[0][2].outcome, "reject")
        self.assertEqual(self.appointment.calls, [])

    def test_missing_head_does_not_repeat_completed_hr_review(self):
        workflow = AcademyRecruitmentWorkflow(
            self.repo, Staff({"academy_registrar": "person:101"}),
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


class BP42DirectorRecordAuthorizationTests(unittest.TestCase):
    def test_record_authorizer_uses_in_game_director_without_credentials(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit, create_bp42_game_access_record_authorizer,
        )
        actor = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.NPC_DIRECTOR, "list",
                "record-set:police_personnel:personnel.file",
                "canonical_record_list",
            ),
        ), audit, policy_version="bp42-academy-record-test")
        authorize = create_bp42_game_access_record_authorizer(policy, actor)

        self.assertTrue(authorize(
            "npc-director:main", "list",
            "record-set:police_personnel:personnel.file",
            "canonical_record_list",
        ))
        self.assertFalse(authorize(
            "npc-director:other", "list",
            "record-set:police_personnel:personnel.file",
            "canonical_record_list",
        ))
        with self.assertRaises(Exception):
            authorize(
                "npc-director:main", "correct", "record:unapproved",
                "canonical_record_correct",
            )
        self.assertEqual(len(audit.records), 2)


if __name__ == "__main__":
    unittest.main()
