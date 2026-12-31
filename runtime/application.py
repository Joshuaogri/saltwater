"""Trusted composition root for the durable Saltwater player application.

This module wires existing PostgreSQL adapters; it does not open connections,
apply migrations, seed data, or change production configuration. Construct and
expose this object only inside a trusted server-side process.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Iterable, Mapping
from uuid import UUID

from runtime.kernel import PostgresRuntimeStore, RuntimeKernel
from runtime.player_interface import CommandResult, PlayerCommandInterface, PlayerProfile
from runtime.bp14_case_hidden_truth_revealer import PostgresCaseHiddenTruthRevealer
from runtime.bp09_crime_occurrence_service import PostgresCrimeOccurrencePersistenceService
from runtime.bp14_crime_generation_supervisor import BP14CrimeGenerationSupervisor
from runtime.recruitment import PostgresRecruitmentService
from runtime.postgres_sessions import PostgresSessionLifecycle
from runtime.player_activation import PostgresPlayerActivationService
from runtime.security import AuthorizationService, PrincipalKind
from runtime.player_commands import parse_player_command
from runtime.bp02_player_road_navigation import BP02PlayerRoadNavigation
from runtime.bp09_resource_service import PostgresPlayerResourceReadService
from runtime.bp02_player_road_travel import (
    PostgresPlayerRoadTravelReader, PostgresPlayerRoadTravelService,
)
from runtime.temporal import PostgresRuntimeTemporalClock, PostgresTemporalConfigurationStore
from runtime.bp07_service_year import PostgresServiceYearReader
from runtime.chief_selection_store import PostgresChiefSelectionStore
from runtime.bp05_chief_selection_cycle import PostgresChiefSelectionCycleService
from runtime.chief_appointment import PostgresChiefAppointmentService
from runtime.bp16_player_service import PostgresBP16PlayerService
from runtime.bp38_record_store import PostgresRecordStore
from runtime.bp34_finance_postgres import PostgresFinanceStore
from runtime.bp04_business_lifecycle_store import (
    BP04BusinessLifecycleService, PostgresBusinessLifecycleWriter,
)
from runtime.bp04_business_lifecycle_supervisor import BP04BusinessLifecycleSupervisor
from runtime.academy_recruitment import AcademyRecruitmentWorkflow, Bp32AcademyStaffDirectory
from runtime.postgres_academy_recruitment import (
    PostgresAcademyRecruitmentRepository, PostgresAcademyRecruitAppointment,
)
from runtime.academy_npc_decisions import (
    RuleBasedAcademyHRNPC, RuleBasedAcademyCommandantNPC,
)
from runtime.bp44_change_control_postgres import PostgresBP44ControlRegister
from runtime.bp42_game_access import (
    PostgresGameAccessAuditSink, NPC_DIRECTOR_AUDIT_PRINCIPAL_ID,
    GameActor, GameActorKind, create_bp42_game_access_record_authorizer,
)
from runtime.bp41_mailbox import BP41MailboxService, PostgresBP41PersonnelDirectory
from runtime.bp41_notifications_reporting import NotificationReportService
from runtime.bp41_report_producers import (
    BP41DailyInvestigationReportScheduleRegistrar,
    PostgresBP41InvestigationReportReader,
)
from runtime.postgres_case_port import PostgresCasePort
from runtime.bp19_interviews import PostgresInterviewStore
from runtime.bp19_npc_knowledge_context import (
    PostgresBP19NPCKnowledgeContext, PostgresBP03NPCPersonResolver,
    respond_from_known_facts,
)
from runtime.bp20_surveillance import PostgresSurveillanceStore
from runtime.bp21_intelligence_store import PostgresBP21IntelligenceStore
from runtime.bp22_crime_scene_store import PostgresBP22CrimeSceneStore
from runtime.bp23_evidence_store import PostgresBP23EvidenceStore
from runtime.bp24_forensic_store import PostgresBP24ForensicStore
from runtime.bp25_arrests_store import PostgresBP25ArrestStore
from runtime.bp26_custody_store import PostgresBP26CustodyStore, PostgresBP26CellProfileResolver, PostgresBP26NPCDirectorHandoverResolver, PostgresBP26PlacementRequirementsResolver
from runtime.bp29_execution_store import PostgresBP29ExecutionResolver
from runtime.bp27_legal_store import PostgresBP27LegalStore
from runtime.bp28_court_store import PostgresBP28CourtStore
from runtime.postgres_bp16_specialist_owner_port import PostgresBP16SpecialistOwnerPort
from runtime.postgres_bp16_specialist_workflow_service import PostgresBP16SpecialistWorkflowService
from runtime.postgres_investigation_port import (
    PostgresInvestigationPort, PostgresBP16LocationReferenceValidator,
)
from runtime.bp16_npc_readiness import PostgresBP16NPCReadinessReader
from runtime.bp16_npc_assignment_service import PostgresBP16NPCAssignmentService
from runtime.bp16_npc_task_result_service import PostgresBP16NPCTaskResultService
from runtime.bp16_npc_investigation_supervisor import BP16NPCInvestigationSupervisor
from runtime.postgres_bp30_authority import PostgresBP30AuthorityResolver
from runtime.bp05_chief_renewal_scheduler import (
    PostgresChiefRenewalAppointmentRegistrar,
    ChiefRenewalAppointmentScheduleHandler,
)
from runtime.bp05_chief_succession_scheduler import (
    PostgresChiefSuccessionCycleRegistrar,
    ChiefSuccessionCycleScheduleHandler,
)
from runtime.bp07_retirement import PostgresMandatoryRetirementService
from runtime.bp05_chief_renewal_decision import PostgresPlayerChiefRenewalService
from runtime.bp05_chief_term_scheduler import (
    ChiefTermRenewalOfferScheduleHandler,
    PostgresChiefTermScheduleRegistrar,
)
from runtime.bp07_retirement_scheduler import (
    MandatoryRetirementScheduleHandler,
    PostgresRetirementScheduleRegistrar,
    RetirementTickCoordinator,
)
from runtime.scheduling import PostgresScheduleStore, TickScheduler
from runtime.simulation_director import SimulationDirector
from runtime.npc_action_supervisor import NPCActionSubject, NPCActionSupervisor
from runtime.npc_action_catalogue import NPCActionDefinition
from runtime.npc_action_extension_catalogue import (
    NPCActionExtensionDefinition, NPC_ACTION_EXTENSIONS,
)
from runtime.npc_action_domain_handlers import (
    NPCActionExtensionRouter, PostgresNPCActionPolicePatrolHandler,
    PostgresNPCActionPoliceResponseHandler,
)
from runtime.npc_action_game_engine import (
    InMemoryNPCActionGameStateStore,
)
from runtime.postgres_npc_action_population import PostgresNPCActionPopulationReader
from runtime.npc_prerequisite_evaluator import EvidenceBackedNPCPrerequisiteEvaluator, NPCFact
from runtime.postgres_npc_action_evidence import PostgresNPCActionEvidenceReader
from runtime.bp03_npc_wake_up import PostgresBP03SleepCycleActivityHandler
from runtime.bp12_incident_operational_events import PostgresIncidentCommandHandoverWriter
from runtime.bp12_incident_service import PostgresIncidentService
from runtime.bp12_incident_created_handler import (
    PostgresIncidentCreatedReader, bp12_incident_created_handler_spec,
)
from runtime.bp15_case_owner_assigned_handler import (
    PostgresCaseOwnerAssignedReader, bp15_case_owner_assigned_handler_spec,
)
from runtime.bp05_chief_term_lifecycle_handler import (
    PostgresChiefTermLifecycleReader, bp05_chief_term_lifecycle_handler_spec,
)
from runtime.bp16_task_deadline_notifications import (
    PostgresBP16TaskDeadlineReader, bp16_task_overdue_handler_spec,
    register_bp16_task_deadline_schedule,
)
from runtime.bp12_incident_supervision import (
    BP12IncidentSupervisor, PostgresBP12IncidentSupervisionProvider,
    PostgresNPCCommanderSelector,
    PostgresIncidentAssessmentWriter, PostgresIncidentDecisionWriter,
)
from runtime.bp13_classification_service import PostgresBP13ClassificationService
from runtime.event_engine import (
    EventEngine, HandlerSpec, PostgresEventWorkStore,
    PostgresBP03NPCActionEventWorkStore,
)
from runtime.bp10_field_activity_operations_read import (PostgresAuthorisedFieldActivityOperationsReader, PostgresFieldActivityOperationsReadPort)
from runtime.bp10_field_activity_read import (PostgresAuthorisedFieldActivityReader, PostgresFieldActivityReadPort,
    PostgresAuthorisedFieldActivityMovementReader, PostgresFieldActivityMovementReadPort,
    PostgresAuthorisedFieldActivityObservationReader, PostgresFieldActivityObservationReadPort)
from runtime.bp10_field_activity import PostgresFieldActivityService
from runtime.bp10_field_activity_port import PostgresFieldActivityPort
from runtime.bp10_patrol_routing import DeterministicPatrolRoutePlanner
from runtime.bp10_access_node_connector import PostgresPatrolAccessNodeResolver
from runtime.bp10_patrol_route_execution import PostgresPatrolRouteExecutor
from runtime.bp10_npc_patrol import NPCPatrolDecisionEngine
from runtime.bp10_npc_patrol_scheduler import register_npc_patrol_decision_schedule
from runtime.bp10_npc_patrol_postgres import (
    PostgresNPCPatrolInputReader, PostgresNPCPatrolActivityExecutor,
)
from runtime.bp10_patrol_route_policy import (
    BP10PatrolTravelPolicyProvider, PostgresBP02RoadGraphReader,
    PostgresBP02PatrolRouteFeasibility,
)
from runtime.bp11_dispatch_board import PostgresDispatchBoard
from runtime.bp11_dispatch_lifecycle import PostgresDispatchLifecycle
from runtime.bp11_dispatcher_console import PostgresDispatcherConsole
from runtime.bp11_dispatch_creation import PostgresDispatchCreationService
from runtime.bp11_dispatch_assignment import PostgresAutomaticDispatchAssignmentService
from runtime.bp11_application import create_postgres_communications_console
from runtime.bp11_communications_console import PostgresCommunicationsConsole
from runtime.bp11_readiness_adapters import PostgresBP11Readiness
from runtime.bp11_recovery import PostgresBP11RecoveryReader
from runtime.npc_dispatch_console import NPCDispatchConsole
from runtime.npc_dispatch_assignment_scheduler import register_npc_dispatch_assignment_schedule
from runtime.postgres_deployment_port import PostgresDeploymentPort
from runtime.bp08_deployment_event_handler import bp08_deployment_event_handler_spec
from runtime.bp10_field_activity_handover_handler import (
    PostgresFieldActivityHandoverReader,
    bp10_field_activity_handover_handler_spec,
)
from runtime.bp05_organisation_command_handover_handler import (
    PostgresOrganisationCommandHandoverReader,
    bp05_organisation_command_handover_handler_spec,
)
from runtime.npc_deployment_progression_scheduler import register_npc_deployment_progression_schedule
from runtime.bp08_roster_scheduler import register_bp08_roster_plan_schedule
from runtime.bp36_canonical_records import BP36CanonicalRecordWriter
from runtime.bp36_postgres_authorization import create_bp36_postgres_authorizer
from runtime.bp36_social_context import create_bp03_npc_source_authorizer
from runtime.bp04_lookup import BP04Lookup
from runtime.bp33_civilian_employment_composition import create_postgres_bp33_civilian_employment_supervisor
from runtime.bp33_civilian_roster_postgres import create_postgres_bp33_civilian_roster_plan_provider
from runtime.bp33_civilian_roster_store import PostgresCivilianRosterStore
from runtime.bp33_civilian_roster_supervisor import BP33CivilianRosterSupervisor


def _compose_authoritative_npc_patrol_services(connect, access_resolver=None):
    """Compose BP08/BP09/BP32/BP33/BP37 eligibility with BP02 routing and BP10 writes."""
    resolver = access_resolver or PostgresPatrolAccessNodeResolver(connect)
    graph_reader = PostgresBP02RoadGraphReader(connect)
    travel_policy = BP10PatrolTravelPolicyProvider()
    route_feasibility = PostgresBP02PatrolRouteFeasibility(
        graph_reader, resolver, travel_policy, DeterministicPatrolRoutePlanner()
    )
    input_reader = PostgresNPCPatrolInputReader(connect, route_feasibility)
    activity_executor = PostgresNPCPatrolActivityExecutor(connect, input_reader)
    return resolver, route_feasibility, input_reader, activity_executor


@dataclass(frozen=True, slots=True)
class PostgresPlayerApplication:
    """One player's command surface over shared durable PostgreSQL services."""

    kernel: RuntimeKernel
    recruitment: PostgresRecruitmentService
    sessions: PostgresSessionLifecycle
    activation: PostgresPlayerActivationService
    commands: PlayerCommandInterface
    simulation_director: SimulationDirector | None = None
    event_engine: EventEngine | None = None
    event_handler_count: int = 0
    temporal_clock: PostgresRuntimeTemporalClock | None = None
    service_years: PostgresServiceYearReader | None = None
    chief_selection: PostgresChiefSelectionStore | None = None
    chief_appointment: PostgresChiefAppointmentService | None = None
    mandatory_retirement: PostgresMandatoryRetirementService | None = None
    retirement_tick_coordinator: RetirementTickCoordinator | None = None
    chief_term_schedule_registrar: PostgresChiefTermScheduleRegistrar | None = None
    chief_renewal: PostgresPlayerChiefRenewalService | None = None
    chief_selection_cycle: PostgresChiefSelectionCycleService | None = None
    npc_dispatch_schedule_id: int | None = None
    npc_dispatch_schedule_handler: Any | None = None
    npc_deployment_progression_schedule_id: int | None = None
    npc_deployment_progression_schedule_handler: Any | None = None
    bp08_roster_schedule_id: int | None = None
    bp08_roster_schedule_handler: Any | None = None
    npc_dispatch_lifecycle: PostgresDispatchLifecycle | None = None
    npc_dispatch_assignment_service: PostgresAutomaticDispatchAssignmentService | None = None
    npc_recovery_reader: PostgresBP11RecoveryReader | None = None
    npc_patrol_schedule_id: int | None = None
    npc_patrol_schedule_handler: Any | None = None
    npc_patrol_input_reader: PostgresNPCPatrolInputReader | None = None
    npc_patrol_activity_executor: PostgresNPCPatrolActivityExecutor | None = None
    npc_patrol_route_feasibility: PostgresBP02PatrolRouteFeasibility | None = None
    investigations: PostgresBP16PlayerService | None = None
    specialist_workflow: PostgresBP16SpecialistWorkflowService | None = None
    npc_investigation_supervisor: BP16NPCInvestigationSupervisor | None = None
    npc_investigation_task_service: PostgresBP16NPCTaskResultService | None = None
    academy_recruitment_supervisor: Any | None = None
    civilian_employment_supervisor: Any | None = None
    bp04_business_lifecycle_supervisor: BP04BusinessLifecycleSupervisor | None = None
    npc_action_population_reader: PostgresNPCActionPopulationReader | None = None
    npc_action_game_state_store: InMemoryNPCActionGameStateStore | None = None
    social_context: BP36CanonicalRecordWriter | None = None
    bp41_mailbox: BP41MailboxService | None = None
    bp41_reports: NotificationReportService | None = None
    bp41_report_schedule_id: int | None = None
    bp41_report_schedule_handler: Any | None = None
    bp41_report_schedule_registrar: BP41DailyInvestigationReportScheduleRegistrar | None = None
    bp13_classification: PostgresBP13ClassificationService | None = None
    bp44_control: PostgresBP44ControlRegister | None = None

    def restart_reconciliation_snapshot(self) -> dict:
        """Expose durable unfinished BP11 work to the NPC Director before resuming."""
        if self.npc_recovery_reader is None:
            raise RuntimeError("BP11 restart reconciliation reader is not configured")
        return self.npc_recovery_reader.snapshot()

    def advance_one_tick(self, *, idempotency_key: str | None = None):
        """Advance the game clock after due police retirements and Chief renewal offers run."""
        if self.retirement_tick_coordinator is None:
            raise RuntimeError("automatic police lifecycle scheduling is not configured")
        return self.retirement_tick_coordinator.advance_one_tick(
            idempotency_key=idempotency_key
        )


