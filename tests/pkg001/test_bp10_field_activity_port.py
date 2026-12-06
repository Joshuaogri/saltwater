import unittest
import json
from uuid import uuid4

from runtime.bp10_field_activity_port import (
    PostgresFieldActivityPort,
    PostgresFieldActivityPortError,
)


class Cursor:
    def __init__(self, row):
        self.row = row
        self.rows = []
        self.sql = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params):
        self.sql, self.params = sql, params

    def fetchone(self):
        return self.row

    def fetchall(self):
        return self.rows


class Connection:
    def __init__(self, row):
        self.cursor_value = Cursor(row)
        self.commits = 0

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self.cursor_value

    def commit(self):
        self.commits += 1


class PortTests(unittest.TestCase):
    def setUp(self):
        self.activity_id = uuid4()
        self.deployment_id = uuid4()
        self.connection = Connection((self.activity_id, "en_route", 101))
        self.port = PostgresFieldActivityPort(lambda: self.connection)

    def test_start_calls_canonical_function_and_maps_result(self):
        result = self.port.start_field_activity(
            field_activity_id=self.activity_id,
            deployment_id=self.deployment_id,
            activity_type="incident_response",
            actor_ref="officer-person:41",
            start_location_ref="spatial:station-1",
            reason="Deployment departure",
            source_ref="dispatch:source-1",
            idempotency_key="start:1",
            effective_tick=12,
        )
        self.assertEqual(result, {
            "field_activity_id": self.activity_id,
            "status": "en_route",
            "event_id": 101,
        })
        self.assertIn("sw_police.start_field_activity", self.connection.cursor_value.sql)
        self.assertEqual(self.connection.cursor_value.params[0:2],
                         (self.activity_id, self.deployment_id))

    def test_arrival_preserves_incident_mirror_reference(self):
        self.connection.cursor_value.row = (self.activity_id, "on_scene", 102, 9001)
        result = self.port.record_field_activity_arrival(
            field_activity_id=self.activity_id,
            actor_ref="officer-person:41",
            location_ref="spatial:scene-4",
            reason="Unit arrived",
            source_ref="dispatch:source-1",
            idempotency_key="arrival:1",
            effective_tick=15,
        )
        self.assertEqual(result["incident_event_id"], 9001)
        self.assertIn("sw_police.record_field_activity_arrival",
                      self.connection.cursor_value.sql)

    def test_attendance_calls_canonical_function_and_validates_membership(self):
        membership_id = uuid4()
        self.connection.cursor_value.row = (
            self.activity_id, membership_id, "present", 104
        )
        result = self.port.record_field_activity_attendance(
            field_activity_id=self.activity_id,
            membership_id=membership_id,
            attendance_status="present",
            actor_ref="officer-person:41",
            reason="Crew check-in",
            source_ref="dispatch:source-1",
            idempotency_key="attendance:1",
            effective_tick=18,
        )
        self.assertEqual(result["membership_id"], membership_id)
        self.assertEqual(result["attendance_status"], "present")
        self.assertIn("sw_police.record_field_activity_attendance",
                      self.connection.cursor_value.sql)

    def test_movement_calls_canonical_function_and_validates_checkpoint(self):
        self.connection.cursor_value.row = (
            self.activity_id, 301, 2, "SWGEO:STATION",
            "SWGEO:CHECKPOINT-1", 18, 105,
        )
        result = self.port.record_field_activity_movement(
            field_activity_id=self.activity_id,
            from_location_ref="SWGEO:STATION",
            to_location_ref="SWGEO:CHECKPOINT-1",
            actor_ref="officer-person:41",
            reason="Movement checkpoint",
            source_ref="dispatch:source-1",
            idempotency_key="movement:1",
            effective_tick=18,
        )
        self.assertEqual(result["sequence_no"], 2)
        self.assertIn("sw_police.record_field_activity_movement",
                      self.connection.cursor_value.sql)

    def test_observation_calls_canonical_function_and_validates_both_identities(self):
        observation_id = uuid4()
        self.connection.cursor_value.row = (
            observation_id, self.activity_id, "road_hazard", 106,
        )
        result = self.port.record_field_activity_observation(
            observation_id=observation_id,
            field_activity_id=self.activity_id,
            observation_type="road_hazard",
            description="Damaged signal at junction",
            subject_ref="asset:SW-SIGNAL-01",
            location_ref=None,
            actor_ref="officer-person:41",
            reason="Record hazard",
            source_ref="patrol:source-1",
            idempotency_key="observation:1",
            effective_tick=20,
        )
        self.assertEqual(result["observation_id"], observation_id)
        self.assertEqual(result["field_activity_id"], self.activity_id)
        self.assertIn("sw_police.record_field_activity_observation",
                      self.connection.cursor_value.sql)

    def test_completion_calls_canonical_function(self):
        self.connection.cursor_value.row = (self.activity_id, "completed", 103)
        result = self.port.complete_field_activity(
            field_activity_id=self.activity_id,
            actor_ref="officer-person:41",
            result="Initial response completed",
            source_ref="dispatch:source-1",
            idempotency_key="complete:1",
            effective_tick=22,
        )
        self.assertEqual(result["status"], "completed")
        self.assertIn("sw_police.complete_field_activity",
                      self.connection.cursor_value.sql)

    def test_terminal_outcome_calls_canonical_function(self):
        self.connection.cursor_value.row = (self.activity_id, "cancelled", 111)
        result = self.port.terminate_field_activity(
            field_activity_id=self.activity_id,outcome="cancelled",
            actor_ref="officer-person:41",reason="Dispatch cancelled",
            source_ref="dispatch:source-1",idempotency_key="terminate:1",effective_tick=24,
        )
        self.assertEqual(result["status"],"cancelled")
        self.assertIn("sw_police.terminate_field_activity",self.connection.cursor_value.sql)

    def test_pause_and_resume_use_canonical_lifecycle_functions(self):
        pause_id=uuid4()
        self.connection.cursor_value.row=(pause_id,"paused",112)
        result=self.port.pause_field_activity(
            pause_id=pause_id,field_activity_id=self.activity_id,actor_ref="officer-person:41",
            reason="Scene safety pause",source_ref="patrol:source-1",
            idempotency_key="pause:1",effective_tick=25,
        )
        self.assertEqual(result["pause_state"],"paused")
        self.assertIn("sw_police.pause_field_activity",self.connection.cursor_value.sql)
        self.connection.cursor_value.row=(pause_id,"resumed",113,"on_scene")
        result=self.port.resume_field_activity(
            pause_id=pause_id,actor_ref="officer-person:41",reason="Scene safe",
            source_ref="patrol:source-1",idempotency_key="resume:1",effective_tick=27,
        )
        self.assertEqual(result["field_activity_status"],"on_scene")
        self.assertIn("sw_police.resume_field_activity",self.connection.cursor_value.sql)

    def test_director_handover_returns_the_original_activity_identity(self):
        handover_id=uuid4()
        self.connection.cursor_value.row=(handover_id,self.activity_id,"handed_over",114)
        result=self.port.handover_field_activity_automatically(
            field_activity_id=self.activity_id,receiving_deployment_id=self.deployment_id,
            reason="Receiving unit takes responsibility",source_ref="dispatch:source-1",
            idempotency_key="handover:1",effective_tick=28,
        )
        self.assertEqual(result["field_activity_id"],self.activity_id)
        self.assertEqual(result["status"],"handed_over")
        self.assertIn("sw_police.handover_field_activity_automatically",self.connection.cursor_value.sql)

    def test_contact_traffic_and_checkpoint_writers_use_canonical_sql(self):
        contact_id=uuid4()
        self.connection.cursor_value.row=(contact_id,"open",201)
        result=self.port.start_field_activity_contact(
            contact_id=contact_id,field_activity_id=self.activity_id,contact_kind="traffic_contact",
            person_ref=None,identity_status="unknown",contact_basis="Observed vehicle stop",
            consent_state="unknown",detention_state="not_detained",detention_authority_ref=None,
            location_ref="bp02:bp02_access_point:AP-1",actor_ref="officer-person:41",
            source_ref="patrol:1",idempotency_key="contact:1",effective_tick=31,
        )
        self.assertEqual(result["contact_state"],"open")
        self.assertIn("sw_police.start_field_activity_contact",self.connection.cursor_value.sql)
        traffic_id=uuid4()
        self.connection.cursor_value.row=(traffic_id,"active",202)
        result=self.port.start_field_activity_traffic_event(
            traffic_event_id=traffic_id,contact_id=contact_id,vehicle_ref="vehicle:1",
            observed_registration="ABC123",registration_check_ref=None,stop_reason="Observed traffic issue",
            safe_location_ref="bp02:bp02_access_point:AP-1",authority_ref="authority:traffic",
            actor_ref="officer-person:41",source_ref="patrol:1",idempotency_key="traffic:1",effective_tick=32,
        )
        self.assertEqual(result["traffic_state"],"active")
        self.assertIn("sw_police.start_field_activity_traffic_event",self.connection.cursor_value.sql)
        self.connection.cursor_value.row=(traffic_id,"ended",204)
        closed=self.port.end_field_activity_traffic_event(
            traffic_event_id=traffic_id,outcome="ended",incident_ref=None,
            actor_ref="officer-person:41",source_ref="patrol:1",
            idempotency_key="traffic:end:1",effective_tick=34,
        )
        self.assertEqual(closed["traffic_state"],"ended")
        self.assertIn("sw_police.end_field_activity_traffic_event",self.connection.cursor_value.sql)
        public_contact_id=uuid4()
        self.connection.cursor_value.row=(public_contact_id,"ended",205)
        closed_contact=self.port.end_field_activity_contact(
            contact_id=public_contact_id,outcome="Advice provided",
            location_ref="bp02:bp02_access_point:AP-1",actor_ref="officer-person:41",
            source_ref="patrol:1",idempotency_key="contact:end:1",effective_tick=35,
        )
        self.assertEqual(closed_contact["contact_state"],"ended")
        self.assertIn("sw_police.end_field_activity_contact",self.connection.cursor_value.sql)
        checkpoint_id=uuid4();plan_id=uuid4();beat_id=uuid4()
        self.connection.cursor_value.row=(checkpoint_id,"reached",203)
        result=self.port.record_patrol_checkpoint(
            checkpoint_event_id=checkpoint_id,plan_id=plan_id,beat_id=beat_id,
            field_activity_id=self.activity_id,checkpoint_ref="bp02:bp02_access_point:AP-1",
            result="reached",actor_ref="officer-person:41",reason="Planned checkpoint reached",
            source_ref="patrol:1",idempotency_key="checkpoint:1",effective_tick=33,
        )
        self.assertEqual(result["checkpoint_result"],"reached")
        self.assertIn("sw_police.record_patrol_checkpoint",self.connection.cursor_value.sql)

    def test_assistance_request_is_a_separate_bp11_handoff_record(self):
        request_id=uuid4()
        self.connection.cursor_value.row=(request_id,"requested",206)
        result=self.port.request_field_activity_assistance(
            assistance_request_id=request_id,field_activity_id=self.activity_id,
            request_kind="distress",urgency="emergency",reason="Officer distress call",
            location_ref="bp02:bp02_access_point:AP-1",actor_ref="officer-person:41",
            source_ref="patrol:1",idempotency_key="assistance:1",effective_tick=36,
        )
        self.assertEqual(result["request_state"],"requested")
        self.assertIn("sw_police.request_field_activity_assistance",self.connection.cursor_value.sql)

    def test_rejects_wrong_identity_and_malformed_event(self):
        self.connection.cursor_value.row = (uuid4(), "en_route", 101)
        with self.assertRaises(PostgresFieldActivityPortError):
            self.port.start_field_activity(
                field_activity_id=self.activity_id,
                deployment_id=self.deployment_id,
                activity_type="incident_response",
                actor_ref="officer-person:41",
                start_location_ref=None,
                reason="Departure",
                source_ref="dispatch:source-1",
                idempotency_key="start:1",
                effective_tick=12,
            )
        self.connection.cursor_value.row = (self.activity_id, "en_route", 0)
        with self.assertRaises(PostgresFieldActivityPortError):
            self.port.start_field_activity(
                field_activity_id=self.activity_id,
                deployment_id=self.deployment_id,
                activity_type="incident_response",
                actor_ref="officer-person:41",
                start_location_ref=None,
                reason="Departure",
                source_ref="dispatch:source-1",
                idempotency_key="start:2",
                effective_tick=12,
            )

    def test_rejects_incorrect_argument_contract_and_tick(self):
        with self.assertRaises(ValueError):
            self.port.start_field_activity(field_activity_id=self.activity_id)
        with self.assertRaises(ValueError):
            self.port.complete_field_activity(
                field_activity_id=self.activity_id,
                actor_ref="officer-person:41",
                result="Done",
                source_ref="dispatch:source-1",
                idempotency_key="complete:2",
                effective_tick=True,
            )

    def test_database_error_is_wrapped_without_leaking_details(self):
        def broken_connect():
            raise RuntimeError("secret database password")
        port = PostgresFieldActivityPort(broken_connect)
        with self.assertRaises(PostgresFieldActivityPortError) as caught:
            port.complete_field_activity(
                field_activity_id=self.activity_id,
                actor_ref="officer-person:41",
                result="Done",
                source_ref="dispatch:source-1",
                idempotency_key="complete:3",
                effective_tick=23,
            )
        self.assertNotIn("secret database password", str(caught.exception))


    def test_external_handoff_request_calls_canonical_outbox_writer(self):
        handoff_id = uuid4()
        self.connection.cursor_value.row = (handoff_id, "BP22", "queued", 33, 203)
        result = self.port.request_field_activity_external_handoff(
            handoff_id=handoff_id, field_activity_id=self.activity_id,
            target_division="BP22", handoff_kind="scene_protection",
            source_refs=("observation:44",), authority_ref="authority:patrol",
            actor_ref="officer-person:41", reason="Request scene protection review",
            source_ref="handoff:1", idempotency_key="handoff-request:1",
            effective_tick=33,
        )
        self.assertEqual(result["handoff_state"], "queued")
        self.assertIn("request_field_activity_external_handoff", self.connection.cursor_value.sql)
        self.assertEqual(json.loads(self.connection.cursor_value.params[4]), ["observation:44"])

    def test_external_handoff_history_reads_owner_queue(self):
        handoff_id = uuid4()
        self.connection.cursor_value.rows = [(
            handoff_id, "BP22", "scene_protection", ["observation:44"],
            "authority:patrol", "Request scene protection review", 33,
            "officer-person:41", "queued", "handoff:1",
        )]
        result = self.port.field_activity_external_handoff_history(self.activity_id, 10)
        self.assertEqual(result[0]["target_division"], "BP22")
        self.assertEqual(result[0]["handoff_state"], "queued")
        self.assertIn("field_activity_external_handoff_history", self.connection.cursor_value.query)

    def test_field_report_submission_calls_canonical_writer(self):
        report_id = uuid4()
        self.connection.cursor_value.row = (report_id, 1, 30, 31, 201)
        result = self.port.submit_field_activity_report(
            report_id=report_id, field_activity_id=self.activity_id,
            report_version=1, supersedes_report_id=None,
            narrative="Officer attended and recorded the observed circumstances.",
            actor_ref="officer-person:41", reason="Initial field report",
            source_ref="field-report:1", idempotency_key="report-submit:1",
            effective_tick=31,
        )
        self.assertEqual(result["event_id"], 201)
        self.assertIn("sw_police.submit_field_activity_report", self.connection.cursor_value.sql)

    def test_field_report_review_calls_canonical_writer(self):
        report_id, review_id = uuid4(), uuid4()
        self.connection.cursor_value.row = (review_id, report_id, "accepted", 32, 202)
        result = self.port.review_field_activity_report(
            review_id=review_id, report_id=report_id, decision="accepted",
            reviewer_actor_ref="officer-person:42", reason="Report is clear and attributable",
            source_ref="field-report-review:1", idempotency_key="report-review:1",
            effective_tick=32,
        )
        self.assertEqual(result["decision"], "accepted")
        self.assertIn("sw_police.review_field_activity_report", self.connection.cursor_value.sql)

    def test_field_report_history_maps_review_state(self):
        report_id = uuid4()
        self.connection.cursor_value.rows = [(
            report_id, 1, None, "Officer attended and recorded the observed circumstances.",
            30, 31, "officer-person:41", "accepted", "officer-person:42", 32,
            "Report is clear and attributable",
        )]
        result = self.port.field_activity_report_history(self.activity_id, 10)
        self.assertEqual(result[0]["report_id"], report_id)
        self.assertEqual(result[0]["review_state"], "accepted")
        self.assertIn("sw_police.field_activity_report_history", self.connection.cursor_value.sql)

if __name__ == "__main__":
    unittest.main()
