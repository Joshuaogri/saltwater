"""Composition and session-bound command gateway tests."""
import unittest
from types import SimpleNamespace
from unittest.mock import ANY, Mock, patch
from uuid import uuid4

from runtime.npc_dispatch_console import NPCDispatchConsole

from runtime.application import (
    PostgresPlayerApplication,
    bind_authorized_player_commands,
    create_postgres_player_application,
    create_postgres_dispatcher_application,
    PostgresDispatcherApplication,
)
from runtime.player_interface import CommandResult, PlayerProfile
from runtime.bp14_case_hidden_truth_revealer import PostgresCaseHiddenTruthRevealer
from runtime.security import AuthorizationService, PrincipalKind
from runtime.temporal import PostgresRuntimeTemporalClock
from runtime.bp07_service_year import PostgresServiceYearReader
from runtime.chief_selection_store import PostgresChiefSelectionStore
from runtime.bp05_chief_selection_cycle import PostgresChiefSelectionCycleService
from runtime.chief_appointment import PostgresChiefAppointmentService
from runtime.bp07_retirement import PostgresMandatoryRetirementService
from runtime.bp05_chief_term_scheduler import PostgresChiefTermScheduleRegistrar
from runtime.bp05_chief_renewal_decision import PostgresPlayerChiefRenewalService
from runtime.bp07_retirement_scheduler import RetirementTickCoordinator
from runtime.bp11_readiness_adapters import PostgresBP11Readiness
from runtime.bp11_recovery import PostgresBP11RecoveryReader
from runtime.simulation_director import SimulationDirector
from runtime.bp33_civilian_roster_postgres import create_postgres_bp33_civilian_roster_plan_provider
from runtime.bp16_npc_task_result_service import PostgresBP16NPCTaskResultService
from runtime.event_engine import HandlerSpec, HandlerReceipt


