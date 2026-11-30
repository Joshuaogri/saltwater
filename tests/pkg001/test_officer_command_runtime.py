import unittest
from uuid import uuid4

from runtime.officer_command_runtime import OfficerCommandRuntime
from runtime.security import PrincipalKind


class Session:
    def __init__(self, kind=PrincipalKind.OFFICER):
        self.principal_kind = kind
        self.principal_id = uuid4()
        self.active_person_id = 27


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
        self.snapshot_calls = 0
    def snapshot(self):
        self.snapshot_calls += 1
        return {"incidents": [], "dispatchable_unit_profiles": [], "eligible_unit_count": 0,
                "field_activities": []}
    @staticmethod
    def render(snapshot):
        return "SALTWATER DISPATCH"
    def review_field_activity(self, activity_id):
        self.reviewed.append(activity_id)
        return {"review_state": "completed", "activity": {"status": "completed"},
                "movement_history": [], "observations": []}
    @staticmethod
    def render_field_activity_review(review):
        return "SALTWATER FIELD ACTIVITY REVIEW"


class Application:
    def __init__(self):
        self.console = Console()


class OfficerCommandRuntimeTests(unittest.TestCase):
    def build(self, kind=PrincipalKind.OFFICER):
        verifier = Verifier(Session(kind))
        calls = []
        def factory(connect, authorization, principal_id, credential):
            calls.append((connect, authorization, principal_id, credential))
            return application
        application = Application()
        runtime = OfficerCommandRuntime(lambda: None, verifier, Authorization(), application_factory=factory)
        return runtime, verifier, application, calls

    def test_help_does_not_construct_database_application(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("officer-session", "help")
        self.assertTrue(result.ok)
        self.assertIn("patrol review", result.output)
        self.assertEqual(calls, [])

    def test_dispatch_command_uses_verified_officer_session(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("officer-session", "dispatch")
        self.assertTrue(result.ok)
        self.assertEqual(result.output, "SALTWATER DISPATCH")
        self.assertEqual(calls[0][2], verifier.session.principal_id)
        self.assertEqual(calls[0][3], "officer-session")

    def test_patrol_review_routes_uuid_to_authorised_console(self):
        runtime, verifier, application, calls = self.build()
        activity_id = uuid4()
        result = runtime.execute("officer-session", f"patrol review {activity_id}")
        self.assertTrue(result.ok)
        self.assertEqual(result.output, "SALTWATER FIELD ACTIVITY REVIEW")
        self.assertEqual(application.console.reviewed, [activity_id])

    def test_player_session_cannot_enter_officer_command_surface(self):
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

    def test_invalid_activity_id_is_rejected_without_application_call(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("officer-session", "patrol review not-a-uuid")
        self.assertFalse(result.ok)
        self.assertIn("valid-activity-uuid", result.output)
        self.assertEqual(calls, [])

    def test_unknown_command_does_not_call_database(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("officer-session", "patrol delete everything")
        self.assertFalse(result.ok)
        self.assertEqual(calls, [])

    def test_malformed_quoted_command_fails_closed(self):
        runtime, verifier, application, calls = self.build()
        result = runtime.execute("officer-session", 'patrol review "unterminated')
        self.assertFalse(result.ok)
        self.assertEqual(result.output, "Officer command unavailable.")
        self.assertEqual(calls, [])


if __name__ == "__main__":
    unittest.main()
