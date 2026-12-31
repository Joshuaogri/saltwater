"""PKG-005 authenticated player context and command runtime tests."""
import unittest
from types import SimpleNamespace
from dataclasses import replace
from datetime import datetime, timedelta, timezone
from unittest.mock import Mock, patch
from uuid import uuid4

from runtime.player_command_runtime import (
    PlayerContextError,
    PostgresPlayerCommandRuntime,
    PostgresPlayerContextResolver,
)
from runtime.player_interface import CommandResult
from runtime.security import (
    AuthorizationService,
    InMemoryAuditSink,
    PrincipalKind,
    PrincipalStatus,
    SessionStatus,
    VerifiedSession,
)


class FakeCursor:
    def __init__(self, rows):
        self.rows = rows
        self.sql = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, sql, params=()):
        self.sql, self.params = sql, params

    def fetchall(self):
        return self.rows


class FakeConnection:
    def __init__(self, cursor):
        self.value = cursor

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self.value


class FakeVerifier:
    def __init__(self, session):
        self.session = session
        self.credentials = []

    def verify(self, credential):
        self.credentials.append(credential)
        return self.session


def make_session(kind=PrincipalKind.PLAYER, status=SessionStatus.ACTIVE):
    now = datetime.now(timezone.utc)
    return VerifiedSession(
        session_id=uuid4(),
        principal_id=uuid4(),
        principal_kind=kind,
        principal_status=PrincipalStatus.ACTIVE,
        session_status=status,
        issued_at=now - timedelta(minutes=1),
        expires_at=now + timedelta(hours=1),
        active_person_id=712,
        policy_version="test-policy",
    )


class PlayerContextResolverTests(unittest.TestCase):
    def test_resolves_database_profile_and_latest_career(self):
        player_id, career_id = uuid4(), uuid4()
        cursor = FakeCursor([(
            player_id, 712, 712, "Database Name", career_id,
            "recruit", "active", "active",
        )])
        resolver = PostgresPlayerContextResolver(lambda: FakeConnection(cursor))

        result = resolver.resolve(uuid4(), 712)

        self.assertEqual(result.profile.player_id, str(player_id))
        self.assertEqual(result.profile.display_name, "Database Name")
        self.assertEqual(result.profile.officer_person_id, 712)
        self.assertEqual(result.profile.career_id, str(career_id))
        self.assertEqual(result.profile.career_stage, "recruit")
        self.assertIn("sw_player.identity_binding", cursor.sql)
        self.assertIn("LEFT JOIN LATERAL", cursor.sql)

    def test_no_career_is_honestly_unassigned(self):
        player_id = uuid4()
        cursor = FakeCursor([(player_id, 712, 712, "New Player", None, None, None, None)])
        result = PostgresPlayerContextResolver(
            lambda: FakeConnection(cursor)
        ).resolve(uuid4(), 712)
        self.assertIsNone(result.profile.career_id)
        self.assertEqual(result.profile.career_stage, "not_started")

    def test_mismatch_missing_or_duplicate_binding_fails_closed(self):
        resolver = PostgresPlayerContextResolver(
            lambda: FakeConnection(FakeCursor([
                (uuid4(), 713, 713, "Wrong Person", None, None, None, None)
            ]))
        )
        with self.assertRaises(PlayerContextError):
            resolver.resolve(uuid4(), 712)

        for rows in ([], [
            (uuid4(), 712, 712, "One", None, None, None, None),
            (uuid4(), 712, 712, "Two", None, None, None, None),
        ]):
            resolver = PostgresPlayerContextResolver(
                lambda rows=rows: FakeConnection(FakeCursor(rows))
            )
            with self.assertRaises(PlayerContextError):
                resolver.resolve(uuid4(), 712)

    def test_principal_person_link_must_match_binding(self):
        cursor = FakeCursor([(uuid4(), 712, 713, "Mismatch", None, None, None, None)])
        with self.assertRaises(PlayerContextError):
            PostgresPlayerContextResolver(
                lambda: FakeConnection(cursor)
            ).resolve(uuid4(), 712)

    def test_ended_career_projects_former_status(self):
        cursor = FakeCursor([(
            uuid4(), 712, 712, "Former Player", uuid4(),
            "recruit", "ended", "separated",
        )])
        result = PostgresPlayerContextResolver(
            lambda: FakeConnection(cursor)
        ).resolve(uuid4(), 712)
        self.assertEqual(result.profile.career_stage, "former")


