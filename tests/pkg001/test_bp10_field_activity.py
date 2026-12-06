import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.bp10_field_activity import FieldActivityError, PostgresFieldActivityService
from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink, PrincipalKind,
    PrincipalStatus, SessionStatus, VerifiedSession,
)


class Verifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "officer-session" else None


class FieldActivityPort:
    def __init__(self):
        self.calls = []
        self.fail = None

    def _call(self, method, status, **kwargs):
        self.calls.append((method, kwargs))
        if self.fail:
            raise self.fail
        return {"status": status, "field_activity_id": kwargs["field_activity_id"]}

    def start_field_activity(self, **kwargs):
        return self._call("start", "en_route", **kwargs)

    def record_field_activity_arrival(self, **kwargs):
        return self._call("arrive", "on_scene", **kwargs)

    def complete_field_activity(self, **kwargs):
        return self._call("complete", "completed", **kwargs)

    def record_field_activity_movement(self, **kwargs):
        self.calls.append(("movement", kwargs))
        if self.fail:
            raise self.fail
        return {"field_activity_id": kwargs["field_activity_id"],
                "from_location_ref": kwargs["from_location_ref"],
                "to_location_ref": kwargs["to_location_ref"], "sequence_no": 1}

    def record_field_activity_observation(self, **kwargs):
        self.calls.append(("observation", kwargs))
        if self.fail:
            raise self.fail
        return {"observation_id": kwargs["observation_id"],
                "field_activity_id": kwargs["field_activity_id"],
                "observation_type": kwargs["observation_type"], "event_id": 992}

    def terminate_field_activity(self, **kwargs):
        return self._call("terminate", kwargs["outcome"], **kwargs)

    def pause_field_activity(self, **kwargs):
        self.calls.append(("pause",kwargs))
        if self.fail: raise self.fail
        return {"pause_id":kwargs["pause_id"],"pause_state":"paused","event_id":991}

    def resume_field_activity(self, **kwargs):
        self.calls.append(("resume",kwargs))
        if self.fail: raise self.fail
        return {"pause_id":kwargs["pause_id"],"pause_state":"resumed",
                "field_activity_status":"on_scene","event_id":992}

    def handover_field_activity_automatically(self, **kwargs):
        self.calls.append(("handover",kwargs))
        if self.fail: raise self.fail
        return {"handover_id":uuid4(),"field_activity_id":kwargs["field_activity_id"],
                "status":"handed_over","event_id":993}

    def start_field_activity_contact(self, **kwargs):
        self.calls.append(("contact_start",kwargs))
        if self.fail: raise self.fail
        return {"contact_id":kwargs["contact_id"],"contact_state":"open","event_id":994}

    def end_field_activity_contact(self, **kwargs):
        self.calls.append(("contact_end",kwargs))
        if self.fail: raise self.fail
        return {"contact_id":kwargs["contact_id"],"contact_state":"ended","event_id":995}

    def start_field_activity_traffic_event(self, **kwargs):
        self.calls.append(("traffic_start",kwargs))
        if self.fail: raise self.fail
        return {"traffic_event_id":kwargs["traffic_event_id"],"traffic_state":"active","event_id":996}

    def end_field_activity_traffic_event(self, **kwargs):
        self.calls.append(("traffic_end",kwargs))
        if self.fail: raise self.fail
        return {"traffic_event_id":kwargs["traffic_event_id"],"traffic_state":kwargs["outcome"],"event_id":997}

    def record_patrol_checkpoint(self, **kwargs):
        self.calls.append(("checkpoint",kwargs))
        if self.fail: raise self.fail
        return {"checkpoint_event_id":kwargs["checkpoint_event_id"],
                "checkpoint_result":kwargs["result"],"event_id":998}

    def request_field_activity_assistance(self, **kwargs):
        self.calls.append(("assistance",kwargs))
        if self.fail: raise self.fail
        return {"assistance_request_id":kwargs["assistance_request_id"],"request_state":"requested","event_id":999}

    def request_field_activity_external_handoff(self, **kwargs):
        self.calls.append(("external_handoff", kwargs))
        if self.fail:
            raise self.fail
        return {
            "handoff_id": kwargs["handoff_id"],
            "target_division": kwargs["target_division"],
            "handoff_state": "queued",
            "requested_tick": kwargs["effective_tick"],
            "event_id": 1003,
        }

    def field_activity_external_handoff_history(self, field_activity_id, limit=20):
        self.calls.append(("external_handoff_history", {
            "field_activity_id": field_activity_id, "limit": limit,
        }))
        return [{"target_division": "BP22", "handoff_state": "queued"}]

    def submit_field_activity_report(self, **kwargs):
        self.calls.append(("report_submit", kwargs))
        if self.fail:
            raise self.fail
        return {
            "report_id": kwargs["report_id"], "report_version": kwargs["report_version"],
            "activity_end_tick": 12, "submitted_tick": kwargs["effective_tick"], "event_id": 1001,
        }

    def review_field_activity_report(self, **kwargs):
        self.calls.append(("report_review", kwargs))
        if self.fail:
            raise self.fail
        return {
            "review_id": kwargs["review_id"], "report_id": kwargs["report_id"],
            "decision": kwargs["decision"], "reviewed_tick": kwargs["effective_tick"], "event_id": 1002,
        }

    def field_activity_report_history(self, field_activity_id, limit=20):
        self.calls.append(("report_history", {"field_activity_id": field_activity_id, "limit": limit}))
        return []

    def record_field_activity_attendance(self, **kwargs):
        self.calls.append(("attendance", kwargs))
        if self.fail:
            raise self.fail
        return {
            "field_activity_id": kwargs["field_activity_id"],
            "membership_id": kwargs["membership_id"],
            "attendance_status": kwargs["attendance_status"],
            "event_id": 991,
        }


