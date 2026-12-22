import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.bp11_dispatch_lifecycle import (
    DispatchLifecycleError, PostgresDispatchLifecycle,
)
from runtime.security import (
    AuthorizationService, Effect, Grant, InMemoryAuditSink, PrincipalKind,
    PrincipalStatus, SessionStatus, VerifiedSession,
)


class Verifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "dispatcher-session" else None


class DeploymentPort:
    def __init__(self, status="issued"):
        self.status = status
        self.commands = []
        self.replays = {}
        self.handovers = []
        self.route_assessments = []
        self.route_update_acks = []

    def get_deployment(self, deployment_id):
        return {"deployment_id": deployment_id, "status": self.status}

    def record_route_assessment(self, **command):
        self.route_assessments.append(command)
        return {"assessment_id": uuid4(), "total_ticks": command["route_evidence"]["total_ticks"], "replayed": False}

    def record_route_update_acknowledgement(self, **command):
        self.route_update_acks.append(command)
        return {
            "acknowledgement_id": uuid4(),
            "assessment_id": command["assessment_id"],
            "deployment_id": uuid4(),
            "unit_id": "SWPS-UNIT-PATROL",
            "replayed": False,
        }

    def record_route_correction(self, **command):
        self.route_assessments.append(command)
        return {
            "location_id": 901,
            "assessment_id": uuid4(),
            "total_ticks": command["route_evidence"]["total_ticks"],
            "replayed": False,
        }

    def record_reassignment_handover(self, **command):
        self.handovers.append(command)
        return {
            "handover_id": uuid4(),
            "prior_deployment_id": command["prior_deployment_id"],
            "replacement_deployment_id": command["replacement_deployment_id"],
            "replayed": False,
        }

    def transition_deployment(self, **command):
        key = command["idempotency_key"]
        if key in self.replays:
            prior, result = self.replays[key]
            if prior != command:
                raise DispatchLifecycleError("idempotency key conflicts")
            return result
        if self.status != command["expected_status"]:
            raise DispatchLifecycleError("deployment status conflict")
        self.commands.append(command)
        self.status = command["resulting_status"]
        result = {
            "deployment_id": command["deployment_id"],
            "status": self.status,
            "event_id": 100 + len(self.commands),
        }
        self.replays[key] = (dict(command), result)
        return result


def make_service(port, *, grants=None, principal_kind=PrincipalKind.OFFICER):
    now = datetime.now(timezone.utc)
    principal_id = uuid4()
    session = VerifiedSession(
        session_id=uuid4(), principal_id=principal_id,
        principal_kind=principal_kind, principal_status=PrincipalStatus.ACTIVE,
        session_status=SessionStatus.ACTIVE, issued_at=now-timedelta(minutes=1),
        expires_at=now+timedelta(hours=1), active_person_id=None if principal_kind == PrincipalKind.SERVICE else 19,
        roles=frozenset({"dispatcher"}),
    )
    actions = ("issue", "acknowledge", "refuse", "cancel", "reassign",
               "mobilise", "start", "complete", "stand_down",
               "route_update.acknowledge")
    allowed = [
        Grant(f"bp11.dispatch.{action}", "dispatch-deployment:*",
              "police_workflow", Effect.ALLOW, principal_kind=principal_kind)
        for action in actions
    ]
    audit = InMemoryAuditSink()
    auth = AuthorizationService(Verifier(session), audit, allowed if grants is None else grants)
    service = PostgresDispatchLifecycle(auth, principal_id, port, principal_kind=principal_kind)
    return service, audit