@dataclass(frozen=True, slots=True)
class PostgresDispatcherApplication:
    """Officer-facing dispatch console composed over BP08, BP10 and BP12."""
    console: PostgresDispatcherConsole
    board: PostgresDispatchBoard
    field_activity_reader: PostgresAuthorisedFieldActivityReader
    field_activity_movement_reader: PostgresAuthorisedFieldActivityMovementReader
    field_activity_observation_reader: PostgresAuthorisedFieldActivityObservationReader
    field_activity_operations_reader: PostgresAuthorisedFieldActivityOperationsReader
    field_activity_port: PostgresFieldActivityPort
    field_activity_service: PostgresFieldActivityService
    deployment_port: PostgresDeploymentPort
    lifecycle: PostgresDispatchLifecycle
    assignment_service: PostgresAutomaticDispatchAssignmentService
    patrol_route_planner: DeterministicPatrolRoutePlanner
    patrol_route_executor: PostgresPatrolRouteExecutor
    npc_patrol_decision_engine: NPCPatrolDecisionEngine
    patrol_access_node_resolver: PostgresPatrolAccessNodeResolver
    connect: Callable[[], Any]
    npc_recovery_reader: PostgresBP11RecoveryReader
    communications_console: PostgresCommunicationsConsole | None = None

    def restart_reconciliation_snapshot(self) -> dict:
        """Return durable unfinished work for the NPC Director before it resumes dispatch."""
        return self.npc_recovery_reader.snapshot()

    def resolve_patrol_access_node(self, access_point_source_id: str, *, effective_tick: int) -> dict:
        """Resolve an explicitly approved BP02 access point to its road node."""
        return self.patrol_access_node_resolver.resolve(
            access_point_source_id, effective_tick=effective_tick
        )

    def register_npc_patrol_schedule(
        self,
        scheduler: Any,
        input_reader: Callable[[int], dict],
        activity_executor: Callable[..., dict],
        *,
        interval_ticks: int = 1,
    ):
        """Attach the BP10 NPC patrol decision loop to the shared BP37 scheduler."""
        return register_npc_patrol_decision_schedule(
            scheduler, input_reader, activity_executor,
            interval_ticks=interval_ticks,
            decision_engine=self.npc_patrol_decision_engine,
        )

    def register_authoritative_npc_patrol_schedule(
        self,
        scheduler: Any,
        *,
        interval_ticks: int = 1,
    ):
        """Register NPC patrol against the live BP02 graph and versioned BP10 travel policy."""
        resolver, route_feasibility, reader, executor = _compose_authoritative_npc_patrol_services(
            self.connect, self.patrol_access_node_resolver
        )
        if self.simulation_director is None:
            raise RuntimeError("BP42 Simulation Director authority is required for NPC patrol.")
        def authorize_npc_patrol(action: str, resource: str, purpose: str) -> bool:
            self.simulation_director.game_access_policy.require(
                self.simulation_director.director_actor,
                action=action, resource=resource, purpose=purpose,
            )
            return True
        reader.bind_bp42(authorize_npc_patrol)
        schedule_id, handler = self.register_npc_patrol_schedule(
            scheduler, reader, executor, interval_ticks=interval_ticks
        )
        return schedule_id, handler, reader, executor, route_feasibility