def make_service(port=None, *, principal_kind=PrincipalKind.OFFICER, grants=None):
    now = datetime.now(timezone.utc)
    principal_id = uuid4()
    session = VerifiedSession(
        session_id=uuid4(), principal_id=principal_id,
        principal_kind=principal_kind, principal_status=PrincipalStatus.ACTIVE,
        session_status=SessionStatus.ACTIVE, issued_at=now-timedelta(minutes=1),
        expires_at=now+timedelta(hours=1), active_person_id=27,
        roles=frozenset({"officer"}),
    )
    actions = ("start", "arrive", "complete", "attendance", "move", "observe", "terminate", "pause", "resume", "handover", "contact_start", "contact_end", "traffic_start", "traffic_end", "checkpoint", "report.submit", "report.review", "report.read", "external_handoff.request", "external_handoff.read")
    allowed = [
        Grant(f"bp10.field_activity.{action}", "*", "police_workflow",
              Effect.ALLOW, principal_kind=PrincipalKind.OFFICER)
        for action in actions
    ]
    allowed.extend(
        Grant(action, "*", "police_workflow", Effect.ALLOW, principal_kind=PrincipalKind.OFFICER)
        for action in (
            "bp10.field_activity.contact.start","bp10.field_activity.contact.end",
            "bp10.field_activity.traffic.start","bp10.field_activity.traffic.end",
            "bp10.patrol.checkpoint.record","bp10.field_activity.assistance.request",
        )
    )
    audit = InMemoryAuditSink()
    auth = AuthorizationService(Verifier(session), audit, allowed if grants is None else grants)
    port = port or FieldActivityPort()
    service = PostgresFieldActivityService(auth, principal_id, port)
    return service, port, audit