class BP11DispatchLifecycleTests(unittest.TestCase):
    def invoke(self, service, command, status, tick=42):
        return service.transition(
            "dispatcher-session", uuid4(), command=command,
            expected_status=status, reason="Dispatcher operational decision",
            source_ref="CAD:CALL-1001", idempotency_key=f"dispatch-{command}-{tick}",
            effective_tick=tick,
        )

    def test_issue_transitions_authorised_deployment_to_issued(self):
        port = DeploymentPort(status="authorised")
        service, audit = make_service(port)
        result = self.invoke(service, "issue", "authorised")
        self.assertEqual(result["status"], "issued")
        self.assertEqual(port.commands[0]["event_kind"], "issued")
        self.assertEqual(port.commands[0]["effective_tick"], 42)
        self.assertTrue(audit.records[-1].allowed)

    def test_acknowledgement_and_refusal_are_explicit_outcomes(self):
        for command, expected in (("acknowledge", "acknowledged"), ("refuse", "rejected")):
            with self.subTest(command=command):
                port = DeploymentPort(status="issued")
                service, _ = make_service(port)
                self.assertEqual(self.invoke(service, command, "issued")["status"], expected)

    def test_cancel_and_reassignment_use_bp08_statuses(self):
        for command, expected in (("cancel", "cancelled"), ("reassign", "reassigned")):
            with self.subTest(command=command):
                port = DeploymentPort(status="acknowledged")
                service, _ = make_service(port)
                self.assertEqual(self.invoke(service, command, "acknowledged")["status"], expected)

    def test_cancel_and_reassign_after_departure_preserve_lifecycle_commands(self):
        for current in ("mobilising", "active"):
            for command, expected in (("cancel", "cancelled"), ("reassign", "reassigned")):
                with self.subTest(current=current, command=command):
                    port = DeploymentPort(status=current)
                    service, _ = make_service(port)
                    result = self.invoke(service, command, current, tick=47)
                    self.assertEqual(result["status"], expected)
                    self.assertEqual(port.commands[0]["expected_status"], current)
                    self.assertEqual(port.commands[0]["effective_tick"], 47)

    def test_mobilisation_start_completion_and_stand_down(self):
        cases = (("mobilise", "acknowledged", "mobilising"),
                 ("start", "mobilising", "active"),
                 ("complete", "active", "completed"),
                 ("stand_down", "active", "stood_down"))
        for command, current, expected in cases:
            with self.subTest(command=command):
                port = DeploymentPort(status=current)
                service, _ = make_service(port)
                self.assertEqual(self.invoke(service, command, current)["status"], expected)

    def test_route_reassessment_is_authorised_and_attributed_to_npc_director(self):
        port = DeploymentPort()
        service, _ = make_service(port, principal_kind=PrincipalKind.SERVICE)
        deployment_id = uuid4()
        evidence = {
            "feasible": True,
            "world_tick": 54,
            "destination_node_ref": "bp02:node:corrected-incident",
            "destination_location_ref": "bp02:location:corrected-incident",
            "destination_location_type": "road",
            "destination_description": "Corrected incident destination reported by caller",
            "destination_confidence": "high",
            "destination_source_ref": "CAD:CALL-1001:destination-correction",
            "total_ticks": 4,
            "route_leg_ticks": [4],
        }

        result = service.reassess_route(
            "dispatcher-session", deployment_id,
            incident_id=12, unit_id="SWPS-UNIT-TRAFFIC",
            route_evidence=evidence,
            idempotency_key="route:corrected:12",
            effective_tick=54,
        )

        self.assertTrue(result["assessment_id"])
        self.assertEqual(port.route_assessments[0]["actor_ref"], f"npc-director:{service._principal_id}")
        self.assertEqual(port.route_assessments[0]["route_evidence"]["destination_node_ref"],
                         "bp02:node:corrected-incident")

    def test_reassignment_handover_is_authorised_and_links_old_and_new_deployments(self):
        port = DeploymentPort()
        service, audit = make_service(port)
        prior, replacement = uuid4(), uuid4()

        result = service.link_reassignment_handover(
            "dispatcher-session", prior, replacement,
            reason="Replacement unit acknowledged the same incident",
            source_ref="CAD:CALL-1001",
            idempotency_key="handover:call-1001",
            effective_tick=42,
        )

        self.assertEqual(result["prior_deployment_id"], prior)
        self.assertEqual(result["replacement_deployment_id"], replacement)
        self.assertEqual(port.handovers[0]["actor_ref"], "officer-person:19")
        self.assertEqual(port.handovers[0]["effective_tick"], 42)
        self.assertTrue(audit.records[-1].allowed)

    def test_service_principal_handover_is_attributed_to_npc_director(self):
        port = DeploymentPort()
        service, _ = make_service(port, principal_kind=PrincipalKind.SERVICE)
        service.link_reassignment_handover(
            "dispatcher-session", uuid4(), uuid4(),
            reason="NPC replacement unit acknowledged",
            source_ref="CAD:CALL-1001",
            idempotency_key="handover:npc:1",
            effective_tick=43,
        )
        self.assertTrue(port.handovers[0]["actor_ref"].startswith("npc-director:"))

    def test_route_reassessment_rejects_stale_or_infeasible_evidence_before_write(self):
        port = DeploymentPort()
        service, _ = make_service(port, principal_kind=PrincipalKind.SERVICE)
        deployment_id = uuid4()
        invalid_evidence = (
            {"feasible": True, "world_tick": 53,
             "destination_node_ref": "bp02:node:destination"},
            {"feasible": False, "world_tick": 54,
             "destination_node_ref": "bp02:node:destination"},
        )
        for index, evidence in enumerate(invalid_evidence):
            with self.subTest(index=index):
                with self.assertRaises(ValueError):
                    service.reassess_route(
                        "dispatcher-session", deployment_id,
                        incident_id=12, unit_id="SWPS-UNIT-TRAFFIC",
                        route_evidence=evidence,
                        idempotency_key=f"route:invalid:{index}",
                        effective_tick=54,
                    )
        self.assertEqual(port.route_assessments, [])

    def test_reassignment_handover_rejects_same_deployment_before_access(self):
        port = DeploymentPort()
        service, audit = make_service(port)
        deployment_id = uuid4()
        with self.assertRaises(ValueError):
            service.link_reassignment_handover(
                "dispatcher-session", deployment_id, deployment_id,
                reason="Replacement unit acknowledged",
                source_ref="CAD:CALL-1001",
                idempotency_key="handover:same-unit",
                effective_tick=42,
            )
        self.assertEqual(port.handovers, [])
        self.assertEqual(audit.records, [])

    def test_assigned_crew_member_can_acknowledge_latest_route_update(self):
        port = DeploymentPort()
        service, audit = make_service(port)
        assessment_id = uuid4()

        result = service.acknowledge_route_update(
            "dispatcher-session", assessment_id,
            source_ref="CAD:CALL-1001:route-correction",
            idempotency_key="route-update-ack:call-1001:19",
            effective_tick=54,
        )

        self.assertEqual(result["assessment_id"], assessment_id)
        self.assertEqual(port.route_update_acks[0]["actor_ref"], "officer-person:19")
        self.assertEqual(port.route_update_acks[0]["effective_tick"], 54)
        self.assertTrue(audit.records[-1].allowed)

    def test_npc_director_service_cannot_acknowledge_on_behalf_of_crew(self):
        port = DeploymentPort()
        service, audit = make_service(port, principal_kind=PrincipalKind.SERVICE)
        with self.assertRaises(PermissionError):
            service.acknowledge_route_update(
                "dispatcher-session", uuid4(),
                source_ref="CAD:CALL-1001:route-correction",
                idempotency_key="route-update-ack:service",
                effective_tick=54,
            )
        self.assertEqual(port.route_update_acks, [])
        self.assertEqual(audit.records, [])

    def test_stale_status_rejected_before_write(self):
        port = DeploymentPort(status="active")
        service, _ = make_service(port)
        with self.assertRaises(DispatchLifecycleError):
            self.invoke(service, "acknowledge", "issued")
        self.assertEqual(port.commands, [])

    def test_exact_command_replay_returns_original_event_after_status_advanced(self):
        port = DeploymentPort(status="authorised")
        service, _ = make_service(port)
        deployment_id = uuid4()
        arguments = dict(
            command="issue", expected_status="authorised",
            reason="Dispatcher operational decision",
            source_ref="CAD:CALL-1001", idempotency_key="dispatch-issue-42",
            effective_tick=42,
        )
        first = service.transition("dispatcher-session", deployment_id, **arguments)
        second = service.transition("dispatcher-session", deployment_id, **arguments)
        self.assertEqual(first, second)
        self.assertEqual(first["event_id"], 101)
        self.assertEqual(len(port.commands), 1)

    def test_invalid_transition_rejected(self):
        port = DeploymentPort(status="proposed")
        service, _ = make_service(port)
        with self.assertRaises(DispatchLifecycleError):
            self.invoke(service, "start", "proposed")
        self.assertEqual(port.commands, [])

    def test_service_principal_can_progress_npc_deployment_without_officer_identity(self):
        port = DeploymentPort(status="issued")
        service, audit = make_service(port, principal_kind=PrincipalKind.SERVICE)
        result = self.invoke(service, "acknowledge", "issued")
        self.assertEqual(result["status"], "acknowledged")
        self.assertEqual(port.commands[0]["actor_ref"], "npc-director:" + str(service._principal_id))
        self.assertTrue(audit.records[-1].allowed)

    def test_default_deny_prevents_deployment_access(self):
        port = DeploymentPort()
        service, audit = make_service(port, grants=())
        with self.assertRaises(PermissionError):
            self.invoke(service, "acknowledge", "issued")
        self.assertEqual(port.commands, [])
        self.assertFalse(audit.records[-1].allowed)

    def test_player_principal_cannot_dispatch(self):
        port = DeploymentPort()
        with self.assertRaisesRegex(ValueError, "officer or trusted service"):
            make_service(port, principal_kind=PrincipalKind.PLAYER)
        self.assertEqual(port.commands, [])

    def test_missing_deployment_rejected(self):
        class MissingPort(DeploymentPort):
            def get_deployment(self, deployment_id):
                return None
        service, _ = make_service(MissingPort())
        with self.assertRaises(LookupError):
            self.invoke(service, "acknowledge", "issued")

    def test_invalid_tick_rejected_before_access(self):
        port = DeploymentPort()
        service, _ = make_service(port)
        with self.assertRaises(ValueError):
            service.transition(
                "dispatcher-session", uuid4(), command="acknowledge",
                expected_status="issued", reason="Acknowledged",
                source_ref="CAD:CALL-1009", idempotency_key="dispatch-bad-tick",
                effective_tick=True,
            )
        self.assertEqual(port.commands, [])


if __name__ == "__main__":
    unittest.main()