@dataclass(frozen=True, slots=True)
class AuthorizedPlayerCommandGateway:
    """Session- and grant-checked boundary around a player's command router."""

    commands: PlayerCommandInterface
    authorization: AuthorizationService
    principal_id: UUID
    player_resource: str
    purpose: str = "gameplay"

    def execute(self, credential: str, line: str) -> CommandResult:
        """Parse one canonical command, authorize its catalogue action, then dispatch."""
        parsed = parse_player_command(line)
        if not parsed.ok:
            return CommandResult(False, "Invalid command.")
        command = parsed.command
        reveal = command.token == "bingo"
        authorization_args = {
            "action": "reveal_hidden_truth" if reveal else command.permission_action,
            "resource": self.player_resource,
            "purpose": "player_requested_reveal" if reveal else self.purpose,
            "expected_principal_id": self.principal_id,
        }
        if not reveal and command.token == "case" and command.arguments and command.arguments[0] == "show":
            clear_selection = getattr(self.commands, "clear_selected_case", None)
            if callable(clear_selection):
                try:
                    clear_selection()
                except Exception:
                    return CommandResult(False, "Case selection is unavailable.")

        if reveal:
            try:
                selected_case_id = getattr(self.commands, "selected_case_id", None)
            except Exception:
                return CommandResult(False, "Case selection is unavailable.")
            if not isinstance(selected_case_id, str) or not selected_case_id.strip():
                return CommandResult(
                    False,
                    "Select a case with case show <case-id> before requesting its hidden truth.",
                )
            authorization_args["resource"] = f"hidden_truth/case/{selected_case_id}"
            authorization_args["expected_principal_kind"] = PrincipalKind.PLAYER
            authorization_args["reveal_trigger"] = command.original_text
        decision = self.authorization.decide(credential, **authorization_args)
        if not decision.allowed:
            return CommandResult(False, "Access denied.")
        reveal_session_id = decision.session_id if reveal else None
        if reveal and not isinstance(reveal_session_id, UUID):
            return CommandResult(False, "Access denied.")

        # BP04 lookup is a second, resource-scoped disclosure boundary. The
        # general player.command.find/inspect grant must not expose property
        # security, access-point or business records by itself.
        if not reveal and command.token in {"find", "inspect"}:
            args = command.arguments
            entity_type = args[0]
            if command.token == "find":
                bp04_action = f"bp04.lookup.search.{entity_type}"
                bp04_resource = f"bp04:{entity_type}:search"
            else:
                identifier = args[1]
                bp04_action = f"bp04.lookup.inspect.{entity_type}"
                bp04_resource = f"bp04:{entity_type}:{identifier}"
            bp04_decision = self.authorization.decide(
                credential,
                action=bp04_action,
                resource=bp04_resource,
                purpose="player_property_lookup",
                expected_principal_id=self.principal_id,
                expected_principal_kind=PrincipalKind.PLAYER,
            )
            if not bp04_decision.allowed:
                return CommandResult(False, "Access denied.")

        # BP15 case show/assign uses a direct case-port adapter rather than
        # the BP16 guarded investigation output service. Add an explicit
        # case-scoped decision here so a generic command grant is insufficient.
        if not reveal and command.token == "case":
            action, case_id = command.arguments[0], command.arguments[1]
            if action in {"show", "assign"}:
                case_decision = self.authorization.decide(
                    credential,
                    action="bp15.case.read" if action == "show" else "bp15.case.assign",
                    resource=f"case:{case_id}",
                    purpose="case_view" if action == "show" else "case_assignment",
                    expected_principal_id=self.principal_id,
                    expected_principal_kind=PrincipalKind.PLAYER,
                )
                if not case_decision.allowed:
                    return CommandResult(False, "Access denied.")

        # BP05 renewal and succession commands expose a confidential
        # appointment process; a generic command grant is not enough.
        if not reveal and command.token == "chief":
            action = command.arguments[0] if command.arguments else "status"
            if action in {"status", "accept", "reject"}:
                renewal_action = (
                    "bp05.chief.renewal.read" if action == "status"
                    else "bp05.chief.renewal.respond"
                )
                renewal_decision = self.authorization.decide(
                    credential,
                    action=renewal_action,
                    resource=f"chief-renewal:player:{self.commands.profile.player_id}",
                    purpose="chief_renewal_response",
                    expected_principal_id=self.principal_id,
                    expected_principal_kind=PrincipalKind.PLAYER,
                )
                if not renewal_decision.allowed:
                    return CommandResult(False, "Access denied.")
            elif action in {"selection", "interview", "appoint"}:
                selection_action = {
                    "selection": "bp05.chief.selection.open",
                    "interview": "bp05.chief.selection.assess",
                    "appoint": "bp05.chief.selection.appoint",
                }[action]
                selection_purpose = {
                    "selection": "chief_succession",
                    "interview": "chief_succession_assessment",
                    "appoint": "chief_succession_appointment",
                }[action]
                selection_decision = self.authorization.decide(
                    credential,
                    action=selection_action,
                    resource="chief-selection:current",
                    purpose=selection_purpose,
                    expected_principal_id=self.principal_id,
                    expected_principal_kind=PrincipalKind.PLAYER,
                )
                if not selection_decision.allowed:
                    return CommandResult(False, "Access denied.")
                if action == "interview":
                    candidate_decision = self.authorization.decide(
                        credential,
                        action="bp05.chief.selection.candidate.read",
                        resource=f"personnel:{command.arguments[1]}",
                        purpose="chief_succession_assessment",
                        expected_principal_id=self.principal_id,
                        expected_principal_kind=PrincipalKind.PLAYER,
                    )
                    if not candidate_decision.allowed:
                        return CommandResult(False, "Access denied.")

        # The domain command adapter may need additional record/source/field
        # decisions after it has resolved a canonical record. Bind only for this
        # dispatch and clear the credential-capturing callback immediately after.
        bind_authorizer = getattr(type(self.commands), "bind_bp42_authorizer", None)
        reset_authorizer = getattr(type(self.commands), "reset_bp42_authorizer", None)
        set_authorizer = getattr(type(self.commands), "set_bp42_authorizer", None)
        authorizer_token = None
        reveal_session_token = None
        def bp42_authorize(action: str, resource: str, purpose: str) -> bool:
            # Bingo was already checked by the gateway using the exact parsed
            # trigger, authenticated player principal and selected case resource.
            # Let the domain command enforce that same decision without recording
            # a duplicate authorization event.
            if (
                reveal
                and action == "reveal_hidden_truth"
                and resource == authorization_args["resource"]
                and purpose == "player_requested_reveal"
            ):
                return True
            scoped = self.authorization.decide(
                credential,
                action=action,
                resource=resource,
                purpose=purpose,
                reveal_trigger=(
                    command.original_text
                    if action == "reveal_hidden_truth" and command.token == "bingo"
                    else None
                ),
                expected_principal_id=self.principal_id,
                expected_principal_kind=PrincipalKind.PLAYER,
            )
            return scoped.allowed
        if callable(bind_authorizer) and callable(reset_authorizer):
            authorizer_token = bind_authorizer(self.commands, bp42_authorize)
        elif callable(set_authorizer):
            set_authorizer(self.commands, bp42_authorize)
        if reveal:
            bind_reveal_session = getattr(type(self.commands), "bind_bp42_reveal_session", None)
            reset_reveal_session = getattr(type(self.commands), "reset_bp42_reveal_session", None)
            if not callable(bind_reveal_session) or not callable(reset_reveal_session):
                if authorizer_token is not None and callable(reset_authorizer):
                    reset_authorizer(self.commands, authorizer_token)
                elif callable(set_authorizer):
                    set_authorizer(self.commands, None)
                return CommandResult(False, "Access denied.")
            try:
                reveal_session_token = bind_reveal_session(self.commands, reveal_session_id)
            except Exception:
                if authorizer_token is not None and callable(reset_authorizer):
                    reset_authorizer(self.commands, authorizer_token)
                elif callable(set_authorizer):
                    set_authorizer(self.commands, None)
                return CommandResult(False, "Access denied.")
        try:
            return self.commands.execute(line)
        finally:
            if reveal_session_token is not None:
                reset_reveal_session(self.commands, reveal_session_token)
            if authorizer_token is not None and callable(reset_authorizer):
                reset_authorizer(self.commands, authorizer_token)
            elif callable(set_authorizer):
                set_authorizer(self.commands, None)