class PlayerCommandRuntimeTests(unittest.TestCase):
    def setUp(self):
        self.session = make_session()
        self.verifier = FakeVerifier(self.session)
        self.cursor = FakeCursor([(
            uuid4(), 712, 712, "Authoritative Name", None, None, None, None,
        )])
        self.connect = lambda: FakeConnection(self.cursor)
        self.authorization = AuthorizationService(
            self.verifier, InMemoryAuditSink(), ()
        )

    def test_runtime_builds_profile_from_database_and_uses_gateway(self):
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "profile")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ) as bind_gateway:
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization
            )
            result = runtime.execute("opaque-credential", "profile")

        self.assertTrue(result.ok)
        profile = create_app.call_args.args[1]
        self.assertEqual(profile.display_name, "Authoritative Name")
        self.assertEqual(profile.officer_person_id, 712)
        bind_gateway.assert_called_once()
        self.assertEqual(
            bind_gateway.call_args.args[2], self.session.principal_id
        )
        gateway.execute.assert_called_once_with("opaque-credential", "profile")


    def test_runtime_keeps_bp03_sleep_cycle_disabled_during_design_with_registered_event_guards(self):
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "profile")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization
            )
            result = runtime.execute("opaque-credential", "profile")

        self.assertTrue(result.ok)
        kwargs = create_app.call_args.kwargs
        self.assertFalse(kwargs["npc_action_bp03_sleep_cycle_enabled"])
        self.assertEqual(kwargs["npc_action_max_npcs_per_cycle"], 25)
        authorize_event = kwargs["event_authorizer"]
        self.assertTrue(callable(authorize_event))
        spec = SimpleNamespace(
            owner_domain="npc_actions",
            handler_key="npc.actions.execute",
            handler_version=1,
            event_codes=frozenset({"NPC_ACTION_REQUESTED"}),
            schema_versions=frozenset({1}),
        )
        work = SimpleNamespace(
            owner_domain="npc_actions",
            handler_key="npc.actions.execute",
            handler_version=1,
            event_code="NPC_ACTION_REQUESTED",
            schema_version=1,
            actor_ref="person:42",
            source_division="npc_action_catalogue",
        )
        self.assertTrue(authorize_event(work, spec))
        self.assertFalse(authorize_event(
            SimpleNamespace(**{**work.__dict__, "actor_ref": "player:42"}), spec
        ))
        self.assertFalse(authorize_event(
            SimpleNamespace(**{**work.__dict__, "event_code": "UNREGISTERED_EVENT"}), spec
        ))

    def test_authenticated_player_credential_is_scoped_into_bp36_bp12_adapters(self):
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "custody")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization
            )
            result = runtime.execute("opaque-credential", "custody list")

        self.assertTrue(result.ok)
        kwargs = create_app.call_args.kwargs
        profile = create_app.call_args.args[1]
        player_ref = f"player:{profile.player_id}"
        bp36_credential = kwargs["bp36_credential_for_player"]
        bp12_credential = kwargs["bp12_incident_credential_for_actor"]
        self.assertEqual(bp36_credential(player_ref), "opaque-credential")
        self.assertIsNone(bp36_credential("player:another-player"))
        self.assertEqual(bp12_credential(player_ref), "opaque-credential")
        self.assertIsNone(bp12_credential("npc-director:main"))
        self.assertIs(kwargs["bp12_incident_authorization"], self.authorization)
        self.assertEqual(kwargs["bp12_incident_principal_id"], self.session.principal_id)

    def test_authenticated_lookup_command_receives_lazy_shared_lookup_provider(self):
        lookup = Mock()
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "address results")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                bp04_lookup=lookup,
            )
            result = runtime.execute("opaque-credential", "find address Harbour Avenue")

        self.assertTrue(result.ok)
        provider = create_app.call_args.kwargs["bp04_lookup"]
        self.assertTrue(callable(provider))
        self.assertIs(provider(), lookup)
        gateway.execute.assert_called_once_with(
            "opaque-credential", "find address Harbour Avenue"
        )

    def test_backend_exception_text_is_not_written_to_host_logs(self):
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            side_effect=RuntimeError("postgres://secret-host/private-db password=hidden"),
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization
            )
            with self.assertLogs("runtime.player_command_runtime", level="ERROR") as captured:
                result = runtime.execute("opaque-credential", "profile")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Command unavailable.")
        logged = "\n".join(captured.output)
        self.assertIn("RuntimeError", logged)
        self.assertNotIn("secret-host", logged)
        self.assertNotIn("password=hidden", logged)

    def test_trusted_hidden_truth_revealer_is_passed_into_player_application(self):
        revealer = lambda player_id, case_id: "Hidden truth for " + player_id + " / " + case_id
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "Hidden truth")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                hidden_truth_revealer=revealer,
            )
            result = runtime.execute("opaque-credential", "bingo")
        self.assertTrue(result.ok)
        self.assertIs(create_app.call_args.kwargs["hidden_truth_revealer"], revealer)
        self.assertIs(create_app.call_args.kwargs["case_selection_store"], runtime._case_selection_store)
        self.assertEqual(
            create_app.call_args.kwargs["case_selection_key"],
            str(self.verifier.session.session_id),
        )
        gateway.execute.assert_called_once_with("opaque-credential", "bingo")

    def test_bp04_business_lifecycle_safe_provider_and_command_role_reach_application(self):
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "profile")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
            )
            runtime.execute("opaque-credential", "profile")
        kwargs = create_app.call_args.kwargs
        self.assertTrue(callable(kwargs["bp04_business_economy_signal_provider"]))
        self.assertIsNone(kwargs["bp04_business_economy_signal_provider"](world_tick=68))
        self.assertTrue(callable(kwargs["bp04_business_command_connect"]))

    def test_bp04_business_writer_connection_uses_only_game_command_role(self):
        class RoleConnection:
            def __init__(self):
                self.commands = []
                self.closed = False
            def execute(self, sql):
                self.commands.append(sql)
            def close(self):
                self.closed = True
        connection = RoleConnection()
        runtime = PostgresPlayerCommandRuntime(
            lambda: connection, self.verifier, self.authorization,
        )
        self.assertIs(runtime._bp04_business_command_connect(), connection)
        self.assertEqual(connection.commands, ["SET ROLE sw_game_command"])
        self.assertFalse(connection.closed)

    def test_trusted_npc_director_providers_reach_composed_player_application(self):
        proposal_provider = lambda tick: None
        context_provider = lambda investigation_id, npc_ref, tick: {}
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "profile")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                npc_investigation_proposal_provider=proposal_provider,
                npc_investigation_context_provider=context_provider,
            )
            runtime.execute("opaque-credential", "profile")
        self.assertIs(
            create_app.call_args.kwargs["npc_investigation_proposal_provider"],
            proposal_provider,
        )
        self.assertIs(
            create_app.call_args.kwargs["npc_investigation_context_provider"],
            context_provider,
        )

    def test_trusted_npc_task_action_provider_reaches_composed_player_application(self):
        proposal_provider = lambda tick: None
        context_provider = lambda investigation_id, npc_ref, tick: {}
        task_action_provider = lambda tick: None
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "profile")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                npc_investigation_proposal_provider=proposal_provider,
                npc_investigation_context_provider=context_provider,
                npc_investigation_task_action_provider=task_action_provider,
            )
            runtime.execute("opaque-credential", "profile")
        self.assertIs(
            create_app.call_args.kwargs["npc_investigation_task_action_provider"],
            task_action_provider,
        )

    def test_npc_task_action_provider_requires_assignment_and_context_providers(self):
        with self.assertRaises(TypeError):
            PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                npc_investigation_task_action_provider=lambda tick: None,
            )

    def test_trusted_npc_interview_responder_reaches_composed_player_application(self):
        responder = lambda record, npc_ref, kind, question, tick: {
            "content": "No comment.", "source_ref": "BP17:MEMORY-1",
            "known_source_refs": ("BP17:MEMORY-1",),
        }
        gateway = Mock()
        gateway.execute.return_value = CommandResult(True, "profile")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ) as create_app, patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                npc_interview_responder=responder,
            )
            runtime.execute("opaque-credential", "profile")
        self.assertIs(
            create_app.call_args.kwargs["npc_interview_responder"], responder,
        )

    def test_npc_interview_responder_must_be_trusted_callable(self):
        with self.assertRaises(TypeError):
            PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                npc_interview_responder={"content": "untrusted"},
            )

    def test_npc_director_proposal_and_context_providers_must_be_paired(self):
        with self.assertRaises(TypeError):
            PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization,
                npc_investigation_proposal_provider=lambda tick: None,
            )

    def test_revoked_session_is_still_sent_to_gateway_for_audited_denial(self):
        self.verifier.session = make_session(status=SessionStatus.REVOKED)
        gateway = Mock()
        gateway.execute.return_value = CommandResult(False, "Access denied.")
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application",
            return_value=object(),
        ), patch(
            "runtime.player_command_runtime.bind_authorized_player_commands",
            return_value=gateway,
        ):
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization
            )
            result = runtime.execute("revoked-credential", "profile")
        self.assertFalse(result.ok)
        gateway.execute.assert_called_once_with("revoked-credential", "profile")

    def test_non_player_principal_never_reaches_command_gateway(self):
        self.verifier.session = make_session(kind=PrincipalKind.OFFICER)
        with patch(
            "runtime.player_command_runtime.create_postgres_player_application"
        ) as create_app:
            runtime = PostgresPlayerCommandRuntime(
                self.connect, self.verifier, self.authorization
            )
            result = runtime.execute("officer-credential", "profile")
        self.assertFalse(result.ok)
        create_app.assert_not_called()

    def test_caller_cannot_supply_or_override_identity_context(self):
        runtime = PostgresPlayerCommandRuntime(
            self.connect, self.verifier, self.authorization
        )
        with self.assertRaises(TypeError):
            runtime.execute(
                "credential", "profile",
                principal_id=uuid4(), player_id=uuid4(), person_id=999,
            )

    def test_missing_session_or_person_link_fails_closed(self):
        self.verifier.session = None
        runtime = PostgresPlayerCommandRuntime(
            self.connect, self.verifier, self.authorization
        )
        self.assertFalse(runtime.execute("unknown", "profile").ok)

        self.verifier.session = make_session()
        self.verifier.session = replace(
            self.verifier.session, active_person_id=None
        )
        self.assertFalse(runtime.execute("no-person", "profile").ok)


if __name__ == "__main__":
    unittest.main()
