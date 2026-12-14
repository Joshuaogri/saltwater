import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4, UUID

from runtime.officer_command_runtime import OfficerCommandRuntime
from runtime.security import PrincipalKind, PrincipalStatus, SessionStatus


class Session:
    def __init__(self, kind=PrincipalKind.OFFICER):
        self.principal_kind = kind
        self.principal_id = uuid4()
        self.active_person_id = 27
        self.principal_status = PrincipalStatus.ACTIVE
        self.session_status = SessionStatus.ACTIVE
        self.roles = frozenset({"officer"})
        self.issued_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        self.expires_at = datetime.now(timezone.utc) + timedelta(minutes=10)


class Verifier:
    def __init__(self, session):
        self.session = session
        self.calls = []
    def verify(self, credential):
        self.calls.append(credential)
        return self.session if credential == "officer-session" else None


class Authorization:
    def decide(self, *args, **kwargs):
        raise AssertionError("application services own command authorization")


class Console:
    def __init__(self):
        self.reviewed = []
        self.operations = []
    def snapshot(self):
        return {"incidents": [], "dispatchable_unit_profiles": [], "eligible_unit_count": 0, "field_activities": []}
    @staticmethod
    def render(snapshot):
        return "SALTWATER DISPATCH"
    def review_field_activity(self, activity_id):
        self.reviewed.append(activity_id)
        return {"review_state": "completed", "activity": {"status": "completed"}, "movement_history": [], "observations": []}
    @staticmethod
    def render_field_activity_review(review):
        return "SALTWATER FIELD ACTIVITY REVIEW"
    def _record(self, name, **kwargs):
        self.operations.append((name, kwargs))
        return {"field_activity_id": kwargs.get("field_activity_id", uuid4()), "status": "recorded"}
    def start_field_activity(self, **kwargs):
        return self._record("start", **kwargs)
    def record_field_activity_attendance(self, **kwargs):
        return self._record("attendance", **kwargs)
    def record_field_activity_movement(self, **kwargs):
        return self._record("move", **kwargs)
    def record_field_activity_observation(self, **kwargs):
        return self._record("observe", **kwargs)
    def record_field_activity_arrival(self, **kwargs):
        return self._record("arrive", **kwargs)
    def complete_field_activity(self, **kwargs):
        return self._record("complete", **kwargs)


class Application:
    def __init__(self):
        self.console = Console()