class PostgresPlayerApplicationTests(unittest.TestCase):
    def setUp(self):
        patcher = patch(
            "runtime.application.register_bp08_roster_plan_schedule",
            return_value=(61, Mock()),
        )
        self.addCleanup(patcher.stop)
        self.bp08_roster_registration = patcher.start()

        npc_patcher = patch(
            "runtime.application.register_npc_patrol_decision_schedule",
            return_value=(62, Mock()),
        )
        self.addCleanup(npc_patcher.stop)
        self.npc_patrol_registration = npc_patcher.start()

        bp16_patcher = patch(
            "runtime.application.register_bp16_task_deadline_schedule",
            return_value=(63, Mock()),
        )
        self.addCleanup(bp16_patcher.stop)
        self.bp16_task_deadline_registration = bp16_patcher.start()

    def test_factory_rejects_legacy_in_memory_dispatch_console(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        legacy_console = object.__new__(NPCDispatchConsole)
        with self.assertRaisesRegex(ValueError, "in-memory NPC dispatch simulator is test-only"):
            create_postgres_player_application(
                lambda: None, profile, dispatch_console=legacy_console
            )

    def test_factory_wires_shared_connection_factory_and_domain_services(self):
        connect = lambda: None
        profile = PlayerProfile(
            "00000000-0000-4000-8000-000000000001",
            "Saltwater Player",
        )
        with patch("runtime.application.PostgresRuntimeStore") as store_type, patch(
            "runtime.application.PostgresRecruitmentService"
        ) as recruitment_type, patch(
            "runtime.application.RuntimeKernel"
        ) as kernel_type, patch(
            "runtime.application.PlayerCommandInterface"
        ) as commands_type, patch(
            "runtime.application.PostgresSessionLifecycle"
        ) as sessions_type, patch(
            "runtime.application.PostgresPlayerActivationService"
        ) as activation_type:
            store = store_type.return_value
            kernel = kernel_type.return_value
            recruitment = recruitment_type.return_value
            sessions = sessions_type.return_value
            activation = activation_type.return_value
            commands = commands_type.return_value
            result = create_postgres_player_application(connect, profile)

        self.assertIsInstance(result, PostgresPlayerApplication)
        self.assertIsInstance(result.npc_recovery_reader, PostgresBP11RecoveryReader)
        self.assertTrue(callable(result.restart_reconciliation_snapshot))
        store_type.assert_called_once_with(connect)
        kernel_type.assert_called_once_with(store)
        recruitment_type.assert_called_once_with(connect)
        sessions_type.assert_called_once_with(connect)
        activation_type.assert_called_once_with(connect, sessions)
        self.assertEqual(commands_type.call_args.args, (kernel, profile, recruitment, None))
        interview_store = commands_type.call_args.kwargs["interview_store"]
        self.assertEqual(
            interview_store._actor_ref,
            "npc-director:2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731",
        )
        # Without a trusted Director credential resolver, access fails closed.
        self.assertIs(
            interview_store._records._authorize(
                interview_store._actor_ref, "read", "record:test", "test"
            ),
            False,
        )
        surveillance_store = commands_type.call_args.kwargs["surveillance_store"]
        mailbox = commands_type.call_args.kwargs["bp41_mailbox"]
        self.assertIs(surveillance_store._records, interview_store._records)
        self.assertIs(mailbox._store, interview_store._records)
        self.assertIs(
            surveillance_store._records._authorize(
                interview_store._actor_ref, "read", "record:test", "test"
            ),
            False,
        )
        self.assertIsInstance(commands_type.call_args.kwargs["chief_renewal"], PostgresPlayerChiefRenewalService)
        self.assertIsInstance(commands_type.call_args.kwargs["chief_selection_cycle"], PostgresChiefSelectionCycleService)
        self.assertIsInstance(commands_type.call_args.kwargs["chief_appointment"], PostgresChiefAppointmentService)
        self.assertIs(result.kernel, kernel)
        self.assertIs(result.recruitment, recruitment)
        self.assertIs(result.sessions, sessions)
        self.assertIs(result.activation, activation)
        self.assertIs(result.commands, commands)
        self.assertEqual(result.npc_patrol_schedule_id, 62)
        self.assertIsNotNone(result.npc_patrol_schedule_handler)
        self.assertIsNotNone(result.npc_patrol_input_reader)
        self.assertTrue(callable(result.npc_patrol_input_reader._authorize_bp42))
        self.assertIsNotNone(result.npc_patrol_activity_executor)
        self.assertIsNotNone(result.npc_patrol_route_feasibility)
        self.npc_patrol_registration.assert_called_once()
        self.assertIsInstance(result.chief_renewal, PostgresPlayerChiefRenewalService)
        self.assertIsInstance(result.chief_renewal, PostgresPlayerChiefRenewalService)
        self.assertIsInstance(result.temporal_clock, PostgresRuntimeTemporalClock)
        self.assertIsInstance(result.service_years, PostgresServiceYearReader)
        self.assertIsInstance(result.chief_selection, PostgresChiefSelectionStore)
        self.assertIs(result.chief_selection._service_year_reader, result.service_years)
        self.assertIsInstance(result.chief_selection_cycle, PostgresChiefSelectionCycleService)
        self.assertIs(result.chief_selection_cycle._service_year_reader, result.service_years)
        self.assertIsInstance(result.chief_appointment, PostgresChiefAppointmentService)
        self.assertIs(result.chief_appointment._selection_store, result.chief_selection)
        self.assertIsInstance(result.mandatory_retirement, PostgresMandatoryRetirementService)
        self.assertIs(result.mandatory_retirement._service_year_reader, result.service_years)
        self.assertIsInstance(result.retirement_tick_coordinator, RetirementTickCoordinator)
        self.assertIsInstance(result.simulation_director, SimulationDirector)
        self.assertEqual(result.bp08_roster_schedule_id, 61)
        self.assertIsNotNone(result.bp08_roster_schedule_handler)
        self.bp08_roster_registration.assert_called_once()
        self.assertIsNone(result.event_engine)
        self.assertIs(result.retirement_tick_coordinator.director, result.simulation_director)
        self.assertIsInstance(result.chief_term_schedule_registrar, PostgresChiefTermScheduleRegistrar)
        self.assertIn("police", result.retirement_tick_coordinator.scheduler.handlers)
        self.assertIn("police_chief", result.retirement_tick_coordinator.scheduler.handlers)

    def test_factory_wires_bp33_roster_reader_to_restricted_read_connection(self):
        profile = PlayerProfile(
            "00000000-0000-4000-8000-000000000001", "Saltwater Player"
        )
        read_connect = Mock(name="bp33_restricted_read_connect")
        command_connect = Mock(name="bp33_restricted_command_connect")
        roster_store = Mock(name="bp33_roster_store")
        provider = Mock(name="bp33_archive_roster_provider")
        roster_supervisor = Mock(name="bp33_roster_supervisor")
        with patch(
            "runtime.application.PostgresCivilianRosterStore",
            return_value=roster_store,
        ) as roster_store_type, patch(
            "runtime.application.BP33CivilianRosterSupervisor",
            return_value=roster_supervisor,
        ) as roster_supervisor_type, patch(
            "runtime.application.create_postgres_bp33_civilian_roster_plan_provider",
            return_value=provider,
        ) as roster_provider_factory, patch(
            "runtime.application.create_postgres_bp33_civilian_employment_supervisor",
        ) as supervisor_factory, patch(
            "runtime.application.PlayerCommandInterface"
        ) as commands_type:
            result = create_postgres_player_application(
                lambda: None,
                profile,
                civilian_employment_read_connect=read_connect,
                civilian_employment_command_connect=command_connect,
            )

        roster_store_type.assert_any_call(read_connect)
        roster_store_type.assert_any_call(command_connect)
        roster_provider_factory.assert_called_once()
        self.assertIs(roster_provider_factory.call_args.args[0], read_connect)
        self.assertTrue(callable(roster_provider_factory.call_args.kwargs["bp04_lookup_provider"]))
        self.assertIs(roster_provider_factory.call_args.kwargs["bp04_lookup"], None)
        self.assertIs(commands_type.call_args.kwargs["civilian_roster_store"], roster_store)
        supervisor_factory.assert_called_once()
        self.assertIs(supervisor_factory.call_args.kwargs["read_connect"], read_connect)
        self.assertIs(supervisor_factory.call_args.kwargs["command_connect"], command_connect)
        self.assertTrue(callable(supervisor_factory.call_args.kwargs["bp04_lookup_provider"]))
        roster_supervisor_type.assert_called_once()
        self.assertIs(roster_supervisor_type.call_args.kwargs["next_roster"], provider)
        self.assertIs(result.simulation_director.civilian_roster_supervisor, roster_supervisor)
    def test_factory_composes_optional_bp33_npc_roster_supervisor(self):
        profile = PlayerProfile(
            "00000000-0000-4000-8000-000000000001", "Saltwater Player"
        )
        read_connect = Mock(name="bp33_restricted_read_connect")
        command_connect = Mock(name="bp33_restricted_command_connect")
        provider = create_postgres_bp33_civilian_roster_plan_provider(read_connect, bp04_lookup=Mock())
        employment_supervisor = Mock(name="bp33_employment_supervisor")
        roster_store = Mock(name="bp33_roster_command_store")
        roster_supervisor = Mock(name="bp33_roster_supervisor")
        with patch(
            "runtime.application.PostgresCivilianRosterStore",
            return_value=roster_store,
        ) as store_type, patch(
            "runtime.application.BP33CivilianRosterSupervisor",
            return_value=roster_supervisor,
        ) as roster_supervisor_type, patch(
            "runtime.application.create_postgres_bp33_civilian_employment_supervisor",
            return_value=employment_supervisor,
        ), patch("runtime.application.PlayerCommandInterface"):
            result = create_postgres_player_application(
                lambda: None,
                profile,
                civilian_employment_read_connect=read_connect,
                civilian_employment_command_connect=command_connect,
                civilian_roster_plan_provider=provider,
            )

        store_type.assert_any_call(read_connect)
        store_type.assert_any_call(command_connect)
        roster_supervisor_type.assert_called_once()
        self.assertIs(
            roster_supervisor_type.call_args.kwargs["roster_store"], roster_store
        )
        self.assertIs(
            roster_supervisor_type.call_args.kwargs["next_roster"], provider
        )
        self.assertTrue(callable(roster_supervisor_type.call_args.kwargs["next_roster"]))
        self.assertIs(
            result.simulation_director.civilian_roster_supervisor,
            roster_supervisor,
        )

    def test_factory_rejects_bp33_roster_provider_without_read_connection(self):
        profile = PlayerProfile(
            "00000000-0000-4000-8000-000000000001", "Saltwater Player"
        )
        with self.assertRaisesRegex(ValueError, "require civilian_employment_read_connect"):
            create_postgres_player_application(
                lambda: None, profile,
                civilian_roster_plan_provider=lambda **kwargs: None,
            )

    def test_factory_composes_bp19_npc_source_gate_from_bp03_and_director_policy(self):
        profile = PlayerProfile(
            "00000000-0000-4000-8000-000000000001", "Saltwater Player"
        )
        connect = lambda: None
        resolve_person = lambda npc_ref: 42 if npc_ref == "npc:person-42" else None
        bp42_authorize = Mock(name="bp42_authorize")
        source_authorizer = Mock(name="bp03_source_authorizer", return_value=True)

        with patch(
            "runtime.application.create_bp36_postgres_authorizer",
            return_value=bp42_authorize,
        ) as bp36_factory, patch(
            "runtime.application.create_bp03_npc_source_authorizer",
            return_value=source_authorizer,
        ) as bp03_factory, patch(
            "runtime.application.PlayerCommandInterface"
        ) as commands_type:
            create_postgres_player_application(
                connect,
                profile,
                bp36_credential_for_npc_director=lambda actor_ref: "opaque-director-credential",
                bp03_person_id_for_npc=resolve_person,
            )

        bp36_factory.assert_called_once()
        self.assertIs(bp36_factory.call_args.args[0], connect)
        self.assertTrue(callable(bp36_factory.call_args.args[1]))
        self.assertIs(
            bp36_factory.call_args.args[1]("player:00000000-0000-4000-8000-000000000001"),
            None,
        )
        self.assertEqual(
            bp36_factory.call_args.args[2]("npc-director:2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731"),
            "opaque-director-credential",
        )
        bp03_factory.assert_called_once()
        self.assertIs(bp03_factory.call_args.args[0], connect)
        source_authorize = bp03_factory.call_args.args[1]
        self.assertTrue(callable(source_authorize))
        self.assertIsNot(source_authorize, bp42_authorize)
        self.assertIs(bp03_factory.call_args.args[2], resolve_person)
        self.assertEqual(
            bp03_factory.call_args.kwargs["director_actor_ref"],
            "npc-director:2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731",
        )
        # BP19 source reads are restricted to the canonical in-game Director;
        # players and other NPC directors fail closed before policy evaluation.
        self.assertFalse(source_authorize(
            "player", "npc-director:2df0d0a7-20f6-5c92-ae0a-bd5f98f3e731",
            "record.read", "npc-knowledge:*", "npc_interview",
        ))
        self.assertFalse(source_authorize(
            "npc_director", "npc-director:unauthorised",
            "record.read", "npc-knowledge:*", "npc_interview",
        ))
        self.assertIs(
            commands_type.call_args.kwargs["npc_source_authorizer"],
            source_authorizer,
        )

    def test_factory_reuses_bp36_player_authorization_for_bp41_mailbox(self):
        profile = PlayerProfile(
            "00000000-0000-4000-8000-000000000001", "Saltwater Player"
        )
        player_ref = "player:00000000-0000-4000-8000-000000000001"
        bp42_authorize = Mock(name="bp42_authorize", return_value=True)
        credential_resolver = lambda actor_ref: "opaque-player-credential"

        with patch(
            "runtime.application.create_bp36_postgres_authorizer",
            return_value=bp42_authorize,
        ), patch("runtime.application.PlayerCommandInterface") as commands_type:
            create_postgres_player_application(
                lambda: None,
                profile,
                bp36_credential_for_player=credential_resolver,
            )

        mailbox = commands_type.call_args.kwargs["bp41_mailbox"]
        self.assertTrue(callable(mailbox._authorize))
        self.assertTrue(mailbox._authorize(
            player_ref, "mailbox.read", "message:123", "mailbox_access"
        ))
        bp42_authorize.assert_any_call(
            "player", player_ref, "mailbox.read", "message:123", "mailbox_access"
        )

    def test_factory_defaults_bp19_npc_source_gate_to_deny(self):
        profile = PlayerProfile(
            "00000000-0000-4000-8000-000000000001", "Saltwater Player"
        )
        with patch("runtime.application.PlayerCommandInterface") as commands_type:
            create_postgres_player_application(lambda: None, profile)
        gate = commands_type.call_args.kwargs["npc_source_authorizer"]
        self.assertIs(gate("npc:person-42", "SW-INFO:PUBLIC-01", 1), False)

    def test_factory_wires_bp33_civilian_supervisor_to_shared_director(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        class Supervisor:
            def run_cycle(self, *, world_tick):
                return {"status": "idle", "world_tick": world_tick}
        supervisor = Supervisor()
        result = create_postgres_player_application(
            lambda: None, profile,
            civilian_employment_supervisor=supervisor,
        )
        self.assertIs(result.civilian_employment_supervisor, supervisor)
        self.assertIs(
            result.simulation_director.civilian_employment_supervisor,
            supervisor,
        )

    def test_factory_rejects_invalid_bp33_civilian_supervisor(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        with self.assertRaisesRegex(TypeError, "civilian_employment_supervisor"):
            create_postgres_player_application(
                lambda: None, profile,
                civilian_employment_supervisor=object(),
            )

    def test_factory_composes_bp16_npc_assignment_start_and_result_lifecycle(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        connect = lambda: None
        assignment_proposals = lambda tick: None
        context_provider = lambda investigation_id, npc_ref, tick: {
            "personnel_id": "PERS-NPC", "capabilities": (),
            "authorities": (), "known_source_refs": (),
            "simulation_paused": False,
        }
        task_action_proposals = lambda tick: None
        result = create_postgres_player_application(
            connect, profile,
            npc_investigation_proposal_provider=assignment_proposals,
            npc_investigation_context_provider=context_provider,
            npc_investigation_task_action_provider=task_action_proposals,
        )
        self.assertIsInstance(
            result.npc_investigation_task_service,
            PostgresBP16NPCTaskResultService,
        )
        self.assertIsNotNone(result.npc_investigation_supervisor)
        self.assertIs(
            result.npc_investigation_supervisor._task_service,
            result.npc_investigation_task_service,
        )
        self.assertIs(
            result.npc_investigation_supervisor._next_task_action,
            task_action_proposals,
        )
        self.assertIs(
            result.simulation_director.investigation_supervisor,
            result.npc_investigation_supervisor,
        )

    def test_factory_rejects_task_action_provider_without_assignment_and_context(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        with self.assertRaisesRegex(ValueError, "requires the assignment and context providers"):
            create_postgres_player_application(
                lambda: None, profile,
                npc_investigation_task_action_provider=lambda tick: None,
            )

    def test_factory_registers_npc_deployment_progression_on_shared_scheduler(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        lifecycle = Mock()
        handler = Mock()
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel") as kernel_type, patch(
            "runtime.application.PlayerCommandInterface"
        ), patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ), patch(
            "runtime.application.register_npc_deployment_progression_schedule",
            return_value=(42, handler),
        ) as register:
            result = create_postgres_player_application(
                connect, profile,
                npc_deployment_lifecycle=lifecycle,
                npc_deployment_credential="trusted-npc-officer-session",
            )
        scheduler = register.call_args.args[0]
        self.assertIs(scheduler.kernel, kernel_type.return_value)
        register.assert_called_once_with(
            scheduler, connect, lifecycle, "trusted-npc-officer-session"
        )
        self.assertEqual(result.npc_deployment_progression_schedule_id, 42)
        self.assertIs(result.npc_deployment_progression_schedule_handler, handler)
        self.assertIs(result.simulation_director.scheduler, scheduler)
        self.assertIs(result.retirement_tick_coordinator.director, result.simulation_director)

    def test_factory_composes_both_npc_dispatch_schedules_from_npc_director_service_identity(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        authorization = Mock(spec=AuthorizationService)
        officer_id = uuid4()
        credential = "trusted-npc-director-session"
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel") as kernel_type, patch(
            "runtime.application.PlayerCommandInterface"
        ), patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ), patch("runtime.application.PostgresDeploymentPort") as port_type, patch(
            "runtime.application.PostgresDispatchLifecycle"
        ) as lifecycle_type, patch(
            "runtime.application.PostgresDispatchCreationService"
        ) as creation_type, patch(
            "runtime.application.PostgresAutomaticDispatchAssignmentService"
        ) as assignment_type, patch(
            "runtime.application.register_npc_dispatch_assignment_schedule",
            return_value=(51, Mock()),
        ) as assignment_register, patch(
            "runtime.application.register_npc_deployment_progression_schedule",
            return_value=(52, Mock()),
        ) as progression_register:
            result = create_postgres_player_application(
                connect, profile,
                npc_dispatch_authorization=authorization,
                npc_dispatch_principal_id=officer_id,
                npc_dispatch_principal_credential=credential,
            )
        port_type.assert_called_once_with(connect)
        lifecycle_type.assert_called_once_with(authorization, officer_id, port_type.return_value, principal_kind=PrincipalKind.SERVICE)
        creation_type.assert_called_once_with(authorization, officer_id, port_type.return_value, principal_kind=PrincipalKind.SERVICE)
        assignment_type.assert_called_once_with(
            connect, authorization, officer_id, creation_type.return_value,
            route_feasibility=ANY, principal_kind=PrincipalKind.SERVICE,
        )
        scheduler = assignment_register.call_args.args[0]
        self.assertIs(scheduler.kernel, kernel_type.return_value)
        assignment_register.assert_called_once_with(
            scheduler, connect, assignment_type.return_value, credential
        )
        progression_register.assert_called_once_with(
            scheduler, connect, lifecycle_type.return_value, credential
        )
        self.assertEqual(result.npc_dispatch_schedule_id, 51)
        self.assertEqual(result.npc_deployment_progression_schedule_id, 52)
        self.assertIs(result.npc_dispatch_assignment_service, assignment_type.return_value)
        self.assertIs(result.npc_dispatch_lifecycle, lifecycle_type.return_value)
        self.assertIs(result.simulation_director.scheduler, scheduler)

    def test_factory_requires_complete_trusted_npc_service_binding(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        with self.assertRaises(ValueError):
            create_postgres_player_application(
                lambda: None, profile,
                npc_dispatch_authorization=Mock(spec=AuthorizationService),
                npc_dispatch_principal_id=uuid4(),
            )
        with self.assertRaises(ValueError):
            create_postgres_player_application(
                lambda: None, profile,
                npc_dispatch_authorization=Mock(spec=AuthorizationService),
                npc_dispatch_principal_id=uuid4(),
                npc_dispatch_principal_credential="trusted-token",
                npc_deployment_lifecycle=Mock(),
                npc_deployment_credential="other-token",
            )

    def test_factory_requires_npc_deployment_lifecycle_and_credential_together(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        with self.assertRaises(ValueError):
            create_postgres_player_application(
                lambda: None, profile, npc_deployment_credential="trusted-token"
            )

    def test_factory_opt_in_wires_bp03_sleep_cycle_through_authorised_npc_supervisor(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        authorizer = lambda work, spec: True
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel") as kernel_type, patch(
            "runtime.application.PlayerCommandInterface"
        ), patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ), patch("runtime.application.PostgresBP03NPCActionEventWorkStore") as action_store_type, patch(
            "runtime.application.EventEngine"
        ) as engine_type, patch(
            "runtime.application.PostgresNPCActionPopulationReader"
        ) as population_reader_type, patch(
            "runtime.application.PostgresTemporalConfigurationStore"
        ) as temporal_store_type, patch(
            "runtime.application.PostgresRuntimeTemporalClock"
        ), patch(
            "runtime.application.PostgresBP03SleepCycleActivityHandler"
        ) as wake_handler_type, patch(
            "runtime.application.NPCActionSupervisor"
        ) as supervisor_type:
            engine_type.return_value.kernel = kernel_type.return_value
            supervisor_type.return_value.event_engine = engine_type.return_value
            supervisor_type.return_value.run_cycle = Mock()
            result = create_postgres_player_application(
                connect, profile, event_authorizer=authorizer,
                npc_action_bp03_sleep_cycle_enabled=True,
                npc_action_max_npcs_per_cycle=25,
            )

        self.assertEqual(result.simulation_director.max_events_per_cycle, 25)
        action_store_type.assert_called_once_with(connect)
        engine_type.assert_called_once_with(
            kernel_type.return_value, action_store_type.return_value, authorizer
        )
        population_reader_type.assert_called_once_with(connect)
        temporal_store_type.assert_called_once_with(connect)
        wake_handler_type.assert_called_once_with(
            connect, temporal_store_type.return_value,
            population_reader_type.return_value.read_activity_evidence,
        )
        args = supervisor_type.call_args.args
        self.assertIs(args[1], population_reader_type.return_value.provide)
        self.assertIs(args[2], wake_handler_type.return_value.check)
        self.assertIs(args[3], wake_handler_type.return_value.execute)
        self.assertIs(result.npc_action_population_reader, population_reader_type.return_value)
        self.assertIs(result.simulation_director.npc_action_supervisor, supervisor_type.return_value)

    def test_factory_wires_bp35_event_engine_only_with_trusted_authorizer(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        authorizer = lambda work, spec: True
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel") as kernel_type, patch(
            "runtime.application.PlayerCommandInterface"
        ), patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ), patch("runtime.application.PostgresEventWorkStore") as event_store_type, patch(
            "runtime.application.EventEngine"
        ) as engine_type:
            engine_type.return_value.kernel = kernel_type.return_value
            result = create_postgres_player_application(
                connect, profile, event_authorizer=authorizer
            )
        event_store_type.assert_called_once_with(connect)
        engine_type.assert_called_once_with(
            kernel_type.return_value, event_store_type.return_value, authorizer
        )
        self.assertIs(result.event_engine, engine_type.return_value)
        self.assertIsInstance(result.simulation_director, SimulationDirector)
        self.assertIs(result.simulation_director.event_engine, result.event_engine)
        self.assertIsNone(result.npc_action_game_state_store)
        self.assertIsNotNone(result.simulation_director.npc_action_supervisor)
        self.assertEqual(
            len(result.simulation_director.npc_action_supervisor.extension_action_by_id),
            2000,
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[0].args[0].handler_key,
            "bp08:deployment:transition",
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[1].args[0].handler_key,
            "sw_police.organisation_command_handover_effective",
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[2].args[0].handler_key,
            "bp10:field-activity:handover",
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[3].args[0].handler_key,
            "bp12:incident:created",
        )
        self.assertGreaterEqual(result.event_handler_count, 5)

    def test_factory_registers_blueprint_owned_event_handlers(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        authorizer = lambda work, spec: True
        handler = HandlerSpec(
            owner_domain="police",
            handler_key="bp08:npc-roster-event",
            handler_version=1,
            event_codes=frozenset({"NPC_ROSTER_DUE"}),
            schema_versions=frozenset({1}),
            permission_action="execute_npc_roster",
            handle=lambda work, tick: HandlerReceipt(True, outcome_ref="roster:1"),
        )
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel") as kernel_type, patch(
            "runtime.application.PlayerCommandInterface"
        ), patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ), patch("runtime.application.PostgresEventWorkStore") as event_store_type, patch(
            "runtime.application.EventEngine"
        ) as engine_type:
            engine_type.return_value.kernel = kernel_type.return_value
            result = create_postgres_player_application(
                lambda: None, profile, event_authorizer=authorizer,
                event_handlers=(handler,),
            )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[0].args[0].handler_key,
            "bp08:deployment:transition",
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[1].args[0].handler_key,
            "sw_police.organisation_command_handover_effective",
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[2].args[0].handler_key,
            "bp10:field-activity:handover",
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[3].args[0].handler_key,
            "bp12:incident:created",
        )
        self.assertEqual(
            engine_type.return_value.register.call_args_list[4].args[0].handler_key,
            "bp15:case:owner:assigned",
        )
        registered_handlers = [
            call.args[0] for call in engine_type.return_value.register.call_args_list
        ]
        self.assertIn(handler, registered_handlers)
        self.assertGreaterEqual(result.event_handler_count, 5)

    def test_factory_requires_authorizer_for_event_handlers(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        handler = HandlerSpec(
            owner_domain="police", handler_key="bp08:npc-roster-event",
            handler_version=1, event_codes=frozenset({"NPC_ROSTER_DUE"}),
            schema_versions=frozenset({1}), permission_action="execute_npc_roster",
            handle=lambda work, tick: HandlerReceipt(True, outcome_ref="roster:1"),
        )
        with self.assertRaises(ValueError):
            create_postgres_player_application(
                lambda: None, profile, event_handlers=(handler,),
            )

    def test_factory_rejects_non_callable_event_authorizer(self):
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        with self.assertRaises(TypeError):
            create_postgres_player_application(
                lambda: None, profile, event_authorizer=object()
            )

    def test_factory_composes_case_scoped_postgres_revealer_by_default(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        source_authorizer = lambda npc_ref, source_ref, tick: True
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel"), patch(
            "runtime.application.PlayerCommandInterface"
        ) as commands_type, patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ):
            create_postgres_player_application(
                connect, profile, npc_source_authorizer=source_authorizer
            )
        provider = commands_type.call_args.kwargs["hidden_truth_revealer"]
        self.assertIsInstance(provider, PostgresCaseHiddenTruthRevealer)

    def test_factory_can_inject_trusted_hidden_truth_revealer(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        revealer = lambda player_id, case_id: "Truth for " + player_id + " / " + case_id
        source_authorizer = lambda npc_ref, source_ref, tick: True
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel"), patch(
            "runtime.application.PlayerCommandInterface"
        ) as commands_type, patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ):
            create_postgres_player_application(connect, profile, hidden_truth_revealer=revealer,
                                            npc_source_authorizer=source_authorizer)
        self.assertIs(commands_type.call_args.kwargs["hidden_truth_revealer"], revealer)
        self.assertIs(commands_type.call_args.kwargs["npc_source_authorizer"], source_authorizer)

    def test_factory_can_inject_trusted_durable_dispatch_console(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        class DispatchConsole:
            def execute(self, arguments=()):
                return "Durable dispatch"
        console = DispatchConsole()
        with patch("runtime.application.PostgresRuntimeStore"), patch(
            "runtime.application.PostgresRecruitmentService"
        ), patch("runtime.application.RuntimeKernel"), patch(
            "runtime.application.PlayerCommandInterface"
        ) as commands_type, patch("runtime.application.PostgresSessionLifecycle"), patch(
            "runtime.application.PostgresPlayerActivationService"
        ):
            create_postgres_player_application(
                connect, profile, dispatch_console=console
            )
        self.assertIs(commands_type.call_args.kwargs["dispatch_console"], console)

    def test_factory_rejects_dispatch_console_without_execute(self):
        connect = lambda: None
        profile = PlayerProfile("00000000-0000-4000-8000-000000000001", "Player")
        with self.assertRaises(TypeError):
            create_postgres_player_application(connect, profile, dispatch_console=object())

    def test_dispatcher_factory_composes_authorised_bp10_feed_and_bp08_lifecycle(self):
        from contextlib import ExitStack
        connect = lambda: None
        authorization = Mock(spec=AuthorizationService)
        principal_id = uuid4()
        targets = [
            "runtime.application.PostgresFieldActivityReadPort",
            "runtime.application.PostgresFieldActivityMovementReadPort",
            "runtime.application.PostgresAuthorisedFieldActivityMovementReader",
            "runtime.application.PostgresFieldActivityObservationReadPort",
            "runtime.application.PostgresAuthorisedFieldActivityObservationReader",
            "runtime.application.PostgresFieldActivityPort",
            "runtime.application.PostgresFieldActivityService",
            "runtime.application.PostgresAuthorisedFieldActivityReader",
            "runtime.application.PostgresDispatchBoard",
            "runtime.application.PostgresDeploymentPort",
            "runtime.application.PostgresDispatchLifecycle",
            "runtime.application.PostgresDispatchCreationService",
            "runtime.application.PostgresAutomaticDispatchAssignmentService",
            "runtime.application.PostgresDispatcherConsole",
        ]
        with ExitStack() as stack:
            mocks = [stack.enter_context(patch(target)) for target in targets]
            result = create_postgres_dispatcher_application(
                connect, authorization, principal_id, "trusted-officer-session"
            )
        port, movement_port, movement_reader, observation_port, observation_reader, command_port, command_service, reader, board, deployment, lifecycle, creation, assignment, console = mocks
        self.assertIsInstance(result, PostgresDispatcherApplication)
        port.assert_called_once_with(connect)
        movement_port.assert_called_once_with(connect)
        movement_reader.assert_called_once_with(movement_port.return_value, authorization, principal_id)
        observation_port.assert_called_once_with(connect)
        observation_reader.assert_called_once_with(observation_port.return_value, authorization, principal_id)
        command_port.assert_called_once_with(connect)
        command_service.assert_called_once_with(authorization, principal_id, command_port.return_value)
        reader.assert_called_once_with(port.return_value, authorization, principal_id)
        board.assert_called_once_with(connect, authorization, principal_id,
                                      field_activity_reader=reader.return_value)
        deployment.assert_called_once_with(connect)
        lifecycle.assert_called_once_with(authorization, principal_id, deployment.return_value)
        creation.assert_called_once_with(authorization, principal_id, deployment.return_value)
        assignment.assert_called_once_with(
            connect, authorization, principal_id, creation.return_value,
            route_feasibility=ANY,
        )
        console.assert_called_once_with(
            board.return_value, lifecycle.return_value, "trusted-officer-session",
            field_activity_service=command_service.return_value,
            field_activity_movement_reader=movement_reader.return_value,
            field_activity_observation_reader=observation_reader.return_value,
            field_activity_reader=reader.return_value,
            field_activity_operations_reader=result.field_activity_operations_reader,
            patrol_route_executor=result.patrol_route_executor,
            assignment_service=assignment.return_value,
            deployment_port=deployment.return_value,
            tick_reader=deployment.return_value.current_tick,
        )
        self.assertIs(result.field_activity_reader, reader.return_value)
        self.assertIs(result.field_activity_port, command_port.return_value)
        self.assertIs(result.field_activity_service, command_service.return_value)
        self.assertIs(result.field_activity_movement_reader, movement_reader.return_value)
        self.assertIs(result.field_activity_observation_reader, observation_reader.return_value)
        self.assertIs(result.assignment_service, assignment.return_value)
        self.assertIsNotNone(result.communications_console)
        self.assertTrue(callable(result.communications_console.open_operator_console))

    def test_dispatcher_factory_wires_live_bp11_readiness_without_opening_database(self):
        authorization = Mock(spec=AuthorizationService)
        result = create_postgres_dispatcher_application(
            lambda: self.fail("composition must remain lazy"),
            authorization, uuid4(), "trusted-officer-session",
        )
        provider = result.communications_console._messages._channel_readiness
        self.assertIsInstance(provider, PostgresBP11Readiness)
        self.assertIs(result.communications_console._messages._service_registry, provider)
        self.assertIs(result.communications_console._operator_sessions._operator_capacity, provider)


    def test_dispatcher_factory_composes_bp11_communications_when_owner_providers_exist(self):
        class ChannelReadiness:
            def assert_channel_ready(self, channel_ref, **kwargs):
                return True
            def assert_recipient_configured(self, recipient_ref, **kwargs):
                return True

        class ServiceRegistry:
            def assert_service_available(self, service_ref, **kwargs):
                return True

        class OperatorCapacity:
            def assert_action_available(self, actor_ref, **kwargs):
                return True

            def assert_console_available(self, console_ref, **kwargs):
                return True

            def assert_operator_can_sign_off(self, actor_ref, **kwargs):
                return True

        result = create_postgres_dispatcher_application(
            lambda: self.fail("composition must not open a database connection"),
            Mock(spec=AuthorizationService), uuid4(), "trusted-officer-session",
            channel_readiness=ChannelReadiness(),
            service_registry=ServiceRegistry(),
            operator_capacity=OperatorCapacity(),
        )
        self.assertIsNotNone(result.communications_console)
        self.assertTrue(callable(result.communications_console.receive_contact))
        self.assertTrue(callable(result.communications_console.send_message))
        self.assertTrue(callable(result.communications_console.record_callback_attempt))
        self.assertTrue(callable(result.communications_console.open_operator_console))
        self.assertTrue(callable(result.communications_console.resume_operator_console))
        self.assertTrue(callable(result.communications_console.close_operator_console))

    def test_dispatcher_factory_rejects_partial_bp11_provider_composition(self):
        with self.assertRaisesRegex(ValueError, "providers together"):
            create_postgres_dispatcher_application(
                lambda: self.fail("invalid composition must not open a database connection"),
                Mock(spec=AuthorizationService), uuid4(), "trusted-officer-session",
                channel_readiness=object(),
            )

    def test_dispatcher_factory_rejects_untrusted_inputs(self):
        with self.assertRaises(TypeError):
            create_postgres_dispatcher_application(None, Mock(spec=AuthorizationService), uuid4(), "token")
        with self.assertRaises(TypeError):
            create_postgres_dispatcher_application(lambda: None, object(), uuid4(), "token")
        with self.assertRaises(ValueError):
            create_postgres_dispatcher_application(lambda: None, Mock(spec=AuthorizationService), uuid4(), "")

    def test_factory_rejects_untrusted_or_invalid_inputs_before_wiring(self):
        with self.assertRaises(TypeError):
            create_postgres_player_application(None, PlayerProfile("p", "Player"))
        with self.assertRaises(TypeError):
            create_postgres_player_application(lambda: None, object())

    def test_gateway_authorizes_and_audits_before_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.execute.return_value = CommandResult(True, "status")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(
            allowed=True, principal_id=principal_id
        )
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(
            application, authorization, principal_id
        )

        result = gateway.execute("opaque-token", "status")

        self.assertTrue(result.ok)
        authorization.decide.assert_called_once_with(
            "opaque-token",
            action="player.command.status",
            resource=f"player:{commands.profile.player_id}",
            purpose="gameplay",
            expected_principal_id=principal_id,
        )
        commands.execute.assert_called_once_with("status")


    def test_gateway_requires_travel_specific_permission_before_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.execute.return_value = CommandResult(True, "ROAD TRAVEL STATUS")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(allowed=False, principal_id=principal_id)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)

        result = gateway.execute("opaque-token", "travel status")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        authorization.decide.assert_called_once_with(
            "opaque-token",
            action="player.command.travel",
            resource=f"player:{commands.profile.player_id}",
            purpose="gameplay",
            expected_principal_id=principal_id,
        )
        commands.execute.assert_not_called()

    def test_gateway_authorizes_property_lookup_before_player_interface_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.execute.return_value = CommandResult(True, "Address results")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(allowed=True, principal_id=principal_id)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)
        result = gateway.execute("opaque-token", "find address Harbour Avenue")
        self.assertTrue(result.ok)
        self.assertEqual(authorization.decide.call_count, 2)
        authorization.decide.assert_any_call(
            "opaque-token", action="player.command.find",
            resource=f"player:{commands.profile.player_id}", purpose="gameplay",
            expected_principal_id=principal_id,
        )
        authorization.decide.assert_any_call(
            "opaque-token", action="bp04.lookup.search.address",
            resource="bp04:address:search", purpose="player_property_lookup",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        commands.execute.assert_called_once_with("find address Harbour Avenue")

    def test_gateway_requires_entity_scoped_bp04_inspection_permission(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.execute.return_value = CommandResult(True, "Property details")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(allowed=True, principal_id=principal_id)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)

        result = gateway.execute("opaque-token", "inspect property SWPROP-1")

        self.assertTrue(result.ok)
        authorization.decide.assert_any_call(
            "opaque-token", action="bp04.lookup.inspect.property",
            resource="bp04:property:SWPROP-1", purpose="player_property_lookup",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        self.assertEqual(authorization.decide.call_count, 2)
        commands.execute.assert_called_once_with("inspect property SWPROP-1")

    def test_gateway_denies_bp04_lookup_without_scoped_permission_before_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.side_effect = [
            SimpleNamespace(allowed=True, principal_id=principal_id),
            SimpleNamespace(allowed=False, principal_id=principal_id, reason="default_deny"),
        ]
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)

        result = gateway.execute("opaque-token", "find business Harbour")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        self.assertEqual(authorization.decide.call_count, 2)
        commands.execute.assert_not_called()

    def test_gateway_requires_case_scoped_permission_for_show_and_assign(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.execute.return_value = CommandResult(True, "Case action")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(allowed=True, principal_id=principal_id)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)

        shown = gateway.execute("opaque-token", "case show CASE-100")
        assigned = gateway.execute(
            "opaque-token",
            'case assign CASE-100 - person:1 "approved reassignment" source-1 key-1',
        )

        self.assertTrue(shown.ok)
        self.assertTrue(assigned.ok)
        authorization.decide.assert_any_call(
            "opaque-token", action="bp15.case.read", resource="case:CASE-100",
            purpose="case_view", expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        authorization.decide.assert_any_call(
            "opaque-token", action="bp15.case.assign", resource="case:CASE-100",
            purpose="case_assignment", expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        self.assertEqual(authorization.decide.call_count, 4)
        self.assertEqual(commands.execute.call_count, 2)

    def test_gateway_denies_case_read_before_case_port_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.side_effect = [
            SimpleNamespace(allowed=True, principal_id=principal_id),
            SimpleNamespace(allowed=False, principal_id=principal_id, reason="default_deny"),
        ]
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)

        result = gateway.execute("opaque-token", "case show CASE-RESTRICTED")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        self.assertEqual(authorization.decide.call_count, 2)
        commands.execute.assert_not_called()

    def test_gateway_requires_separate_bp05_permissions_for_renewal_and_succession(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile("PLAYER-42", "Player")
        commands.execute.return_value = CommandResult(True, "Chief action")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(allowed=True, principal_id=principal_id)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)
        candidate_id = str(uuid4())

        commands_to_run = (
            "chief status",
            "chief accept",
            "chief selection",
            f"chief interview {candidate_id} 10 20 30 40 50 60",
            "chief appoint",
        )
        results = [gateway.execute("opaque-token", line) for line in commands_to_run]

        self.assertTrue(all(result.ok for result in results))
        authorization.decide.assert_any_call(
            "opaque-token", action="bp05.chief.renewal.read",
            resource="chief-renewal:player:PLAYER-42",
            purpose="chief_renewal_response",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        authorization.decide.assert_any_call(
            "opaque-token", action="bp05.chief.renewal.respond",
            resource="chief-renewal:player:PLAYER-42",
            purpose="chief_renewal_response",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        authorization.decide.assert_any_call(
            "opaque-token", action="bp05.chief.selection.open",
            resource="chief-selection:current", purpose="chief_succession",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        authorization.decide.assert_any_call(
            "opaque-token", action="bp05.chief.selection.assess",
            resource="chief-selection:current", purpose="chief_succession_assessment",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        authorization.decide.assert_any_call(
            "opaque-token", action="bp05.chief.selection.candidate.read",
            resource=f"personnel:{candidate_id}", purpose="chief_succession_assessment",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        authorization.decide.assert_any_call(
            "opaque-token", action="bp05.chief.selection.appoint",
            resource="chief-selection:current", purpose="chief_succession_appointment",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        self.assertEqual(commands.execute.call_count, 5)

    def test_gateway_denies_bp05_chief_succession_before_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile("PLAYER-42", "Player")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.side_effect = [
            SimpleNamespace(allowed=True, principal_id=principal_id),
            SimpleNamespace(allowed=False, principal_id=principal_id, reason="default_deny"),
        ]
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)

        result = gateway.execute("opaque-token", "chief appoint")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        self.assertEqual(authorization.decide.call_count, 2)
        commands.execute.assert_not_called()

    def test_gateway_denies_bp05_candidate_without_candidate_read_permission(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile("PLAYER-42", "Player")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.side_effect = [
            SimpleNamespace(allowed=True, principal_id=principal_id),
            SimpleNamespace(allowed=True, principal_id=principal_id),
            SimpleNamespace(allowed=False, principal_id=principal_id, reason="default_deny"),
        ]
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(),
            activation=object(), commands=commands,
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)
        candidate_id = str(uuid4())

        result = gateway.execute(
            "opaque-token", f"chief interview {candidate_id} 10 20 30 40 50 60"
        )

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        self.assertEqual(authorization.decide.call_count, 3)
        commands.execute.assert_not_called()

    def test_gateway_denies_invalid_session_or_wrong_principal_without_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(
            allowed=False, principal_id=uuid4(), reason="principal_mismatch"
        )
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(
            application, authorization, principal_id
        )

        result = gateway.execute("other-player-token", "recruit")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        commands.execute.assert_not_called()

    def test_gateway_rejects_malformed_empty_and_multi_argument_input(self):
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        authorization = Mock(spec=AuthorizationService)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(
            application, authorization, uuid4()
        )

        for line in ("", "   ", "status profile", 'status "unterminated'):
            with self.subTest(line=line):
                result = gateway.execute("token", line)
                self.assertFalse(result.ok)
                self.assertEqual(result.message, "Invalid command.")

        authorization.decide.assert_not_called()
        commands.execute.assert_not_called()

    def test_gateway_denies_unknown_commands_without_dispatch(self):
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        authorization = Mock(spec=AuthorizationService)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(
            application, authorization, uuid4()
        )

        result = gateway.execute("token", "reveal-secret")

        self.assertFalse(result.ok)
        authorization.decide.assert_not_called()
        commands.execute.assert_not_called()

    def test_gateway_bingo_uses_exact_reveal_authorization_before_dispatch(self):
        principal_id = uuid4()
        session_id = uuid4()

        class Commands:
            def __init__(self):
                self.profile = PlayerProfile(str(uuid4()), "Player")
                self.selected_case_id = "CASE-001"
                self.execute = Mock(return_value=CommandResult(True, "Hidden truth"))
                self.session_bound = None
                self.bound_sessions = []
                self.authorizer = None

            def bind_bp42_authorizer(self, authorize):
                self.authorizer = authorize
                return "authorization-token"

            def reset_bp42_authorizer(self, token):
                self.authorizer = None

            def bind_bp42_reveal_session(self, value):
                self.session_bound = value
                self.bound_sessions.append(value)
                return "session-token"

            def reset_bp42_reveal_session(self, token):
                self.session_bound = None

        commands = Commands()
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(
            allowed=True, principal_id=principal_id, session_id=session_id
        )
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)
        result = gateway.execute("opaque-token", "bingo")
        self.assertTrue(result.ok)
        authorization.decide.assert_called_once_with(
            "opaque-token", action="reveal_hidden_truth",
            resource="hidden_truth/case/CASE-001",
            purpose="player_requested_reveal", reveal_trigger="bingo",
            expected_principal_id=principal_id,
            expected_principal_kind=PrincipalKind.PLAYER,
        )
        self.assertEqual(commands.bound_sessions, [session_id])
        self.assertIsNone(commands.session_bound)
        self.assertIsNone(commands.authorizer)
        commands.execute.assert_called_once_with("bingo")

    def test_gateway_bingo_requires_verified_session_id_before_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.selected_case_id = "CASE-001"
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(
            allowed=True, principal_id=principal_id, session_id=None
        )
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)
        result = gateway.execute("opaque-token", "bingo")
        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        authorization.decide.assert_called_once()
        commands.execute.assert_not_called()

    def test_gateway_clears_old_case_selection_before_a_new_case_read(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.selected_case_id = "CASE-OLD"
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(allowed=False, principal_id=principal_id)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(application, authorization, principal_id)
        result = gateway.execute("opaque-token", "case show CASE-NEW")
        self.assertFalse(result.ok)
        commands.clear_selected_case.assert_called_once_with()
        commands.execute.assert_not_called()

    def test_gateway_bingo_requires_selected_case_before_authorization(self):
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.selected_case_id = None
        authorization = Mock(spec=AuthorizationService)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(application, authorization, uuid4())
        result = gateway.execute("opaque-token", "bingo")
        self.assertFalse(result.ok)
        self.assertIn("case show", result.message)
        authorization.decide.assert_not_called()
        commands.execute.assert_not_called()

    def test_gateway_rejects_non_exact_bingo_before_authorization(self):
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        authorization = Mock(spec=AuthorizationService)
        application = PostgresPlayerApplication(
            kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands
        )
        gateway = bind_authorized_player_commands(application, authorization, uuid4())
        for text in ("Bingo", " bingo", "bingo ", '"bingo"', "not bingo"):
            self.assertFalse(gateway.execute("opaque-token", text).ok)
        authorization.decide.assert_not_called()
        commands.execute.assert_not_called()

    def test_gateway_factory_rejects_untrusted_bindings(self):
        with self.assertRaises(TypeError):
            bind_authorized_player_commands(object(), Mock(), uuid4())

    def test_workspace_gateway_authorizes_before_dispatch(self):
        principal_id = uuid4()
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        commands.execute.return_value = CommandResult(True, "Current workspace: Cases")
        authorization = Mock(spec=AuthorizationService)
        authorization.decide.return_value = SimpleNamespace(allowed=True, principal_id=principal_id)
        application = PostgresPlayerApplication(kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands)
        gateway = bind_authorized_player_commands(application, authorization, principal_id)
        result = gateway.execute("opaque-token", "workspace cases")
        self.assertTrue(result.ok)
        authorization.decide.assert_called_once_with(
            "opaque-token", action="player.command.workspace",
            resource=f"player:{commands.profile.player_id}", purpose="gameplay",
            expected_principal_id=principal_id,
        )
        commands.execute.assert_called_once_with("workspace cases")

    def test_workspace_gateway_rejects_invalid_ids_before_authorization(self):
        commands = Mock()
        commands.profile = PlayerProfile(str(uuid4()), "Player")
        authorization = Mock(spec=AuthorizationService)
        application = PostgresPlayerApplication(kernel=object(), recruitment=object(), sessions=object(), activation=object(), commands=commands)
        gateway = bind_authorized_player_commands(application, authorization, uuid4())
        for line in ("workspace", "workspace cases extra", "workspace Cases", "workspace unknown", "workspace;quit"):
            self.assertFalse(gateway.execute("token", line).ok)
        authorization.decide.assert_not_called()
        commands.execute.assert_not_called()


if __name__ == "__main__":
    unittest.main()