def create_postgres_player_application(
    connect: Callable[[], Any],
    profile: PlayerProfile,
    bp04_lookup=None,
    hidden_truth_revealer=None,
    dispatch_console=None,
    event_authorizer=None,
    event_handlers: Iterable[HandlerSpec] = (),
    npc_dispatch_assignment_service=None,
    npc_dispatch_credential: str | None = None,
    npc_deployment_lifecycle: PostgresDispatchLifecycle | None = None,
    npc_deployment_credential: str | None = None,
    npc_dispatch_authorization: AuthorizationService | None = None,
    npc_dispatch_principal_id: UUID | None = None,
    npc_dispatch_principal_credential: str | None = None,
    incident_supervision_provider: Callable[[int], dict] | None = None,
    npc_commander_selector: Callable[..., str] | None = None,
    npc_investigation_proposal_provider: Callable[[int], Any] | None = None,
    npc_investigation_context_provider: Callable[[str, str, int], Any] | None = None,
    npc_investigation_task_action_provider: Callable[[int], Any] | None = None,
    academy_recruitment_supervisor: Any | None = None,
    civilian_employment_supervisor: Any | None = None,
    civilian_employment_read_connect: Callable[[], Any] | None = None,
    civilian_employment_command_connect: Callable[[], Any] | None = None,
    civilian_roster_plan_provider: Callable[..., Any] | None = None,
    npc_action_subject_provider: Callable[[int], Iterable[NPCActionSubject]] | None = None,
    npc_action_subject_resolver: Callable[[str, int], NPCActionSubject | None] | None = None,
    npc_action_prerequisite_check: Callable[[NPCActionSubject, int, str], bool] | None = None,
    npc_action_evidence_reader: Callable[[NPCActionSubject, int, str], Iterable[NPCFact]] | None = None,
    npc_action_executor: Callable[[str, NPCActionDefinition, int], Any] | None = None,
    npc_action_bp03_sleep_cycle_enabled: bool = False,
    npc_action_max_npcs_per_cycle: int = 25,
    npc_action_extension_prerequisite_check: Callable[[NPCActionSubject, int, str], bool] | None = None,
    npc_action_extension_executor: Callable[[str, NPCActionExtensionDefinition, int], Any] | None = None,
    npc_action_extension_handlers: Mapping[str, Any] | None = None,
    academy_supervisor_person_id_for_application: Callable[[dict], int | None] | None = None,
    academy_approver_principal_id_for_application: Callable[[dict], UUID | str | None] | None = None,
    npc_interview_responder: Callable[[Any, str, str, str, int], Any] | None = None,
    npc_source_authorizer: Callable[[str, str, int], bool] | None = None,
    npc_interview_context_provider: Callable[[str, int], Any] | None = None,
    bp36_credential_for_player: Callable[[str], str | None] | None = None,
    bp36_credential_for_npc_director: Callable[[str], str | None] | None = None,
    bp03_person_id_for_npc: Callable[[str], int | None] | None = None,
    training_record_store=None,
    mailbox_recipient_exists: Callable[[str], bool] | None = None,
    mailbox_npc_exists: Callable[[str], bool] | None = None,
    mailbox_authorize: Callable[[str, str, str, str], bool] | None = None,
    case_selection_store=None,
    case_selection_key: str | None = None,
    bp14_crime_candidate_provider: Callable[[int], Iterable[Mapping[str, Any]]] | None = None,
    bp12_incident_authorization: AuthorizationService | None = None,
    bp12_incident_principal_id: UUID | None = None,
    bp12_incident_credential_for_actor: Callable[[str], str | None] | None = None,
    bp29_execution_resolver: Callable[[str], Any | None] | None = None,
    bp30_authority_register_resolver: Callable[[], Any] | None = None,
    bp26_cell_profile_resolver: Callable[[str, str], Any | None] | None = None,
    bp26_placement_requirements_resolver: Callable[[str], dict] | None = None,
    bp26_handover_decision_resolver: Callable[[Any, str, str, int], Any] | None = None,
    bp44_control: PostgresBP44ControlRegister | None = None,
    bp04_business_economy_signal_provider: Callable[..., Mapping[str, Any] | None] | None = None,
    bp04_business_command_connect: Callable[[], Any] | None = None,
) -> PostgresPlayerApplication:
    """Build the durable application using one trusted connection factory.

    The factory is lazy: this function does not connect to PostgreSQL. The
    database must already contain the approved foundation and proposal schemas.
    Authentication, credential management and HTTP/ChatGPT transport remain
    responsibilities of the trusted host around this object.
    """
    if not callable(connect):
        raise TypeError("connect must be a trusted PostgreSQL connection factory")
    if (bp04_business_economy_signal_provider is None) != (bp04_business_command_connect is None):
        raise ValueError(
            "BP04 business lifecycle requires both a verified economy-signal provider "
            "and a dedicated sw_game_command connection factory"
        )
    if bp04_business_economy_signal_provider is not None and not callable(bp04_business_economy_signal_provider):
        raise TypeError("bp04_business_economy_signal_provider must be callable")
    if bp04_business_command_connect is not None and not callable(bp04_business_command_connect):
        raise TypeError("bp04_business_command_connect must be callable")
    if not isinstance(profile, PlayerProfile):
        raise TypeError("profile must be a PlayerProfile")
    if (mailbox_recipient_exists is None) != (mailbox_npc_exists is None):
        raise ValueError("BP41 personnel and NPC identity resolvers must be supplied together")
    if mailbox_recipient_exists is not None and (not callable(mailbox_recipient_exists) or not callable(mailbox_npc_exists)):
        raise TypeError("BP41 identity resolvers must be trusted callables")
    if mailbox_authorize is not None and not callable(mailbox_authorize):
        raise TypeError("mailbox_authorize must be a trusted BP42 authorization callback")
    if case_selection_store is not None and any(
        not callable(getattr(case_selection_store, name, None))
        for name in ("get_selected", "select", "clear")
    ):
        raise TypeError("case_selection_store must provide get_selected, select and clear")
    if case_selection_key is not None and (
        not isinstance(case_selection_key, str) or not case_selection_key.strip()
    ):
        raise ValueError("case_selection_key must be non-empty text")
    if bp14_crime_candidate_provider is not None and not callable(bp14_crime_candidate_provider):
        raise TypeError("bp14_crime_candidate_provider must be a trusted candidate provider")
    bp12_incident_options = (bp12_incident_authorization, bp12_incident_principal_id, bp12_incident_credential_for_actor)
    if any(value is not None for value in bp12_incident_options):
        if not isinstance(bp12_incident_authorization, AuthorizationService):
            raise TypeError("bp12_incident_authorization must be an AuthorizationService")
        if not isinstance(bp12_incident_principal_id, UUID):
            raise TypeError("bp12_incident_principal_id must be a UUID")
        if not callable(bp12_incident_credential_for_actor):
            raise TypeError("bp12_incident_credential_for_actor must be a trusted credential provider")
    if bp29_execution_resolver is not None and not callable(bp29_execution_resolver):
        raise TypeError("bp29_execution_resolver must be a trusted BP29 owner resolver")
    if bp30_authority_register_resolver is not None and not callable(bp30_authority_register_resolver):
        raise TypeError("bp30_authority_register_resolver must be a trusted BP30 authority resolver")
    if bp26_cell_profile_resolver is not None and not callable(bp26_cell_profile_resolver):
        raise TypeError("bp26_cell_profile_resolver must be a trusted cell profile resolver")
    if bp26_placement_requirements_resolver is not None and not callable(bp26_placement_requirements_resolver):
        raise TypeError("bp26_placement_requirements_resolver must be a trusted placement requirements resolver")
    if bp26_handover_decision_resolver is not None and not callable(bp26_handover_decision_resolver):
        raise TypeError("bp26_handover_decision_resolver must be a trusted NPC Director decision resolver")
    if hidden_truth_revealer is not None and not callable(hidden_truth_revealer):
        raise TypeError("hidden_truth_revealer must be a trusted callable")
    if hidden_truth_revealer is None:
        hidden_truth_revealer = PostgresCaseHiddenTruthRevealer(connect)
    if npc_interview_responder is not None and not callable(npc_interview_responder):
        raise TypeError("npc_interview_responder must be a trusted callable")
    if npc_source_authorizer is not None and not callable(npc_source_authorizer):
        raise TypeError("npc_source_authorizer must be a trusted BP42 source validator")
    if npc_interview_context_provider is not None and not callable(npc_interview_context_provider):
        raise TypeError("npc_interview_context_provider must be a trusted BP42 knowledge provider")
    if (npc_investigation_proposal_provider is None) != (npc_investigation_context_provider is None):
        raise ValueError("NPC investigation proposal and context providers must be supplied together")
    if npc_investigation_proposal_provider is not None and not callable(npc_investigation_proposal_provider):
        raise TypeError("npc_investigation_proposal_provider must be a trusted callable")
    if npc_investigation_context_provider is not None and not callable(npc_investigation_context_provider):
        raise TypeError("npc_investigation_context_provider must be a trusted callable")
    if bp36_credential_for_player is not None and not callable(bp36_credential_for_player):
        raise TypeError("bp36_credential_for_player must be a trusted callable")
    if bp36_credential_for_npc_director is not None and not callable(bp36_credential_for_npc_director):
        raise TypeError("bp36_credential_for_npc_director must be a trusted callable")
    if bp03_person_id_for_npc is not None and not callable(bp03_person_id_for_npc):
        raise TypeError("bp03_person_id_for_npc must be a trusted NPC-to-BP03 identity resolver")
    if npc_source_authorizer is not None and bp03_person_id_for_npc is not None:
        raise ValueError("Supply either a prebuilt NPC source authorizer or the canonical BP03 identity resolver, not both")
    if npc_action_prerequisite_check is not None and npc_action_evidence_reader is not None:
        raise ValueError("supply either a prerequisite checker or an evidence reader, not both")
    if npc_action_evidence_reader is not None and not callable(npc_action_evidence_reader):
        raise TypeError("npc_action_evidence_reader must be a trusted authoritative evidence reader")
    if type(npc_action_bp03_sleep_cycle_enabled) is not bool:
        raise TypeError("npc_action_bp03_sleep_cycle_enabled must be a boolean opt-in")
    bp03_activity_population_reader = None
    bp03_temporal_configuration_store = None
    if npc_action_bp03_sleep_cycle_enabled:
        if any(value is not None for value in (
            npc_action_prerequisite_check, npc_action_evidence_reader, npc_action_executor,
        )):
            raise ValueError("BP03 sleep-cycle opt-in cannot be combined with separate base-action callbacks")
        bp03_activity_population_reader = PostgresNPCActionPopulationReader(connect)
        bp03_temporal_configuration_store = PostgresTemporalConfigurationStore(connect)
        bp03_sleep_cycle_handler = PostgresBP03SleepCycleActivityHandler(
            connect,
            bp03_temporal_configuration_store,
            bp03_activity_population_reader.read_activity_evidence,
        )
        npc_action_prerequisite_check = bp03_sleep_cycle_handler.check
        npc_action_executor = bp03_sleep_cycle_handler.execute
    if (
        npc_action_executor is not None
        and npc_action_prerequisite_check is None
        and npc_action_evidence_reader is None
    ):
        # The built-in evidence adapter reads BP33's explicit weekly shifts,
        # BP37's active calendar, and the narrow BP03 sleep-routine fact. Other
        # requirements remain blocked until their owner-domain adapters exist.
        bp03_activity_population_reader = bp03_activity_population_reader or PostgresNPCActionPopulationReader(connect)
        bp03_temporal_configuration_store = bp03_temporal_configuration_store or PostgresTemporalConfigurationStore(connect)
        npc_action_evidence_reader = PostgresNPCActionEvidenceReader(
            civilian_employment_read_connect or connect,
            bp03_temporal_configuration_store,
            activity_evidence_reader=bp03_activity_population_reader.read_activity_evidence,
        )
    prerequisite_check = (
        EvidenceBackedNPCPrerequisiteEvaluator(npc_action_evidence_reader).check
        if npc_action_evidence_reader is not None else npc_action_prerequisite_check
    )
    simulation_director_holder = {"director": None}
    npc_dispatch_lifecycle_holder = {"lifecycle": None}
    npc_dispatch_credential_holder = {"credential": None}

    def authorize_npc_action(action: str, resource: str, purpose: str) -> bool:
        director = simulation_director_holder["director"]
        if director is None:
            return False
        try:
            director.game_access_policy.require(
                director.director_actor, action=action, resource=resource, purpose=purpose,
            )
            return True
        except Exception:
            return False

    # Legacy NPC actions stay disabled unless a real owner-backed executor
    # and its prerequisite checker are explicitly supplied. The extension
    # catalogue below is wired separately to its existing BP10/BP11 owners.
    npc_action_game_state_store = None
    npc_action_callbacks = (prerequisite_check, npc_action_executor)
    if any(value is not None for value in npc_action_callbacks) and not all(callable(value) for value in npc_action_callbacks):
        raise ValueError("NPC action runtime requires prerequisite and executor callbacks together")
    if npc_action_extension_handlers is not None:
        if any(value is not None for value in (
            npc_action_extension_prerequisite_check, npc_action_extension_executor,
        )):
            raise ValueError("supply either NPC action extension handlers or explicit callbacks, not both")
        if event_authorizer is None:
            raise ValueError("NPC action extension handlers require the existing authorised event engine")
        extension_router = NPCActionExtensionRouter(npc_action_extension_handlers)
        npc_action_extension_prerequisite_check = extension_router.check
        npc_action_extension_executor = extension_router.execute
    elif (npc_action_extension_prerequisite_check is None
          and npc_action_extension_executor is None and event_authorizer is not None):
        # Only connect the extension actions that have real canonical owners.
        # Other domains remain unavailable until their blueprint adapters exist.
        extension_router = NPCActionExtensionRouter({
            "police_patrol": PostgresNPCActionPolicePatrolHandler(
                connect, authorize_npc_action,
            ),
            "police_response": PostgresNPCActionPoliceResponseHandler(
                connect, authorize_npc_action,
                lambda: npc_dispatch_lifecycle_holder["lifecycle"],
                lambda: npc_dispatch_credential_holder["credential"],
            ),
        })
        npc_action_extension_prerequisite_check = extension_router.check
        npc_action_extension_executor = extension_router.execute
    npc_action_extension_callbacks = (
        npc_action_extension_prerequisite_check, npc_action_extension_executor,
    )
    if any(value is not None for value in npc_action_extension_callbacks) and not all(
        callable(value) for value in npc_action_extension_callbacks
    ):
        raise ValueError("NPC action extension runtime requires its own prerequisite and executor callbacks")
    if any(value is not None for value in npc_action_extension_callbacks) and event_authorizer is None:
        raise ValueError("NPC action extension runtime requires the existing authorised event engine")
    npc_action_runtime_enabled = all(callable(value) for value in npc_action_callbacks) or all(
        callable(value) for value in npc_action_extension_callbacks
    )
    if npc_action_subject_provider is not None and not callable(npc_action_subject_provider):
        raise TypeError("npc_action_subject_provider must be a trusted callable")
    if npc_action_subject_resolver is not None and not callable(npc_action_subject_resolver):
        raise TypeError("npc_action_subject_resolver must be a trusted callable")
    if all(value is not None for value in npc_action_callbacks) and event_authorizer is None:
        raise ValueError("NPC action runtime requires the existing authorised event engine")
    if type(npc_action_max_npcs_per_cycle) is not int or not 1 <= npc_action_max_npcs_per_cycle <= 100:
        raise ValueError("npc_action_max_npcs_per_cycle must be from 1 to 100")
    if (civilian_employment_read_connect is None) != (civilian_employment_command_connect is None):
        raise ValueError("BP33 civilian hiring requires both restricted read and command connection factories")
    if civilian_employment_read_connect is not None and civilian_employment_supervisor is not None:
        raise ValueError("supply either a BP33 supervisor or its read/command connections, not both")
    if civilian_employment_read_connect is not None and (
        not callable(civilian_employment_read_connect) or not callable(civilian_employment_command_connect)
    ):
        raise TypeError("BP33 civilian read and command connections must be trusted callables")
    if academy_recruitment_supervisor is not None and not callable(
        getattr(academy_recruitment_supervisor, "run_cycle", None)
    ):
        raise TypeError("academy_recruitment_supervisor must provide run_cycle(world_tick=...)")
    if civilian_employment_supervisor is not None and not callable(
        getattr(civilian_employment_supervisor, "run_cycle", None)
    ):
        raise TypeError("civilian_employment_supervisor must provide run_cycle(world_tick=...)")
    if (academy_supervisor_person_id_for_application is not None
            and not callable(academy_supervisor_person_id_for_application)):
        raise TypeError("academy supervisor resolver must be a trusted callable")
    if (academy_approver_principal_id_for_application is not None
            and not callable(academy_approver_principal_id_for_application)):
        raise TypeError("Academy recruitment approver resolver must be a trusted callable")
    if npc_investigation_task_action_provider is not None:
        if not callable(npc_investigation_task_action_provider):
            raise TypeError("npc_investigation_task_action_provider must be a trusted callable")
        if npc_investigation_proposal_provider is None:
            raise ValueError("NPC task-action provider requires the assignment and context providers")
    # Default BP12 to canonical read-only incident and command-authority readers.
    # A host may still inject an established selector/provider explicitly.
    if incident_supervision_provider is None:
        incident_supervision_provider = PostgresBP12IncidentSupervisionProvider(connect)
    if npc_commander_selector is None:
        npc_commander_selector = PostgresNPCCommanderSelector(connect)
    if not callable(incident_supervision_provider) or not callable(npc_commander_selector):
        raise TypeError("BP12 supervision provider and NPC commander selector must be callable")
    incident_supervisor = BP12IncidentSupervisor(
        assessment_writer=PostgresIncidentAssessmentWriter(connect),
        decision_writer=PostgresIncidentDecisionWriter(connect),
        handover_writer=PostgresIncidentCommandHandoverWriter(connect),
        select_commander=npc_commander_selector,
        cycle_provider=incident_supervision_provider,
    )
    if isinstance(dispatch_console, NPCDispatchConsole):
        raise ValueError(
            "the in-memory NPC dispatch simulator is test-only; production dispatch uses the PostgreSQL dispatcher application"
        )
    if dispatch_console is not None and not callable(getattr(dispatch_console, "execute", None)):
        raise TypeError("dispatch_console must provide execute(arguments)")
    if event_authorizer is not None and not callable(event_authorizer):
        raise TypeError("event_authorizer must be a trusted callable")
    if (npc_dispatch_assignment_service is None) != (npc_dispatch_credential is None):
        raise ValueError("NPC dispatch assignment service and trusted credential must be supplied together")
    if npc_dispatch_assignment_service is not None and not callable(getattr(npc_dispatch_assignment_service, "assign", None)):
        raise TypeError("npc_dispatch_assignment_service must implement assign")
    if npc_dispatch_credential is not None and (not isinstance(npc_dispatch_credential, str) or not npc_dispatch_credential.strip()):
        raise ValueError("npc_dispatch_credential must be a trusted non-empty credential")
    if (npc_deployment_lifecycle is None) != (npc_deployment_credential is None):
        raise ValueError("NPC deployment lifecycle and trusted credential must be supplied together")
    if npc_deployment_lifecycle is not None and not callable(getattr(npc_deployment_lifecycle, "transition", None)):
        raise TypeError("npc_deployment_lifecycle must implement transition")
    if npc_deployment_credential is not None and (not isinstance(npc_deployment_credential, str) or not npc_deployment_credential.strip()):
        raise ValueError("npc_deployment_credential must be a trusted non-empty credential")
    composed_npc_values = (
        npc_dispatch_authorization, npc_dispatch_principal_id,
        npc_dispatch_principal_credential,
    )
    if any(value is not None for value in composed_npc_values) and not all(
        value is not None for value in composed_npc_values
    ):
        raise ValueError(
            "NPC dispatch authorization, service principal ID and credential must be supplied together"
        )
    if npc_dispatch_authorization is not None:
        if not isinstance(npc_dispatch_authorization, AuthorizationService):
            raise TypeError("npc_dispatch_authorization must be an AuthorizationService")
        if not isinstance(npc_dispatch_principal_id, UUID):
            raise TypeError("npc_dispatch_principal_id must be a UUID")
        if not isinstance(npc_dispatch_principal_credential, str) or not npc_dispatch_principal_credential.strip():
            raise ValueError("npc_dispatch_principal_credential must be a trusted non-empty credential")
        if npc_dispatch_assignment_service is not None or npc_deployment_lifecycle is not None:
            raise ValueError("Use either composed NPC Director credentials or prebuilt NPC services, not both")
    try:
        event_handlers = tuple(event_handlers)
    except TypeError as exc:
        raise TypeError("event_handlers must be an iterable of HandlerSpec values") from exc
    if any(not isinstance(spec, HandlerSpec) for spec in event_handlers):
        raise TypeError("every event handler must be a HandlerSpec")
    if event_handlers and event_authorizer is None:
        raise ValueError("event handlers require an explicit trusted event authorizer")

    npc_recovery_reader = PostgresBP11RecoveryReader(connect)
    kernel = RuntimeKernel(PostgresRuntimeStore(connect))
    recruitment = PostgresRecruitmentService(connect)
    sessions = PostgresSessionLifecycle(connect)
    activation = PostgresPlayerActivationService(connect, sessions)
    # BP38 keeps player records on BP36. The shared in-game Director uses
    # its credential-free, narrowly scoped BP42 policy only for Academy
    # queue records; all other Director record access remains on the existing
    # BP36 path or fails closed.
    bp36_record_authorizer = (
        create_bp36_postgres_authorizer(
            connect,
            bp36_credential_for_player or (lambda _actor_ref: None),
            bp36_credential_for_npc_director,
        )
        if (bp36_credential_for_player is not None
            or bp36_credential_for_npc_director is not None) else None
    )
    director_knowledge_actor_ref = f"npc-director:{NPC_DIRECTOR_AUDIT_PRINCIPAL_ID}"

    def authorize_director_record_actor(actor_ref: str, action: str,
                                        resource: str, purpose: str) -> bool:
        if actor_ref not in {"npc-director:main", director_knowledge_actor_ref}:
            return False
        director = simulation_director_holder["director"]
        if director is None:
            return False
        try:
            actor = (
                director.director_actor if actor_ref == "npc-director:main"
                else GameActor(actor_ref, GameActorKind.NPC_DIRECTOR)
            )
            director.game_access_policy.require(
                actor, action=action, resource=resource, purpose=purpose,
            )
            return True
        except Exception:
            return False

    def authorize_bp38_record(actor_ref: str, action: str, resource: str, purpose: str) -> bool:
        if actor_ref in {"npc-director:main", director_knowledge_actor_ref}:
            return authorize_director_record_actor(actor_ref, action, resource, purpose)
        if bp36_record_authorizer is None:
            return False
        actor_kind = "player" if actor_ref.startswith("player:") else "npc-director"
        return bp36_record_authorizer(
            actor_kind, actor_ref, action, resource, purpose,
        )

    bp38_records = PostgresRecordStore(connect, authorize_bp38_record)
    bp34_finance_store = PostgresFinanceStore(
        connect, bp38_records, authorize_bp38_record, director_knowledge_actor_ref,
    )
    bp27_legal_store = PostgresBP27LegalStore(bp38_records)
    bp28_court_store = PostgresBP28CourtStore(
        bp38_records, actor_ref=director_knowledge_actor_ref,
    )
    if bp29_execution_resolver is None:
        bp29_execution_resolver = PostgresBP29ExecutionResolver(
            bp38_records, actor_ref=director_knowledge_actor_ref,
        )
    if academy_recruitment_supervisor is None:
        academy_repository = PostgresAcademyRecruitmentRepository(
            bp38_records,
            tick_reader=lambda: kernel.status().world_tick,
        )
        def authorize_academy_appointment(application_id: str, idempotency_key: str) -> bool:
            director = simulation_director_holder["director"]
            if director is None:
                return False
            try:
                decision = director.game_access_policy.require(
                    director.director_actor,
                    action="academy.recruit.appoint",
                    resource=f"academy-application:{application_id}/appointment:{idempotency_key}",
                    purpose="academy_appointment",
                )
                return decision.allowed is True
            except Exception:
                return False

        academy_appointment = PostgresAcademyRecruitAppointment(
            connect,
            academy_repository,
            supervisor_person_id_for_application=academy_supervisor_person_id_for_application,
            approver_principal_id_for_application=academy_approver_principal_id_for_application,
            authorize_appointment=authorize_academy_appointment,
        )
        academy_recruitment_supervisor = AcademyRecruitmentWorkflow(
            academy_repository,
            Bp32AcademyStaffDirectory(),
            RuleBasedAcademyHRNPC(),
            RuleBasedAcademyCommandantNPC(),
            academy_appointment,
        )
    # Reuse the same trusted BP36/BP42 player credential path for mailbox
    # actions when the host has not supplied a narrower mailbox callback.
    if mailbox_authorize is None and bp36_credential_for_player is not None:
        bp36_mailbox_authorize = create_bp36_postgres_authorizer(
            connect, bp36_credential_for_player, bp36_credential_for_npc_director,
        )

        def mailbox_authorize(actor_ref: str, action: str, resource: str, purpose: str) -> bool:
            if not isinstance(actor_ref, str) or not actor_ref.startswith("player:"):
                return False
            return bp36_mailbox_authorize(
                "player", actor_ref, action, resource, purpose,
            )

    bp41_mailbox = None
    if mailbox_recipient_exists is None:
        mailbox_directory = PostgresBP41PersonnelDirectory(connect)
        mailbox_recipient_exists = mailbox_directory.exists
        mailbox_npc_exists = mailbox_directory.npc_exists
        mailbox_recipient_lister = mailbox_directory.list_recipients
    else:
        mailbox_recipient_lister = None
    bp41_mailbox = BP41MailboxService(
        bp38_records, f"player:{profile.player_id}",
        lambda: kernel.status().world_tick,
        mailbox_recipient_exists, mailbox_npc_exists,
        recipient_lister=mailbox_recipient_lister,
        authorize=mailbox_authorize,
    )
    def bp41_report_authorize(actor_ref: str, action: str, resource: str, purpose: str) -> bool:
        if isinstance(actor_ref, str) and actor_ref.startswith("player:"):
            return callable(mailbox_authorize) and mailbox_authorize(
                actor_ref, action, resource, purpose,
            )
        if isinstance(actor_ref, str) and actor_ref.startswith("npc-director:"):
            return authorize_director_record_actor(actor_ref, action, resource, purpose)
        return False

    bp41_reports = NotificationReportService(
        authorize=bp41_report_authorize,
        authorize_service=lambda _actor_ref, _action, _resource: False,
        record_store=bp38_records,
        tick_provider=lambda: kernel.status().world_tick,
    )
    # BP19 uses the existing in-game BP42 Simulation Director policy. Its
    # canonical UUID actor is separately auditable in Neon; no new service
    # secret or host-only identity mapping is required.
    if npc_source_authorizer is None:
        if bp03_person_id_for_npc is None:
            bp03_person_id_for_npc = PostgresBP03NPCPersonResolver(connect)

        def authorize_bp03_npc_knowledge(actor_kind, actor_ref, action, resource, purpose):
            return (
                actor_kind == "npc_director"
                and actor_ref == director_knowledge_actor_ref
                and authorize_director_record_actor(actor_ref, action, resource, purpose)
            )

        npc_source_authorizer = create_bp03_npc_source_authorizer(
            connect,
            authorize_bp03_npc_knowledge,
            bp03_person_id_for_npc,
            director_actor_ref=director_knowledge_actor_ref,
        )

    if npc_interview_context_provider is None and bp03_person_id_for_npc is not None:
        def authorize_bp03_npc_knowledge(actor_kind, actor_ref, action, resource, purpose):
            return (
                actor_kind == "npc_director"
                and actor_ref == director_knowledge_actor_ref
                and authorize_director_record_actor(actor_ref, action, resource, purpose)
            )

        npc_interview_context_provider = PostgresBP19NPCKnowledgeContext(
            connect,
            authorize_bp03_npc_knowledge,
            bp03_person_id_for_npc,
            bp38_records,
            director_actor_ref=director_knowledge_actor_ref,
        ).for_npc
    if npc_interview_responder is None:
        # Default NPC Director interview behavior is deliberately source-bound:
        # it can answer from matching BP03-known BP20 observations, otherwise
        # it records a source-free non-answer.
        npc_interview_responder = respond_from_known_facts

    if bp03_person_id_for_npc is None:
        bp03_person_id_for_npc = PostgresBP03NPCPersonResolver(connect)
    bp26_store = PostgresBP26CustodyStore(bp38_records)
    if bp26_cell_profile_resolver is None:
        bp26_cell_profile_resolver = PostgresBP26CellProfileResolver(
            connect, bp26_store, actor_ref=director_knowledge_actor_ref,
        )
    if not callable(bp26_cell_profile_resolver):
        raise TypeError("bp26_cell_profile_resolver must be a trusted callable")
    if bp26_placement_requirements_resolver is None:
        bp26_placement_requirements_resolver = PostgresBP26PlacementRequirementsResolver(
            connect, bp03_person_id_for_npc,
        )
    if not callable(bp26_placement_requirements_resolver):
        raise TypeError("bp26_placement_requirements_resolver must be a trusted callable")
    if bp26_handover_decision_resolver is None:
        bp26_handover_decision_resolver = PostgresBP26NPCDirectorHandoverResolver(
            connect, bp26_cell_profile_resolver,
        )
    if not callable(bp26_handover_decision_resolver):
        raise TypeError("bp26_handover_decision_resolver must be a trusted NPC Director callable")
    if bp30_authority_register_resolver is None:
        bp30_authority_register_resolver = lambda: PostgresBP30AuthorityResolver(connect)
    if not callable(bp30_authority_register_resolver):
        raise TypeError("bp30_authority_register_resolver must be a trusted BP30 resolver factory")
    command_options = {
        "bp03_person_exists": lambda person_ref: bp03_person_id_for_npc(person_ref) is not None,
        "road_navigation": BP02PlayerRoadNavigation.postgres(connect),
        "bp09_resource_read_service": PostgresPlayerResourceReadService(connect),
        "npc_source_authorizer": npc_source_authorizer,
        "npc_interview_context_provider": npc_interview_context_provider,
        "interview_store": PostgresInterviewStore(
            bp38_records, actor_ref=f"npc-director:{NPC_DIRECTOR_AUDIT_PRINCIPAL_ID}"
        ),
        "surveillance_store": PostgresSurveillanceStore(bp38_records),
        "intelligence_store": PostgresBP21IntelligenceStore(bp38_records),
        "scene_store": PostgresBP22CrimeSceneStore(bp38_records),
        "evidence_store": PostgresBP23EvidenceStore(bp38_records),
        "forensic_store": PostgresBP24ForensicStore(bp38_records),
        "bp25_store": PostgresBP25ArrestStore(bp38_records),
        "bp26_store": bp26_store,
        "legal_store": bp27_legal_store,
        "court_store": bp28_court_store,
    }
    # BP33 roster inspection uses the separately supplied restricted read role.
    # The player command never receives the roster writer or command connection.
    if civilian_employment_read_connect is not None:
        command_options["civilian_roster_store"] = PostgresCivilianRosterStore(
            civilian_employment_read_connect
        )
    if case_selection_store is not None:
        command_options["case_selection_store"] = case_selection_store
    if case_selection_key is not None:
        command_options["case_selection_key"] = case_selection_key
    command_options["case_port"] = PostgresCasePort(connect)
    if training_record_store is not None:
        command_options["training_record_store"] = training_record_store
    command_options["finance_store"] = bp34_finance_store
    if bp41_mailbox is not None:
        command_options["bp41_mailbox"] = bp41_mailbox
    command_options["bp41_reports"] = bp41_reports
    if hidden_truth_revealer is not None:
        command_options["hidden_truth_revealer"] = hidden_truth_revealer
    if npc_interview_responder is not None:
        command_options["npc_interview_responder"] = npc_interview_responder
    if npc_source_authorizer is not None:
        command_options["npc_source_authorizer"] = npc_source_authorizer
    bp16_location_validator = PostgresBP16LocationReferenceValidator()
    investigations = PostgresBP16PlayerService(
        connect, kernel, profile.player_id, location_validator=bp16_location_validator,
    )
    command_options["investigation_service"] = investigations
    specialist_workflow = PostgresBP16SpecialistWorkflowService(
        connect, PostgresInvestigationPort(connect, location_validator=bp16_location_validator),
        PostgresBP16SpecialistOwnerPort(connect), investigations.access_policy,
        PostgresBP30AuthorityResolver(connect),
    )
    investigations.attach_specialist_workflow(specialist_workflow)
    npc_investigation_supervisor = None
    npc_investigation_task_service = None
    if npc_investigation_proposal_provider is not None:
        assignment_service = PostgresBP16NPCAssignmentService(
            PostgresInvestigationPort(connect), PostgresBP16NPCReadinessReader(connect),
            investigations.access_policy, PostgresBP30AuthorityResolver(connect),
            npc_investigation_context_provider,
        )
        supervisor_options = {}
        if npc_investigation_task_action_provider is not None:
            npc_investigation_task_service = PostgresBP16NPCTaskResultService(
                PostgresInvestigationPort(connect), PostgresBP16NPCReadinessReader(connect),
                investigations.access_policy, PostgresBP30AuthorityResolver(connect),
                npc_investigation_context_provider,
            )
            supervisor_options = {
                "task_service": npc_investigation_task_service,
                "next_task_action": npc_investigation_task_action_provider,
            }
        npc_investigation_supervisor = BP16NPCInvestigationSupervisor(
            assignment_service, npc_investigation_proposal_provider,
            **supervisor_options,
        )
    if dispatch_console is not None:
        command_options["dispatch_console"] = dispatch_console
    chief_renewal = PostgresPlayerChiefRenewalService(connect, profile.player_id)
    command_options["chief_renewal"] = chief_renewal
    temporal_store = bp03_temporal_configuration_store or PostgresTemporalConfigurationStore(connect)
    service_years = PostgresServiceYearReader(connect, temporal_store, kernel)
    chief_selection = PostgresChiefSelectionStore(connect, service_years, kernel)
    chief_selection_cycle = PostgresChiefSelectionCycleService(
        connect, service_years, kernel, f"player:{profile.player_id}"
    )
    command_options["chief_selection_cycle"] = chief_selection_cycle
    chief_appointment = PostgresChiefAppointmentService(
        connect, chief_selection, service_years, kernel, temporal_store
    )
    command_options["chief_appointment"] = chief_appointment
    # BP12 incident writes are enabled only with a host-supplied authorization context and credential resolver.
    if bp12_incident_authorization is not None:
        command_options["bp12_incident_service"] = PostgresIncidentService(
            connect, bp12_incident_authorization, bp12_incident_principal_id,
        )
        command_options["bp12_credential_provider"] = bp12_incident_credential_for_actor
    if bp29_execution_resolver is not None:
        command_options["bp29_execution_resolver"] = bp29_execution_resolver
    if bp30_authority_register_resolver is not None:
        command_options["bp30_authority_register_resolver"] = bp30_authority_register_resolver
    if bp26_cell_profile_resolver is not None:
        command_options["bp26_cell_profile_resolver"] = bp26_cell_profile_resolver
    command_options["bp26_placement_requirements_resolver"] = bp26_placement_requirements_resolver
    if bp26_handover_decision_resolver is not None:
        command_options["bp26_handover_decision_resolver"] = bp26_handover_decision_resolver
    commands = PlayerCommandInterface(kernel, profile, recruitment, bp04_lookup, **command_options)
    mandatory_retirement = PostgresMandatoryRetirementService(
        connect, service_years, kernel
    )
    scheduler = TickScheduler(kernel, PostgresScheduleStore(connect), {})
    retirement_registrar = PostgresRetirementScheduleRegistrar(
        connect, service_years, scheduler
    )
    retirement_handler = MandatoryRetirementScheduleHandler(
        mandatory_retirement, service_years, retirement_registrar,
        connect=connect, chief_selection_cycle_service=chief_selection_cycle,
    )
    scheduler.register_owner_handler("police", retirement_handler)
    composed_npc_dispatch_lifecycle = npc_deployment_lifecycle
    composed_npc_assignment_service = npc_dispatch_assignment_service
    assignment_credential = npc_dispatch_credential
    progression_credential = npc_deployment_credential
    if npc_dispatch_authorization is not None:
        npc_deployment_port = PostgresDeploymentPort(connect)
        composed_npc_dispatch_lifecycle = PostgresDispatchLifecycle(
            npc_dispatch_authorization, npc_dispatch_principal_id, npc_deployment_port,
            principal_kind=PrincipalKind.SERVICE,
        )
        npc_creation_service = PostgresDispatchCreationService(
            npc_dispatch_authorization, npc_dispatch_principal_id, npc_deployment_port,
            principal_kind=PrincipalKind.SERVICE,
        )
        assignment_credential = npc_dispatch_principal_credential
        progression_credential = npc_dispatch_principal_credential
    npc_dispatch_lifecycle_holder["lifecycle"] = composed_npc_dispatch_lifecycle
    npc_dispatch_credential_holder["credential"] = progression_credential

    # BP08 NPC roster planning is always driven by the shared Simulation Director.
    bp08_roster_schedule_id, bp08_roster_schedule_handler = register_bp08_roster_plan_schedule(
        scheduler, connect,
    )

    # BP10 NPC patrol is registered on the same BP37 scheduler. Every tick
    # re-reads authoritative BP08/BP09/BP32/BP33 state and plans against BP02.
    (
        npc_patrol_access_resolver,
        npc_patrol_route_feasibility,
        npc_patrol_input_reader,
        npc_patrol_activity_executor,
    ) = _compose_authoritative_npc_patrol_services(connect)
    if npc_dispatch_authorization is not None:
        composed_npc_assignment_service = PostgresAutomaticDispatchAssignmentService(
            connect, npc_dispatch_authorization, npc_dispatch_principal_id,
            npc_creation_service, route_feasibility=npc_patrol_route_feasibility,
            principal_kind=PrincipalKind.SERVICE,
        )
    npc_patrol_schedule_id, npc_patrol_schedule_handler = register_npc_patrol_decision_schedule(
        scheduler, npc_patrol_input_reader, npc_patrol_activity_executor,
        interval_ticks=1,
    )

    # Register each existing durable BP11 schedule exactly once, regardless
    # of whether its trusted services were injected or composed above.
    npc_dispatch_schedule_id = None
    npc_dispatch_schedule_handler = None
    if composed_npc_assignment_service is not None:
        npc_dispatch_schedule_id, npc_dispatch_schedule_handler = register_npc_dispatch_assignment_schedule(
            scheduler, connect, composed_npc_assignment_service, assignment_credential,
        )
    npc_deployment_progression_schedule_id = None
    npc_deployment_progression_schedule_handler = None
    if composed_npc_dispatch_lifecycle is not None:
        npc_deployment_progression_schedule_id, npc_deployment_progression_schedule_handler = register_npc_deployment_progression_schedule(
            scheduler, connect, composed_npc_dispatch_lifecycle, progression_credential,
        )
    chief_term_schedule_registrar = PostgresChiefTermScheduleRegistrar(connect, scheduler, service_years)
    chief_term_offer_handler = ChiefTermRenewalOfferScheduleHandler(
        connect, chief_selection_cycle
    )
    scheduler.register_owner_handler("police_chief", chief_term_offer_handler)
    chief_renewal_appointment_registrar = PostgresChiefRenewalAppointmentRegistrar(connect, scheduler)
    chief_renewal_appointment_handler = ChiefRenewalAppointmentScheduleHandler(chief_appointment)
    scheduler.register_owner_handler("police_chief_renewal", chief_renewal_appointment_handler)
    chief_succession_cycle_registrar = PostgresChiefSuccessionCycleRegistrar(connect, scheduler)
    scheduler.register_owner_handler("police_chief_succession", ChiefSuccessionCycleScheduleHandler(chief_selection_cycle))
    bp13_classification = PostgresBP13ClassificationService(connect)
    if bp44_control is None:
        bp44_control = PostgresBP44ControlRegister(connect)
    elif not isinstance(bp44_control, PostgresBP44ControlRegister):
        raise TypeError("bp44_control must be a PostgresBP44ControlRegister")
    if npc_action_bp03_sleep_cycle_enabled and event_authorizer is None:
        raise ValueError("BP03 sleep-cycle runtime requires the trusted event authorizer")
    event_work_store = (
        PostgresBP03NPCActionEventWorkStore(connect)
        if npc_action_bp03_sleep_cycle_enabled
        else PostgresEventWorkStore(connect)
    )
    event_engine = (
        EventEngine(kernel, event_work_store, event_authorizer)
        if event_authorizer is not None else None
    )
    if event_engine is not None:
        event_engine.register(
            bp08_deployment_event_handler_spec(PostgresDeploymentPort(connect))
        )
        event_engine.register(
            bp05_organisation_command_handover_handler_spec(
                PostgresOrganisationCommandHandoverReader(connect)
            )
        )
        event_engine.register(
            bp10_field_activity_handover_handler_spec(
                PostgresFieldActivityHandoverReader(connect)
            )
        )
        event_engine.register(
            bp12_incident_created_handler_spec(
                PostgresIncidentCreatedReader(connect), bp13_classification
            )
        )
        event_engine.register(
            bp15_case_owner_assigned_handler_spec(PostgresCaseOwnerAssignedReader(connect))
        )
        event_engine.register(
            bp05_chief_term_lifecycle_handler_spec(
                PostgresChiefTermLifecycleReader(connect)
            )
        )
        event_engine.register(
            bp16_task_overdue_handler_spec(PostgresBP16TaskDeadlineReader(connect))
        )
        bp16_task_deadline_schedule_id, bp16_task_deadline_schedule_handler = (
            register_bp16_task_deadline_schedule(scheduler, connect, interval_ticks=1)
        )
        for handler_spec in event_handlers:
            event_engine.register(handler_spec)
    if civilian_employment_read_connect is not None:
        def get_bp04_lookup():
            nonlocal bp04_lookup
            if bp04_lookup is None:
                with civilian_employment_read_connect() as conn:
                    bp04_lookup = BP04Lookup(conn)
            return bp04_lookup

        def authorize_bp33_civilian_employment(action: str, resource: str, purpose: str) -> bool:
            director = simulation_director_holder["director"]
            if director is None:
                return False
            try:
                director.game_access_policy.require(
                    director.director_actor,
                    action=action, resource=resource, purpose=purpose,
                )
                return True
            except (TypeError, ValueError, RuntimeError):
                return False

        civilian_employment_supervisor = create_postgres_bp33_civilian_employment_supervisor(
            read_connect=civilian_employment_read_connect,
            command_connect=civilian_employment_command_connect,
            authorize=authorize_bp33_civilian_employment,
            bp04_lookup=bp04_lookup,
            bp04_lookup_provider=get_bp04_lookup,
            director_actor_ref="npc-director:main",
        )
        if civilian_roster_plan_provider is None:
            civilian_roster_plan_provider = create_postgres_bp33_civilian_roster_plan_provider(
                civilian_employment_read_connect,
                bp04_lookup=bp04_lookup,
                bp04_lookup_provider=get_bp04_lookup,
            )
        if civilian_roster_plan_provider is not None:
            if not callable(civilian_roster_plan_provider):
                raise TypeError("civilian_roster_plan_provider must be a trusted callable")
            if civilian_employment_command_connect is None:
                raise ValueError(
                    "BP33 roster plans require the restricted civilian employment command connection"
                )
            civilian_roster_supervisor = BP33CivilianRosterSupervisor(
                roster_store=PostgresCivilianRosterStore(
                    civilian_employment_command_connect
                ),
                next_roster=civilian_roster_plan_provider,
                authorize=authorize_bp33_civilian_employment,
                director_actor_ref="npc-director:main",
            )
        else:
            civilian_roster_supervisor = None
    else:
        if civilian_roster_plan_provider is not None:
            raise ValueError(
                "BP33 roster plans require civilian_employment_read_connect"
            )
        civilian_roster_supervisor = None

    npc_action_supervisor = None
    population_reader = bp03_activity_population_reader
    if npc_action_runtime_enabled:
        subject_resolver = npc_action_subject_resolver
        if npc_action_subject_provider is None:
            population_reader = population_reader or PostgresNPCActionPopulationReader(connect)
            subject_provider = population_reader.provide
            if subject_resolver is None:
                subject_resolver = population_reader.resolve
        else:
            subject_provider = npc_action_subject_provider
        extension_enabled = all(callable(value) for value in npc_action_extension_callbacks)
        npc_action_supervisor = NPCActionSupervisor(
            event_engine, subject_provider, prerequisite_check,
            npc_action_executor, max_npcs_per_cycle=npc_action_max_npcs_per_cycle,
            subject_resolver=subject_resolver,
            extension_action_catalogue=NPC_ACTION_EXTENSIONS if extension_enabled else (),
            extension_prerequisite_check=npc_action_extension_prerequisite_check,
            extension_action_executor=npc_action_extension_executor,
        )

    crime_generation_supervisor = None
    if bp14_crime_candidate_provider is not None:
        crime_persistence = PostgresCrimeOccurrencePersistenceService(
            connect, current_tick=lambda: kernel.status().world_tick,
        )
        crime_generation_supervisor = BP14CrimeGenerationSupervisor(
            candidate_provider=bp14_crime_candidate_provider,
            persistence=crime_persistence,
        )

    def authorize_bp04_business_lifecycle(action: str, resource: str, purpose: str) -> bool:
        director = simulation_director_holder["director"]
        if director is None:
            return False
        try:
            director.game_access_policy.require(
                director.director_actor, action=action, resource=resource, purpose=purpose,
            )
            return True
        except Exception:
            return False

    bp04_business_lifecycle_supervisor = None
    if bp04_business_economy_signal_provider is not None:
        bp04_lifecycle_service = BP04BusinessLifecycleService(
            writer=PostgresBusinessLifecycleWriter(bp04_business_command_connect),
            authorize=authorize_bp04_business_lifecycle,
        )
        bp04_business_lifecycle_supervisor = BP04BusinessLifecycleSupervisor(
            lifecycle_service=bp04_lifecycle_service,
            next_business_inputs=bp04_business_economy_signal_provider,
            director_actor_ref="npc-director:main",
        )

    simulation_director = SimulationDirector(
        kernel, scheduler, event_engine,
        max_schedules_per_cycle=100,
        max_events_per_cycle=(
            npc_action_max_npcs_per_cycle
            if npc_action_bp03_sleep_cycle_enabled else 1
        ),
        incident_supervisor=incident_supervisor,
        investigation_supervisor=npc_investigation_supervisor,
        academy_recruitment_supervisor=academy_recruitment_supervisor,
        civilian_employment_supervisor=civilian_employment_supervisor,
        civilian_roster_supervisor=civilian_roster_supervisor,
        npc_action_supervisor=npc_action_supervisor,
        crime_generation_supervisor=crime_generation_supervisor,
        business_lifecycle_supervisor=bp04_business_lifecycle_supervisor,
        bp41_mailbox=bp41_mailbox,
        bp41_reports=bp41_reports,
        game_access_audit=PostgresGameAccessAuditSink(
            connect, principal_id=NPC_DIRECTOR_AUDIT_PRINCIPAL_ID
        ),
    )
    simulation_director_holder["director"] = simulation_director

    # BP41's first recurring official report is sourced only from BP16's
    # authoritative investigation snapshots and runs on the shared BP37 clock.
    bp41_report_schedule_id = None
    bp41_report_schedule_handler = None
    bp41_report_schedule_registrar = None
    if bp41_reports is not None:
        # Schedule creation is deferred until the first canonical running tick.
        # Application construction happens during bootstrap, when BP37 correctly
        # refuses to register gameplay work.
        bp41_report_schedule_registrar = BP41DailyInvestigationReportScheduleRegistrar(
            scheduler, PostgresBP41InvestigationReportReader(connect),
            bp41_reports, simulation_director, interval_ticks=1440,
        )
        bp41_report_schedule_handler = bp41_report_schedule_registrar.handler

    bp13_classification.bind_access_policy(simulation_director.game_access_policy)

    def authorize_npc_patrol(action: str, resource: str, purpose: str) -> bool:
        simulation_director.game_access_policy.require(
            simulation_director.director_actor,
            action=action, resource=resource, purpose=purpose,
        )
        return True
    npc_patrol_input_reader.bind_bp42(authorize_npc_patrol)
    bp08_roster_schedule_handler.bind_bp42(authorize_npc_patrol)
    if event_engine is not None:
        event_engine.register_completion_listener(
            simulation_director.deliver_completed_event_notification
        )
    retirement_tick_coordinator = RetirementTickCoordinator(
        kernel, scheduler, retirement_registrar, director=simulation_director,
        additional_registrars=tuple(
            item for item in (
                chief_term_schedule_registrar, chief_renewal_appointment_registrar,
                chief_succession_cycle_registrar, bp41_report_schedule_registrar,
            ) if item is not None
        ),
    )
    if profile.officer_person_id is not None:
        commands.road_travel = PostgresPlayerRoadTravelService(
            kernel=kernel,
            navigation=commands.road_navigation,
            tick_coordinator=retirement_tick_coordinator,
            reader=PostgresPlayerRoadTravelReader(connect),
            person_id=profile.officer_person_id,
            actor_ref=f"player:{profile.player_id}",
        )
    social_context = None
    if bp36_record_authorizer is not None:
        social_context = BP36CanonicalRecordWriter(
            bp38_records, bp36_record_authorizer, director_knowledge_actor_ref,
        )
    return PostgresPlayerApplication(
        kernel=kernel,
        recruitment=recruitment,
        sessions=sessions,
        activation=activation,
        commands=commands,
        investigations=investigations,
        specialist_workflow=specialist_workflow,
        npc_investigation_supervisor=npc_investigation_supervisor,
        npc_investigation_task_service=npc_investigation_task_service,
        academy_recruitment_supervisor=academy_recruitment_supervisor,
        civilian_employment_supervisor=civilian_employment_supervisor,
        bp04_business_lifecycle_supervisor=bp04_business_lifecycle_supervisor,
        npc_action_population_reader=population_reader,
        npc_action_game_state_store=npc_action_game_state_store,
        social_context=social_context,
        bp41_mailbox=bp41_mailbox,
        bp41_reports=bp41_reports,
        bp41_report_schedule_id=bp41_report_schedule_id,
        bp41_report_schedule_handler=bp41_report_schedule_handler,
        bp41_report_schedule_registrar=bp41_report_schedule_registrar,
        bp13_classification=bp13_classification,
        bp44_control=bp44_control,
        simulation_director=simulation_director,
        event_engine=event_engine,
        event_handler_count=(len(event_handlers) + (5 if event_engine is not None else 0)
                            + (1 if npc_action_supervisor is not None else 0)),
        temporal_clock=PostgresRuntimeTemporalClock(kernel, temporal_store),
        service_years=service_years,
        chief_selection=chief_selection,
        chief_appointment=chief_appointment,
        mandatory_retirement=mandatory_retirement,
        retirement_tick_coordinator=retirement_tick_coordinator,
        chief_term_schedule_registrar=chief_term_schedule_registrar,
        chief_renewal=chief_renewal,
        chief_selection_cycle=chief_selection_cycle,
        npc_dispatch_schedule_id=npc_dispatch_schedule_id,
        npc_dispatch_schedule_handler=npc_dispatch_schedule_handler,
        npc_deployment_progression_schedule_id=npc_deployment_progression_schedule_id,
        npc_deployment_progression_schedule_handler=npc_deployment_progression_schedule_handler,
        bp08_roster_schedule_id=bp08_roster_schedule_id,
        bp08_roster_schedule_handler=bp08_roster_schedule_handler,
        npc_dispatch_lifecycle=composed_npc_dispatch_lifecycle,
        npc_dispatch_assignment_service=composed_npc_assignment_service,
        npc_recovery_reader=npc_recovery_reader,
        npc_patrol_schedule_id=npc_patrol_schedule_id,
        npc_patrol_schedule_handler=npc_patrol_schedule_handler,
        npc_patrol_input_reader=npc_patrol_input_reader,
        npc_patrol_activity_executor=npc_patrol_activity_executor,
        npc_patrol_route_feasibility=npc_patrol_route_feasibility,
    )