class OfficerCommandRuntimeTests(unittest.TestCase):
    def build(self, kind=PrincipalKind.OFFICER):
        verifier = Verifier(Session(kind))
        calls = []
        application = Application()
        def factory(connect, authorization, principal_id, credential):
            calls.append((connect, authorization, principal_id, credential))
            return application
        runtime = OfficerCommandRuntime(lambda: None, verifier, Authorization(), application_factory=factory)
        return runtime, verifier, application, calls

    def test_help_does_not_construct_database_application(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("officer-session", "help")
        self.assertTrue(result.ok)
        self.assertIn("patrol start", result.output)
        self.assertIn("incident report", result.output)
        self.assertEqual(calls, [])

    def test_dispatch_uses_verified_officer_session(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("officer-session", "dispatch")
        self.assertTrue(result.ok)
        self.assertEqual(result.output, "SALTWATER DISPATCH")
        self.assertEqual(calls[0][2], verifier.session.principal_id)
        self.assertEqual(calls[0][3], "officer-session")

    def test_review_routes_activity_uuid(self):
        runtime, verifier, application, calls = self.build()
        activity_id = uuid4()
        result = runtime.execute("officer-session", f"patrol review activity_id={activity_id}")
        self.assertTrue(result.ok)
        self.assertEqual(result.output, "SALTWATER FIELD ACTIVITY REVIEW")
        self.assertEqual(application.console.reviewed, [activity_id])

    def test_all_six_patrol_operations_route_typed_arguments(self):
        runtime, verifier, application, calls = self.build()
        activity_id, deployment_id, membership_id, observation_id = (uuid4() for _ in range(4))
        common = f'field_activity_id={activity_id} reason="routine patrol" source_ref=radio idempotency_key=key-1 effective_tick=12'
        commands = [
            f'patrol start {common} deployment_id={deployment_id} activity_type=general_patrol',
            f'patrol attendance field_activity_id={activity_id} membership_id={membership_id} attendance_status=present reason=rollcall source_ref=radio idempotency_key=key-2 effective_tick=12',
            f'patrol move field_activity_id={activity_id} from_location_ref=LOC-1 to_location_ref=LOC-2 reason=movement source_ref=radio idempotency_key=key-3 effective_tick=13',
            f'patrol observe observation_id={observation_id} {common} observation_type=road_hazard description="fallen tree" location_ref=LOC-2',
            f'patrol arrive field_activity_id={activity_id} location_ref=LOC-2 reason=arrival source_ref=radio idempotency_key=key-4 effective_tick=14',
            f'patrol complete field_activity_id={activity_id} result_text="area checked" source_ref=radio idempotency_key=key-5 effective_tick=15',
        ]
        expected = ["start", "attendance", "move", "observe", "arrive", "complete"]
        for command, method in zip(commands, expected):
            result = runtime.execute("officer-session", command)
            self.assertTrue(result.ok, result.output)
            self.assertIn("recorded", result.output.lower())
        self.assertEqual([name for name, _ in application.console.operations], expected)
        self.assertEqual(application.console.operations[0][1]["deployment_id"], deployment_id)
        self.assertEqual(application.console.operations[0][1]["effective_tick"], 12)
        self.assertEqual(application.console.operations[3][1]["description"], "fallen tree")
        self.assertIsInstance(application.console.operations[3][1]["observation_id"], UUID)


    def test_inactive_principal_states_are_denied_before_application_construction(self):
        for status in (PrincipalStatus.SUSPENDED, PrincipalStatus.LOCKED, PrincipalStatus.DISABLED):
            with self.subTest(status=status):
                runtime, verifier, application, calls = self.build()
                verifier.session.principal_status = status
                result = runtime.execute("officer-session", "dispatch")
                self.assertFalse(result.ok)
                self.assertEqual(result.output, "Access denied.")
                self.assertEqual(calls, [])

    def test_non_active_session_states_are_denied_before_application_construction(self):
        for status in (SessionStatus.RESTRICTED, SessionStatus.EXPIRED, SessionStatus.REVOKED, SessionStatus.TERMINATED):
            with self.subTest(status=status):
                runtime, verifier, application, calls = self.build()
                verifier.session.session_status = status
                result = runtime.execute("officer-session", "dispatch")
                self.assertFalse(result.ok)
                self.assertEqual(result.output, "Access denied.")
                self.assertEqual(calls, [])

    def test_expired_future_dated_and_naive_session_windows_are_denied(self):
        cases = (
            (datetime.now(timezone.utc) - timedelta(hours=2),
             datetime.now(timezone.utc) - timedelta(hours=1)),
            (datetime.now(timezone.utc) + timedelta(hours=1),
             datetime.now(timezone.utc) + timedelta(hours=2)),
            (datetime.now(timezone.utc).replace(tzinfo=None),
             datetime.now(timezone.utc) + timedelta(hours=1)),
        )
        for issued_at, expires_at in cases:
            with self.subTest(issued_at=issued_at, expires_at=expires_at):
                runtime, verifier, application, calls = self.build()
                verifier.session.issued_at = issued_at
                verifier.session.expires_at = expires_at
                result = runtime.execute("officer-session", "dispatch")
                self.assertFalse(result.ok)
                self.assertEqual(result.output, "Access denied.")
                self.assertEqual(calls, [])

    def test_missing_or_invalid_active_person_binding_is_denied(self):
        for person_id in (None, 0, -1, "27", True):
            with self.subTest(person_id=person_id):
                runtime, verifier, application, calls = self.build()
                verifier.session.active_person_id = person_id
                result = runtime.execute("officer-session", "dispatch")
                self.assertFalse(result.ok)
                self.assertEqual(result.output, "Access denied.")
                self.assertEqual(calls, [])

    def test_player_session_is_denied(self):
        runtime, verifier, application, calls = self.build(PrincipalKind.PLAYER)
        result = runtime.execute("officer-session", "dispatch")
        self.assertFalse(result.ok)
        self.assertEqual(result.output, "Access denied.")
        self.assertEqual(calls, [])

    def test_missing_or_invalid_session_is_denied(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("invalid", "dispatch")
        self.assertFalse(result.ok)
        self.assertEqual(result.output, "Access denied.")
        self.assertEqual(calls, [])

    def test_bad_uuid_and_tick_fail_before_database_application_construction(self):
        runtime, verifier, application, calls = self.build()
        bad = [
            "patrol review activity_id=not-a-uuid",
            "patrol arrive field_activity_id=not-a-uuid location_ref=x reason=y source_ref=z idempotency_key=k effective_tick=1",
            "patrol arrive field_activity_id=00000000-0000-0000-0000-000000000001 location_ref=x reason=y source_ref=z idempotency_key=k effective_tick=-1",
            "patrol arrive field_activity_id=00000000-0000-0000-0000-000000000001 location_ref=x reason=y source_ref=z idempotency_key=k effective_tick=abc",
        ]
        for command in bad:
            self.assertFalse(runtime.execute("officer-session", command).ok, command)
        self.assertEqual(calls, [])

    def test_unknown_duplicate_missing_and_extra_arguments_fail_before_database_use(self):
        runtime, verifier, application, calls = self.build()
        bad = [
            "patrol delete everything",
            "patrol arrive field_activity_id=x field_activity_id=y",
            "patrol arrive field_activity_id=x location_ref=y",
            "patrol arrive field_activity_id=x location_ref=y reason=z source_ref=s idempotency_key=k effective_tick=1 extra=q",
        ]
        for command in bad:
            self.assertFalse(runtime.execute("officer-session", command).ok, command)
        self.assertEqual(calls, [])

    def test_malformed_quotes_and_missing_credentials_fail_closed(self):
        runtime, verifier, application, calls = self.build()
        self.assertFalse(runtime.execute("officer-session", 'patrol review activity_id="unterminated').ok)
        self.assertFalse(runtime.execute("", "dispatch").ok)
        self.assertEqual(calls, [])



    def test_incident_report_uses_verified_officer_and_authorised_bp12_service(self):
        incident_calls = []
        def incident_factory(connect, authorization, principal_id):
            incident_calls.append(("factory", connect, authorization, principal_id))
            class Service:
                def create(self, credential, **kwargs):
                    incident_calls.append(("create", credential, kwargs))
                    return 712
            return Service()
        runtime, verifier, application, calls = self.build()
        runtime._incident_service_factory = incident_factory
        result = runtime.execute(
            "officer-session",
            'incident report source_type=police_call source_record_id=CALL-712 '
            'narrative="Caller reports a disturbance" idempotency_key=incident:CALL-712 '
            'caller_identity_state=anonymous location_raw="outside the terminal" priority=2'
        )
        self.assertTrue(result.ok, result.output)
        self.assertEqual(result.output, "Incident recorded. Incident ID: 712.")
        self.assertEqual(incident_calls[0][3], verifier.session.principal_id)
        self.assertEqual(incident_calls[1][1], "officer-session")
        self.assertEqual(incident_calls[1][2]["narrative"], "Caller reports a disturbance")
        self.assertEqual(incident_calls[1][2]["priority"], 2)
        self.assertEqual(calls, [])

    def test_malformed_incident_report_fails_before_service_construction(self):
        runtime, verifier, application, calls = self.build()
        bad = (
            "incident report source_type=police_call source_record_id=CALL-1 idempotency_key=key",
            'incident report source_type=police_call source_record_id=CALL-1 narrative="Report" idempotency_key=key priority=8',
            'incident report source_type=police_call source_record_id=CALL-1 narrative="Report" idempotency_key=key extra=value',
        )
        for command in bad:
            self.assertFalse(runtime.execute("officer-session", command).ok, command)
        self.assertEqual(calls, [])

if __name__ == "__main__":
    unittest.main()