class BP10FieldActivityServiceTests(unittest.TestCase):
    def setUp(self):
        self.service, self.port, self.audit = make_service()
        self.activity_id = uuid4()
        self.deployment_id = uuid4()

    def test_terminate_pause_resume_and_handover_use_authorised_npc_boundaries(self):
        result=self.service.terminate(
            "officer-session",field_activity_id=self.activity_id,outcome="unable",
            reason="Road is blocked",source_ref="patrol:1",idempotency_key="term:1",effective_tick=41,
        )
        self.assertEqual(result["status"],"unable")
        self.assertEqual(self.port.calls[-1][0],"terminate")
        pause_id=uuid4()
        result=self.service.pause(
            "officer-session",pause_id=pause_id,field_activity_id=self.activity_id,
            reason="Scene safety pause",source_ref="patrol:1",idempotency_key="pause:1",effective_tick=42,
        )
        self.assertEqual(result["pause_state"],"paused")
        result=self.service.resume(
            "officer-session",pause_id=pause_id,reason="Scene safe",
            source_ref="patrol:1",idempotency_key="resume:1",effective_tick=44,
        )
        self.assertEqual(result["field_activity_status"],"on_scene")
        result=self.service.handover_automatically(
            "officer-session",field_activity_id=self.activity_id,
            receiving_deployment_id=self.deployment_id,reason="Incoming unit assumes responsibility",
            source_ref="patrol:1",idempotency_key="handover:1",effective_tick=45,
        )
        self.assertEqual(result["status"],"handed_over")
        self.assertEqual(self.port.calls[-1][0],"handover")

    def test_contact_traffic_and_checkpoint_commands_are_authorised_and_separate(self):
        contact_id=uuid4()
        contact=self.service.start_contact(
            "officer-session",contact_id=contact_id,field_activity_id=self.activity_id,
            contact_kind="traffic_contact",person_ref=None,identity_status="unknown",
            contact_basis="Observed vehicle stop",consent_state="unknown",detention_state="not_detained",
            detention_authority_ref=None,location_ref="bp02:bp02_access_point:AP-1",
            source_ref="patrol:1",idempotency_key="contact:1",effective_tick=51,
        )
        self.assertEqual(contact["contact_state"],"open")
        self.assertEqual(self.port.calls[-1][0],"contact_start")
        traffic_id=uuid4()
        traffic=self.service.start_traffic_event(
            "officer-session",traffic_event_id=traffic_id,contact_id=contact_id,
            vehicle_ref="vehicle:1",observed_registration="ABC123",registration_check_ref=None,
            stop_reason="Observed traffic issue",safe_location_ref="bp02:bp02_access_point:AP-1",
            authority_ref="authority:traffic",source_ref="patrol:1",idempotency_key="traffic:1",effective_tick=52,
        )
        self.assertEqual(traffic["traffic_state"],"active")
        closed=self.service.end_traffic_event(
            "officer-session",traffic_event_id=traffic_id,outcome="ended",incident_ref=None,
            source_ref="patrol:1",idempotency_key="traffic:end:1",effective_tick=53,
        )
        self.assertEqual(closed["traffic_state"],"ended")
        public_contact_id=uuid4()
        self.service.start_contact(
            "officer-session",contact_id=public_contact_id,field_activity_id=self.activity_id,
            contact_kind="public_assistance",person_ref=None,identity_status="unknown",
            contact_basis="Member of public requested directions",consent_state="not_applicable",
            detention_state="not_detained",detention_authority_ref=None,
            location_ref="bp02:bp02_access_point:AP-1",source_ref="patrol:1",
            idempotency_key="contact:2",effective_tick=54,
        )
        closed_contact=self.service.end_contact(
            "officer-session",contact_id=public_contact_id,outcome="Advice provided",
            location_ref="bp02:bp02_access_point:AP-1",source_ref="patrol:1",
            idempotency_key="contact:end:2",effective_tick=55,
        )
        self.assertEqual(closed_contact["contact_state"],"ended")
        checkpoint_id=uuid4()
        checkpoint=self.service.record_checkpoint(
            "officer-session",checkpoint_event_id=checkpoint_id,plan_id=uuid4(),beat_id=uuid4(),
            field_activity_id=self.activity_id,checkpoint_ref="bp02:bp02_access_point:AP-1",
            result="reached",reason="Planned checkpoint reached",source_ref="patrol:1",
            idempotency_key="checkpoint:1",effective_tick=54,
        )
        self.assertEqual(checkpoint["checkpoint_result"],"reached")
        self.assertEqual(self.port.calls[-1][0],"checkpoint")
        assistance=self.service.request_assistance(
            "officer-session",assistance_request_id=uuid4(),field_activity_id=self.activity_id,
            request_kind="distress",urgency="emergency",reason="Officer distress call",
            location_ref="bp02:bp02_access_point:AP-1",source_ref="patrol:1",
            idempotency_key="assistance:1",effective_tick=56,
        )
        self.assertEqual(assistance["request_state"],"requested")
        self.assertEqual(self.port.calls[-1][0],"assistance")

    def test_start_records_verified_actor_and_deployment_scope(self):
        result = self.service.start(
            "officer-session", field_activity_id=self.activity_id,
            deployment_id=self.deployment_id, activity_type="incident_response",
            reason="Begin incident response movement", source_ref="CAD:INC-100",
            idempotency_key="bp10-start-001", effective_tick=42,
            start_location_ref="SWGEO:STATION",
        )
        self.assertEqual(result["status"], "en_route")
        method, args = self.port.calls[0]
        self.assertEqual(method, "start")
        self.assertEqual(args["actor_ref"], "officer-person:27")
        self.assertEqual(args["deployment_id"], self.deployment_id)
        self.assertEqual(self.audit.records[-1].resource, f"dispatch-deployment:{self.deployment_id}")

    def test_arrival_is_separately_authorised_for_activity(self):
        result = self.service.arrive(
            "officer-session", field_activity_id=self.activity_id,
            location_ref="SWGEO:INCIDENT-SITE", reason="Reached incident access point",
            source_ref="CAD:INC-100", idempotency_key="bp10-arrive-001",
            effective_tick=43,
        )
        self.assertEqual(result["status"], "on_scene")
        self.assertEqual(self.port.calls[0][1]["actor_ref"], "officer-person:27")
        self.assertEqual(self.audit.records[-1].resource, f"field-activity:{self.activity_id}")

    def test_observation_is_separately_authorised_and_actor_is_derived(self):
        observation_id = uuid4()
        result = self.service.record_observation(
            "officer-session", observation_id=observation_id,
            field_activity_id=self.activity_id, observation_type="road_hazard",
            description="Damaged traffic signal at the junction.",
            subject_ref="asset:SW-SIGNAL-01", location_ref=None,
            reason="Record a road safety observation", source_ref="patrol:SW-001",
            idempotency_key="bp10-observation-001", effective_tick=44,
        )
        self.assertEqual(result["observation_id"], observation_id)
        method, args = self.port.calls[0]
        self.assertEqual(method, "observation")
        self.assertEqual(args["actor_ref"], "officer-person:27")
        self.assertEqual(args["subject_ref"], "asset:SW-SIGNAL-01")
        self.assertEqual(self.audit.records[-1].resource, f"field-activity:{self.activity_id}")

    def test_observation_rejects_unsupported_type_and_invalid_description(self):
        with self.assertRaises(ValueError):
            self.service.record_observation(
                "officer-session", observation_id=uuid4(),
                field_activity_id=self.activity_id, observation_type="invented",
                description="Observation", reason="Reason", source_ref="patrol:1",
                idempotency_key="bp10-observation-invalid", effective_tick=1,
            )
        with self.assertRaises(ValueError):
            self.service.record_observation(
                "officer-session", observation_id=uuid4(),
                field_activity_id=self.activity_id, observation_type="other",
                description=" ", reason="Reason", source_ref="patrol:1",
                idempotency_key="bp10-observation-invalid", effective_tick=1,
            )
        self.assertEqual(self.port.calls, [])

    def test_movement_checkpoint_is_separately_authorised_and_actor_is_derived(self):
        result = self.service.record_movement(
            "officer-session", field_activity_id=self.activity_id,
            from_location_ref="SWGEO:STATION", to_location_ref="SWGEO:CHECKPOINT-1",
            reason="Recorded movement checkpoint", source_ref="CAD:INC-100",
            idempotency_key="bp10-movement-001", effective_tick=43,
        )
        self.assertEqual(result["sequence_no"], 1)
        method, args = self.port.calls[0]
        self.assertEqual(method, "movement")
        self.assertEqual(args["actor_ref"], "officer-person:27")
        self.assertEqual(self.audit.records[-1].resource, f"field-activity:{self.activity_id}")

    def test_completion_is_separately_authorised(self):
        result = self.service.complete(
            "officer-session", field_activity_id=self.activity_id,
            result_text="Attendance activity completed", source_ref="CAD:INC-100",
            idempotency_key="bp10-complete-001", effective_tick=44,
        )
        self.assertEqual(result["status"], "completed")
        self.assertEqual(self.port.calls[0][1]["result"], "Attendance activity completed")

    def test_attendance_is_separately_authorised_and_actor_is_derived(self):
        membership_id = uuid4()
        result = self.service.record_attendance(
            "officer-session", field_activity_id=self.activity_id,
            membership_id=membership_id, attendance_status="present",
            reason="Crew member checked in", source_ref="CAD:INC-100",
            idempotency_key="bp10-attendance-001", effective_tick=43,
        )
        self.assertEqual(result["attendance_status"], "present")
        method, args = self.port.calls[0]
        self.assertEqual(method, "attendance")
        self.assertEqual(args["membership_id"], membership_id)
        self.assertEqual(args["actor_ref"], "officer-person:27")
        self.assertEqual(self.audit.records[-1].resource, f"field-activity:{self.activity_id}")

    def test_default_deny_prevents_port_call(self):
        service, port, audit = make_service(grants=())
        with self.assertRaises(PermissionError):
            service.start(
                "officer-session", field_activity_id=self.activity_id,
                deployment_id=self.deployment_id, activity_type="incident_response",
                reason="Start", source_ref="CAD:INC-100",
                idempotency_key="bp10-start-denied", effective_tick=42,
            )
        self.assertEqual(port.calls, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_start_field_activity(self):
        service, port, audit = make_service(principal_kind=PrincipalKind.PLAYER)
        with self.assertRaises(PermissionError):
            service.start(
                "officer-session", field_activity_id=self.activity_id,
                deployment_id=self.deployment_id, activity_type="incident_response",
                reason="Start", source_ref="CAD:INC-100",
                idempotency_key="bp10-start-player", effective_tick=42,
            )
        self.assertEqual(port.calls, [])
        self.assertEqual(audit.records[-1].reason, "principal_kind_mismatch")

    def test_invalid_tick_rejected_before_authorisation_or_write(self):
        with self.assertRaises(ValueError):
            self.service.start(
                "officer-session", field_activity_id=self.activity_id,
                deployment_id=self.deployment_id, activity_type="incident_response",
                reason="Start", source_ref="CAD:INC-100",
                idempotency_key="bp10-start-invalid", effective_tick=True,
            )
        self.assertEqual(self.port.calls, [])

    def test_unknown_activity_type_rejected(self):
        with self.assertRaises(ValueError):
            self.service.start(
                "officer-session", field_activity_id=self.activity_id,
                deployment_id=self.deployment_id, activity_type="covert_surveillance",
                reason="Start", source_ref="CAD:INC-100",
                idempotency_key="bp10-start-invalid-type", effective_tick=42,
            )
        self.assertEqual(self.port.calls, [])

    def test_invalid_activity_identity_rejected(self):
        with self.assertRaises(ValueError):
            self.service.arrive(
                "officer-session", field_activity_id="not-a-uuid",
                location_ref="SWGEO:INCIDENT-SITE", reason="Arrived",
                source_ref="CAD:INC-100", idempotency_key="bp10-arrive-invalid",
                effective_tick=43,
            )
        self.assertEqual(self.port.calls, [])

    def test_database_failure_is_wrapped_without_leaking_details(self):
        self.port.fail = RuntimeError("private database details")
        with self.assertRaises(FieldActivityError) as raised:
            self.service.arrive(
                "officer-session", field_activity_id=self.activity_id,
                location_ref="SWGEO:INCIDENT-SITE", reason="Arrived",
                source_ref="CAD:INC-100", idempotency_key="bp10-arrive-failure",
                effective_tick=43,
            )
        self.assertNotIn("private database details", str(raised.exception))


    def test_external_referral_is_owner_typed_source_bounded_and_queued(self):
        handoff_id = uuid4()
        result = self.service.refer_external_work(
            "officer-session", handoff_id=handoff_id,
            field_activity_id=self.activity_id, target_division="BP22",
            handoff_kind="scene_protection", source_refs=("observation:44",),
            authority_ref="authority:patrol", reason="Request BP22 scene protection review",
            source_ref="patrol:external:1", idempotency_key="external-handoff-001",
            effective_tick=60,
        )
        self.assertEqual(result["handoff_state"], "queued")
        self.assertEqual(self.port.calls[-1][0], "external_handoff")
        self.assertEqual(self.port.calls[-1][1]["actor_ref"], "officer-person:27")
        self.assertEqual(self.audit.records[-1].action, "bp10.field_activity.external_handoff.request")

    def test_external_referral_rejects_owner_kind_mismatch_and_reads_queue_history(self):
        with self.assertRaises(ValueError):
            self.service.refer_external_work(
                "officer-session", handoff_id=uuid4(), field_activity_id=self.activity_id,
                target_division="BP22", handoff_kind="exhibit_referral",
                source_refs=("observation:44",), authority_ref="authority:patrol",
                reason="Request an invalid owner-kind pair", source_ref="patrol:external:2",
                idempotency_key="external-handoff-002", effective_tick=61,
            )
        history = self.service.external_handoff_history(
            "officer-session", field_activity_id=self.activity_id, limit=10
        )
        self.assertEqual(history[0]["target_division"], "BP22")
        self.assertEqual(self.port.calls[-1][0], "external_handoff_history")
        self.assertEqual(self.audit.records[-1].action, "bp10.field_activity.external_handoff.read")

    def test_field_report_submission_is_authorised_and_uses_accountable_officer(self):
        report_id = uuid4()
        result = self.service.submit_report(
            "officer-session", report_id=report_id,
            field_activity_id=self.activity_id, report_version=1,
            supersedes_report_id=None,
            narrative="Officer attended, recorded the observed facts and completed the assigned response.",
            reason="Initial report for completed patrol activity",
            source_ref="CAD:INC-100:REPORT",
            idempotency_key="bp10-report-submit-001", effective_tick=50,
        )
        self.assertEqual(result["report_id"], report_id)
        method, args = self.port.calls[0]
        self.assertEqual(method, "report_submit")
        self.assertEqual(args["actor_ref"], "officer-person:27")
        self.assertEqual(self.audit.records[-1].action, "bp10.field_activity.report.submit")

    def test_report_review_is_authorised_and_history_is_readable(self):
        report_id, review_id = uuid4(), uuid4()
        result = self.service.review_report(
            "officer-session", review_id=review_id, report_id=report_id,
            decision="returned", reason="Clarify the chronology and source attribution",
            source_ref="CAD:INC-100:REVIEW",
            idempotency_key="bp10-report-review-001", effective_tick=51,
        )
        self.assertEqual(result["decision"], "returned")
        self.assertEqual(self.port.calls[0][1]["reviewer_actor_ref"], "officer-person:27")
        history = self.service.report_history(
            "officer-session", field_activity_id=self.activity_id, limit=10
        )
        self.assertEqual(history, [])
        self.assertEqual(self.port.calls[-1][0], "report_history")
        self.assertEqual(self.audit.records[-1].action, "bp10.field_activity.report.read")

if __name__ == "__main__":
    unittest.main()
