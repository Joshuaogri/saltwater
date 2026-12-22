"""End-to-end in-process composition of the officer ChatGPT command path."""
import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.officer_command_runtime import OfficerCommandRuntime
from runtime.officer_host_adapter import TrustedOfficerHostAdapter
from runtime.officer_tool_handler import handle_officer_command
from runtime.player_host_adapter import TrustedHostContext
from runtime.security import PrincipalKind, PrincipalStatus, SessionStatus


class ActiveOfficerSession:
    principal_kind = PrincipalKind.OFFICER
    principal_status = PrincipalStatus.ACTIVE
    session_status = SessionStatus.ACTIVE
    active_person_id = 41
    roles = frozenset({"officer"})
    issued_at = datetime.now(timezone.utc) - timedelta(minutes=1)
    expires_at = datetime.now(timezone.utc) + timedelta(minutes=10)

    def __init__(self):
        self.principal_id = uuid4()


class Verifier:
    def __init__(self, session):
        self.session = session
        self.seen = []
    def verify(self, credential):
        self.seen.append(credential)
        return self.session if credential == "trusted-officer-credential" else None


class Authorization:
    def decide(self, *args, **kwargs):
        raise AssertionError("application services own field-level authorization")


class CredentialProvider:
    def __init__(self):
        self.seen = []
    def resolve(self, context):
        self.seen.append(context)
        return "trusted-officer-credential"


class Console:
    def __init__(self):
        self.calls = []
    def snapshot(self):
        return {"incidents": [], "dispatchable_unit_profiles": [],
                "eligible_unit_count": 0, "field_activities": []}
    def render(self, snapshot):
        return "Saltwater dispatch board"
    def record_field_activity_arrival(self, **kwargs):
        self.calls.append(kwargs)
        return {"field_activity_id": kwargs["field_activity_id"], "status": "on_scene"}


class Application:
    def __init__(self):
        self.console = Console()


class OfficerCommandCompositionTests(unittest.TestCase):
    def setUp(self):
        self.context = TrustedHostContext(
            "host-owned-officer-session",
            datetime.now(timezone.utc) + timedelta(minutes=10),
        )
        self.session = ActiveOfficerSession()
        self.verifier = Verifier(self.session)
        self.provider = CredentialProvider()
        self.application = Application()
        self.factory_calls = []

        def application_factory(connect, authorization, principal_id, credential):
            self.factory_calls.append((principal_id, credential))
            return self.application

        self.runtime = OfficerCommandRuntime(
            lambda: None, self.verifier, Authorization(),
            application_factory=application_factory,
        )
        self.adapter = TrustedOfficerHostAdapter(self.provider, self.runtime)

    def test_chatgpt_tool_to_trusted_host_to_verified_officer_dispatch(self):
        result = handle_officer_command(
            {"command_text": "dispatch", "request_reference": "integration-001"},
            self.context,
            self.adapter,
        )
        self.assertEqual(result, {"ok": True, "message": "Saltwater dispatch board"})
        self.assertEqual(self.provider.seen, [self.context])
        self.assertEqual(self.verifier.seen, ["trusted-officer-credential"])
        self.assertEqual(self.factory_calls, [
            (self.session.principal_id, "trusted-officer-credential")
        ])

    def test_chatgpt_tool_patrol_command_reaches_authorised_console_method(self):
        activity_id = uuid4()
        command = (
            f"patrol arrive field_activity_id={activity_id} "
            "location_ref=SWGEO-TEST-STATION reason=arrived "
            "source_ref=radio idempotency_key=integration-arrival-001 effective_tick=18"
        )
        result = handle_officer_command(
            {"command_text": command}, self.context, self.adapter
        )
        self.assertTrue(result["ok"], result)
        self.assertIn("Patrol arrival recorded", result["message"])
        self.assertEqual(len(self.application.console.calls), 1)
        self.assertEqual(self.application.console.calls[0], {
            "field_activity_id": activity_id,
            "location_ref": "SWGEO-TEST-STATION",
            "reason": "arrived",
            "source_ref": "radio",
            "idempotency_key": "integration-arrival-001",
            "effective_tick": 18,
        })
        self.assertEqual(self.factory_calls[0][0], self.session.principal_id)

    def test_forged_tool_identity_never_reaches_host_or_runtime(self):
        result = handle_officer_command(
            {"command_text": "dispatch", "principal_id": str(uuid4())},
            self.context,
            self.adapter,
        )
        self.assertFalse(result["ok"])
        self.assertEqual(self.provider.seen, [])
        self.assertEqual(self.verifier.seen, [])
        self.assertEqual(self.factory_calls, [])


if __name__ == "__main__":
    unittest.main()