def bind_authorized_player_commands(
    application: PostgresPlayerApplication,
    authorization: AuthorizationService,
    principal_id: UUID,
) -> AuthorizedPlayerCommandGateway:
    """Bind a trusted authenticated principal to this application's player."""
    if not isinstance(application, PostgresPlayerApplication):
        raise TypeError("application must be a PostgresPlayerApplication")
    if not isinstance(authorization, AuthorizationService):
        raise TypeError("authorization must be an AuthorizationService")
    if not isinstance(principal_id, UUID):
        raise TypeError("principal_id must be a UUID")
    return AuthorizedPlayerCommandGateway(
        commands=application.commands,
        authorization=authorization,
        principal_id=principal_id,
        player_resource=f"player:{application.commands.profile.player_id}",
    )


def create_postgres_dispatcher_application(
    connect: Callable[[], Any],
    authorization: AuthorizationService,
    principal_id: UUID,
    credential: str,
    *,
    channel_readiness: Any = None,
    service_registry: Any = None,
    operator_capacity: Any = None,
) -> PostgresDispatcherApplication:
    """Compose the officer dispatch console and authorised BP10 activity feed.

    The credential is trusted host context, never model/player command input.
    Construction is lazy and performs no database writes or migrations.
    """
    if not callable(connect):
        raise TypeError("connect must be a trusted PostgreSQL connection factory")
    if not isinstance(authorization, AuthorizationService):
        raise TypeError("authorization must be an AuthorizationService")
    if not isinstance(principal_id, UUID):
        raise TypeError("principal_id must be a UUID")
    if not isinstance(credential, str) or not credential.strip():
        raise ValueError("a trusted officer credential is required")
    readiness_inputs = (channel_readiness, service_registry, operator_capacity)
    if any(value is not None for value in readiness_inputs) and not all(
        value is not None for value in readiness_inputs
    ):
        raise ValueError(
            "BP11 communications composition requires channel, interagency and operator-capacity providers together"
        )
    if all(value is None for value in readiness_inputs):
        readiness = PostgresBP11Readiness(connect)
        channel_readiness = readiness
        service_registry = readiness
        operator_capacity = readiness
    npc_recovery_reader = PostgresBP11RecoveryReader(connect)
    communications_console = create_postgres_communications_console(
        credential, authorization, principal_id, connect,
        channel_readiness=channel_readiness,
        service_registry=service_registry,
        operator_capacity=operator_capacity,
    )
    field_port = PostgresFieldActivityReadPort(connect)
    field_reader = PostgresAuthorisedFieldActivityReader(
        field_port, authorization, principal_id
    )
    movement_port = PostgresFieldActivityMovementReadPort(connect)
    movement_reader = PostgresAuthorisedFieldActivityMovementReader(
        movement_port, authorization, principal_id
    )
    observation_port = PostgresFieldActivityObservationReadPort(connect)
    observation_reader = PostgresAuthorisedFieldActivityObservationReader(
        observation_port, authorization, principal_id
    )
    operations_port = PostgresFieldActivityOperationsReadPort(connect)
    operations_reader = PostgresAuthorisedFieldActivityOperationsReader(
        operations_port, authorization, principal_id
    )
    board = PostgresDispatchBoard(
        connect, authorization, principal_id, field_activity_reader=field_reader
    )
    field_activity_port = PostgresFieldActivityPort(connect)
    field_activity_service = PostgresFieldActivityService(
        authorization, principal_id, field_activity_port
    )
    deployment_port = PostgresDeploymentPort(connect)
    lifecycle = PostgresDispatchLifecycle(
        authorization, principal_id, deployment_port
    )
    creation_service = PostgresDispatchCreationService(
        authorization, principal_id, deployment_port
    )
    _, dispatch_route_feasibility, _, _ = _compose_authoritative_npc_patrol_services(connect)
    assignment_service = PostgresAutomaticDispatchAssignmentService(
        connect, authorization, principal_id, creation_service,
        route_feasibility=dispatch_route_feasibility,
    )
    route_executor = PostgresPatrolRouteExecutor(
        field_activity_service, credential, movement_history_reader=movement_reader
    )
    console = PostgresDispatcherConsole(
        board, lifecycle, credential, field_activity_service=field_activity_service,
        field_activity_movement_reader=movement_reader,
        field_activity_observation_reader=observation_reader,
        field_activity_reader=field_reader,
        field_activity_operations_reader=operations_reader,
        patrol_route_executor=route_executor,
        assignment_service=assignment_service,
        deployment_port=deployment_port,
        tick_reader=deployment_port.current_tick,
    )
    return PostgresDispatcherApplication(
        console=console, board=board, field_activity_reader=field_reader,
        field_activity_movement_reader=movement_reader,
        field_activity_observation_reader=observation_reader,
        field_activity_operations_reader=operations_reader,
        field_activity_port=field_activity_port,
        field_activity_service=field_activity_service,
        deployment_port=deployment_port, lifecycle=lifecycle,
        assignment_service=assignment_service,
        patrol_route_planner=DeterministicPatrolRoutePlanner(),
        patrol_route_executor=route_executor,
        npc_patrol_decision_engine=NPCPatrolDecisionEngine(),
        patrol_access_node_resolver=PostgresPatrolAccessNodeResolver(connect),
        connect=connect, npc_recovery_reader=npc_recovery_reader,
        communications_console=communications_console,
    )
