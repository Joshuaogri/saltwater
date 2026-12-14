from __future__ import annotations

import unittest
from pathlib import Path
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.academy_recruitment import (
    ACADEMY_HR_QUEUE_REFERENCE,
    academy_application_reference, academy_application_record_references,
    HRRecommendation,
    HeadDecision,
)
from runtime.bp38_record_store import InMemoryRecordStore
from runtime.postgres_academy_recruitment import (
    AcademyPersonnelFileError,
    PostgresAcademyRecruitmentRepository,
    PostgresAcademyRecruitAppointment,
)


class PostgresAcademyRecruitmentRepositoryTests(unittest.TestCase):
    def setUp(self):
        self.store = InMemoryRecordStore()
        self.application_id = "recruit-application:42:2027"
        self.person_ref = "person:42"
        self.submitted = datetime(2027, 1, 4, 9, tzinfo=timezone.utc)
        self.due = self.submitted + timedelta(hours=24)
        application = {
            "application_type": "recruit",
            "recruitment_year": 2027,
            "submitted_at": self.submitted.isoformat(),
            "decision_due_at": self.due.isoformat(),
            "decision_status": "pending",
            "academy_application_id": self.application_id,
            "academy_workflow_status": "awaiting_hr",
            "academy_dispatch_status": "pending",
            "academy_review_due_at": self.due.isoformat(),
        }
        self.record = self.store.create_record(
            owner_domain="police_personnel",
            record_type="personnel.file",
            schema_version=1,
            payload={
                "person_id": 42,
                "file_type": "police_personnel",
                "status": "applicant",
                "applications": [application],
            },
            references=academy_application_record_references(
                self.person_ref, self.application_id,
            ),
            source_ref="source:recruitment-application",
            actor_ref="player",
            recorded_tick=1,
            idempotency_key="test:academy:application:42",
        )
        self.repository = PostgresAcademyRecruitmentRepository(
            self.store, tick_reader=lambda: 10,
        )

    def test_api_submission_persists_the_queue_reference_on_new_personnel_files(self):
        source = Path("api/server.py").read_text(encoding="utf-8")
        start = source.index('@app.post("/api/player/recruit-application")')
        end = source.index('@app.get("/api/player/recruit-application")', start)
        submit = source[start:end]
        self.assertIn("application_references = academy_application_record_references(", submit)
        self.assertIn("references=application_references,", submit)
        self.assertNotIn("references=(person_ref,),", submit)

    def test_hr_queue_is_discovered_from_personnel_file_reference(self):
        self.repository.enqueue_for_hr(
            self.application_id, due_at=self.due,
            idempotency_key=f"academy-hr-intake:{self.application_id}",
        )
        due_ids = self.repository.list_due_application_ids(
            now=self.due + timedelta(seconds=1), limit=10,
        )
        self.assertEqual(due_ids, (self.application_id,))
        self.assertEqual(len(self.store.list_records("police_personnel", "personnel.file")), 1)

    def test_legacy_referred_application_is_requeued_for_final_decision(self):
        self.repository.enqueue_for_hr(
            self.application_id, due_at=self.due,
            idempotency_key=f"academy-hr-intake:{self.application_id}",
        )
        self.repository.record_hr_recommendation(
            self.application_id,
            npc_ref="npc:academy:academy-registrar",
            recommendation=HRRecommendation("refer", "Please add more detail."),
            recorded_at=self.due,
        )
        self.assertEqual(
            self.repository.list_due_application_ids(now=self.due, limit=10),
            (self.application_id,),
        )

    def test_academy_head_and_appointment_retries_remain_queued(self):
        self.repository.enqueue_for_hr(
            self.application_id, due_at=self.due,
            idempotency_key=f"academy-hr-intake:{self.application_id}",
        )
        self.repository.record_hr_recommendation(
            self.application_id, npc_ref="npc:academy:academy-registrar",
            recommendation=HRRecommendation("recommend_accept", "Reviewed."),
            recorded_at=self.due,
        )
        self.assertEqual(
            self.repository.list_due_application_ids(now=self.due, limit=10),
            (self.application_id,),
        )
        self.repository.record_head_decision(
            self.application_id, npc_ref="npc:academy:academy-commandant",
            decision=HeadDecision("accept", "Approved."),
            recorded_at=self.due,
        )
        self.assertEqual(
            self.repository.list_due_application_ids(now=self.due, limit=10),
            (self.application_id,),
        )

    def test_hr_and_head_decisions_append_to_same_personnel_file(self):
        self.repository.enqueue_for_hr(
            self.application_id, due_at=self.due,
            idempotency_key=f"academy-hr-intake:{self.application_id}",
        )
        self.repository.record_hr_recommendation(
            self.application_id,
            npc_ref="npc:academy:academy-registrar",
            recommendation=HRRecommendation("recommend_accept", "Required evidence reviewed."),
            recorded_at=self.due,
        )
        self.repository.record_head_decision(
            self.application_id,
            npc_ref="npc:academy:academy-commandant",
            decision=HeadDecision("accept", "Final Academy approval."),
            recorded_at=self.due,
        )
        application = self.repository.get_submitted_application(self.application_id)
        self.assertEqual(application["academy_workflow_status"], "accepted")
        self.assertEqual(
            application["academy_hr_npc_ref"], "npc:academy:academy-registrar"
        )
        self.assertEqual(
            application["academy_hr_recommendation"],
            {
                "outcome": "recommend_accept",
                "rationale": "Required evidence reviewed.",
                "evidence_refs": [],
            },
        )
        self.assertEqual(
            application["academy_hr_recorded_at"], self.due.isoformat()
        )
        self.assertEqual(
            application["academy_head_npc_ref"], "npc:academy:academy-commandant"
        )
        self.assertEqual(
            application["academy_head_decision"],
            {"outcome": "accept", "rationale": "Final Academy approval."},
        )
        self.assertEqual(
            application["academy_head_recorded_at"], self.due.isoformat()
        )
        self.assertEqual(len(self.store.list_records("police_personnel", "personnel.file")), 1)
        self.assertEqual(len(self.store.get_history(self.record.record_id)), 4)
        self.assertIn(
            ACADEMY_HR_QUEUE_REFERENCE,
            self.store.get_record(self.record.record_id).references,
        )

    def test_appointment_completion_removes_only_the_pending_queue_reference(self):
        self.repository.enqueue_for_hr(
            self.application_id, due_at=self.due,
            idempotency_key=f"academy-hr-intake:{self.application_id}",
        )
        self.repository.record_hr_recommendation(
            self.application_id, npc_ref="npc:academy:academy-registrar",
            recommendation=HRRecommendation("recommend_accept", "Reviewed."),
            recorded_at=self.due,
        )
        self.repository.record_head_decision(
            self.application_id, npc_ref="npc:academy:academy-commandant",
            decision=HeadDecision("accept", "Approved."),
            recorded_at=self.due,
        )
        self.repository.mark_appointed(
            self.application_id, academy_head_ref="npc:academy:academy-commandant",
        )
        record = self.store.find_by_reference(
            academy_application_reference(self.application_id)
        )[0]
        application = next(
            item for item in record.payload()["applications"]
            if item["academy_application_id"] == self.application_id
        )
        self.assertEqual(application["academy_workflow_status"], "appointed")
        self.assertNotIn(ACADEMY_HR_QUEUE_REFERENCE, record.references)
        self.assertIn(self.person_ref, record.references)
        self.assertEqual(
            self.repository.list_due_application_ids(now=self.due, limit=10), ()
        )

    def test_only_academy_commandant_can_record_final_decision(self):
        with self.assertRaises(ValueError):
            self.repository.record_head_decision(
                self.application_id, npc_ref="npc:academy:academy-registrar",
                decision=HeadDecision("accept", "Not authorised."),
                recorded_at=self.due,
            )

    def test_appointment_uses_bp42_audit_identity_and_existing_supervisor_guard(self):
        self.repository.enqueue_for_hr(
            self.application_id, due_at=self.due,
            idempotency_key=f"academy-hr-intake:{self.application_id}",
        )
        self.repository.record_hr_recommendation(
            self.application_id, npc_ref="npc:academy:academy-registrar",
            recommendation=HRRecommendation("recommend_accept", "Reviewed."),
            recorded_at=self.due,
        )
        self.repository.record_head_decision(
            self.application_id, npc_ref="npc:academy:academy-commandant",
            decision=HeadDecision("accept", "Approved."),
            recorded_at=self.due,
        )
        intake_id, career_id = uuid4(), uuid4()
        statements = []

        class Cursor:
            def __enter__(self):
                return self

            def __exit__(self, *_args):
                return False

            def execute(self, sql, params):
                statements.append((sql, params))

            def fetchone(self):
                if "SELECT intake_id" in statements[-1][0]:
                    return (intake_id,)
                return (career_id,)

        class Connection:
            def __init__(self):
                self.closed = False

            def __enter__(self):
                return self

            def __exit__(self, *_args):
                return False

            def cursor(self):
                return Cursor()

            def close(self):
                self.closed = True

        connection = Connection()
        authorised = []
        adapter = PostgresAcademyRecruitAppointment(
            lambda: connection,
            self.repository,
            supervisor_person_id_for_application=lambda _application: 17,
            authorize_appointment=lambda application_id, key: (
                authorised.append((application_id, key)) or True
            ),
        )
        result = adapter.appoint_after_academy_approval(
            self.application_id,
            academy_head_ref="npc:academy:academy-commandant",
            idempotency_key=f"academy-approved-appointment:{self.application_id}",
        )
        self.assertEqual(result, career_id)
        self.assertEqual(
            authorised,
            [(self.application_id, f"academy-approved-appointment:{self.application_id}")],
        )
        self.assertEqual(statements[0][1], (self.application_id,))
        self.assertEqual(
            statements[1][1],
            (
                intake_id, 17, "academy:commandant-approval",
                f"academy-approved-appointment:{self.application_id}",
                __import__("runtime.bp42_game_access", fromlist=["NPC_DIRECTOR_AUDIT_PRINCIPAL_ID"]).NPC_DIRECTOR_AUDIT_PRINCIPAL_ID,
            ),
        )
        self.assertTrue(connection.closed)

    def test_appointment_requires_a_bp42_authorisation_callback(self):
        self.repository.enqueue_for_hr(
            self.application_id, due_at=self.due,
            idempotency_key=f"academy-hr-intake:{self.application_id}",
        )
        self.repository.record_hr_recommendation(
            self.application_id, npc_ref="npc:academy:academy-registrar",
            recommendation=HRRecommendation("recommend_accept", "Reviewed."),
            recorded_at=self.due,
        )
        self.repository.record_head_decision(
            self.application_id, npc_ref="npc:academy:academy-commandant",
            decision=HeadDecision("accept", "Approved."),
            recorded_at=self.due,
        )
        with self.assertRaises(AcademyPersonnelFileError):
            # The application is not approved yet, so this fails closed before
            # opening a database connection or attempting the appointment.
            adapter = PostgresAcademyRecruitAppointment(
                lambda: self.fail("database must not be opened"),
                self.repository,
                supervisor_person_id_for_application=lambda _application: 17,
            )
            adapter.appoint_after_academy_approval(
                self.application_id,
                academy_head_ref="npc:academy:academy-commandant",
                idempotency_key=f"academy-approved-appointment:{self.application_id}",
            )

    def test_application_reference_must_resolve_to_one_personnel_file(self):
        with self.assertRaises(AcademyPersonnelFileError):
            self.repository._record_for_application("unknown-application")


if __name__ == "__main__":
    unittest.main()
