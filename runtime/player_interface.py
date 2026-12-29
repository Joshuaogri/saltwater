"""Low-friction, text-first player command interface for Saltwater.

This is an application layer over the shared runtime kernel. It deliberately
accepts injected durable adapters; it does not pretend an in-memory test store
is a persistent game save.
"""
from __future__ import annotations

from contextvars import ContextVar, Token
from dataclasses import asdict, dataclass, replace
import hashlib
import json
from types import SimpleNamespace
from typing import Any, Callable
from uuid import UUID

from runtime.kernel import KernelError, Lifecycle, RuntimeKernel
from runtime.player_case_selection import InMemoryPlayerCaseSelectionStore
from runtime.recruitment import PostgresRecruitmentService, RecruitmentError
from runtime.player_workspace import (WorkspaceNavigation, WORKSPACE_BY_ID, render_home, render_workspace_catalogue)
from runtime.player_commands import parse_player_command, render_command_help
from runtime.bp02_player_road_navigation import PlayerRoadNavigationUnavailable
from runtime.bp33_civilian_employment import OCCUPATIONS, OCCUPATION_BY_ID, SECTORS, SCHEDULE_TEMPLATES
from runtime.bp33_civilian_roster_store import CivilianRosterStoreError
from runtime.bp16_player_service import PostgresBP16PlayerService, BP16PlayerServiceError
from runtime.bp19_interviews import (InterviewError, create_interview, change_state, add_turn, add_npc_turn, record_notice, assign_participant_role, record_derivative, record_dispute)
from runtime.bp20_surveillance import (SurveillanceError, create_operation, register_source, set_source_status, set_operation_state, record_observation, link_source_record, record_derivative as record_surveillance_derivative, assess_coverage)
from runtime.bp21_intelligence import (IntelligenceError, Hypothesis, receive_item, evaluate_item, correct_item, link_item, change_item_state, create_product, disseminate)
from runtime.bp22_crime_scenes import (SceneError, create_scene, set_scene_state, record_access, add_search_area, update_search_area, add_scene_note, link_recovery_request, add_scene_boundary, update_scene_boundary, record_scene_hazard, update_scene_hazard, record_search_activity, record_scene_handover)
from runtime.bp23_evidence_management import (
    EvidenceError, register_exhibit, accept_initial_custody, dispatch_transfer,
    resolve_transfer, record_condition, set_package_and_seal, submit_for_forensics,
    return_from_forensics, quarantine_exhibit, record_recovery_context,
    record_digital_acquisition, record_exhibit_access, record_disclosure,
    record_court_production, set_retention, dispose_exhibit, record_exception,
    resolve_exception, correct_exhibit, source_version_for_ref,
)
from runtime.bp24_forensic_examination import (ForensicError, request_examination, set_status as set_forensic_status, add_finding, record_sample, link_exhibit_version, record_quality_review, issue_report, add_report_addendum, correct_report)
from runtime.bp25_arrests_warrants import (ActionError, consider_arrest, decide_arrest, record_arrest_execution, record_arrest_safeguards, record_arrest_execution_detail, record_personal_property, create_warrant, decide_warrant, submit_warrant, record_warrant_service, record_warrant_execution, update_warrant, create_search, update_search, record_seizure)
from runtime.bp25_arrests_store import BP25StoreError
from runtime.bp26_custody_detention import (CustodyError, receive_handover, record_welfare_check, record_contact, release_person, begin_transfer, resolve_transfer as resolve_custody_transfer, record_control, record_corrections_admission, record_booking_identity_correction, record_custody_movement, record_access_visit, record_custody_attendance, record_custody_attendance_return,
    record_custody_shift_handover, acknowledge_custody_shift_handover)
from runtime.bp26_custody_controls import AccessArrangement, CustodyIncident, HealthcareEvent, CustodyClock, CustodyCellProfile, CustodyControlError, HandoverDecision, PropertyEntry, CustodyMovement, DetentionAuthority, AccessVisit, BP12IncidentLink, BP12IncidentAcknowledgement, BP12IncidentOutcome, CustodyAttendance, CustodyAttendanceReturn, validate_owner_links
from runtime.bp26_justice_bridge import (
    notify_custody_access_arrangement, create_healthcare_emergency_incident,
    create_custody_incident_report, validate_detention_authority,
    release_under_court_order,
)
from runtime.bp26_custody_store import BP26StoreError
from runtime.bp27_legal_processes import (LegalProcessError, create_referral, submit_referral, decide_referral, add_disclosure_reference, file_with_court)
from runtime.bp27_legal_store import BP27LegalStoreError
from runtime.bp28_courts_outcomes import (CourtError, receive_filing, list_hearing, record_hearing, receive_material, record_verdict, issue_order)
from runtime.bp29_corrections import (CorrectionsError, receive_sentence, admit_custodial_sentence, start_community_supervision, complete_execution, record_release)
from runtime.bp30_governance import (GovernanceError, record_decision, change_decision_status, decision_is_active)
from runtime.bp31_professional_standards import (StandardsError, create_matter, add_allegation, add_source_reference, set_status as set_standards_status, record_finding, record_outcome)
from runtime.bp32_training import (TrainingError, Course, LearnerRecord, TrainingEvent, register_course, enrol, record_attendance, complete_course, assess, award_qualification, qualification_is_valid, withdraw_enrolment, change_qualification_status)
from runtime.bp38_record_store import InMemoryRecordStore
from runtime.bp41_mailbox import BP41MailboxService, MailboxError
from runtime.bp41_notifications_reporting import NotificationReportService, BP41Error
from runtime.bp32_academy import academy_overview, list_schools, describe_school
from runtime.bp32_academy_instructors import build_student_profile, instructor_reply, graduation_conversation_summary, normalise_activity
from runtime.bp32_academy_expansion import (academy_expansion_summary, list_skill_families, describe_skill, list_skill_scenarios, fitness_catalogue, university_timetable, academy_governance, FITNESS_PROGRAMMES, describe_skill_course)
from runtime import bp32_academy_programmes as _bp32_academy_programmes
COURSES = _bp32_academy_programmes.COURSES
COURSE_BY_REF = _bp32_academy_programmes.COURSE_BY_REF
from runtime.bp32_recruit_school import (RecruitCohort, REQUIRED_RECRUIT_MODULES, create_recruit_cohort, graduate_recruit, show_recruit_cohort, advance_recruit_month, record_recruit_practical)
from runtime.bp32_academy_programmes import (COURSES, COURSE_BY_REF, CADRES, ACADEMY_STAFF, ACADEMY_PERSONNEL, ACADEMY_PERSONNEL_BY_POST, ACADEMY_NPC_LEARNERS, MANDATORY_REQUIREMENTS, RANGE_EXERCISES, DRONE_EXERCISES, academy_catalogue_summary, list_courses, describe_course, list_practicals, academy_timetable, academy_staff_organization_chart, run_npc_academy_cycle, pathway_progress, AcademyEligibility, register_academy_eligibility, eligibility_allows, obligations_for_person, obligation_status, book_obligation, assess_obligation, create_honours_referral, assess_honours_referral, issue_honours)
from runtime.bp33_human_resources import (HRError, decide_leave, cancel_leave, leave_is_active, record_attendance as record_hr_attendance, attendance_available_for_payroll)
from runtime.bp34_finance import (FinanceError, JournalLine, post_journal, create_budget, create_commitment, close_commitment)


@dataclass(frozen=True, slots=True)
class PlayerProfile:
    """Game-native player identity; not a real-world account or credential."""

    player_id: str
    display_name: str
    officer_person_id: int | None = None
    career_id: str | None = None
    career_stage: str = "not_started"

    def __post_init__(self) -> None:
        if not self.player_id.strip() or not self.display_name.strip():
            raise ValueError("player_id and display_name are required")
        if self.career_stage not in {"not_started", "recruit", "serving", "former"}:
            raise ValueError("unsupported career stage")


@dataclass(frozen=True, slots=True)
class NPCInterviewPrompt:
    """Interview routing context plus only the NPC's BP42-approved known facts."""
    interview_id: str
    state: str
    current_tick: int
    known_facts: tuple[dict[str, Any], ...] = ()


@dataclass(frozen=True, slots=True)
class CommandResult:
    ok: bool
    message: str
    quit_requested: bool = False


HELP = render_command_help()


class PlayerCommandInterface:
    """Small command router; domain mutations remain with their owning systems."""

    def __init__(self, kernel: RuntimeKernel, profile: PlayerProfile,
                 recruitment: PostgresRecruitmentService | None = None,
                 bp04_lookup: Any | None = None,
                 dispatch_console: Any | None = None,
                 npc_dispatch_console: Any | None = None,
                 hidden_truth_revealer: Callable[[str, str, UUID], str] | None = None,
                 chief_renewal: Any | None = None,
                 chief_selection_cycle: Any | None = None,
                 chief_appointment: Any | None = None,
                 investigation_service: PostgresBP16PlayerService | None = None,
                 npc_interview_responder: Callable[[Any, str, str, str, int], Any] | None = None,
                 npc_source_authorizer: Callable[[str, str, int], bool] | None = None,
                 npc_interview_context_provider: Callable[[str, int], Any] | None = None,
                 interview_store: Any | None = None,
                 surveillance_store: Any | None = None,
                 intelligence_store: Any | None = None,
                 scene_store: Any | None = None,
                 training_record_store: Any | None = None,
                 finance_store: Any | None = None,
                 bp41_mailbox: BP41MailboxService | None = None,
                 bp41_reports: NotificationReportService | None = None,
                 case_port: Any | None = None,
                 road_navigation: Any | None = None,
                 road_travel: Any | None = None,
                 civilian_roster_store: Any | None = None,
                 case_selection_store: Any | None = None,
                 case_selection_key: str | None = None,
                 bp09_resource_read_service: Any | None = None,
                 evidence_store: Any | None = None,
                 forensic_store: Any | None = None,
                 bp25_store: Any | None = None,
                 bp26_store: Any | None = None,
                 legal_store: Any | None = None,
                 court_store: Any | None = None,
                 bp03_person_exists: Callable[[str], bool] | None = None,
                 bp12_incident_service: Any | None = None,
                 bp12_credential_provider: Callable[[str], str] | None = None,
                 bp29_execution_resolver: Callable[[str], Any | None] | None = None,
                 bp30_authority_register_resolver: Callable[[], Any] | None = None,
                 bp26_cell_profile_resolver: Callable[[str, str], Any | None] | None = None,
                 bp26_placement_requirements_resolver: Callable[[str], dict] | None = None,
                 bp26_handover_decision_resolver: Callable[[Any, str, str, int], Any] | None = None):
        self.kernel = kernel
        self.profile = profile
        self.recruitment = recruitment
        self.bp04_lookup = bp04_lookup
        self.dispatch_console = dispatch_console
        self.npc_dispatch_console = npc_dispatch_console
        self.hidden_truth_revealer = hidden_truth_revealer
        self.chief_renewal = chief_renewal
        self.chief_selection_cycle = chief_selection_cycle
        self.chief_appointment = chief_appointment
        self.investigation_service = investigation_service
        self.npc_interview_responder = npc_interview_responder
        self.npc_source_authorizer = npc_source_authorizer
        if npc_interview_context_provider is not None and not callable(npc_interview_context_provider):
            raise TypeError("npc_interview_context_provider must be a trusted callable")
        self.npc_interview_context_provider = npc_interview_context_provider
        self.interview_store = interview_store
        self.surveillance_store = surveillance_store
        self.intelligence_store = intelligence_store
        self.scene_store = scene_store
        self.scene_actor_ref = f"player:{profile.player_id}"
        self.evidence_store = evidence_store
        self.forensic_store = forensic_store
        self.bp25_store = bp25_store
        self.bp26_store = bp26_store
        if legal_store is not None and any(
            not callable(getattr(legal_store, name, None))
            for name in ("get", "list", "save")
        ):
            raise TypeError("legal_store must provide durable BP27 get/list/save")
        self.legal_store = legal_store
        self.bp27_actor_ref = f"player:{profile.player_id}"
        if court_store is not None and any(
            not callable(getattr(court_store, name, None))
            for name in ("get", "list", "save", "resolve_order")
        ):
            raise TypeError("court_store must provide durable BP28 get/list/save/order resolution")
        self.court_store = court_store
        self.bp12_incident_service = bp12_incident_service
        if bp12_credential_provider is not None and not callable(bp12_credential_provider):
            raise TypeError("bp12_credential_provider must be a trusted credential resolver")
        self.bp12_credential_provider = bp12_credential_provider
        if bp29_execution_resolver is not None and not callable(bp29_execution_resolver):
            raise TypeError("bp29_execution_resolver must be a trusted BP29 record resolver")
        self.bp29_execution_resolver = bp29_execution_resolver
        if bp30_authority_register_resolver is not None and not callable(bp30_authority_register_resolver):
            raise TypeError("bp30_authority_register_resolver must be a trusted BP30 authority resolver")
        self.bp30_authority_register_resolver = bp30_authority_register_resolver
        if bp26_cell_profile_resolver is not None and not callable(bp26_cell_profile_resolver):
            raise TypeError("bp26_cell_profile_resolver must be a trusted BP04/BP26 cell source")
        if bp26_placement_requirements_resolver is not None and not callable(bp26_placement_requirements_resolver):
            raise TypeError("bp26_placement_requirements_resolver must be a trusted BP26 placement source")
        self.bp26_cell_profile_resolver = bp26_cell_profile_resolver
        self.bp26_placement_requirements_resolver = bp26_placement_requirements_resolver
        if bp26_handover_decision_resolver is not None and not callable(bp26_handover_decision_resolver):
            raise TypeError("bp26_handover_decision_resolver must be a trusted NPC Director decision provider")
        self.bp26_handover_decision_resolver = bp26_handover_decision_resolver
        if bp03_person_exists is not None and not callable(bp03_person_exists):
            raise TypeError("bp03_person_exists must be a trusted BP03 canonical person resolver")
        self.bp03_person_exists = bp03_person_exists
        self.bp26_actor_ref = f"player:{profile.player_id}"
        self.bp25_actor_ref = f"player:{profile.player_id}"
        self.forensic_actor_ref = f"player:{profile.player_id}"
        self.evidence_actor_ref = f"player:{profile.player_id}"
        self.intelligence_actor_ref = f"player:{profile.player_id}"
        self.training_record_store = training_record_store if training_record_store is not None else InMemoryRecordStore()
        if finance_store is not None and any(
            not callable(getattr(finance_store, name, None))
            for name in ("list_budgets", "list_commitments", "list_journals", "create_budget", "create_commitment", "close_commitment", "post_journal")
        ):
            raise TypeError("finance_store must provide durable BP34 finance operations")
        self.finance_store = finance_store
        self.bp41_mailbox = bp41_mailbox
        self.bp41_reports = bp41_reports
        self.case_port = case_port
        self.road_navigation = road_navigation
        self.road_travel = road_travel
        self.civilian_roster_store = civilian_roster_store
        self.bp09_resource_read_service = bp09_resource_read_service
        if bp09_resource_read_service is not None and any(
            not callable(getattr(bp09_resource_read_service, name, None))
            for name in ("unit_readiness", "unit_inventory")
        ):
            raise TypeError("BP09 resource read service must provide unit_readiness and unit_inventory")
        self.case_selection_store = (
            case_selection_store if case_selection_store is not None
            else InMemoryPlayerCaseSelectionStore()
        )
        if any(not callable(getattr(self.case_selection_store, name, None))
               for name in ("get_selected", "select", "clear")):
            raise TypeError("case_selection_store must provide get_selected, select and clear")
        self.case_selection_key = (
            profile.player_id if case_selection_key is None else case_selection_key
        )
        if not isinstance(self.case_selection_key, str) or not self.case_selection_key.strip():
            raise ValueError("case_selection_key must be non-empty text")
        self._bp42_authorize_context: ContextVar[
            Callable[[str, str, str], bool] | None
        ] = ContextVar("player_interface_bp42_authorizer", default=None)
        self._bp42_reveal_session_context: ContextVar[UUID | None] = ContextVar(
            "player_interface_bp42_reveal_session", default=None
        )
        self._surveillance: dict[str, Any] = {}
        self._interviews: dict[str, Any] = {}
        self._intelligence_items: dict[str, Any] = {}
        self._intelligence_products: dict[str, Any] = {}
        self._intelligence_disseminations: dict[str, Any] = {}
        self._scenes: dict[str, Any] = {}
        self._exhibits: dict[str, Any] = {}
        self._forensic_examinations: dict[str, Any] = {}
        self._arrests: dict[str, Any] = {}
        self._warrants: dict[str, Any] = {}
        self._searches: dict[str, Any] = {}
        self._custody_records: dict[str, Any] = {}
        self._legal_processes: dict[str, Any] = {}
        self._court_proceedings: dict[str, Any] = {}
        self._corrections: dict[str, Any] = {}
        self._governance_decisions: dict[str, Any] = {}
        self._standards_matters: dict[str, Any] = {}
        self._training_courses: dict[tuple[str, str], Any] = {}
        self._training_records: dict[str, Any] = {}
        self._recruit_cohorts: dict[str, Any] = {}
        self._academy_career_handoffs: dict[str, str] = {}
        self._academy_personnel_handoffs: dict[str, dict[str, str]] = {}
        self._academy_appeals: dict[str, dict[str, str]] = {}
        self._academy_eligibility: dict[str, Any] = {}
        self._academy_practical_records: dict[str, dict[str, Any]] = {}
        self._academy_obligations: dict[tuple[str, str], Any] = {}
        self._academy_honours_referrals: dict[str, Any] = {}
        self._academy_credits: dict[str, list[tuple[str, int]]] = {}
        self._academy_credit_records: set[str] = set()
        self._academy_notifications: dict[str, list[str]] = {}
        self._academy_calendar_month = 1
        self._academy_fitness_records: dict[tuple[str, str], dict[str, int]] = {}
        self._academy_instructor_conversations: dict[str, list[dict[str, str]]] = {}
        self._academy_graduation_summaries: dict[str, str] = {}
        self._academy_npc_cycles: dict[int, Any] = {}
        self._academy_npc_progress: dict[str, dict[str, int]] = {
            person_ref: {"course_index": 0, "attempt": 1, "cycle": 1}
            for person_ref, _, _ in ACADEMY_NPC_LEARNERS
        }
        for person_ref, _, cadre in ACADEMY_NPC_LEARNERS:
            self._academy_eligibility[person_ref] = register_academy_eligibility(
                person_ref, 28, 0 if cadre == "RECRUIT" else 4, cadre,
                "NPC-ACADEMY-ELIGIBILITY-AUTHORITY",
            )
        self._hr_leave_records: dict[str, Any] = {}
        self._hr_attendance_records: dict[str, Any] = {}
        self._finance_budgets: dict[str, Any] = {}
        self._finance_commitments: dict[str, Any] = {}
        self._finance_journals: dict[str, Any] = {}
        self._restore_training_state()
        self.workspace_navigation = WorkspaceNavigation()
        self._commands: dict[str, Callable[[], CommandResult]] = {
            "help": self._help,
            "status": self._status,
            "profile": self._profile,
            "recruit": self._recruit,
            "career": self._career,
            "start": self._start,
            "pause": self._pause,
            "resume": self._resume,
            "quit": self._quit,
            "home": self._home,
            "workspaces": self._workspaces,
            "back": self._back,
            "where": self._where,
            "dispatch": self._dispatch,
            "bingo": self._bingo,
        }

    @property
    def selected_case_id(self) -> str | None:
        """Current case selection for this authenticated player session."""
        return self.case_selection_store.get_selected(self.case_selection_key)

    def clear_selected_case(self) -> None:
        """Clear session UI context before any new case selection attempt."""
        self.case_selection_store.clear(self.case_selection_key)

    def bind_bp42_authorizer(
        self, authorize: Callable[[str, str, str], bool]
    ) -> Token[Callable[[str, str, str], bool] | None]:
        """Bind a trusted BP42 callback in this request's execution context."""
        if not callable(authorize):
            raise TypeError("BP42 authorizer must be callable")
        return self._bp42_authorize_context.set(authorize)

    def reset_bp42_authorizer(
        self, token: Token[Callable[[str, str, str], bool] | None]
    ) -> None:
        self._bp42_authorize_context.reset(token)

    def set_bp42_authorizer(
        self, authorize: Callable[[str, str, str], bool] | None
    ) -> None:
        """Test helper for setting the BP42 callback in the current context."""
        if authorize is not None and not callable(authorize):
            raise TypeError("BP42 authorizer must be callable or None")
        self._bp42_authorize_context.set(authorize)

    def bind_bp42_reveal_session(self, session_id: UUID) -> Token[UUID | None]:
        """Bind the verified BP42 session only for this authorized reveal dispatch."""
        if not isinstance(session_id, UUID):
            raise TypeError("BP42 reveal session must be a verified UUID")
        return self._bp42_reveal_session_context.set(session_id)

    def reset_bp42_reveal_session(self, token: Token[UUID | None]) -> None:
        self._bp42_reveal_session_context.reset(token)

    def set_bp42_reveal_session(self, session_id: UUID | None) -> None:
        """Test helper for setting a verified reveal session in the current context."""
        if session_id is not None and not isinstance(session_id, UUID):
            raise TypeError("BP42 reveal session must be a UUID or None")
        self._bp42_reveal_session_context.set(session_id)

    def _bp42_allowed(self, action: str, resource: str, purpose: str) -> bool:
        authorize = self._bp42_authorize_context.get()
        if not callable(authorize):
            return False
        try:
            return authorize(action, resource, purpose) is True
        except Exception:
            return False

    def _bp42_require(self, action: str, resource: str, purpose: str) -> None:
        if not self._bp42_allowed(action, resource, purpose):
            raise PermissionError("BP42 access denied.")

    def _bp42_sources(self, source_refs: tuple[str, ...], purpose: str) -> None:
        for source_ref in dict.fromkeys(source_refs):
            if isinstance(source_ref, str) and source_ref.strip():
                resource = source_ref.strip()
                if not resource.casefold().startswith("source:"):
                    resource = f"source:{resource}"
                self._bp42_require("read", resource, f"{purpose}:source")

    def _bp42_target(self, target_kind: str, target_ref: str, purpose: str) -> None:
        kind = target_kind.strip().upper()
        resource = f"person:{target_ref}" if kind == "PERSON" else f"target:{kind.lower()}:{target_ref}"
        self._bp42_require("read", resource, f"{purpose}:target")

    def _bp42_exhibits(self, exhibit_refs: tuple[str, ...], purpose: str) -> None:
        for exhibit_ref in dict.fromkeys(exhibit_refs):
            if isinstance(exhibit_ref, str) and exhibit_ref.strip():
                ref = exhibit_ref.strip()
                self._bp42_require("read", f"exhibit:{ref}", f"{purpose}:exhibit")
                self._bp42_require("read", f"source:{ref}", f"{purpose}:source")

    def _bp42_filter_fields(
        self, values: dict[str, Any], *, action: str, resource: str, purpose: str
    ) -> dict[str, Any]:
        return {
            name: value for name, value in values.items()
            if self._bp42_allowed(action, f"{resource}/field/{name}", purpose)
        }

    def _bp05_require_selection_read(self) -> None:
        self._bp42_require(
            "bp05.chief.selection.read", "chief-selection:current", "chief_succession"
        )

    def _bp05_require_shortlist_candidate_reads(self) -> None:
        """Require a separate read grant for every candidate disclosed in the shortlist."""
        if self.chief_selection_cycle is None:
            return
        current = self.chief_selection_cycle.current_cycle()
        if current is None:
            return
        _cycle_id, shortlist, _selection_route = current
        for row in shortlist:
            self._bp42_require(
                "bp05.chief.selection.candidate.read",
                f"personnel:{row['personnel_id']}",
                "chief_succession",
            )

    def execute(self, line: str) -> CommandResult:
        parsed = parse_player_command(line)
        if not parsed.ok:
            error = parsed.error
            if error.code.value == "empty_input":
                return CommandResult(True, error.message)
            return CommandResult(False, error.message)
        command = parsed.command
        if command.token in {"find", "inspect"}:
            return self._property_lookup(command.token, command.arguments)
        if command.token == "resources":
            return self._resources(command.arguments)
        if command.token == "navigate":
            return self._navigate(command.arguments)
        if command.token == "travel":
            return self._travel(command.arguments)
        if command.token == "dispatch":
            return self._dispatch(command.arguments)
        if command.token == "chief":
            return self._chief(command.arguments)
        if command.token == "mail":
            return self._mail(command.arguments)
        if command.token == "case":
            return self._case(command.arguments)
        if command.token == "investigation":
            return self._investigation(command.arguments)
        if command.token == "interview":
            return self._interview(command.arguments)
        if command.token == "surveillance":
            return self._surveillance_command(command.arguments)
        if command.token == "intelligence":
            return self._intelligence(command.arguments)
        if command.token == "scene":
            return self._scene_command(command.arguments)
        if command.token == "evidence":
            return self._evidence_command(command.arguments)
        if command.token == "forensics":
            return self._forensics_command(command.arguments)
        if command.token == "arrest":
            return self._arrest_command(command.arguments)
        if command.token == "custody":
            return self._custody_command(command.arguments)
        if command.token == "legal":
            return self._legal_command(command.arguments)
        if command.token == "court":
            return self._court_command(command.arguments)
        if command.token == "corrections":
            return self._corrections_command(command.arguments)
        if command.token == "governance":
            return self._governance_command(command.arguments)
        if command.token == "standards":
            return self._standards_command(command.arguments)
        if command.token == "academy":
            return self._academy_command(command.arguments)
        if command.token == "training":
            return self._training_command(command.arguments)
        if command.token == "hr":
            return self._hr_command(command.arguments)
        if command.token == "finance":
            return self._finance_command(command.arguments)
        if command.token == "workspace":
            self.workspace_navigation = self.workspace_navigation.select(command.arguments[0])
            return CommandResult(True, f"Current workspace: {WORKSPACE_BY_ID[self.workspace_navigation.current].label}")
        handler = self._commands.get(command.token)
        if handler is None:
            return CommandResult(False, "Command unavailable.")
        try:
            return handler()
        except KernelError as exc:
            return CommandResult(False, str(exc))


    def _resources(self, arguments: tuple[str, ...]) -> CommandResult:
        """Show BP09 read projections only after unit- and field-scoped BP42 checks."""
        if self.bp09_resource_read_service is None:
            return CommandResult(False, "BP09 resource read service is not connected.")
        operation, unit_id = arguments
        resource = f"police-resources:unit:{unit_id}"
        try:
            self._bp42_require("bp09.resources.unit.read", resource, "police_workflow")
            if operation == "readiness":
                record = self.bp09_resource_read_service.unit_readiness(unit_id)
                visible = self._bp42_filter_fields(
                    record, action="bp09.resources.read_field",
                    resource=resource, purpose="police_workflow",
                )
                if not visible:
                    return CommandResult(False, "No resource-readiness fields are authorised.")
                labels = {
                    "unit_id": "Unit",
                    "resources_ready": "Resources ready",
                    "requirement_count": "Requirements",
                    "satisfied_requirements": "Satisfied",
                }
                lines = ["BP09 unit resource readiness"]
                for key in ("unit_id", "resources_ready", "requirement_count",
                            "satisfied_requirements"):
                    if key in visible:
                        value = visible[key]
                        if key == "resources_ready":
                            value = "yes" if value is True else "no" if value is False else "unknown"
                        lines.append(f"{labels[key]}: {value}")
                return CommandResult(True, "\n".join(lines))

            rows = self.bp09_resource_read_service.unit_inventory(unit_id)
            if not rows:
                return CommandResult(True, f"No resource inventory entries are recorded for {unit_id}.")
            lines = [f"BP09 unit resource inventory — {unit_id}"]
            for row in rows:
                model_id = row.get("resource_model_id")
                if not isinstance(model_id, str) or not model_id:
                    continue
                model_resource = f"{resource}/model:{model_id}"
                visible = self._bp42_filter_fields(
                    row, action="bp09.resources.read_field",
                    resource=model_resource, purpose="police_workflow",
                )
                if not visible:
                    continue
                title = visible.get("model_name") or visible.get("resource_model_id") or "Restricted model"
                lines.append(str(title))
                for key, label in (
                    ("minimum_quantity", "Required"),
                    ("allocated_quantity", "Allocated"),
                    ("serviceable_quantity", "Serviceable"),
                ):
                    if key in visible:
                        lines.append(f"  {label}: {visible[key]}")
            if len(lines) == 1:
                return CommandResult(False, "No resource-inventory fields are authorised.")
            return CommandResult(True, "\n".join(lines))
        except PermissionError:
            return CommandResult(False, "Access denied.")
        except LookupError:
            return CommandResult(False, "Unit resource record not found.")
        except Exception:
            return CommandResult(False, "BP09 resource information is unavailable.")

    def _navigate(self, arguments: tuple[str, ...]) -> CommandResult:
        if self.road_navigation is None:
            return CommandResult(False, "BP02 player road navigation is not connected.")
        try:
            if len(arguments) == 2 and arguments[0] == "road":
                return CommandResult(True, self.road_navigation.find_road_nodes(arguments[1]))
            mode, origin_ref, destination_ref = arguments
            current_tick = self.kernel.status().world_tick
            preview = self.road_navigation.preview(
                mode=mode,
                origin_ref=origin_ref,
                destination_ref=destination_ref,
                effective_tick=current_tick,
            )
            return CommandResult(True, preview)
        except PlayerRoadNavigationUnavailable as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Road route preview unavailable. No route was guessed and no game time advanced.")

    def _travel(self, arguments: tuple[str, ...]) -> CommandResult:
        if self.road_travel is None:
            return CommandResult(False, "BP02 player road travel is not connected.")
        try:
            action = arguments[0]
            if action == "status":
                return CommandResult(True, self.road_travel.status())
            from uuid import UUID
            if action == "start":
                result = self.road_travel.start(
                    mode=arguments[1], origin_ref=arguments[2],
                    destination_ref=arguments[3], journey_id=UUID(arguments[4]),
                )
            elif action == "continue":
                result = self.road_travel.continue_journey(UUID(arguments[1]))
            elif action == "stop":
                result = self.road_travel.stop(UUID(arguments[1]))
            else:
                return CommandResult(False, "Unsupported road travel action.")
            return CommandResult(True, result)
        except Exception as exc:
            from runtime.bp02_player_road_travel import PlayerRoadTravelUnavailable
            if isinstance(exc, PlayerRoadTravelUnavailable):
                return CommandResult(False, str(exc))
            return CommandResult(
                False,
                "Road travel could not complete. Check travel status before retrying; any committed junction progress is preserved.",
            )

    def _property_lookup(self, operation: str, arguments: tuple[str, ...]) -> CommandResult:
        if self.bp04_lookup is None:
            return CommandResult(False, "Property lookup service is not connected.")
        try:
            lookup = self.bp04_lookup
            if callable(lookup) and not callable(getattr(lookup, "search", None)):
                lookup = lookup()
                if lookup is None:
                    return CommandResult(False, "Property lookup service is not connected.")
                self.bp04_lookup = lookup
            entity_type = arguments[0]
            if operation == "find":
                matches = lookup.search(entity_type, " ".join(arguments[1:]), limit=10)
                if not matches:
                    return CommandResult(True, f"No {entity_type} records matched that search.")
                lines = [f"Matches: {len(matches)} (maximum 10)"]
                for row in matches:
                    if entity_type == "address":
                        label = row.get("address_label") or row.get("address_id")
                        lines.append(f"{row['address_id']} | {label} | property {row.get('property_id')}")
                        lines.append(f"  source: {row.get('source_ref') or 'not recorded'}")
                        lines.append("  recorded/effective time: " + str(row.get('recorded_at') or row.get('effective_from') or "not recorded"))
                        lines.append("  uncertainty: " + str(row.get('uncertainty') or "inspect for record details"))
                    elif entity_type == "business":
                        label = row.get("trading_name") or row.get("registered_name") or row.get("business_id")
                        lines.append(f"{row['business_id']} | {label} | {row.get('sector')}")
                        lines.append(f"  status: {row.get('status') or 'not recorded'}")
                        provenance = row.get("provenance") or {}
                        lines.append(f"  source: {provenance.get('source_ref') or provenance.get('source_basis') or 'inspect for record details'}")
                        lines.append(f"  recorded/effective time: {provenance.get('recorded_at') or provenance.get('effective_from') or 'not recorded'}")
                        lines.append(f"  uncertainty: {provenance.get('uncertainty') or 'not recorded'}")
                    else:
                        lines.append(
                            f"{row['property_id']} | {row.get('primary_use')} | "
                            f"{row.get('source_district_id')} / {row.get('source_neighbourhood_id')}"
                        )
                        lines.append(
                            f"  status: {row.get('canonical_status') or row.get('site_state') or 'not recorded'}"
                        )
                        provenance = row.get("provenance") or {}
                        lines.append(f"  source: {provenance.get('source_ref') or provenance.get('source_basis') or 'inspect for record details'}")
                        lines.append(f"  recorded/effective time: {provenance.get('recorded_at') or provenance.get('effective_from') or 'not recorded'}")
                        lines.append(f"  uncertainty: {provenance.get('uncertainty') or 'not recorded'}")
                lines.append(f"Use inspect <entity-type> <stable-id> for full details, source and uncertainty where recorded.")
                return CommandResult(True, "\n".join(lines))

            identifier = arguments[1]
            if entity_type == "property":
                detail = lookup.property_detail(identifier)
                if detail is None:
                    return CommandResult(True, "Property not found.")
                prop, address = detail["property"], detail["address"]
                provenance = prop.get("provenance", {})
                lines = [
                    f"Property: {prop['property_id']}",
                    f"Address: {(address or {}).get('address_label', 'not recorded')}",
                    f"Use: {prop.get('primary_use')}",
                    f"District / neighbourhood: {prop.get('source_district_id')} / {prop.get('source_neighbourhood_id')}",
                    f"Buildings: {len(detail['buildings'])}",
                    "Businesses: " + (", ".join(
                        row.get("trading_name") or row.get("registered_name") or row["business_id"]
                        for row in detail["businesses"]
                    ) or "none linked"),
                    f"Geography: {detail['geography_binding']}",
                    f"Record origin / assertion: {provenance.get('origin_class', 'unclassified')} / {provenance.get('assertion_class', 'unclassified')}",
                    f"Source: {provenance.get('source_ref') or provenance.get('source_basis') or provenance.get('source_dataset') or 'not recorded'}",
                    f"Recorded / effective time: {provenance.get('recorded_at') or provenance.get('effective_from') or 'not recorded'}",
                    f"Uncertainty: {provenance.get('uncertainty') or 'none explicitly recorded'}",
                ]
                return CommandResult(True, "\n".join(lines))
            if entity_type == "address":
                detail = lookup.address_detail(identifier)
                if detail is None:
                    return CommandResult(True, "Address not found.")
                address = detail["address"]
                return CommandResult(True, "\n".join((
                    f"Address: {address['address_id']}",
                    f"Label: {address.get('address_label')}",
                    f"Property: {address.get('property_id')}",
                    f"Road / district / neighbourhood: {address.get('road_id')} / {address.get('district_id')} / {address.get('neighbourhood_id')}",
                    f"Source: {address.get('source_ref') or 'not recorded'}",
                    f"Recorded / effective time: {address.get('recorded_at') or address.get('effective_from') or 'not recorded'}",
                    f"Uncertainty: {address.get('uncertainty') or 'not recorded'}",
                    f"Geography: {detail['geography_binding']}",
                )))
            if entity_type == "business":
                detail = lookup.business_detail(identifier)
                if detail is None:
                    return CommandResult(True, "Business not found.")
                business = detail["business"]
                provenance = business.get("provenance", {})
                lines = [
                    f"Business: {business['business_id']}",
                    f"Name: {business.get('trading_name') or business.get('registered_name')}",
                    f"Sector: {business.get('sector')}",
                    f"Status: {business.get('status')}",
                    f"Establishments: {len(detail['establishments'])}",
                    f"Staffing band: {business.get('employee_band') or 'not recorded'}",
                    f"Record origin / assertion: {provenance.get('origin_class', 'unclassified')} / {provenance.get('assertion_class', 'unclassified')}",
                    f"Source: {provenance.get('source_ref') or provenance.get('source_basis') or provenance.get('source_dataset') or 'not recorded'}",
                    f"Recorded / effective time: {provenance.get('recorded_at') or provenance.get('effective_from') or 'not recorded'}",
                    f"Uncertainty: {provenance.get('uncertainty') or 'none explicitly recorded'}",
                ]
                for row in detail["establishments"][:20]:
                    address = row.get("address") or {}
                    lines.append(
                        f"{row['establishment_id']} | {row.get('establishment_name')} | "
                        f"{address.get('address_label', 'address unavailable')} | "
                        f"property {row.get('property_id')}"
                    )
                return CommandResult(True, "\n".join(lines))

            record = lookup.get(entity_type, identifier)
            if record is None:
                return CommandResult(True, f"{entity_type.replace('_', ' ').title()} not found.")
            # Access modes, door/floor locators and other physical-security
            # details are not part of the ordinary player-facing lookup view.
            fields = (
                "property_id", "building_id", "premises_id", "unit_id",
                "business_id", "establishment_id", "address_id",
                "building_use", "primary_function", "primary_use",
            )
            lines = [f"{entity_type.replace('_', ' ').title()}: {identifier}"]
            for field in fields:
                if field in record and record[field] is not None:
                    lines.append(f"{field.replace('_', ' ').title()}: {record[field]}")
            return CommandResult(True, "\n".join(lines))
        except (KeyError, ValueError):
            return CommandResult(False, "Property lookup unavailable.")
        except Exception:
            return CommandResult(False, "Property lookup unavailable.")

    def _bingo(self) -> CommandResult:
        """Reveal case truth only through the trusted, gateway-authorised service."""
        if self.hidden_truth_revealer is None:
            return CommandResult(False, "Hidden-truth reveal service is not connected.")
        try:
            selected_case_id = self.selected_case_id
            if selected_case_id is None:
                return CommandResult(False, "Select a case with case show <case-id> before requesting its hidden truth.")
            self._bp42_require(
                "reveal_hidden_truth",
                f"hidden_truth/case/{selected_case_id}",
                "player_requested_reveal",
            )
            session_id = self._bp42_reveal_session_context.get()
            if not isinstance(session_id, UUID):
                raise PermissionError("verified BP42 reveal session is unavailable")
            result = self.hidden_truth_revealer(
                self.profile.player_id, selected_case_id, session_id
            )
            if not isinstance(result, str) or not result.strip():
                return CommandResult(False, "No revealable hidden truth is available.")
            return CommandResult(True, result)
        except PermissionError:
            return CommandResult(False, "Access denied.")
        except Exception:
            return CommandResult(False, "Hidden-truth reveal is unavailable.")

    def _dispatch(self, arguments: tuple[str, ...] = ()):
        if self.dispatch_console is not None and callable(
            getattr(self.dispatch_console, "execute", None)
        ):
            try:
                return CommandResult(True, self.dispatch_console.execute(arguments))
            except Exception:
                return CommandResult(False, "Dispatch command failed. Check the authorised dispatch record before retrying.")
        if self.npc_dispatch_console is not None:
            try:
                return CommandResult(True, self.npc_dispatch_console.execute(arguments))
            except Exception:
                return CommandResult(False, "NPC dispatch command failed. Check the deployment record before retrying.")
        if arguments:
            return CommandResult(False, "Dispatch commands are not connected. Use dispatch to view the board.")
        if self.dispatch_console is None:
            return CommandResult(False, "Dispatcher console is not connected.")
        try:
            snapshot = self.dispatch_console.snapshot(incident_limit=25)
            return CommandResult(True, self.dispatch_console.render(snapshot))
        except Exception:
            return CommandResult(False, "Dispatcher console is unavailable.")

    def _mail(self, arguments: tuple[str, ...] = ()) -> CommandResult:
        action = arguments[0] if arguments else "inbox"
        actor_ref = f"player:{self.profile.player_id}"
        if action in {"reports", "report"}:
            if self.bp41_reports is None:
                return CommandResult(False, "BP41 reporting is not connected to the canonical report store.")
            try:
                if action == "reports":
                    reports = self.bp41_reports.list_reports(actor_ref=actor_ref)
                    if not reports:
                        return CommandResult(True, "No issued reports are available to this player.")
                    lines = [f"Reports · {len(reports)}"]
                    for report in reports:
                        lines.append(
                            f"{report.report_id} | {report.state.value.upper()} | "
                            f"{report.report_type}:{report.scope} | tick {report.generated_tick} | {report.period_label}"
                        )
                    return CommandResult(True, "\n".join(lines))
                if len(arguments) != 2:
                    return CommandResult(False, "Use mail report <report-uuid>.")
                from uuid import UUID
                report = self.bp41_reports.get_report(UUID(arguments[1]), actor_ref=actor_ref)
                return CommandResult(True,
                    f"From: BP41 Reporting Service\nSubject: {report.report_type} · {report.scope}"
                    f"\nTick: {report.generated_tick}\nPeriod: {report.period_label}"
                    f"\nState: {report.state.value}\nReconciliation: {report.reconciliation_state}"
                    f"\nSources: {', '.join(report.source_refs)}"
                    f"\nSource versions: {', '.join(report.source_versions) or 'Not supplied'}"
                    f"\nOutput SHA-256: {report.output_sha256}"
                    f"\nLimitations: {'; '.join(report.limitations) or 'None'}\n\n{report.content}")
            except (BP41Error, ValueError) as exc:
                return CommandResult(False, str(exc))
        if self.bp41_mailbox is None:
            return CommandResult(False, "BP41 mailbox is not connected to the authoritative personnel directory.")
        try:
            if action == "directory":
                rows = self.bp41_mailbox.list_recipients(
                    " ".join(arguments[1:]), actor_ref=actor_ref
                )
                if not rows:
                    return CommandResult(True, "No active NPC personnel matched the directory search.")
                lines = ["ACTIVE POLICE PERSONNEL DIRECTORY"]
                lines.extend(f"{row['person_ref']} | {row['display_name']}" for row in rows)
                return CommandResult(True, "\n".join(lines))
            if action in {"inbox", "sent", "archived", "notifications", "drafts"}:
                folder = "archive" if action == "archived" else action
                messages = self.bp41_mailbox.list_folder(folder, actor_ref=actor_ref)
                if not messages:
                    return CommandResult(True, f"{action.title()} is empty.")
                lines = [f"{action.title()} · {len(messages)} message(s)"]
                for item in messages:
                    is_received = action in {"inbox", "notifications"}
                    peer = item.sender_ref if is_received else item.recipient_ref
                    state = "DRAFT" if item.message_kind == "draft" else "UNREAD" if item.unread and is_received else "READ" if is_received else "SENT"
                    lines.append(f"{item.message_id} | {state} | {peer} | tick {item.created_tick} | {item.subject}")
                return CommandResult(True, "\n".join(lines))
            if action in {"send", "draft"} and len(arguments) == 4:
                if action == "draft":
                    item = self.bp41_mailbox.save_draft(arguments[1], arguments[2], arguments[3], actor_ref=actor_ref)
                    return CommandResult(True, f"Draft {item.message_id} saved for {item.recipient_ref}.")
                item = self.bp41_mailbox.send(arguments[1], arguments[2], arguments[3], actor_ref=actor_ref)
                return CommandResult(True, f"Message {item.message_id} sent to {item.recipient_ref}.")
            if action == "send-draft" and len(arguments) == 2:
                from uuid import UUID
                item = self.bp41_mailbox.send_draft(UUID(arguments[1]), actor_ref=actor_ref)
                return CommandResult(True, f"Message {item.message_id} sent to {item.recipient_ref}.")
            if action in {"read", "open"} and len(arguments) == 2:
                from uuid import UUID
                item = self.bp41_mailbox.open_message(UUID(arguments[1]), actor_ref=actor_ref)
                return CommandResult(True, f"From: {item.sender_ref}\nSubject: {item.subject}\nTick: {item.created_tick}\n\n{item.body}")
            if action == "archive" and len(arguments) == 2:
                from uuid import UUID
                item = self.bp41_mailbox.archive(UUID(arguments[1]), actor_ref=actor_ref)
                return CommandResult(True, f"Message {item.message_id} archived.")
            return CommandResult(False, 'Use mail directory [search], mail inbox, mail notifications, mail sent, mail drafts, mail archived, mail reports, mail report <report-uuid>, mail open <message-uuid>, mail draft <person-ref> "subject" "message", mail send-draft <message-uuid>, mail send <person-ref> "subject" "message", mail read <message-uuid>, or mail archive <message-uuid>.')
        except (MailboxError, ValueError) as exc:
            return CommandResult(False, "Mailbox action unavailable.")

    def _case(self, arguments: tuple[str, ...] = ()) -> CommandResult:
        if self.case_port is None:
            return CommandResult(False, "BP15 case ledger is not connected.")
        action = arguments[0] if arguments else ""
        try:
            if action == "show":
                # A failed or denied new selection must never leave an older case
                # eligible for a subsequent standalone bingo command.
                self.clear_selected_case()
                record = self.case_port.get_case(arguments[1])
                if record is None:
                    return CommandResult(True, "Case not found.")
                visible = self._bp42_filter_fields(
                    {
                        "title": record.get("title"),
                        "case_state": record.get("case_state"),
                        "owner_ref": record.get("owner_ref"),
                        "last_event_tick": record.get("last_event_tick"),
                    },
                    action="bp15.case.read_field",
                    resource=f"case:{arguments[1]}",
                    purpose="case_view",
                )
                if not visible:
                    return CommandResult(True, f"Case {arguments[1]} has no fields available to this session.")
                selected_case_id = record.get("case_id")
                if (not isinstance(selected_case_id, str)
                        or not selected_case_id.strip()
                        or selected_case_id != arguments[1]):
                    return CommandResult(False, "Case action unavailable.")
                self.case_selection_store.select(self.case_selection_key, selected_case_id)
                labels = {
                    "title": "Title",
                    "case_state": "State",
                    "owner_ref": "Owner",
                    "last_event_tick": "Last event tick",
                }
                lines = [f"Case: {record['case_id']}"]
                lines.extend(
                    f"{labels[name]}: {value if value is not None else 'not recorded'}"
                    for name, value in visible.items()
                )
                return CommandResult(True, "\n".join(lines))
            if action == "assign":
                case_id, expected_ref, new_ref, reason, source_ref, idempotency_key = arguments[1:]
                result = self.case_port.assign_case_owner(
                    case_id=case_id,
                    expected_owner_ref=None if expected_ref == "-" else expected_ref,
                    new_owner_ref=new_ref,
                    actor_ref=self.profile.player_id,
                    tick=self.kernel.status().world_tick,
                    reason=reason,
                    source_ref=source_ref,
                    idempotency_key=idempotency_key,
                )
                return CommandResult(
                    True,
                    f"Case {result['case_id']} assigned to {result['owner_ref']}."
                    + (" (idempotent replay)" if result.get("replayed") else ""),
                )
            return CommandResult(False, "Use case show|assign.")
        except (ValueError, KeyError) as exc:
            return CommandResult(False, "Case action unavailable.")
        except Exception:
            return CommandResult(False, "Case action failed. Check the case ledger before retrying.")

    def _chief(self, arguments: tuple[str, ...] = ()) -> CommandResult:
        """Handle player Chief renewal and succession commands."""
        action = arguments[0] if arguments else "status"
        try:
            if action in {"status", "accept", "reject"}:
                if self.chief_renewal is None:
                    return CommandResult(False, "Chief renewal service is not connected.")
                if action == "status":
                    offer = self.chief_renewal.pending_offer()
                    if offer is None:
                        return CommandResult(True, "No Chief renewal offer is currently pending for your character.")
                    return CommandResult(True, f"Chief renewal offer for term {offer.term_id} is due at tick {offer.due_tick}. You may respond with chief accept or chief reject.")
                event_id = self.chief_renewal.respond(action)
                decision = "accepted" if action == "accept" else "rejected"
                if action == "reject":
                    return CommandResult(True, f"Your Chief renewal offer was rejected. Event {event_id} recorded. The succession cycle will open at the next term boundary.")
                return CommandResult(True, f"Your Chief renewal offer was {decision}. Event {event_id} recorded.")
            if self.chief_selection_cycle is None:
                return CommandResult(False, "Chief succession service is not connected.")
            if action == "selection":
                self._bp05_require_selection_read()
                self.chief_selection_cycle.open_for_current_outgoing_term()
                self._bp05_require_shortlist_candidate_reads()
                return CommandResult(True, self.chief_selection_cycle.render_current_cycle())
            if action == "interview":
                from uuid import UUID
                personnel_id = UUID(arguments[1])
                scores = tuple(int(value) for value in arguments[2:])
                self._bp05_require_selection_read()
                self._bp05_require_shortlist_candidate_reads()
                assessment_id = self.chief_selection_cycle.record_interview(personnel_id, scores)
                return CommandResult(True, f"Interview assessment {assessment_id} recorded.\n{self.chief_selection_cycle.render_current_cycle()}")
            if action == "appoint":
                if self.chief_appointment is None:
                    return CommandResult(False, "Chief appointment service is not connected.")
                current = self.chief_selection_cycle.current_cycle()
                if current is None:
                    return CommandResult(False, "No Chief selection cycle is open at the current tick.")
                result = self.chief_appointment.appoint(current[0])
                return CommandResult(True, f"Chief appointed: {result.selection.selected_service_number}. Effective tick {result.effective_tick}.")
            return CommandResult(False, "Unsupported Chief command.")
        except PermissionError:
            return CommandResult(False, "Access denied.")
        except Exception:
            return CommandResult(False, "Chief command unavailable. Check the current succession record before retrying.")

    def _home(self) -> CommandResult:
        return CommandResult(True, render_home(self.profile, self.kernel.status(), self.workspace_navigation))

    def _workspaces(self) -> CommandResult:
        return CommandResult(True, render_workspace_catalogue(self.workspace_navigation.current))

    def _back(self) -> CommandResult:
        self.workspace_navigation = self.workspace_navigation.back()
        return CommandResult(True, f"Current workspace: {WORKSPACE_BY_ID[self.workspace_navigation.current].label}")

    def _where(self) -> CommandResult:
        current = WORKSPACE_BY_ID[self.workspace_navigation.current]
        return CommandResult(True, f"Workspace: {current.label} ({current.id})\nSelected record: none\nCapability: {current.availability}")

    def _investigation(self, arguments: tuple[str, ...]) -> CommandResult:
        if self.investigation_service is None:
            return CommandResult(False, "BP16 investigation service is not connected.")
        action = arguments[0]
        try:
            if action == "list":
                return CommandResult(True, self.investigation_service.list_investigations())
            if action == "create":
                return CommandResult(True, self.investigation_service.create(
                    arguments[1], arguments[2], arguments[3]))
            if action == "show":
                return CommandResult(True, self.investigation_service.show(arguments[1]))
            if action == "report":
                return CommandResult(True, self.investigation_service.show_report(
                    arguments[1], arguments[2]))
            if action == "lead":
                return CommandResult(True, self.investigation_service.add_lead(
                    arguments[1], arguments[2], arguments[3], arguments[4]))
            if action == "task":
                return CommandResult(True, self.investigation_service.add_task(
                    arguments[1], arguments[2], arguments[3]))
            if action == "request":
                return CommandResult(True, self.investigation_service.request_specialist(
                    arguments[1], arguments[2], arguments[3], arguments[4],
                    arguments[5], arguments[6], arguments[7]))
            if action == "dispatch":
                return CommandResult(True, self.investigation_service.dispatch_specialist(
                    arguments[1], arguments[2], arguments[3]))
            if action == "progress":
                return CommandResult(True, self.investigation_service.progress_specialist(
                    arguments[1], arguments[2], arguments[3], arguments[4],
                    arguments[5], arguments[6]))
            return CommandResult(False, "Unsupported investigation action.")
        except (BP16PlayerServiceError, PermissionError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Investigation command unavailable.")


    def _advance_surveillance_tick(self) -> int:
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            raise KernelError("Start active play before changing a surveillance operation.")
        return self.kernel.advance_tick().world_tick

    def _save_surveillance(self, operation) -> None:
        if self.surveillance_store is not None:
            self.surveillance_store.save(operation, actor_ref="player:primary")
        else:
            self._surveillance[operation.operation_id] = operation

    def _surveillance_command(self, arguments: tuple[str, ...]) -> CommandResult:
        action = arguments[0]
        try:
            if action == "list":
                if self.surveillance_store is not None:
                    self._bp42_require(
                        "bp20.surveillance.list", "surveillance:register",
                        "surveillance_list",
                    )
                records = self.surveillance_store.list(actor_ref="player:primary") if self.surveillance_store is not None else tuple(self._surveillance.values())
                if self.surveillance_store is not None:
                    visible_records = []
                    for item in records:
                        if not self._bp42_allowed(
                            "read", f"surveillance:{item.operation_id}",
                            "surveillance_list",
                        ):
                            continue
                        try:
                            self._bp42_sources(
                                (item.case_id, item.investigation_id, item.authority_ref),
                                "surveillance_list",
                            )
                        except PermissionError:
                            continue
                        visible_records.append(item)
                    records = tuple(visible_records)
                if not records:
                    return CommandResult(True, "No accessible surveillance operations have been recorded.")
                return CommandResult(True, "\n".join(
                    f"{item.operation_id} | case {item.case_id} | {item.status} | {item.purpose}"
                    for item in records
                ))
            if action == "create":
                _, operation_id, case_id, investigation_id, authority_ref, scope, purpose = arguments
                if self.surveillance_store is not None:
                    self._bp42_require(
                        "bp20.surveillance.create", "surveillance:register",
                        "surveillance_create",
                    )
                    self._bp42_sources(
                        (case_id, investigation_id, authority_ref),
                        "surveillance_create",
                    )
                existing = self.surveillance_store.get(operation_id, actor_ref="player:primary") if self.surveillance_store is not None else self._surveillance.get(operation_id)
                if existing is not None:
                    return CommandResult(False, "That surveillance operation ID already exists.")
                tick = self._advance_surveillance_tick()
                operation = create_operation(
                    operation_id=operation_id, case_id=case_id,
                    investigation_id=investigation_id, authority_ref=authority_ref,
                    scope=scope, purpose=purpose, actor_ref="player", tick=tick,
                    event_id=f"{operation_id}:created",
                )
                self._save_surveillance(operation)
                return CommandResult(True, f"Surveillance operation {operation_id} created. State: PLANNED.")
            operation_id = arguments[1]
            if self.surveillance_store is not None:
                if action in {"show", "coverage"}:
                    self._bp42_require(
                        "read", f"surveillance:{operation_id}", "surveillance_view"
                    )
                else:
                    action_rules = {
                        "authorize": ("bp20.surveillance.authorize", "surveillance_authorization"),
                        "start": ("bp20.surveillance.update_state", "surveillance_lifecycle"),
                        "pause": ("bp20.surveillance.update_state", "surveillance_lifecycle"),
                        "resume": ("bp20.surveillance.update_state", "surveillance_lifecycle"),
                        "complete": ("bp20.surveillance.update_state", "surveillance_lifecycle"),
                        "cancel": ("bp20.surveillance.update_state", "surveillance_lifecycle"),
                        "source": ("bp20.surveillance.add_source", "surveillance_source"),
                        "source-status": ("bp20.surveillance.update_source", "surveillance_source_status"),
                        "observe": ("bp20.surveillance.record_observation", "surveillance_observation"),
                        "link": ("bp20.surveillance.link_source", "surveillance_link"),
                        "summary": ("bp20.surveillance.create_derivative", "surveillance_derivative"),
                    }
                    if action in action_rules:
                        bp_action, purpose = action_rules[action]
                        resource = f"surveillance:{operation_id}"
                        if action == "source-status":
                            resource += f"/source:{arguments[2]}"
                        self._bp42_require(bp_action, resource, purpose)
                        if action == "observe":
                            self._bp42_require(
                                "surveillance.read_field",
                                f"surveillance:{operation_id}/field/sources",
                                "surveillance_observation",
                            )
                            self._bp42_sources(
                                (arguments[3],), "surveillance_observation"
                            )
                        elif action == "summary":
                            self._bp42_require(
                                "surveillance.read_field",
                                f"surveillance:{operation_id}/field/observations",
                                "surveillance_derivative",
                            )
                        elif action == "source-status":
                            self._bp42_sources(
                                (arguments[2],), "surveillance_source_status"
                            )
                        elif action == "link":
                            self._bp42_require(
                                "read", f"source:{arguments[2]}", "surveillance_link:source"
                            )
            operation = self.surveillance_store.get(operation_id, actor_ref="player:primary") if self.surveillance_store is not None else self._surveillance.get(operation_id)
            if operation is None:
                return CommandResult(False, "Surveillance operation not found.")
            if action == "summary" and self.surveillance_store is not None:
                self._bp42_sources(
                    tuple(item.source_id for item in operation.sources)
                    + tuple(operation.external_source_refs),
                    "surveillance_derivative",
                )
            if action == "show":
                if self.surveillance_store is not None:
                    self._bp42_sources(
                        (operation.case_id, operation.investigation_id, operation.authority_ref)
                        + tuple(item.source_id for item in operation.sources)
                        + tuple(operation.external_source_refs),
                        "surveillance_view",
                    )
                    for source in operation.sources:
                        owner_ref = source.owner_ref
                        if owner_ref and owner_ref != "player" and not owner_ref.startswith("npc-director:"):
                            owner_resource = owner_ref if ":" in owner_ref else f"person:{owner_ref}"
                            self._bp42_require(
                                "read", owner_resource, "surveillance_view:source_owner"
                            )
                    payload = {
                        "operation_id": operation.operation_id,
                        "case_id": operation.case_id,
                        "investigation_id": operation.investigation_id,
                        "authority_ref": operation.authority_ref,
                        "scope": operation.scope,
                        "purpose": operation.purpose,
                        "status": operation.status,
                        "sources": operation.sources,
                        "observations": operation.observations,
                        "derivatives": operation.derivatives,
                        "external_source_refs": operation.external_source_refs,
                    }
                    visible = self._bp42_filter_fields(
                        payload, action="surveillance.read_field",
                        resource=f"surveillance:{operation_id}",
                        purpose="surveillance_view",
                    )
                    for required in ("operation_id", "case_id", "status"):
                        if required not in visible:
                            raise PermissionError("BP42 surveillance fields are restricted.")
                    lines = [
                        f"Operation: {visible['operation_id']}",
                        f"Case: {visible['case_id']}",
                        f"State: {visible['status']}",
                    ]
                    if "investigation_id" in visible:
                        lines.append(f"Investigation: {visible['investigation_id']}")
                    if "purpose" in visible:
                        lines.append(f"Purpose: {visible['purpose']}")
                    if "authority_ref" in visible:
                        lines.append(f"Authority: {visible['authority_ref']}")
                    if "scope" in visible:
                        lines.append(f"Scope: {visible['scope']}")
                    if "sources" in visible:
                        lines.append(f"Sources: {len(visible['sources'])}")
                        lines.extend(
                            f"Source {item.source_id} | {item.source_type} | owner {item.owner_ref} | {item.status} | {item.limitations}"
                            for item in visible["sources"]
                        )
                    if "observations" in visible:
                        lines.append(f"Observations: {len(visible['observations'])}")
                        lines.extend(
                            f"Observation {item.observation_id} | {item.tick} | {item.description} | certainty {item.certainty} | limit {item.limitation}"
                            for item in visible["observations"]
                        )
                    if "derivatives" in visible:
                        lines.append(f"Summaries: {len(visible['derivatives'])}")
                        lines.extend(
                            f"Summary {item.derivative_id} | sources {','.join(item.source_observation_ids)} | {item.content}"
                            for item in visible["derivatives"]
                        )
                    if "external_source_refs" in visible:
                        lines.append(f"External source references: {', '.join(visible['external_source_refs']) or 'None'}")
                    return CommandResult(True, "\n".join(lines))

                lines = [
                    f"Operation: {operation.operation_id}",
                    f"Case / investigation: {operation.case_id} / {operation.investigation_id}",
                    f"Purpose: {operation.purpose}",
                    f"Authority: {operation.authority_ref}",
                    f"Scope: {operation.scope}",
                    f"State: {operation.status}",
                    f"Sources: {len(operation.sources)} | Observations: {len(operation.observations)} | Summaries: {len(operation.derivatives)}",
                    f"External source references: {', '.join(operation.external_source_refs) or 'None'}",
                ]
                lines.extend(
                    f"Source {item.source_id} | {item.source_type} | owner {item.owner_ref} | {item.status} | {item.limitations}"
                    for item in operation.sources
                )
                lines.extend(
                    f"Observation {item.observation_id} | {item.tick} | {item.description} | certainty {item.certainty} | limit {item.limitation}"
                    for item in operation.observations
                )
                lines.extend(
                    f"Summary {item.derivative_id} | sources {','.join(item.source_observation_ids)} | {item.content}"
                    for item in operation.derivatives
                )
                return CommandResult(True, "\n".join(lines))
            if action == "coverage":
                if self.surveillance_store is not None:
                    self._bp42_sources(
                        (operation.case_id, operation.investigation_id, operation.authority_ref)
                        + tuple(item.source_id for item in operation.sources)
                        + tuple(operation.external_source_refs),
                        "surveillance_coverage",
                    )
                    self._bp42_require(
                        "bp20.surveillance.coverage", f"surveillance:{operation_id}",
                        "surveillance_coverage",
                    )
                    self._bp42_require(
                        "surveillance.read_field",
                        f"surveillance:{operation_id}/field/observations",
                        "surveillance_coverage",
                    )
                coverage = assess_coverage(operation)
                return CommandResult(True, f"{coverage.coverage_state} | observations {coverage.observation_count} | {coverage.conclusion}")
            tick = self._advance_surveillance_tick()
            if action in {"authorize", "start", "pause", "resume", "complete", "cancel"}:
                target = {
                    "authorize": "AUTHORIZED", "start": "ACTIVE",
                    "pause": "PAUSED", "resume": "ACTIVE",
                    "complete": "COMPLETED", "cancel": "CANCELLED",
                }[action]
                updated = set_operation_state(
                    operation, state=target, actor_ref="player", tick=tick,
                    event_id=f"{operation_id}:{target.lower()}:{tick}",
                    reason=f"Player selected {action}",
                )
                self._save_surveillance(updated)
                return CommandResult(True, f"Surveillance operation {operation_id} is now {target}.")
            if action == "source-status":
                _, _, source_id, status = arguments
                updated = set_source_status(
                    operation, source_id=source_id, status=status,
                    actor_ref="player", tick=tick,
                    event_id=f"{operation_id}:source-status:{tick}",
                    reason=f"Player set source status to {status}",
                )
                self._save_surveillance(updated)
                return CommandResult(True, f"Source {source_id} status is now {status}.")
            if action == "link":
                _, _, source_ref = arguments
                updated = link_source_record(
                    operation, source_ref=source_ref, actor_ref="player",
                    tick=tick, event_id=f"{operation_id}:link:{tick}",
                    reason="Player linked an external source record",
                )
                self._save_surveillance(updated)
                return CommandResult(True, f"External source {source_ref} linked by reference.")
            if action == "summary":
                _, _, derivative_id, source_ids, summary_text = arguments
                updated = record_surveillance_derivative(
                    operation, derivative_id=derivative_id, content=summary_text,
                    source_observation_ids=tuple(source_ids.split(",")),
                    actor_ref="player", tick=tick,
                    event_id=f"{operation_id}:summary:{tick}",
                    reason="Player recorded a source-linked summary",
                )
                self._save_surveillance(updated)
                return CommandResult(True, f"Summary {derivative_id} recorded and linked to its observations.")
            if action == "source":
                _, _, source_id, source_type, location_ref, description, limitations = arguments
                updated = register_source(
                    operation, source_id=source_id, source_type=source_type,
                    location_ref=location_ref, description=description,
                    limitations=limitations, actor_ref="player", tick=tick,
                    event_id=f"{operation_id}:source:{tick}",
                )
                self._save_surveillance(updated)
                return CommandResult(True, f"Source {source_id} registered.")
            if action == "observe":
                _, _, observation_id, source_id, certainty, description, limitation = arguments
                updated = record_observation(
                    operation, observation_id=observation_id, source_id=source_id,
                    observer_ref="player", tick=tick, certainty=certainty,
                    description=description, limitation=limitation,
                    event_id=f"{operation_id}:observation:{tick}",
                )
                self._save_surveillance(updated)
                return CommandResult(True, f"Observation {observation_id} recorded.")
            return CommandResult(False, "Unsupported surveillance action.")
        except PermissionError:
            return CommandResult(False, "Access denied.")
        except (SurveillanceError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Surveillance command unavailable.")

    def _intelligence(self, arguments: tuple[str, ...]) -> CommandResult:
        """BP21 text-first intelligence workflow backed by BP38 when composed in production."""
        action = arguments[0]
        store = self.intelligence_store
        actor_ref = self.intelligence_actor_ref
        try:
            def get_item(item_id):
                value = self._intelligence_items.get(item_id)
                if value is None and store is not None:
                    value = store.get_item(item_id, actor_ref=actor_ref)
                    if value is not None:
                        self._intelligence_items[item_id] = value
                return value

            def get_product(product_id):
                value = self._intelligence_products.get(product_id)
                if value is None and store is not None:
                    value = store.get_product(product_id, actor_ref=actor_ref)
                    if value is not None:
                        self._intelligence_products[product_id] = value
                return value

            if action == "list":
                self._bp42_require("list", "intelligence:register", "bp21_intelligence:list")
                items = tuple(self._intelligence_items.values())
                products = tuple(self._intelligence_products.values())
                deliveries = tuple(self._intelligence_disseminations.values())
                if store is not None:
                    items = store.list_items(actor_ref=actor_ref)
                    products = store.list_products(actor_ref=actor_ref)
                    deliveries = store.list_disseminations(actor_ref=actor_ref)
                    self._intelligence_items = {item.item_id: item for item in items}
                    self._intelligence_products = {item.product_id: item for item in products}
                    self._intelligence_disseminations = {item.dissemination_id: item for item in deliveries}
                if not items and not products and not deliveries:
                    return CommandResult(True, "No intelligence reports or products have been recorded.")
                lines = [
                    f"{item.item_id} | {item.state} | {item.source_type} | {item.information}"
                    for item in items
                ]
                lines.extend(
                    f"{item.product_id} | PRODUCT | {item.title} | sources {','.join(item.item_refs)}"
                    for item in products
                )
                lines.extend(
                    f"{item.dissemination_id} | DISSEMINATED | {item.product_id} | {item.recipient_ref} | {item.delivery_result}"
                    for item in deliveries
                )
                return CommandResult(True, "\n".join(lines))

            if action == "receive":
                self._bp42_require("bp21.intelligence.receive", "intelligence:register", "bp21_intelligence:receive")
                receive_args = arguments[1:]
                if len(receive_args) == 7:
                    item_id, source_ref, source_type, origin_ref, handling, information, source_limitations = receive_args
                else:
                    return CommandResult(False, "Receive requires report ID, source, type, origin, handling, information and source limitations.")
                if get_item(item_id) is not None:
                    return CommandResult(False, "That intelligence item ID already exists.")
                self._bp42_sources((source_ref,), "bp21_intelligence:receive")
                if origin_ref != "-":
                    self._bp42_sources((origin_ref,), "bp21_intelligence:receive:origin")
                tick = self._advance_interview_tick()
                item = receive_item(
                    item_id=item_id, source_ref=source_ref, source_type=source_type,
                    origin_ref=None if origin_ref == "-" else origin_ref,
                    information=information, handling=handling, source_limitations=source_limitations,
                    actor_ref="player", tick=tick, event_id=f"{item_id}:received",
                )
                if store is not None:
                    store.save_item(item, actor_ref=actor_ref)
                self._intelligence_items[item_id] = item
                return CommandResult(True, f"Intelligence item {item_id} received.")

            if action == "show":
                item_id = arguments[1]
                item = get_item(item_id)
                if item is None:
                    product = get_product(item_id)
                    if product is None:
                        return CommandResult(False, "Intelligence item or product not found.")
                    self._bp42_require("read", f"intelligence:{product.product_id}", "bp21_intelligence:show")
                    lines = [
                        f"Product: {product.product_id} | {product.title}",
                        f"Scope: {product.scope} | Cutoff tick: {product.cutoff_tick}",
                        f"Source items: {', '.join(product.item_refs)}",
                        f"Exact source versions: {', '.join(product.source_versions) or 'Not pinned'}",
                        f"Originating claims: {', '.join(str(value) for value in product.source_origin_refs) or 'Unknown'}",
                        f"Repeated origin claims: {', '.join(product.duplicate_origin_refs) or 'None identified'}",
                        f"Contradictions: {product.contradictions}",
                        f"Gaps: {product.gaps}",
                        f"Limitations: {product.limitations}",
                    ]
                    lines.extend(
                        f"Hypothesis {h.hypothesis_id} | {h.confidence} | {h.explanation} | caveat: {h.caveats}"
                        for h in product.hypotheses
                    )
                    return CommandResult(True, "\n".join(lines))
                self._bp42_require("read", f"intelligence:{item.item_id}", "bp21_intelligence:show")
                self._bp42_sources((item.source_ref,), "bp21_intelligence:show")
                lines = [
                    f"Intelligence: {item.item_id} | {item.state}",
                    f"Source: {item.source_ref} ({item.source_type}) | Origin: {item.origin_ref or 'Unknown'}",
                    f"Received tick: {item.received_tick} | Handling: {item.handling}",
                    f"Report: {item.information}",
                    f"Source limitations: {item.source_limitations}",
                    f"Linked records: {', '.join(item.linked_refs) or 'None'}",
                ]
                lines.extend(
                    f"Evaluation {e.evaluation_id} | {e.dimension} {e.grade} | {e.framework} | {e.caveat}"
                    for e in item.evaluations
                )
                lines.extend(
                    f"Event {e.event_id} | {e.kind} | tick {e.tick} | {e.detail}"
                    for e in item.events
                )
                return CommandResult(True, "\n".join(lines))

            if action in {"evaluate", "correct", "link", "supersede", "withdraw"}:
                item_id = arguments[1]
                item = get_item(item_id)
                if item is None:
                    return CommandResult(False, "Intelligence item not found.")
                self._bp42_require(f"bp21.intelligence.{action}", f"intelligence:{item_id}", f"bp21_intelligence:{action}")
                self._bp42_sources((item.source_ref,), f"bp21_intelligence:{action}")
                tick = self._advance_interview_tick()
                if action == "correct":
                    _, _, information, source_limitations, reason = arguments
                    updated = correct_item(
                        item, information=information,
                        source_limitations=source_limitations, reason=reason,
                        actor_ref="player", tick=tick,
                        event_id=f"{item_id}:correction:{tick}",
                    )
                    self._intelligence_items[item_id] = updated
                    if store is not None:
                        store.save_item(updated, actor_ref=actor_ref)
                    return CommandResult(True, f"Intelligence item {item_id} corrected; prior version retained.")
                if action == "evaluate":
                    _, _, evaluation_id, dimension, grade, framework, caveat = arguments
                    updated = evaluate_item(
                        item, evaluation_id=evaluation_id, dimension=dimension,
                        grade=grade, framework=framework, caveat=caveat,
                        actor_ref="player", tick=tick,
                        event_id=f"{item_id}:evaluation:{tick}",
                    )
                    self._intelligence_items[item_id] = updated
                    if store is not None:
                        store.save_item(updated, actor_ref=actor_ref)
                    return CommandResult(True, f"Recorded {dimension} evaluation for {item_id}.")
                if action == "link":
                    _, _, source_ref, reason = arguments
                    self._bp42_sources((source_ref,), "bp21_intelligence:link")
                    updated = link_item(
                        item, source_ref=source_ref, actor_ref="player", tick=tick,
                        event_id=f"{item_id}:link:{tick}", reason=reason,
                    )
                else:
                    _, _, reason = arguments
                    state = "SUPERSEDED" if action == "supersede" else "WITHDRAWN"
                    updated = change_item_state(
                        item, state=state, actor_ref="player", tick=tick,
                        event_id=f"{item_id}:{state.lower()}:{tick}", reason=reason,
                    )
                self._intelligence_items[item_id] = updated
                if store is not None:
                    store.save_item(updated, actor_ref=actor_ref)
                return CommandResult(True, f"Intelligence item {item_id} updated.")

            if action == "product":
                product_args = arguments[1:]
                if len(product_args) != 11:
                    return CommandResult(False, "Product requires ID, title, scope, cutoff, source IDs, confidence, explanation, caveat, gaps, limitations and contradictions.")
                (product_id, title, scope, cutoff, item_ids, confidence,
                 explanation, caveat, gaps, limitations) = product_args[:10]
                self._bp42_require("bp21.intelligence.product", "intelligence:products", "bp21_intelligence:product")
                if get_product(product_id) is not None:
                    return CommandResult(False, "That intelligence product ID already exists.")
                refs = tuple(item_ids.split(","))
                source_items = tuple(get_item(ref) for ref in refs)
                if any(item is None for item in source_items):
                    return CommandResult(False, "Every product source must be an existing intelligence item.")
                for item in source_items:
                    self._bp42_require("read", f"intelligence:{item.item_id}", "bp21_intelligence:product:source")
                    self._bp42_sources((item.source_ref,), "bp21_intelligence:product")
                tick = self._advance_interview_tick()
                hypotheses = []
                if ";" in explanation or explanation.count("|") >= 3:
                    for entry in explanation.split(";"):
                        parts = entry.split("|", 3)
                        if len(parts) != 4:
                            return CommandResult(False, "Each alternative must use ID|CONFIDENCE|EXPLANATION|CAVEAT.")
                        hypotheses.append(Hypothesis(parts[0], parts[2], parts[1], parts[3]))
                else:
                    hypotheses.append(Hypothesis("H1", explanation, confidence, caveat))
                source_versions = tuple(
                    store.item_version_ref(ref, actor_ref=actor_ref) for ref in refs
                ) if store is not None else tuple(f"{ref}:UNPINNED" for ref in refs)
                product = create_product(
                    product_id=product_id, title=title, scope=scope,
                    cutoff_tick=int(cutoff), item_refs=refs,
                    hypotheses=tuple(hypotheses), gaps=gaps,
                    limitations=limitations, actor_ref="player",
                    tick=tick, event_id=f"{product_id}:created",
                    source_versions=source_versions,
                    source_origin_refs=tuple(item.origin_ref for item in source_items),
                    contradictions=(product_args[10] if len(product_args) == 11 else "Not recorded"),
                )
                if store is not None:
                    store.save_product(product, actor_ref=actor_ref)
                self._intelligence_products[product_id] = product
                return CommandResult(True, f"Intelligence product {product_id} created from {len(refs)} report(s).")

            if action == "disseminate":
                delivery_args = arguments[1:]
                if len(delivery_args) == 8:
                    product_id, dissemination_id, recipient_ref, purpose, authority_ref, scope, restrictions, delivery_result = delivery_args
                else:
                    return CommandResult(False, "Disseminate requires product, delivery ID, recipient, purpose, authority, scope, restrictions and delivery result.")
                self._bp42_require("bp21.intelligence.disseminate", f"intelligence:{product_id}", "bp21_intelligence:disseminate")
                product = get_product(product_id)
                if product is None:
                    return CommandResult(False, "Intelligence product not found.")
                if dissemination_id in self._intelligence_disseminations:
                    return CommandResult(False, "That dissemination ID already exists.")
                for item_ref in product.item_refs:
                    version_ref = (
                        product.source_versions[product.item_refs.index(item_ref)]
                        if product.source_versions else None
                    )
                    source_item = (
                        store.get_item_version(version_ref, actor_ref=actor_ref)
                        if store is not None and version_ref and ":UNPINNED" not in version_ref
                        else get_item(item_ref)
                    )
                    if source_item is None:
                        return CommandResult(False, "A pinned source report is unavailable.")
                    self._bp42_require("read", f"intelligence:{item_ref}", "bp21_intelligence:disseminate:source")
                    self._bp42_sources((source_item.source_ref,), "bp21_intelligence:disseminate")
                self._bp42_require("bp21.intelligence.receive", f"recipient:{recipient_ref}", "bp21_intelligence:recipient")
                tick = self._advance_interview_tick()
                record = disseminate(
                    product, dissemination_id=dissemination_id,
                    recipient_ref=recipient_ref, purpose=purpose,
                    restrictions=restrictions, actor_ref="player", tick=tick,
                    authority_ref=authority_ref, scope=scope,
                    delivery_result=delivery_result,
                )
                if store is not None:
                    store.save_dissemination(record, actor_ref=actor_ref)
                self._intelligence_disseminations[dissemination_id] = record
                return CommandResult(True, f"Product {product_id} disseminated to {recipient_ref}.")

            return CommandResult(False, "Unsupported intelligence action.")
        except (IntelligenceError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Intelligence command unavailable.")

    def _bp22_scene_get(self, scene_id: str):
        if self.scene_store is not None:
            return self.scene_store.get_scene(scene_id, actor_ref=self.scene_actor_ref)
        return self._scenes.get(scene_id)

    def _bp22_scene_values(self):
        if self.scene_store is not None:
            return self.scene_store.list_scenes(actor_ref=self.scene_actor_ref)
        return tuple(self._scenes.values())

    def _bp22_scene_save(self, scene) -> None:
        if self.scene_store is not None:
            self.scene_store.save_scene(scene, actor_ref=self.scene_actor_ref)
        self._scenes[scene.scene_id] = scene

    def _scene_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple text-first BP22 scene gameplay using the existing scene rules."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "scene:register", "bp22_scene:list")
                visible = []
                for item in self._bp22_scene_values():
                    if (
                        self._bp42_allowed("read", f"scene:{item.scene_id}", "bp22_scene:list:record")
                        and self._bp42_allowed("read", f"location:{item.location_ref}", "bp22_scene:list:location")
                    ):
                        visible.append(
                            f"{item.scene_id} | {item.status} | {item.scene_type} | {item.location_ref}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible crime scenes.")
            if action == "create":
                self._bp42_require("bp22.scene.create", "scene:register", "bp22_scene:create")
                scene_id, scene_type, location_ref, authority_ref, purpose = arguments[1:]
                self._bp42_require("read", f"location:{location_ref}", "bp22_scene:create:location")
                self._bp42_require("read", f"authority:{authority_ref}", "bp22_scene:create:authority")
                if self._bp22_scene_get(scene_id) is not None:
                    return CommandResult(False, "That scene ID already exists.")
                tick = self._advance_interview_tick()
                scene = create_scene(
                    scene_id=scene_id, scene_type=scene_type,
                    location_ref=location_ref, authority_ref=authority_ref,
                    purpose=purpose, actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:created",
                )
                self._bp22_scene_save(scene)
                return CommandResult(True, f"Scene {scene_id} created. State: PROPOSED.")
            scene_id = arguments[1]
            if action == "show":
                self._bp42_require("read", f"scene:{scene_id}", "bp22_scene:show")
            elif action in {"state", "access", "area", "area-status", "note", "recovery", "boundary", "boundary-status", "hazard", "hazard-status", "search", "handover", "recovery-detail"}:
                self._bp42_require(
                    f"bp22.scene.{action}", f"scene:{scene_id}",
                    f"bp22_scene:{action}",
                )
            else:
                return CommandResult(False, "Unsupported scene action.")
            scene = self._bp22_scene_get(scene_id)
            if scene is None:
                return CommandResult(False, "Crime scene not found.")
            self._bp42_require("read", f"location:{scene.location_ref}", f"bp22_scene:{action}:location")
            self._bp42_require("read", f"authority:{scene.authority_ref}", f"bp22_scene:{action}:authority")
            for case_ref in scene.case_refs:
                self._bp42_require("read", f"case:{case_ref}", f"bp22_scene:{action}:case")
            for incident_ref in scene.incident_refs:
                self._bp42_require("read", f"incident:{incident_ref}", f"bp22_scene:{action}:incident")
            for access_entry in scene.access_log:
                self._bp42_require("read", f"person:{access_entry.person_ref}", f"bp22_scene:{action}:access_person")
            for note in scene.notes:
                if note.source_ref:
                    self._bp42_sources((note.source_ref,), f"bp22_scene:{action}:note")
            for recovery_ref in scene.recovery_refs:
                self._bp42_require("read", f"recovery:{recovery_ref}", f"bp22_scene:{action}:recovery")
            for boundary in scene.boundaries:
                for access_point_ref in boundary.access_point_refs:
                    self._bp42_require("read", f"access_point:{access_point_ref}", f"bp22_scene:{action}:boundary")
            for hazard in scene.hazards:
                if hazard.escalation_ref:
                    self._bp42_require("read", f"source:{hazard.escalation_ref}", f"bp22_scene:{action}:hazard")
            for activity in scene.search_activities:
                for person_ref in activity.person_refs:
                    self._bp42_require("read", f"person:{person_ref}", f"bp22_scene:{action}:search")
            for link in scene.recovery_links:
                if link.source_ref:
                    self._bp42_require("read", f"source:{link.source_ref}", f"bp22_scene:{action}:recovery_detail")
                if link.collector_ref:
                    self._bp42_require("read", f"person:{link.collector_ref}", f"bp22_scene:{action}:recovery_detail")
            if action == "show":
                lines = [
                    f"Scene: {scene.scene_id} | {scene.status}",
                    f"Type / location: {scene.scene_type} / {scene.location_ref}",
                    f"Authority: {scene.authority_ref}",
                    f"Purpose: {scene.purpose}",
                    f"Cases: {', '.join(scene.case_refs) or 'None'} | Incidents: {', '.join(scene.incident_refs) or 'None'}",
                    f"Access entries: {len(scene.access_log)} | Search areas: {len(scene.search_areas)} | Search activities: {len(scene.search_activities)} | Notes: {len(scene.notes)}",
                    f"Boundaries: {len(scene.boundaries)} | Hazards: {len(scene.hazards)}",
                    f"BP23 recovery references: {', '.join(scene.recovery_refs) or 'None'}",
                ]
                lines.extend(
                    f"Access {a.access_id} | {a.person_ref} | {a.role} | {a.action} | {a.purpose} | zone {a.zone_ref} | {a.uncertainty}"
                    for a in scene.access_log
                )
                lines.extend(
                    f"Area {a.area_id} | {a.status} | {a.description} | {a.limitations}"
                    for a in scene.search_areas
                )
                lines.extend(
                    f"Note {n.note_id} | {n.description} | source {n.source_ref or 'None'} | {n.certainty} | {n.limitation}"
                    for n in scene.notes
                )
                lines.extend(
                    f"Boundary {b.boundary_id} | {b.status} | {b.confidence} | {b.description} | access points {', '.join(b.access_point_refs) or 'None'} | {b.limitation}"
                    for b in scene.boundaries
                )
                lines.extend(
                    f"Hazard {h.hazard_id} | {h.category} | {h.severity} | {h.status} | controls {h.controls} | escalation {h.escalation_ref or 'None'} | tick {h.tick} | actor {h.actor_ref} | {h.limitations}"
                    for h in scene.hazards
                )
                lines.extend(
                    f"Search {s.activity_id} | area {s.area_id} | method {s.method} | people {', '.join(s.person_refs)} | observations {s.observations} | tick {s.tick} | actor {s.actor_ref} | {s.limitations}"
                    for s in scene.search_activities
                )
                lines.extend(
                    f"Recovery {r.recovery_ref} | source {r.source_ref or 'Not recorded'} | collector {r.collector_ref or 'Not recorded'} | {r.context} | tick {r.tick} | actor {r.actor_ref} | {r.limitations}"
                    for r in scene.recovery_links
                )
                lines.extend(
                    f"Event {e.event_id} | {e.kind} | tick {e.tick} | {e.detail}"
                    for e in scene.events
                )
                return CommandResult(True, "\n".join(lines))
            tick = self._advance_interview_tick()
            if action == "state":
                _, _, state, reason = arguments
                updated = set_scene_state(
                    scene, state=state, actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:{state.lower()}:{tick}", reason=reason,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Scene {scene_id} is now {state}.")
            if action == "access":
                _, _, access_id, person_ref, role, access_action, purpose, zone_ref, uncertainty = arguments
                self._bp42_require("read", f"person:{person_ref}", "bp22_scene:access:person")
                self._bp42_require("read", f"zone:{zone_ref}", "bp22_scene:access:zone")
                updated = record_access(
                    scene, access_id=access_id, person_ref=person_ref, role=role,
                    action=access_action, purpose=purpose, zone_ref=zone_ref,
                    actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:access:{tick}", uncertainty=uncertainty,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Access event {access_id} recorded.")
            if action == "area":
                _, _, area_id, description, limitations = arguments
                updated = add_search_area(
                    scene, area_id=area_id, description=description,
                    actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:area:{tick}", limitations=limitations,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Search area {area_id} added.")
            if action == "area-status":
                _, _, area_id, state, limitations, reason = arguments
                updated = update_search_area(
                    scene, area_id=area_id, state=state, limitations=limitations,
                    actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:area-status:{tick}", reason=reason,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Search area {area_id} is now {state}.")
            if action == "note":
                _, _, note_id, description, source_ref, certainty, limitation = arguments
                if source_ref != "-":
                    self._bp42_sources((source_ref,), "bp22_scene:note")
                updated = add_scene_note(
                    scene, note_id=note_id, description=description,
                    source_ref=None if source_ref == "-" else source_ref,
                    certainty=certainty, limitation=limitation,
                    actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:note:{tick}",
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Scene note {note_id} recorded.")
            if action == "recovery":
                _, _, recovery_ref, reason = arguments
                self._bp42_require("read", f"recovery:{recovery_ref}", "bp22_scene:recovery:reference")
                updated = link_recovery_request(
                    scene, recovery_ref=recovery_ref, actor_ref="player",
                    tick=tick, event_id=f"{scene_id}:recovery:{tick}", reason=reason,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"BP23 recovery reference {recovery_ref} linked.")
            if action == "boundary":
                _, _, boundary_id, description, access_point_ref, confidence, limitation = arguments
                refs = () if access_point_ref == "-" else (access_point_ref,)
                for ref in refs:
                    self._bp42_require("read", f"access_point:{ref}", "bp22_scene:boundary:access_point")
                updated = add_scene_boundary(
                    scene, boundary_id=boundary_id, description=description,
                    access_point_refs=refs, confidence=confidence, limitation=limitation,
                    actor_ref="player", tick=tick, event_id=f"{scene_id}:boundary:{tick}",
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Scene boundary {boundary_id} recorded.")
            if action == "boundary-status":
                _, _, boundary_id, state, confidence, limitation, reason = arguments
                updated = update_scene_boundary(
                    scene, boundary_id=boundary_id, status=state, confidence=confidence,
                    limitation=limitation, actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:boundary-status:{tick}", reason=reason,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Scene boundary {boundary_id} is now {state}.")
            if action == "hazard":
                _, _, hazard_id, category, description, severity, controls, escalation_ref, limitations = arguments
                if escalation_ref != "-":
                    self._bp42_sources((escalation_ref,), "bp22_scene:hazard:escalation")
                updated = record_scene_hazard(
                    scene, hazard_id=hazard_id, category=category, description=description,
                    severity=severity, controls=controls,
                    escalation_ref=None if escalation_ref == "-" else escalation_ref,
                    limitations=limitations, actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:hazard:{tick}",
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Scene hazard {hazard_id} recorded.")
            if action == "hazard-status":
                _, _, hazard_id, state, controls, limitations, reason = arguments
                updated = update_scene_hazard(
                    scene, hazard_id=hazard_id, status=state, controls=controls,
                    limitations=limitations, actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:hazard-status:{tick}", reason=reason,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Scene hazard {hazard_id} is now {state}.")
            if action == "search":
                _, _, activity_id, area_id, method, person_ref, observations, limitations = arguments
                self._bp42_require("read", f"person:{person_ref}", "bp22_scene:search:person")
                updated = record_search_activity(
                    scene, activity_id=activity_id, area_id=area_id, method=method,
                    person_refs=(person_ref,), observations=observations,
                    limitations=limitations, actor_ref="player", tick=tick,
                    event_id=f"{scene_id}:search:{tick}",
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Search activity {activity_id} recorded.")
            if action == "handover":
                _, _, to_actor_ref, scope, reason = arguments
                self._bp42_require("read", f"actor:{to_actor_ref}", "bp22_scene:handover:recipient")
                updated = record_scene_handover(
                    scene, to_actor_ref=to_actor_ref, scope=scope, reason=reason,
                    actor_ref="player", tick=tick, event_id=f"{scene_id}:handover:{tick}",
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"Scene handed over to {to_actor_ref}.")
            if action == "recovery-detail":
                _, _, recovery_ref, source_ref, collector_ref, context, limitations = arguments
                self._bp42_require("read", f"recovery:{recovery_ref}", "bp22_scene:recovery:reference")
                if source_ref != "-":
                    self._bp42_sources((source_ref,), "bp22_scene:recovery-detail:source")
                if collector_ref != "-":
                    self._bp42_require("read", f"person:{collector_ref}", "bp22_scene:recovery-detail:collector")
                updated = link_recovery_request(
                    scene, recovery_ref=recovery_ref, source_ref=None if source_ref == "-" else source_ref,
                    collector_ref=None if collector_ref == "-" else collector_ref,
                    context=context, limitations=limitations, actor_ref="player",
                    tick=tick, event_id=f"{scene_id}:recovery-detail:{tick}",
                    reason=context,
                )
                self._bp22_scene_save(updated)
                return CommandResult(True, f"BP23 recovery reference {recovery_ref} linked with context.")
            return CommandResult(False, "Unsupported scene action.")
        except (SceneError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Crime-scene command unavailable.")

    def _bp24_forensic_get(self, examination_id: str):
        if self.forensic_store is not None:
            return self.forensic_store.get_examination(
                examination_id, actor_ref=self.forensic_actor_ref
            )
        return self._forensic_examinations.get(examination_id)

    def _bp24_forensic_values(self):
        if self.forensic_store is not None:
            return self.forensic_store.list_examinations(actor_ref=self.forensic_actor_ref)
        return tuple(self._forensic_examinations.values())

    def _bp24_forensic_save(self, examination) -> None:
        if self.forensic_store is not None:
            self.forensic_store.save_examination(
                examination, actor_ref=self.forensic_actor_ref
            )
        self._forensic_examinations[examination.examination_id] = examination

    def _bp23_evidence_get(self, exhibit_id: str):
        if self.evidence_store is not None:
            return self.evidence_store.get_exhibit(exhibit_id, actor_ref=self.evidence_actor_ref)
        return self._exhibits.get(exhibit_id)

    def _bp23_evidence_values(self):
        if self.evidence_store is not None:
            return self.evidence_store.list_exhibits(actor_ref=self.evidence_actor_ref)
        return tuple(self._exhibits.values())

    def _bp23_evidence_save(self, exhibit) -> None:
        if self.evidence_store is not None:
            self.evidence_store.save_exhibit(exhibit, actor_ref=self.evidence_actor_ref)
        self._exhibits[exhibit.exhibit_id] = exhibit

    def _evidence_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """BP23 exhibit custody, integrity, disclosure and retention workflow."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "evidence:register", "bp23_evidence:list")
                visible = []
                for item in self._bp23_evidence_values():
                    permitted = (
                        self._bp42_allowed("read", f"exhibit:{item.exhibit_id}", "bp23_evidence:list:record")
                        and all(self._bp42_allowed("read", f"source:{ref}", "bp23_evidence:list:source") for ref in item.source_refs)
                        and all(self._bp42_allowed("read", f"scene:{ref}", "bp23_evidence:list:scene") for ref in item.scene_refs)
                        and all(self._bp42_allowed("read", f"case:{ref}", "bp23_evidence:list:case") for ref in item.case_refs)
                        and all(self._bp42_allowed("read_field", f"exhibit:{item.exhibit_id}/field/{field}", "bp23_evidence:list")
                                for field in ("exhibit_id", "state", "category", "current_custodian_ref"))
                    )
                    if permitted:
                        visible.append(
                            f"{item.exhibit_id} | {item.state} | {item.category} | custodian {item.current_custodian_ref or 'unassigned'}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible exhibits have been registered.")

            if action == "register":
                self._bp42_require("bp23.evidence.register", "evidence:register", "bp23_evidence:register")
                exhibit_id, category, source_ref, scene_ref, case_ref, description = arguments[1:]
                self._bp42_sources((source_ref,), "bp23_evidence")
                if scene_ref != "-":
                    self._bp42_require("read", f"scene:{scene_ref}", "bp23_evidence:linked_record")
                if case_ref != "-":
                    self._bp42_require("read", f"case:{case_ref}", "bp23_evidence:linked_record")
                if self._bp23_evidence_get(exhibit_id) is not None:
                    return CommandResult(False, "That exhibit ID already exists.")
                tick = self._advance_interview_tick()
                exhibit = register_exhibit(
                    exhibit_id=exhibit_id, description=description, category=category,
                    source_refs=(source_ref,),
                    scene_refs=() if scene_ref == "-" else (scene_ref,),
                    case_refs=() if case_ref == "-" else (case_ref,),
                    actor_ref="player", tick=tick, event_id=f"{exhibit_id}:registered",
                )
                self._bp23_evidence_save(exhibit)
                return CommandResult(True, f"Exhibit {exhibit_id} registered.")

            exhibit_id = arguments[1]
            write_actions = {
                "custody", "transfer", "accept", "reject", "condition", "package",
                "forensic-submit", "forensic-return", "quarantine", "recovery",
                "digital", "access", "disclose", "court", "retention", "dispose",
                "exception", "resolve-exception", "correct",
            }
            if action == "show":
                self._bp42_require("read", f"exhibit:{exhibit_id}", "bp23_evidence:show")
            elif action in write_actions:
                self._bp42_require(
                    f"bp23.evidence.{action}", f"exhibit:{exhibit_id}",
                    f"bp23_evidence:{action}",
                )
            else:
                return CommandResult(False, "Unsupported evidence action.")

            exhibit = self._bp23_evidence_get(exhibit_id)
            if exhibit is None:
                return CommandResult(False, "Exhibit not found.")
            self._bp42_sources(exhibit.source_refs, "bp23_evidence")
            for scene_ref in exhibit.scene_refs:
                self._bp42_require("read", f"scene:{scene_ref}", "bp23_evidence:linked_record")
            for case_ref in exhibit.case_refs:
                self._bp42_require("read", f"case:{case_ref}", "bp23_evidence:linked_record")
            for forensic_ref in exhibit.forensic_refs:
                self._bp42_require("read", f"forensic:{forensic_ref}", "bp23_evidence:linked_record")
            for link in exhibit.forensic_links:
                self._bp42_require("read", f"lab:{link.lab_ref}", "bp23_evidence:linked_record")
                if link.report_ref:
                    self._bp42_require("read", f"forensic:{link.report_ref}", "bp23_evidence:linked_record")
            if exhibit.current_custodian_ref:
                self._bp42_require("read", f"custodian:{exhibit.current_custodian_ref}", "bp23_evidence:linked_record")
            if exhibit.current_location_ref:
                self._bp42_require("read", f"location:{exhibit.current_location_ref}", "bp23_evidence:linked_record")
            if exhibit.package_ref:
                self._bp42_require("read", f"package:{exhibit.package_ref}", "bp23_evidence:linked_record")
            if exhibit.seal_ref:
                self._bp42_require("read", f"seal:{exhibit.seal_ref}", "bp23_evidence:linked_record")
            for package_event in exhibit.packaging_history:
                self._bp42_require("read", f"package:{package_event.package_ref}", "bp23_evidence:linked_record")
                if package_event.seal_ref:
                    self._bp42_require("read", f"seal:{package_event.seal_ref}", "bp23_evidence:linked_record")
                if package_event.previous_seal_ref:
                    self._bp42_require("read", f"seal:{package_event.previous_seal_ref}", "bp23_evidence:linked_record")
            for condition in exhibit.conditions:
                self._bp42_require("read", f"assessor:{condition.assessor_ref}", "bp23_evidence:linked_record")
            for recovery in exhibit.recovery_contexts:
                self._bp42_require("read", f"location:{recovery.location_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"person:{recovery.collector_ref}", "bp23_evidence:linked_record")
            for access in exhibit.access_log:
                self._bp42_require("read", f"authority:{access.authority_ref}", "bp23_evidence:linked_record")
            for disclosure in exhibit.disclosures:
                self._bp42_require("read", f"recipient:{disclosure.recipient_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"authority:{disclosure.authority_ref}", "bp23_evidence:linked_record")
            for production in exhibit.court_productions:
                self._bp42_require("read", f"court:{production.court_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"authority:{production.authority_ref}", "bp23_evidence:linked_record")
            if exhibit.retention is not None:
                self._bp42_require("read", f"authority:{exhibit.retention.authority_ref}", "bp23_evidence:linked_record")
                for hold_ref in exhibit.retention.hold_refs:
                    self._bp42_require("read", f"hold:{hold_ref}", "bp23_evidence:linked_record")
            for retention_item in exhibit.retention_history:
                self._bp42_require("read", f"source:{retention_item.schedule_ref}", "bp23_evidence:source")
                self._bp42_require("read", f"authority:{retention_item.authority_ref}", "bp23_evidence:linked_record")
                for hold_ref in retention_item.hold_refs:
                    self._bp42_require("read", f"hold:{hold_ref}", "bp23_evidence:linked_record")

            if action == "show":
                fields = (
                    "exhibit_id", "state", "description", "category", "source_refs",
                    "scene_refs", "case_refs", "current_custodian_ref", "current_location_ref",
                    "package_ref", "seal_ref", "forensic_refs", "unresolved_gaps",
                    "recovery_contexts", "digital_acquisitions", "access_log",
                    "packaging_history", "forensic_links", "disclosures",
                    "court_productions", "retention", "retention_history",
                    "exceptions", "corrections", "custody", "conditions",
                )
                for field in fields:
                    self._bp42_require(
                        "read_field", f"exhibit:{exhibit_id}/field/{field}",
                        "bp23_evidence:show",
                    )
                lines = [
                    f"Exhibit: {exhibit.exhibit_id} | {exhibit.state}",
                    f"Description / category: {exhibit.description} / {exhibit.category}",
                    f"Sources: {', '.join(exhibit.source_refs)}",
                    f"Scenes / cases: {', '.join(exhibit.scene_refs) or 'None'} / {', '.join(exhibit.case_refs) or 'None'}",
                    f"Custodian / location: {exhibit.current_custodian_ref or 'Unassigned'} / {exhibit.current_location_ref or 'Unassigned'}",
                    f"Package / seal: {exhibit.package_ref or 'None'} / {exhibit.seal_ref or 'None'}",
                    f"Forensic references: {', '.join(exhibit.forensic_refs) or 'None'}",
                    f"Digital acquisitions: {len(exhibit.digital_acquisitions)} | disclosures: {len(exhibit.disclosures)} | court productions: {len(exhibit.court_productions)}",
                    f"Retention: {exhibit.retention.status if exhibit.retention else 'Not set'} | exceptions: {len(exhibit.exceptions)} | corrections: {len(exhibit.corrections)}",
                    f"Unresolved gaps: {', '.join(exhibit.unresolved_gaps) or 'None'}",
                ]
                lines.extend(
                    f"Custody {e.event_id} | {e.kind} | {e.from_ref or '-'} -> {e.to_ref or '-'} | {e.acknowledgement} | {e.purpose}"
                    for e in exhibit.custody
                )
                lines.extend(
                    f"Condition {item.condition_id} | {item.description} | assessor {item.assessor_ref} | {item.limitation}"
                    for item in exhibit.conditions
                )
                lines.extend(
                    f"Digital {item.acquisition_id} | SHA-256 original {item.original_sha256} | acquired {item.acquired_sha256} | {item.integrity_status}"
                    for item in exhibit.digital_acquisitions
                )
                lines.extend(
                    f"Exception {item.exception_id} | {item.kind} | {item.status} | {item.description}"
                    for item in exhibit.exceptions
                )
                lines.extend(
                    f"Correction {item.correction_id} | {item.field_name}: {item.previous_value} -> {item.corrected_value} | {item.reason}"
                    for item in exhibit.corrections
                )
                return CommandResult(True, "\n".join(lines))

            tick = self._advance_interview_tick()
            if action == "custody":
                _, _, custodian_ref, location_ref = arguments
                self._bp42_require("read", f"custodian:{custodian_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"location:{location_ref}", "bp23_evidence:linked_record")
                updated = accept_initial_custody(
                    exhibit, custodian_ref=custodian_ref, location_ref=location_ref,
                    actor_ref="player", tick=tick, event_id=f"{exhibit_id}:custody:{tick}",
                )
            elif action == "transfer":
                _, _, transfer_id, receiving_custodian, purpose = arguments
                self._bp42_require("read", f"custodian:{receiving_custodian}", "bp23_evidence:linked_record")
                updated = dispatch_transfer(
                    exhibit, transfer_id=transfer_id,
                    from_ref=exhibit.current_custodian_ref or "",
                    to_ref=receiving_custodian, actor_ref="player", tick=tick,
                    event_id=f"{exhibit_id}:transfer:{tick}", purpose=purpose,
                )
            elif action in {"accept", "reject"}:
                _, _, transfer_id, *details = arguments
                accepted = action == "accept"
                location_ref, reason = (details[0], details[1]) if accepted else (None, details[0])
                if accepted:
                    self._bp42_require("read", f"location:{location_ref}", "bp23_evidence:linked_record")
                updated = resolve_transfer(
                    exhibit, transfer_id=transfer_id, accepted=accepted,
                    actor_ref="npc-director:receiving-custodian", tick=tick,
                    event_id=f"{exhibit_id}:transfer-resolution:{tick}",
                    receiving_location_ref=location_ref, reason=reason,
                )
            elif action == "condition":
                _, _, condition_id, assessor_ref, description, limitation = arguments
                self._bp42_require("read", f"assessor:{assessor_ref}", "bp23_evidence:linked_record")
                updated = record_condition(
                    exhibit, condition_id=condition_id, description=description,
                    assessor_ref=assessor_ref, tick=tick,
                    event_id=f"{exhibit_id}:condition:{tick}",
                    limitation=limitation, actor_ref="player",
                )
            elif action == "package":
                _, _, package_ref, seal_ref, purpose = arguments
                self._bp42_require("read", f"package:{package_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"seal:{seal_ref}", "bp23_evidence:linked_record")
                updated = set_package_and_seal(
                    exhibit, package_ref=package_ref, seal_ref=seal_ref,
                    actor_ref="player", tick=tick,
                    event_id=f"{exhibit_id}:package:{tick}", purpose=purpose,
                )
            elif action == "forensic-submit":
                _, _, submission_ref, lab_ref, authority_ref, purpose = arguments
                self._bp42_require("read", f"lab:{lab_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"authority:{authority_ref}", "bp23_evidence:linked_record")
                updated = submit_for_forensics(
                    exhibit, submission_ref=submission_ref, lab_ref=lab_ref,
                    authority_ref=authority_ref, actor_ref="player", tick=tick,
                    event_id=f"{exhibit_id}:forensic-submit:{tick}", purpose=purpose,
                )
            elif action == "forensic-return":
                _, _, lab_ref, custodian_ref, location_ref, report_ref, reason = arguments
                self._bp42_require("read", f"lab:{lab_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"custodian:{custodian_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"location:{location_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"forensic:{report_ref}", "bp23_evidence:linked_record")
                updated = return_from_forensics(
                    exhibit, lab_ref=lab_ref, custodian_ref=custodian_ref,
                    location_ref=location_ref, report_ref=report_ref,
                    actor_ref="npc-director:lab", tick=tick,
                    event_id=f"{exhibit_id}:forensic-return:{tick}", reason=reason,
                )
            elif action == "quarantine":
                updated = quarantine_exhibit(
                    exhibit, actor_ref="player", tick=tick,
                    event_id=f"{exhibit_id}:quarantine:{tick}", reason=arguments[2],
                )
            elif action == "recovery":
                _, _, recovery_id, location_ref, method, collector_ref, condition, limitation = arguments
                if not exhibit.scene_refs:
                    raise EvidenceError("recovery context requires a linked BP22 scene")
                self._bp42_require("read", f"location:{location_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"person:{collector_ref}", "bp23_evidence:linked_record")
                updated = record_recovery_context(
                    exhibit, recovery_id=recovery_id, source_ref=exhibit.source_refs[0],
                    scene_ref=exhibit.scene_refs[0], location_ref=location_ref,
                    method=method, collector_ref=collector_ref, tick=tick,
                    condition=condition, limitation=limitation, actor_ref="player",
                    package_ref=exhibit.package_ref,
                )
            elif action == "digital":
                _, _, acquisition_id, source_ref, original_hash, acquired_hash, acquired_by, format_ref, byte_length, limitation = arguments
                self._bp42_require("read", f"source:{source_ref}", "bp23_evidence:source")
                updated = record_digital_acquisition(
                    exhibit, acquisition_id=acquisition_id, source_ref=source_ref,
                    original_sha256=original_hash, acquired_sha256=acquired_hash,
                    acquired_by=acquired_by, tick=tick, format_ref=format_ref,
                    byte_length=int(byte_length), limitation=limitation, actor_ref="player",
                )
            elif action == "access":
                _, _, access_id, access_action, authority_ref, purpose, before, after, limitation = arguments
                self._bp42_require("read", f"authority:{authority_ref}", "bp23_evidence:linked_record")
                updated = record_exhibit_access(
                    exhibit, access_id=access_id, action=access_action,
                    authority_ref=authority_ref, purpose=purpose,
                    condition_before=before, condition_after=after,
                    limitation=limitation, actor_ref="player", tick=tick,
                )
            elif action == "disclose":
                _, _, disclosure_id, recipient_ref, authority_ref, fields_csv, purpose = arguments
                source_version_ref = source_version_for_ref(
                    f"BP23:EXHIBIT-{exhibit_id}",
                    exhibit_lookup=lambda candidate: exhibit if candidate == exhibit_id else None,
                )
                if source_version_ref is None:
                    raise EvidenceError("could not resolve the exact BP23 exhibit version")
                self._bp42_require("read", f"recipient:{recipient_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"authority:{authority_ref}", "bp23_evidence:linked_record")
                fields = tuple(fields_csv.split(","))
                for field in fields:
                    self._bp42_require("read_field", f"exhibit:{exhibit_id}/field/{field}", "bp23_evidence:disclose")
                updated = record_disclosure(
                    exhibit, disclosure_id=disclosure_id, recipient_ref=recipient_ref,
                    authority_ref=authority_ref, fields=fields, tick=tick,
                    actor_ref="player", purpose=purpose, source_version_ref=source_version_ref,
                )
            elif action == "court":
                _, _, production_id, court_ref, authority_ref, fields_csv, purpose = arguments
                source_version_ref = source_version_for_ref(
                    f"BP23:EXHIBIT-{exhibit_id}",
                    exhibit_lookup=lambda candidate: exhibit if candidate == exhibit_id else None,
                )
                if source_version_ref is None:
                    raise EvidenceError("could not resolve the exact BP23 exhibit version")
                self._bp42_require("read", f"court:{court_ref}", "bp23_evidence:linked_record")
                self._bp42_require("read", f"authority:{authority_ref}", "bp23_evidence:linked_record")
                fields = tuple(fields_csv.split(","))
                for field in fields:
                    self._bp42_require("read_field", f"exhibit:{exhibit_id}/field/{field}", "bp23_evidence:court")
                updated = record_court_production(
                    exhibit, production_id=production_id, court_ref=court_ref,
                    authority_ref=authority_ref, fields=fields, tick=tick,
                    actor_ref="player", purpose=purpose, source_version_ref=source_version_ref,
                )
            elif action == "retention":
                _, _, schedule_ref, review_tick, hold_csv, authority_ref, decision_ref, reason = arguments
                self._bp42_require("read", f"source:{schedule_ref}", "bp23_evidence:source")
                self._bp42_require("read", f"authority:{authority_ref}", "bp23_evidence:linked_record")
                holds = () if hold_csv == "-" else tuple(hold_csv.split(","))
                for hold_ref in holds:
                    self._bp42_require("read", f"hold:{hold_ref}", "bp23_evidence:linked_record")
                updated = set_retention(
                    exhibit, schedule_ref=schedule_ref, review_tick=int(review_tick),
                    hold_refs=holds, authority_ref=authority_ref, decision_ref=decision_ref,
                    actor_ref="player", tick=tick, reason=reason,
                )
            elif action == "dispose":
                _, _, authority_ref, decision_ref, reason = arguments
                self._bp42_require("read", f"authority:{authority_ref}", "bp23_evidence:linked_record")
                updated = dispose_exhibit(
                    exhibit, authority_ref=authority_ref, decision_ref=decision_ref,
                    actor_ref="player", tick=tick, event_id=f"{exhibit_id}:disposed:{tick}",
                    reason=reason,
                )
            elif action == "exception":
                _, _, exception_id, kind, source_ref, description, limitation = arguments
                self._bp42_require("read", f"source:{source_ref}", "bp23_evidence:source")
                updated = record_exception(
                    exhibit, exception_id=exception_id, kind=kind, description=description,
                    source_ref=source_ref, actor_ref="player", tick=tick, limitation=limitation,
                )
            elif action == "resolve-exception":
                _, _, exception_id, resolution_ref, reason = arguments
                self._bp42_require("read", f"source:{resolution_ref}", "bp23_evidence:source")
                updated = resolve_exception(
                    exhibit, exception_id=exception_id, resolution_ref=resolution_ref,
                    actor_ref="player", tick=tick, reason=reason,
                    event_id=f"{exhibit_id}:exception-resolution:{tick}",
                )
            elif action == "correct":
                _, _, correction_id, field_name, corrected_value, source_ref, reason = arguments
                self._bp42_require("read", f"source:{source_ref}", "bp23_evidence:source")
                self._bp42_require("read_field", f"exhibit:{exhibit_id}/field/{field_name}", "bp23_evidence:correct")
                updated = correct_exhibit(
                    exhibit, correction_id=correction_id, field_name=field_name,
                    corrected_value=corrected_value, source_ref=source_ref,
                    actor_ref="player", tick=tick, reason=reason,
                )
            else:
                return CommandResult(False, "Unsupported evidence action.")

            self._bp23_evidence_save(updated)
            if action in {"disclose", "court"}:
                projection = "\n".join(
                    f"{field}: {getattr(exhibit, field)!r}" for field in fields
                )
                destination = recipient_ref if action == "disclose" else court_ref
                return CommandResult(
                    True,
                    f"BP23 {action} to {destination} recorded against {source_version_ref}.\n{projection}",
                )
            return CommandResult(True, f"Evidence {exhibit_id}: {action} recorded.")
        except (EvidenceError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Evidence command unavailable.")

    def _custody_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP26 detention workflow; intake requires a completed BP25 arrest."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "custody:register", "bp26_custody:list")
                visible = []
                for item in self._bp26_values():
                    if (
                        self._bp42_allowed("read", f"custody:{item.custody_id}", "bp26_custody:list:record")
                        and self._bp42_allowed("read", f"case:{item.case_ref}", "bp26_custody:list:case")
                        and self._bp42_allowed("read", f"person:{item.person_ref}", "bp26_custody:list:person")
                        and self._bp42_allowed("read", f"arrest:{item.arrest_ref}", "bp26_custody:list:arrest")
                    ):
                        visible.append(
                            f"{item.custody_id} | {item.status} | person {item.person_ref} | {item.facility_ref}/{item.cell_ref}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible custody records.")
            if action == "intake":
                self._bp42_require("bp26.custody.intake", "custody:register", "bp26_custody:intake")
                if self.bp26_store is not None and (
                    self.bp26_cell_profile_resolver is None
                    or self.bp26_placement_requirements_resolver is None
                    or self.bp26_handover_decision_resolver is None
                ):
                    return CommandResult(
                        False,
                        "Production custody intake is blocked until authoritative facility/cell profiles, person-specific placement requirements and NPC handover decisions are connected.",
                    )
                custody_id, arrest_id, facility_ref, cell_ref = arguments[1:]
                self._bp42_require("read", f"arrest:{arrest_id}", "bp26_custody:intake:arrest")
                if self._bp26_get(custody_id) is not None:
                    return CommandResult(False, "That custody ID already exists.")
                arrest = self._bp25_get("arrest", arrest_id)
                if arrest is None or arrest.status != "COMPLETED":
                    return CommandResult(False, "A completed BP25 arrest is required for custody intake.")
                if self.bp03_person_exists is not None:
                    validate_owner_links(
                        person_ref=arrest.person_ref, arrest_ref=arrest.arrest_id,
                        case_ref=arrest.case_ref,
                        person_exists=self.bp03_person_exists,
                        arrest_lookup=lambda ref: arrest if ref == arrest.arrest_id else None,
                    )
                self._bp42_require("read", f"case:{arrest.case_ref}", "bp26_custody:intake:case")
                self._bp42_require("read", f"person:{arrest.person_ref}", "bp26_custody:intake:person")
                self._bp42_require("read", f"facility:{facility_ref}", "bp26_custody:intake:facility")
                self._bp42_require("read", f"cell:{cell_ref}", "bp26_custody:intake:cell")
                tick = self._advance_interview_tick()
                if self.bp26_cell_profile_resolver is not None:
                    profile = self.bp26_cell_profile_resolver(facility_ref, cell_ref)
                    if not isinstance(profile, CustodyCellProfile):
                        raise CustodyError("an authoritative BP26 cell profile is required for custody intake")
                    requirements = {}
                    if self.bp26_placement_requirements_resolver is not None:
                        requirements = self.bp26_placement_requirements_resolver(arrest.person_ref)
                    if not isinstance(requirements, dict):
                        raise CustodyError("BP26 placement requirements must be a trusted structured result")
                    required_accessibility = requirements.get("required_accessibility", False)
                    prohibited_groups = requirements.get("prohibited_separation_groups", ())
                    if type(required_accessibility) is not bool or not isinstance(prohibited_groups, (tuple, list)) or any(not isinstance(x, str) or not x.strip() for x in prohibited_groups):
                        raise CustodyError("BP26 placement requirements contain invalid accessibility or separation rules")
                    try:
                        profile.validate_for_admission(
                            facility_ref=facility_ref, cell_ref=cell_ref, tick=tick,
                            required_accessibility=required_accessibility,
                            prohibited_separation_groups=tuple(prohibited_groups),
                        )
                    except CustodyControlError as exc:
                        raise CustodyError(str(exc)) from exc
                    except (TypeError, ValueError) as exc:
                        raise CustodyError("authoritative cell profile or placement requirements are invalid") from exc
                offer_ref = f"{custody_id}:handover"
                offer = HandoverDecision(
                    offer_ref, arrest.arrest_id, "OFFERED", tick,
                )
                if self.bp26_handover_decision_resolver is not None:
                    try:
                        handover_decision = self.bp26_handover_decision_resolver(
                            offer, facility_ref, cell_ref, tick,
                        )
                    except Exception as exc:
                        raise CustodyError("NPC Director handover decision provider failed") from exc
                else:
                    handover_decision = offer.arrive(tick).resolve(
                        outcome="ACCEPTED", tick=tick,
                        officer_ref="npc-director:detention-officer",
                        reason="NPC custody officer accepted the completed BP25 arrest handover",
                    )
                if not isinstance(handover_decision, HandoverDecision):
                    raise CustodyError("trusted NPC Director must return a typed handover decision")
                if (
                    handover_decision.offer_ref != offer_ref
                    or handover_decision.arrest_ref != arrest.arrest_id
                    or handover_decision.offered_tick != tick
                    or handover_decision.status not in {"ACCEPTED", "REJECTED", "REDIRECTED"}
                    or handover_decision.arrived_tick is None
                    or handover_decision.resolved_tick is None
                    or handover_decision.resolved_tick > tick
                    or handover_decision.receiving_officer_ref is None
                    or not handover_decision.receiving_officer_ref.startswith("npc-director:")
                ):
                    raise CustodyError("NPC Director handover decision does not match the current arrest offer")
                # Persist the NPC decision independently of custody admission.
                # Rejected and redirected offers must survive restart without
                # creating a HELD custody episode.
                handover_offer_saver = getattr(self.bp26_store, "save_handover_offer", None)
                if callable(handover_offer_saver):
                    try:
                        handover_offer_saver(
                            handover_decision,
                            person_ref=arrest.person_ref,
                            facility_ref=facility_ref,
                            cell_ref=cell_ref,
                            actor_ref=self.bp26_actor_ref,
                        )
                    except Exception as exc:
                        raise CustodyError("durable BP38 handover-offer persistence failed") from exc
                if handover_decision.status != "ACCEPTED":
                    if handover_decision.status == "REDIRECTED":
                        return CommandResult(
                            False,
                            f"NPC receiving officer redirected handover to {handover_decision.redirect_to_ref}; no custody admission occurred.",
                        )
                    return CommandResult(
                        False,
                        f"NPC receiving officer rejected custody handover: {handover_decision.reason}",
                    )
                record = receive_handover(
                    custody_id=custody_id, case_ref=arrest.case_ref,
                    arrest_ref=arrest.arrest_id, person_ref=arrest.person_ref,
                    facility_ref=facility_ref, cell_ref=cell_ref,
                    receiving_npc_ref=handover_decision.receiving_officer_ref,
                    arrest_status=arrest.status, actor_ref="npc-director:booking-officer",
                    tick=tick, event_id=f"{custody_id}:received",
                )
                booking_ref = f"{custody_id}:booking"
                record = record_control(
                    record, control_kind="BOOKING",
                    payload={
                        "booking_ref": booking_ref,
                        "booking_officer_ref": "npc-director:booking-officer",
                        "booked_tick": tick, "source_ref": arrest.arrest_id,
                        "confidence": "HIGH",
                        "original_belief": arrest.person_ref,
                        "current_belief": arrest.person_ref,
                    },
                    actor_ref="npc-director:booking-officer", tick=tick,
                    event_id=f"{custody_id}:booking:initial",
                )
                # Preserve the provider's real staged NPC decision as append-only controls.
                handover_steps = (
                    ("OFFERED", {
                        "offer_ref": offer_ref, "arrest_ref": arrest.arrest_id,
                        "status": "OFFERED", "offered_tick": handover_decision.offered_tick,
                    }),
                    ("ARRIVED", {
                        "offer_ref": offer_ref, "arrest_ref": arrest.arrest_id,
                        "status": "ARRIVED", "offered_tick": handover_decision.offered_tick,
                        "arrived_tick": handover_decision.arrived_tick,
                    }),
                    (handover_decision.status, {
                        "offer_ref": offer_ref, "arrest_ref": arrest.arrest_id,
                        "status": handover_decision.status,
                        "offered_tick": handover_decision.offered_tick,
                        "arrived_tick": handover_decision.arrived_tick,
                        "resolved_tick": handover_decision.resolved_tick,
                        "receiving_officer_ref": handover_decision.receiving_officer_ref,
                        "reason": handover_decision.reason,
                        **({"redirect_to_ref": handover_decision.redirect_to_ref}
                           if handover_decision.redirect_to_ref else {}),
                    }),
                )
                for step, payload in handover_steps:
                    record = record_control(
                        record, control_kind="HANDOVER", payload=payload,
                        actor_ref="npc-director:booking-officer", tick=tick,
                        event_id=f"{custody_id}:handover:{step.lower()}",
                    )
                # BP37 is authoritative: start the custody clock at the same
                # canonical world tick as accepted custody, then persist it
                # inside the existing BP38 custody episode.
                record = record_control(
                    record, control_kind="CLOCK",
                    payload=asdict(CustodyClock(start_tick=tick)),
                    actor_ref="npc-director:booking-officer", tick=tick,
                    event_id=f"{custody_id}:clock-start",
                )
                self._bp26_save(record)
                return CommandResult(True, f"Arrest {arrest_id} accepted into custody as {custody_id}.")
            custody_id = arguments[1]
            access_action = "transfer" if action == "corrections-transfer" else "control" if action in {"handover", "handover-ack"} else action
            if action == "show":
                self._bp42_require("read", f"custody:{custody_id}", "bp26_custody:show")
            elif action in {"check", "contact", "release", "transfer", "resolve", "control", "corrections-transfer", "handover", "handover-ack"}:
                self._bp42_require(
                    f"bp26.custody.{access_action}", f"custody:{custody_id}",
                    f"bp26_custody:{access_action}",
                )
            else:
                return CommandResult(False, "Unsupported custody action.")
            record = self._bp26_get(custody_id)
            if record is None:
                return CommandResult(False, "Custody record not found.")
            # These BP03/BP25 references are read under the existing custody-view grant;
            # the action itself remains separately authorized above.
            self._bp42_require("read", f"case:{record.case_ref}", "bp26_custody:show:case")
            self._bp42_require("read", f"person:{record.person_ref}", "bp26_custody:show:person")
            self._bp42_require("read", f"arrest:{record.arrest_ref}", "bp26_custody:show:arrest")
            if action == "show":
                lines = [
                    f"Custody: {record.custody_id} | {record.status}",
                    f"Case / arrest / person: {record.case_ref} / {record.arrest_ref} / {record.person_ref}",
                    f"Facility / cell / receiving NPC: {record.facility_ref} / {record.cell_ref} / {record.receiving_npc_ref}",
                    f"External corrections destination: {record.external_destination_ref}" if record.external_destination_ref else "External corrections destination: None",
                    f"Welfare checks: " + (", ".join(f"{x.check_id}:{x.status}" for x in record.checks) or "None"),
                    f"Contact references: " + (", ".join(record.contact_refs) or "None"),
                    f"Structured control records: {len(record.control_records)}",
                ]
                booking_entry = next(
                    (item for item in record.control_records if item.get("kind") == "BOOKING"),
                    None,
                )
                if booking_entry is not None:
                    booking = booking_entry["value"]
                    lines.append(
                        f"Booking identity: {booking['original_belief']} -> {booking['current_belief']} "
                        f"| confidence {booking['confidence']} | source {booking['source_ref']}"
                    )
                for correction in (
                    item for item in record.control_records
                    if item.get("kind") == "BOOKING_CORRECTION"
                ):
                    value = correction["value"]
                    lines.append(
                        f"Booking correction {value['correction_ref']}: "
                        f"{value['corrected_belief']} | authority {value['authority_ref']}"
                    )
                runtime_state = self.kernel.status()
                clock_entry = next(
                    (item for item in reversed(record.control_records)
                     if item.get("kind") == "CLOCK"), None
                )
                if clock_entry is not None:
                    custody_clock = CustodyClock(**clock_entry["value"])
                    paused = runtime_state.lifecycle == Lifecycle.PAUSED
                    # World ticks do not advance in PAUSED, so the active pause
                    # contributes zero simulation ticks. Reconstruct the
                    # transient pause boundary from the canonical runtime.
                    custody_clock = replace(
                        custody_clock,
                        paused_at_tick=runtime_state.world_tick if paused else None,
                    )
                    elapsed = custody_clock.elapsed(
                        runtime_state.world_tick, is_paused=paused
                    )
                    lines.append(
                        f"Custody clock: {elapsed} simulation ticks elapsed "
                        f"(BP37 world tick {runtime_state.world_tick}; "
                        f"{'paused' if paused else runtime_state.lifecycle.value.lower()})"
                    )
                safeguarding_items = [
                    item for item in record.control_records
                    if item.get("kind") == "SAFEGUARDING"
                ]
                for safeguarding in safeguarding_items:
                    event_ref = safeguarding["reference"]
                    reviews = [
                        item for item in record.control_records
                        if item.get("kind") == "SAFEGUARDING_REVIEW"
                        and item["value"].get("event_ref") == event_ref
                    ]
                    latest_review = reviews[-1] if reviews else None
                    if latest_review is not None and latest_review["value"]["decision"] == "CLOSE":
                        review_state = "CLOSED"
                        due_tick = None
                    else:
                        due_tick = (
                            latest_review["value"]["next_review_due_tick"]
                            if latest_review is not None
                            else safeguarding["value"].get("review_due_tick")
                        )
                        if due_tick is not None and runtime_state.world_tick >= due_tick:
                            escalation_ref = f"{event_ref}:{due_tick}"
                            escalated = any(
                                item.get("kind") == "SAFEGUARDING_ESCALATION"
                                and item.get("reference") == escalation_ref
                                for item in record.control_records
                            )
                            review_state = "ESCALATED" if escalated else "REVIEW DUE"
                        else:
                            review_state = "SCHEDULED" if due_tick is not None else "NO REVIEW DEADLINE"
                    decision = (
                        latest_review["value"]["decision"]
                        if latest_review is not None else "UNREVIEWED"
                    )
                    suffix = f" | next review tick {due_tick}" if due_tick is not None else ""
                    lines.append(
                        f"Safeguarding {event_ref}: {review_state} | {decision}{suffix}"
                    )
                lines.extend(
                    f"CONTROL {item['kind']} | {item['reference']}"
                    for item in record.control_records
                )
                lines.extend(f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}" for e in record.events)
                return CommandResult(True, "\n".join(lines))
            if action == "handover":
                tick = self._advance_interview_tick()
                record = self._bp26_get(custody_id)
                if record is None:
                    raise CustodyError("custody record disappeared during tick processing")
                updated = record_custody_shift_handover(
                    record, handover_ref=arguments[2],
                    incoming_actor_ref=arguments[3], tick=tick,
                    event_id=f"{custody_id}:shift-handover:{arguments[2]}",
                )
                self._bp26_save(updated)
                return CommandResult(
                    True, f"Custody shift handover {arguments[2]} offered to {arguments[3]}; incoming acknowledgement required.",
                )
            if action == "handover-ack":
                tick = self._advance_interview_tick()
                record = self._bp26_get(custody_id)
                if record is None:
                    raise CustodyError("custody record disappeared during tick processing")
                accepted = arguments[3] == "ACCEPTED"
                exception_ref = None if arguments[4] == "-" else arguments[4]
                updated = acknowledge_custody_shift_handover(
                    record, handover_ref=arguments[2], accepted=accepted,
                    exception_ref=exception_ref, tick=tick,
                    event_id=f"{custody_id}:shift-handover-ack:{arguments[2]}",
                )
                self._bp26_save(updated)
                if accepted:
                    return CommandResult(True, f"Custody shift handover {arguments[2]} accepted by {updated.receiving_npc_ref}.")
                return CommandResult(True, f"Custody shift handover {arguments[2]} rejected; outgoing custodian retained. Exception {exception_ref}.")
            if action == "corrections-transfer":
                execution_ref = arguments[2]
                if self.bp29_execution_resolver is None:
                    raise CustodyError("BP29 corrections execution resolver is not connected")
                execution = self.bp29_execution_resolver(execution_ref)
                if execution is None:
                    raise CustodyError("BP29 custodial execution was not found or is not visible")
                tick = self._advance_interview_tick()
                record = self._bp26_get(custody_id)
                if record is None:
                    raise CustodyError("custody record disappeared during tick processing")
                updated = record_corrections_admission(
                    record, execution, actor_ref="npc-director:detention-supervisor",
                    tick=tick, event_id=f"{custody_id}:corrections-admission:{tick}",
                )
                self._bp26_save(updated)
                return CommandResult(
                    True,
                    f"Custody {custody_id} transferred to corrections at {updated.external_destination_ref}.",
                )
            if action == "control":
                _, _, control_kind, payload_text = arguments
                try:
                    payload = json.loads(payload_text)
                except (TypeError, ValueError) as exc:
                    raise CustodyError("custody control payload must be valid JSON") from exc
                if control_kind.upper() == "CLOCK":
                    raise CustodyError("the BP37-bound custody clock is managed by the runtime")
                tick = self._advance_interview_tick()
                record = self._bp26_get(custody_id)
                if record is None:
                    raise CustodyError("custody record disappeared during tick processing")
                control_actor_ref = "npc-director:custody-controller"
                if control_kind.upper() in {"BP12_ACK", "BP12_OUTCOME"}:
                    if self.bp12_incident_service is None or self.bp12_credential_provider is None:
                        raise CustodyError("BP12 incident service and authenticated credential provider are required")
                    event_ref = payload.get("event_ref")
                    link = next((
                        item for item in reversed(record.control_records)
                        if item.get("kind") == "BP12_INCIDENT_LINK"
                        and item.get("reference") == event_ref
                    ), None)
                    if link is None:
                        raise CustodyError("BP12 incident must be linked to this custody event before acknowledgement")
                    incident_actor = "npc-director:custody-controller"
                    credential = self.bp12_credential_provider(incident_actor)
                    incident = self.bp12_incident_service.inspect(
                        credential, link["value"]["incident_id"],
                    )
                    if incident is None:
                        raise CustodyError("BP12 incident record could not be resolved")
                    if control_kind.upper() == "BP12_ACK":
                        acknowledgement = BP12IncidentAcknowledgement(
                            event_ref=event_ref,
                            incident_id=link["value"]["incident_id"],
                            acknowledged_status=incident.get("status"),
                            tick=tick,
                            actor_ref=control_actor_ref,
                        )
                        updated = record_control(
                            record, control_kind="BP12_INCIDENT_ACK",
                            payload=asdict(acknowledgement), actor_ref=control_actor_ref,
                            tick=tick, event_id=f"{custody_id}:bp12-ack:{event_ref}:{tick}",
                        )
                        self._bp26_save(updated)
                        return CommandResult(
                            True,
                            f"BP12 dispatch acknowledgement recorded at status {acknowledgement.acknowledged_status}.",
                        )
                    final_status = incident.get("status")
                    resolution_code = incident.get("resolution_code")
                    closure_reason = incident.get("closure_reason")
                    outcome = BP12IncidentOutcome(
                        event_ref=event_ref,
                        incident_id=link["value"]["incident_id"],
                        final_status=final_status,
                        resolution_code=resolution_code,
                        closure_reason=closure_reason,
                        tick=tick,
                        actor_ref=control_actor_ref,
                    )
                    updated = record_control(
                        record, control_kind="BP12_INCIDENT_OUTCOME",
                        payload=asdict(outcome), actor_ref=control_actor_ref,
                        tick=tick, event_id=f"{custody_id}:bp12-outcome:{event_ref}:{tick}",
                    )
                    self._bp26_save(updated)
                    return CommandResult(
                        True,
                        f"BP12 healthcare/incident outcome recorded as {outcome.final_status} ({outcome.resolution_code}).",
                    )
                if control_kind.upper() == "ATTENDANCE":
                    if self.bp30_authority_register_resolver is None:
                        raise CustodyError("BP30 detention authority resolver is required for attendance")
                    authority_entry = next((
                        item for item in reversed(record.control_records)
                        if item.get("kind") == "AUTHORITY"
                    ), None)
                    if authority_entry is None:
                        raise CustodyError("hospital/court attendance requires an active detention authority")
                    authority = DetentionAuthority(**authority_entry["value"])
                    if authority.status != "ACTIVE":
                        raise CustodyError("hospital/court attendance requires ACTIVE detention authority")
                    attendance_kind = payload.get("attendance_kind")
                    source_ref = payload.get("source_ref")
                    acknowledgement_ref = None
                    receiving_actor_ref = None
                    destination_ref = None
                    if attendance_kind == "HOSPITAL":
                        if self.bp12_incident_service is None or self.bp12_credential_provider is None:
                            raise CustodyError("BP12 healthcare service and credential provider are required")
                        link = next((
                            item for item in reversed(record.control_records)
                            if item.get("kind") == "BP12_INCIDENT_LINK"
                            and item.get("reference") == source_ref
                            and item.get("value", {}).get("source_kind") == "HEALTHCARE"
                        ), None)
                        if link is None:
                            raise CustodyError("hospital attendance requires a linked BP12 healthcare incident")
                        credential = self.bp12_credential_provider(control_actor_ref)
                        incident = self.bp12_incident_service.inspect(
                            credential, link["value"]["incident_id"],
                        )
                        if incident is None or incident.get("status") not in {
                            "ATTENDED", "ACTIVE_MANAGEMENT", "MONITORING", "RESOLVED", "CLOSED",
                        }:
                            raise CustodyError("BP12 has not acknowledged healthcare attendance")
                        personnel_ref = incident.get("incident_owner_personnel_id") or incident.get("commander_personnel_id")
                        if not personnel_ref:
                            raise CustodyError("BP12 healthcare acknowledgement has no attributed receiving officer")
                        receiving_actor_ref = (
                            personnel_ref if str(personnel_ref).startswith("npc-director:")
                            else f"npc-director:personnel:{personnel_ref}"
                        )
                        acknowledgement_ref = (
                            f"BP12:INCIDENT:{link['value']['incident_id']}:"
                            f"{incident['status']}:{incident.get('updated_tick', tick)}"
                        )
                        destination_ref = f"BP12:HEALTHCARE:{link['value']['incident_id']}"
                    elif attendance_kind == "COURT":
                        if self.court_store is None:
                            raise CustodyError("durable BP28 court proceeding resolver is required")
                        proceeding = self._court_get(source_ref)
                        hearing_ref = payload.get("hearing_ref")
                        if (proceeding is None or proceeding.person_ref != record.person_ref
                                or proceeding.case_ref != record.case_ref
                                or not hearing_ref or not proceeding.hearing_refs
                                or proceeding.hearing_refs[-1] != hearing_ref
                                or proceeding.status not in {"HEARD", "DECIDED", "SENTENCED"}):
                            raise CustodyError("BP28 has not acknowledged the matching person's scheduled court hearing")
                        hearing_event = next((
                            event for event in reversed(proceeding.events)
                            if event.kind == "HEARING_HELD"
                        ), None)
                        if hearing_event is None or not hearing_event.actor_ref.startswith("npc-director:"):
                            raise CustodyError("BP28 hearing acknowledgement is not NPC Director attributed")
                        receiving_actor_ref = hearing_event.actor_ref
                        acknowledgement_ref = (
                            f"BP28:HEARING:{proceeding.proceeding_id}:"
                            f"{hearing_ref}:{hearing_event.event_id}"
                        )
                        destination_ref = proceeding.court_ref
                    else:
                        raise CustodyError("attendance kind must be HOSPITAL or COURT")
                    attendance = CustodyAttendance(
                        attendance_ref=payload["attendance_ref"],
                        attendance_kind=attendance_kind,
                        source_ref=source_ref,
                        destination_ref=destination_ref,
                        acknowledgement_ref=acknowledgement_ref,
                        receiving_actor_ref=receiving_actor_ref,
                        authority_ref=authority.authority_ref,
                        tick=tick,
                        actor_ref=control_actor_ref,
                    )
                    updated = record_custody_attendance(
                        record, attendance, authority=authority,
                        authority_register=self.bp30_authority_register_resolver(),
                        actor_ref=control_actor_ref, tick=tick,
                        event_id=f"{custody_id}:attendance:{attendance.attendance_ref}:{tick}",
                    )
                    self._bp26_save(updated)
                    return CommandResult(
                        True,
                        f"{attendance.attendance_kind} attendance {attendance.attendance_ref} accepted by {attendance.receiving_actor_ref}; custody remains active.",
                    )
                if control_kind.upper() == "ATTENDANCE_RETURN":
                    attendance_ref = payload.get("attendance_ref")
                    attendance_entry = next((
                        item for item in reversed(record.control_records)
                        if item.get("kind") == "ATTENDANCE"
                        and item.get("reference") == attendance_ref
                    ), None)
                    if attendance_entry is None:
                        raise CustodyError("attendance return requires a matching active attendance")
                    attendance_value = attendance_entry["value"]
                    authority_entry = next((
                        item for item in reversed(record.control_records)
                        if item.get("kind") == "AUTHORITY"
                    ), None)
                    if authority_entry is None:
                        raise CustodyError("attendance return requires active detention authority")
                    authority = DetentionAuthority(**authority_entry["value"])
                    if authority.status != "ACTIVE" or authority.authority_ref != attendance_value["authority_ref"]:
                        raise CustodyError("attendance return requires the original ACTIVE detention authority")
                    outcome_ref = None
                    if attendance_value["attendance_kind"] == "HOSPITAL":
                        if self.bp12_incident_service is None or self.bp12_credential_provider is None:
                            raise CustodyError("BP12 healthcare service is required to verify hospital return")
                        link = next((
                            item for item in reversed(record.control_records)
                            if item.get("kind") == "BP12_INCIDENT_LINK"
                            and item.get("reference") == attendance_value["source_ref"]
                        ), None)
                        if link is None:
                            raise CustodyError("hospital return cannot resolve its BP12 incident")
                        incident = self.bp12_incident_service.inspect(
                            self.bp12_credential_provider(control_actor_ref),
                            link["value"]["incident_id"],
                        )
                        if incident is None or incident.get("status") not in {"RESOLVED", "CLOSED"}:
                            raise CustodyError("BP12 healthcare outcome must be resolved or closed before return")
                        outcome_control = next((
                            item for item in reversed(record.control_records)
                            if item.get("kind") == "BP12_INCIDENT_OUTCOME"
                            and item.get("reference") == attendance_value["source_ref"]
                        ), None)
                        if outcome_control is None:
                            raise CustodyError("BP12 healthcare outcome must be recorded before return")
                        outcome_ref = (
                            f"BP12:INCIDENT:{link['value']['incident_id']}:"
                            f"{incident.get('resolution_code')}"
                        )
                    else:
                        if self.court_store is None:
                            raise CustodyError("BP28 court proceeding resolver is required to verify court return")
                        proceeding = self._court_get(attendance_value["source_ref"])
                        if proceeding is None or proceeding.status not in {"DECIDED", "SENTENCED"}:
                            raise CustodyError("BP28 court proceeding must record its decision before return")
                        final_event = next((
                            event for event in reversed(proceeding.events)
                            if event.kind.startswith("VERDICT_") or event.kind.startswith("COURT_ORDER_")
                        ), None)
                        if final_event is None:
                            raise CustodyError("BP28 final court outcome is not recorded")
                        outcome_ref = f"BP28:COURT:{proceeding.proceeding_id}:{final_event.event_id}"
                    if (self.bp26_cell_profile_resolver is None
                            or self.bp26_placement_requirements_resolver is None):
                        raise CustodyError("authoritative return cell and BP03 placement resolvers are required")
                    return_cell_ref = payload.get("return_cell_ref")
                    profile = self.bp26_cell_profile_resolver(record.facility_ref, return_cell_ref)
                    requirements = self.bp26_placement_requirements_resolver(record.person_ref)
                    if not isinstance(requirements, dict):
                        raise CustodyError("BP03 return placement requirements are unavailable")
                    attendance_return = CustodyAttendanceReturn(
                        attendance_ref=attendance_ref,
                        return_cell_ref=return_cell_ref,
                        authority_ref=authority.authority_ref,
                        outcome_ref=outcome_ref,
                        placement_source_refs=tuple(requirements.get("source_refs", ())),
                        tick=tick,
                        actor_ref=control_actor_ref,
                    )
                    updated = record_custody_attendance_return(
                        record, attendance_return, authority=authority,
                        authority_register=self.bp30_authority_register_resolver(),
                        cell_profile=profile, placement_requirements=requirements,
                        actor_ref=control_actor_ref, tick=tick,
                        event_id=f"{custody_id}:attendance-return:{attendance_ref}:{tick}",
                    )
                    self._bp26_save(updated)
                    return CommandResult(
                        True,
                        f"Custody returned from attendance {attendance_ref} to {updated.facility_ref}/{updated.cell_ref}.",
                    )
                if control_kind.upper() == "BOOKING_CORRECTION":
                    if self.bp03_person_exists is None or self.bp30_authority_register_resolver is None:
                        raise CustodyError("BP03 person resolver and BP30 authority registry are required for booking correction")
                    updated = record_booking_identity_correction(
                        record, booking_ref=payload["booking_ref"],
                        correction_ref=payload["correction_ref"],
                        corrected_person_ref=payload["corrected_person_ref"],
                        corrected_belief=payload["corrected_belief"],
                        authority_ref=payload["authority_ref"], reason_ref=payload["reason_ref"],
                        actor_ref="npc-director:booking-supervisor", tick=tick,
                        bp03_person_exists=self.bp03_person_exists,
                        bp30_authority_register=self.bp30_authority_register_resolver(),
                        event_id=f"{custody_id}:booking-correction:{payload['correction_ref']}",
                    )
                    self._bp26_save(updated)
                    return CommandResult(True, f"Booking identity correction {payload['correction_ref']} recorded under BP30 authority.")
                if control_kind.upper() == "AUTHORITY":
                    if self.bp30_authority_register_resolver is None:
                        raise CustodyError("BP30 authority registry is not connected")
                    validate_detention_authority(
                        custody_id, DetentionAuthority(**payload),
                        self.bp30_authority_register_resolver(), tick=tick,
                    )
                control_actor_ref = "npc-director:custody-controller"
                if control_kind.upper() == "PROPERTY":
                    entry = PropertyEntry(**payload)
                    if entry.received_tick != tick:
                        raise CustodyError("property receipt tick must match the canonical runtime tick")
                    if entry.kind == "PERSONAL":
                        arrest = self._bp25_get("arrest", record.arrest_ref)
                        if arrest is None or entry.property_ref not in arrest.personal_property_refs:
                            raise CustodyError("personal property must resolve to the originating BP25 arrest record")
                        if entry.description_ref != entry.property_ref:
                            raise CustodyError("personal property description must remain a BP25 reference")
                    elif entry.kind == "EXHIBIT_REFERENCE":
                        if self.evidence_store is None or not entry.description_ref.startswith("BP23:EXHIBIT-"):
                            raise CustodyError("exhibit property must reference a BP23-owned exhibit")
                        exhibit_id = entry.description_ref[len("BP23:EXHIBIT-"):]
                        exhibit = self.evidence_store.get_exhibit(
                            exhibit_id, actor_ref=self.evidence_actor_ref,
                        )
                        exact_version = source_version_for_ref(
                            entry.description_ref,
                            exhibit_lookup=lambda candidate: exhibit if candidate == exhibit_id else None,
                        )
                        if exhibit is None or exact_version is None or entry.sealed_or_exhibit_ref != exact_version:
                            raise CustodyError("BP23 exhibit reference must resolve to its exact current source version")
                        self._bp42_require("read", f"exhibit:{exhibit_id}", "bp26_custody:property:exhibit")
                    payload = asdict(entry)
                if control_kind.upper() == "MOVEMENT":
                    if (self.bp30_authority_register_resolver is None
                            or self.bp26_cell_profile_resolver is None
                            or self.bp26_placement_requirements_resolver is None):
                        raise CustodyError("BP30 authority and authoritative BP26 placement owners are required for movement")
                    movement = CustodyMovement(**payload)
                    if movement.actor_ref != control_actor_ref or movement.tick != tick:
                        raise CustodyError("movement actor and tick must match the runtime")
                    authority_entry = next((
                        item for item in reversed(record.control_records)
                        if item.get("kind") == "AUTHORITY"
                    ), None)
                    if authority_entry is None:
                        raise CustodyError("custody movement requires an active BP30-backed detention authority")
                    authority = DetentionAuthority(**authority_entry["value"])
                    if authority.status != "ACTIVE":
                        raise CustodyError("custody movement requires detention authority in ACTIVE status")
                    profile = self.bp26_cell_profile_resolver(
                        movement.to_facility_ref, movement.to_cell_ref,
                    )
                    requirements = self.bp26_placement_requirements_resolver(record.person_ref)
                    updated = record_custody_movement(
                        record, movement, authority=authority,
                        authority_register=self.bp30_authority_register_resolver(),
                        cell_profile=profile, placement_requirements=requirements,
                        actor_ref=control_actor_ref, tick=tick,
                        event_id=f"{custody_id}:movement:{movement.movement_ref}",
                    )
                    self._bp26_save(updated)
                    return CommandResult(True, f"Custody movement {movement.movement_ref} recorded; current cell is {updated.cell_ref}.")
                if control_kind.upper() == "SAFEGUARDING_REVIEW":
                    event_ref = payload.get("event_ref")
                    if any(
                        item.get("kind") == "SAFEGUARDING_ESCALATION"
                        and item.get("value", {}).get("event_ref") == event_ref
                        for item in record.control_records
                    ):
                        control_actor_ref = "npc-director:safeguarding-supervisor"
                if control_kind.upper() == "VISIT":
                    visit = AccessVisit(**payload)
                    if visit.actor_ref != control_actor_ref or visit.tick != tick:
                        raise CustodyError("visit actor and tick must match the runtime")
                    self._bp42_require(
                        "read", f"person:{visit.visitor_ref}", "bp26_custody:visit",
                    )
                    updated = record_access_visit(
                        record, visit, actor_ref=control_actor_ref, tick=tick,
                        event_id=f"{custody_id}:visit:{visit.visit_ref}:{tick}",
                    )
                    self._bp26_save(updated)
                    return CommandResult(
                        True,
                        f"Visit {visit.visit_ref} recorded with outcome {visit.status}.",
                    )
                updated = record_control(
                    record, control_kind=control_kind, payload=payload,
                    actor_ref=control_actor_ref, tick=tick,
                    event_id=f"{custody_id}:control:{tick}",
                )
                self._bp26_save(updated)
                if control_kind.upper() == "ACCESS" and payload.get("recipient_ref"):
                    try:
                        message_id = notify_custody_access_arrangement(
                            self.bp41_mailbox, AccessArrangement(**payload),
                            actor_ref=self.bp26_actor_ref,
                        )
                    except Exception as exc:
                        return CommandResult(
                            False,
                            f"Access arrangement stored, but BP41 notification failed: {exc}",
                        )
                    return CommandResult(
                        True,
                        f"Access arrangement recorded and BP41 notice {message_id} sent.",
                    )
                if control_kind.upper() == "CUSTODY_INCIDENT" or (
                    control_kind.upper() == "HEALTHCARE" and payload.get("emergency")
                ):
                    if self.bp12_incident_service is None or self.bp12_credential_provider is None:
                        return CommandResult(
                            False,
                            f"{control_kind} control stored; BP12 incident service is not configured.",
                        )
                    try:
                        incident_actor = "npc-director:custody-controller"
                        credential = self.bp12_credential_provider(incident_actor)
                        if control_kind.upper() == "CUSTODY_INCIDENT":
                            incident_id = create_custody_incident_report(
                                self.bp12_incident_service, credential, custody_id,
                                CustodyIncident(**payload),
                            )
                        else:
                            incident_id = create_healthcare_emergency_incident(
                                self.bp12_incident_service, credential, custody_id,
                                HealthcareEvent(**payload),
                            )
                    except Exception as exc:
                        return CommandResult(
                            False,
                            f"{control_kind} control stored; BP12 incident handoff failed: {exc}",
                        )
                    try:
                        link = BP12IncidentLink(
                            event_ref=payload["event_ref"],
                            incident_id=incident_id,
                            source_kind=control_kind.upper(),
                            tick=tick,
                            actor_ref=incident_actor,
                        )
                        updated = record_control(
                            updated, control_kind="BP12_INCIDENT_LINK",
                            payload=asdict(link), actor_ref=incident_actor,
                            tick=tick,
                            event_id=f"{custody_id}:bp12-link:{payload['event_ref']}",
                        )
                        self._bp26_save(updated)
                    except Exception as exc:
                        return CommandResult(
                            False,
                            f"BP12 incident {incident_id} was created but its BP26 source link could not be persisted: {exc}",
                        )
                    return CommandResult(
                        True,
                        f"{control_kind} control recorded; BP12 incident {incident_id} created and linked.",
                    )
                return CommandResult(True, f"{control_kind} control recorded for custody {custody_id}.")
            tick = self._advance_interview_tick()
            record = self._bp26_get(custody_id)
            if record is None:
                raise CustodyError("custody record disappeared during tick processing")
            if action == "check":
                _, _, check_id, status, note = arguments
                updated = record_welfare_check(record, check_id=check_id, status=status,
                    actor_ref="npc-director:detention-officer", tick=tick,
                    event_id=f"{custody_id}:check:{tick}", note=note)
            elif action == "contact":
                _, _, contact_ref, outcome = arguments
                self._bp42_require("read", f"contact:{contact_ref}", "bp26_custody:contact:reference")
                updated = record_contact(record, contact_ref=contact_ref,
                    actor_ref="npc-director:detention-officer", tick=tick,
                    event_id=f"{custody_id}:contact:{tick}", outcome=outcome)
            elif action == "release":
                _, _, order_ref, reason = arguments
                proceeding = self._court_resolve_order(order_ref)
                if proceeding is None:
                    raise CustodyError(
                        "BP28 issued bail or release order is required; an arbitrary authority reference cannot release custody."
                    )
                updated = release_under_court_order(
                    record, proceeding, order_ref=order_ref,
                    actor_ref="npc-director:court-clerk", tick=tick,
                    event_id=f"{custody_id}:court-release:{order_ref}:{tick}",
                    reason=reason,
                )
            elif action == "transfer":
                _, _, destination_ref, authority_ref, reason = arguments
                self._bp42_require("read", f"facility:{destination_ref}", "bp26_custody:transfer:destination")
                updated = begin_transfer(record, destination_ref=destination_ref,
                    authority_ref=authority_ref, actor_ref="npc-director:supervisor",
                    tick=tick, event_id=f"{custody_id}:transfer:{tick}", reason=reason)
            elif action == "resolve":
                _, _, outcome, facility_ref, cell_ref, authority_ref, reason = arguments
                if outcome == "ACCEPTED":
                    self._bp42_require("read", f"facility:{facility_ref}", "bp26_custody:resolve:facility")
                    self._bp42_require("read", f"cell:{cell_ref}", "bp26_custody:resolve:cell")
                    if self.bp26_cell_profile_resolver is not None:
                        profile = self.bp26_cell_profile_resolver(facility_ref, cell_ref)
                        if not isinstance(profile, CustodyCellProfile):
                            raise CustodyError("an authoritative receiving cell profile is required to complete transfer")
                        requirements = self.bp26_placement_requirements_resolver(record.person_ref)
                        if not isinstance(requirements, dict):
                            raise CustodyError("BP26 transfer placement requirements are unavailable")
                        required_accessibility = requirements.get("required_accessibility", False)
                        prohibited_groups = requirements.get("prohibited_separation_groups", ())
                        if type(required_accessibility) is not bool or not isinstance(prohibited_groups, (tuple, list)) or any(not isinstance(x, str) or not x.strip() for x in prohibited_groups):
                            raise CustodyError("BP26 transfer placement requirements are invalid")
                        try:
                            profile.validate_for_admission(
                                facility_ref=facility_ref, cell_ref=cell_ref, tick=tick,
                                required_accessibility=required_accessibility,
                                prohibited_separation_groups=tuple(prohibited_groups),
                            )
                        except CustodyControlError as exc:
                            raise CustodyError(str(exc)) from exc
                        except (TypeError, ValueError) as exc:
                            raise CustodyError("authoritative receiving cell profile is invalid") from exc
                    elif self.bp26_store is not None:
                        raise CustodyError("production transfer is blocked without authoritative receiving cell profile and placement requirements")
                updated = resolve_custody_transfer(record, accepted=outcome == "ACCEPTED",
                    receiving_facility_ref=None if facility_ref == "-" else facility_ref,
                    receiving_cell_ref=None if cell_ref == "-" else cell_ref,
                    authority_ref=authority_ref, actor_ref="npc-director:receiving-officer",
                    tick=tick, event_id=f"{custody_id}:transfer-resolution:{tick}", reason=reason)
            else:
                return CommandResult(False, "Unsupported custody action.")
            self._bp26_save(updated)
            return CommandResult(True, f"Custody {custody_id} is now {updated.status}.")
        except (CustodyError, BP26StoreError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Custody command unavailable.")

    def _finance_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP34 budget, commitment and balanced-journal workflow."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "finance:register", "bp34_finance:list")
                if self.finance_store is not None:
                    self._finance_budgets = {x.budget_ref: x for x in self.finance_store.list_budgets()}
                    self._finance_commitments = {x.commitment_ref: x for x in self.finance_store.list_commitments()}
                    self._finance_journals = {x.journal_ref: x for x in self.finance_store.list_journals()}
                lines = []
                for item in self._finance_budgets.values():
                    if (
                        self._bp42_allowed("read", f"budget:{item.budget_ref}", "bp34_finance:list:budget")
                        and self._bp42_allowed("read", f"authority:{item.authority_ref}", "bp34_finance:list:authority")
                    ):
                        lines.append(
                            f"BUDGET {item.budget_ref} | {item.currency} {item.approved_minor} | authority {item.authority_ref}"
                        )
                for item in self._finance_commitments.values():
                    if (
                        self._bp42_allowed("read", f"commitment:{item.commitment_ref}", "bp34_finance:list:commitment")
                        and self._bp42_allowed("read", f"budget:{item.budget_ref}", "bp34_finance:list:budget")
                        and self._bp42_allowed("read", f"source:{item.source_ref}", "bp34_finance:list:source")
                        and self._bp42_allowed("read", f"authority:{item.authority_ref}", "bp34_finance:list:authority")
                    ):
                        lines.append(
                            f"COMMITMENT {item.commitment_ref} | {item.amount_minor} | {item.status} | budget {item.budget_ref}"
                        )
                for item in self._finance_journals.values():
                    if (
                        self._bp42_allowed("read", f"journal:{item.journal_ref}", "bp34_finance:list:journal")
                        and self._bp42_allowed("read", f"source:{item.source_ref}", "bp34_finance:list:source")
                    ):
                        lines.append(
                            f"JOURNAL {item.journal_ref} | {item.currency} | source {item.source_ref}"
                        )
                return CommandResult(True, "\n".join(lines) if lines else "No accessible finance budgets, commitments or journals.")
            if action == "budget":
                self._bp42_require("bp34.finance.budget.create", "finance:register", "bp34_finance:budget")
                budget_ref, currency, amount, authority, start, end = arguments[1:]
                self._bp42_require("read", f"authority:{authority}", "bp34_finance:budget:authority")
                if self.finance_store is not None:
                    self._finance_budgets = {x.budget_ref: x for x in self.finance_store.list_budgets()}
                if budget_ref in self._finance_budgets:
                    return CommandResult(False, "That budget reference already exists.")
                tick = self._advance_interview_tick()
                budget = create_budget(
                    budget_ref=budget_ref, currency=currency,
                    approved_minor=int(amount), authority_ref=authority,
                    effective_from_tick=int(start),
                    effective_to_tick=None if end == "-" else int(end),
                )
                if self.finance_store is not None:
                    budget = self.finance_store.create_budget(
                        budget_ref=budget_ref, currency=currency,
                        approved_minor=int(amount), authority_ref=authority,
                        effective_from_tick=int(start),
                        effective_to_tick=None if end == "-" else int(end),
                        recorded_tick=tick,
                    )
                self._finance_budgets[budget_ref] = budget
                return CommandResult(True, f"Budget {budget_ref} registered: {budget.currency} {budget.approved_minor} minor units.")
            if action == "budget-show":
                budget_ref = arguments[1]
                self._bp42_require("read", f"budget:{budget_ref}", "bp34_finance:budget-show")
                if self.finance_store is not None:
                    self._finance_budgets = {x.budget_ref: x for x in self.finance_store.list_budgets()}
                budget = self._finance_budgets.get(budget_ref)
                if budget is None:
                    return CommandResult(False, "Budget not found.")
                self._bp42_require("read", f"authority:{budget.authority_ref}", "bp34_finance:budget-show:authority")
                tick = self.kernel.status().world_tick
                active = tick >= budget.effective_from_tick and (
                    budget.effective_to_tick is None or tick < budget.effective_to_tick
                )
                if self.finance_store is not None:
                    self._finance_commitments = {x.commitment_ref: x for x in self.finance_store.list_commitments()}
                committed = sum(
                    x.amount_minor for x in self._finance_commitments.values()
                    if x.budget_ref == budget.budget_ref and x.status in {"OPEN", "SETTLED"}
                )
                return CommandResult(True,
                    f"Budget: {budget.budget_ref} | {budget.currency} {budget.approved_minor} minor units\n"
                    f"Authority: {budget.authority_ref} | active: {'YES' if active else 'NO'}\n"
                    f"Committed/spent: {committed} | available: {budget.approved_minor - committed}")
            if action == "commit":
                commitment_ref, budget_ref, amount, currency, source, authority = arguments[1:]
                self._bp42_require("bp34.finance.commit.create", f"budget:{budget_ref}", "bp34_finance:commit")
                self._bp42_require("read", f"budget:{budget_ref}", "bp34_finance:commit:budget")
                self._bp42_sources((source,), "bp34_finance:commit")
                self._bp42_require("read", f"authority:{authority}", "bp34_finance:commit:authority")
                if self.finance_store is not None:
                    self._finance_budgets = {x.budget_ref: x for x in self.finance_store.list_budgets()}
                    self._finance_commitments = {x.commitment_ref: x for x in self.finance_store.list_commitments()}
                if commitment_ref in self._finance_commitments:
                    return CommandResult(False, "That commitment reference already exists.")
                budget = self._finance_budgets.get(budget_ref)
                if budget is None:
                    return CommandResult(False, "Budget not found.")
                tick = self._advance_interview_tick()
                already = sum(
                    x.amount_minor for x in self._finance_commitments.values()
                    if x.budget_ref == budget_ref and x.status in {"OPEN", "SETTLED"}
                )
                if self.finance_store is not None:
                    commitment = self.finance_store.create_commitment(
                        commitment_ref=commitment_ref, budget_ref=budget_ref,
                        amount_minor=int(amount), currency=currency,
                        source_ref=source, authority_ref=authority, tick=tick,
                    )
                else:
                    commitment = create_commitment(
                        commitment_ref=commitment_ref, budget=budget,
                        amount_minor=int(amount), currency=currency,
                        already_committed_minor=already, source_ref=source,
                        authority_ref=authority, actor_ref="npc-director:finance",
                        tick=tick,
                    )
                self._finance_commitments[commitment_ref] = commitment
                return CommandResult(True, f"Commitment {commitment_ref} opened for {commitment.amount_minor} minor units.")
            if action == "commit-show":
                commitment_ref = arguments[1]
                self._bp42_require("read", f"commitment:{commitment_ref}", "bp34_finance:commit-show")
                if self.finance_store is not None:
                    self._finance_commitments = {x.commitment_ref: x for x in self.finance_store.list_commitments()}
                commitment = self._finance_commitments.get(commitment_ref)
                if commitment is None:
                    return CommandResult(False, "Commitment not found.")
                self._bp42_require("read", f"budget:{commitment.budget_ref}", "bp34_finance:commit-show:budget")
                self._bp42_sources((commitment.source_ref,), "bp34_finance:commit-show")
                self._bp42_require("read", f"authority:{commitment.authority_ref}", "bp34_finance:commit-show:authority")
                return CommandResult(True,
                    f"Commitment: {commitment.commitment_ref} | {commitment.status}\n"
                    f"Budget / amount: {commitment.budget_ref} / {commitment.amount_minor}\n"
                    f"Source / authority: {commitment.source_ref} / {commitment.authority_ref}")
            if action == "close":
                commitment_ref, outcome, authority = arguments[1:]
                self._bp42_require("bp34.finance.commit.close", f"commitment:{commitment_ref}", "bp34_finance:close")
                if self.finance_store is not None:
                    self._finance_commitments = {x.commitment_ref: x for x in self.finance_store.list_commitments()}
                commitment = self._finance_commitments.get(commitment_ref)
                if commitment is None:
                    return CommandResult(False, "Commitment not found.")
                self._bp42_require("read", f"budget:{commitment.budget_ref}", "bp34_finance:close:budget")
                self._bp42_require("read", f"authority:{authority}", "bp34_finance:close:authority")
                tick = self._advance_interview_tick()
                if self.finance_store is not None:
                    updated = self.finance_store.close_commitment(
                        commitment_ref, outcome=outcome, authority_ref=authority,
                        tick=tick,
                    )
                else:
                    updated = close_commitment(
                        commitment, outcome=outcome, authority_ref=authority,
                        actor_ref="npc-director:finance",
                    )
                self._finance_commitments[commitment_ref] = updated
                return CommandResult(True, f"Commitment {commitment_ref} closed as {outcome}.")
            if action == "journal":
                self._bp42_require("bp34.finance.journal.post", "finance:journal", "bp34_finance:journal")
                journal_ref, currency, source, authority, encoded_lines, reason = arguments[1:]
                self._bp42_sources((source,), "bp34_finance:journal")
                self._bp42_require("read", f"authority:{authority}", "bp34_finance:journal:authority")
                if self.finance_store is not None:
                    self._finance_journals = {x.journal_ref: x for x in self.finance_store.list_journals()}
                if journal_ref in self._finance_journals:
                    return CommandResult(False, "That journal reference already exists.")
                lines = []
                for entry in encoded_lines.split(","):
                    account, debit, credit = entry.split(":")
                    self._bp42_require("read", f"account:{account}", "bp34_finance:journal:account")
                    lines.append(JournalLine(account, int(debit), int(credit)))
                tick = self._advance_interview_tick()
                if self.finance_store is not None:
                    journal = self.finance_store.post_journal(
                        journal_ref=journal_ref, currency=currency,
                        source_ref=source, authority_ref=authority, tick=tick,
                        lines=lines, reason=reason,
                    )
                else:
                    journal = post_journal(
                        journal_ref=journal_ref, currency=currency,
                        source_ref=source, authority_ref=authority, tick=tick,
                        lines=lines, actor_ref="npc-director:finance", reason=reason,
                    )
                self._finance_journals[journal_ref] = journal
                return CommandResult(True, f"Balanced journal {journal_ref} posted.")
            if action == "journal-show":
                journal_ref = arguments[1]
                self._bp42_require("read", f"journal:{journal_ref}", "bp34_finance:journal-show")
                if self.finance_store is not None:
                    self._finance_journals = {x.journal_ref: x for x in self.finance_store.list_journals()}
                journal = self._finance_journals.get(journal_ref)
                if journal is None:
                    return CommandResult(False, "Journal not found.")
                self._bp42_sources((journal.source_ref,), "bp34_finance:journal-show")
                self._bp42_require("read", f"authority:{journal.authority_ref}", "bp34_finance:journal-show:authority")
                for entry in journal.lines:
                    self._bp42_require("read", f"account:{entry.account_ref}", "bp34_finance:journal-show:account")
                lines = [
                    f"Journal: {journal.journal_ref} | {journal.currency}",
                    f"Source / authority: {journal.source_ref} / {journal.authority_ref}",
                    f"Tick / actor: {journal.tick} / {journal.actor_ref}",
                ]
                lines.extend(
                    f"{line.account_ref} | debit {line.debit_minor} | credit {line.credit_minor}"
                    for line in journal.lines
                )
                return CommandResult(True, "\n".join(lines))
            return CommandResult(False, "Unsupported finance action.")
        except (FinanceError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))

    def _hr_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP33 leave and actual-attendance register."""
        action = arguments[0]
        try:
            if action in {"occupations", "occupation"}:
                self._bp42_require(
                    "read", "catalogue:bp33:occupations",
                    "bp33_hr:occupation_catalogue",
                )
                if action == "occupations":
                    sector_id = arguments[1].upper() if len(arguments) > 1 else None
                    selected = tuple(
                        item for item in OCCUPATIONS
                        if sector_id is None or item.sector_id == sector_id
                    )
                    lines = [
                        f"CIVILIAN OCCUPATIONS | {len(selected)} of {len(OCCUPATIONS)}"
                        + (f" | sector {sector_id}" if sector_id else " | all sectors"),
                    ]
                    for sector_id_item, sector_name, *_ in SECTORS:
                        sector_items = [item for item in selected if item.sector_id == sector_id_item]
                        if sector_items:
                            lines.append(f"\n{sector_id_item} — {sector_name}")
                            lines.extend(
                                f"{item.occupation_id} | {item.title}"
                                for item in sector_items
                            )
                    lines.append("\nUse hr occupation <occupation-id> for skills, specialisations, qualifications and career levels.")
                    return CommandResult(True, "\n".join(lines))
                occupation = OCCUPATION_BY_ID.get(arguments[1])
                if occupation is None:
                    return CommandResult(False, "Occupation not found. Use hr occupations.")
                lines = [
                    f"{occupation.title} | {occupation.occupation_id}",
                    f"Sector: {occupation.sector_name} ({occupation.sector_id})",
                    f"Specialisations: {', '.join(occupation.specialisations)}",
                    f"Required skills: {', '.join(occupation.minimum_skills)}",
                    f"Career levels: {', '.join(occupation.career_levels)}",
                    f"Eligible employer types: {', '.join(occupation.employer_types)}",
                    f"Regulated occupation: {'YES — qualification references required' if occupation.regulated else 'No special regulated-qualification gate in this catalogue'}",
                    f"Work-pattern templates: {', '.join(SCHEDULE_TEMPLATES)}",
                    "Work-pattern templates are reusable patterns, not confirmed employee rosters or BP37 shift bookings.",
                ]
                return CommandResult(True, "\n".join(lines))
            if action == "roster":
                employment_ref, tick_text = arguments[1], arguments[2]
                self._bp42_require(
                    "bp33.hr.roster.read", f"employment:{employment_ref}",
                    "bp33_hr:roster:read",
                )
                self._bp42_require(
                    "read", f"employment:{employment_ref}",
                    "bp33_hr:roster:employment",
                )
                if self.civilian_roster_store is None:
                    return CommandResult(False, "BP33 persistent civilian roster reader is not connected.")
                shifts = self.civilian_roster_store.list_for_employment(
                    employment_ref, at_tick=int(tick_text)
                )
                if not shifts:
                    return CommandResult(
                        True, f"No active recurring civilian shifts for {employment_ref} at simulation tick {tick_text}."
                    )
                day_names = ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
                lines = [
                    f"CIVILIAN WEEKLY ROSTER | {employment_ref} | simulation tick {tick_text}",
                    "Times are Saltwater local simulation time; end times are exclusive.",
                ]
                for shift in shifts:
                    start = f"{shift.start_minute // 60:02d}:{shift.start_minute % 60:02d}"
                    end = "24:00" if shift.end_minute == 1440 else f"{shift.end_minute // 60:02d}:{shift.end_minute % 60:02d}"
                    lines.append(
                        f"{day_names[shift.day_of_week - 1]} | {start}–{end} | {shift.shift_id}"
                    )
                return CommandResult(True, "\n".join(lines))
            if action == "list":
                self._bp42_require("list", "hr:register", "bp33_hr:list")
                lines = []
                for item in self._hr_leave_records.values():
                    if (
                        self._bp42_allowed("read", f"leave:{item.leave_ref}", "bp33_hr:list:leave")
                        and self._bp42_allowed("read", f"employment:{item.employment_ref}", "bp33_hr:list:employment")
                    ):
                        lines.append(
                            f"LEAVE {item.leave_ref} | {item.employment_ref} | {item.category} | {item.status}"
                        )
                for item in self._hr_attendance_records.values():
                    if (
                        self._bp42_allowed("read", f"attendance:{item.attendance_ref}", "bp33_hr:list:attendance")
                        and self._bp42_allowed("read", f"employment:{item.employment_ref}", "bp33_hr:list:employment")
                        and self._bp42_allowed("read", f"shift:{item.shift_ref}", "bp33_hr:list:shift")
                    ):
                        lines.append(
                            f"ATTENDANCE {item.attendance_ref} | {item.employment_ref} | {item.shift_ref} | {item.status} | {item.verification}"
                        )
                return CommandResult(True, "\n".join(lines) if lines else "No accessible HR leave or attendance records.")
            if action == "leave":
                leave_ref, employment_ref, category, decision, start, end, authority, policy, reason = arguments[1:]
                self._bp42_require("bp33.hr.leave.decide", f"employment:{employment_ref}", "bp33_hr:leave")
                self._bp42_require("read", f"employment:{employment_ref}", "bp33_hr:leave:employment")
                self._bp42_require("read", f"authority:{authority}", "bp33_hr:leave:authority")
                self._bp42_require("read", f"policy:{policy}", "bp33_hr:leave:policy")
                if leave_ref in self._hr_leave_records:
                    return CommandResult(False, "That leave reference already exists.")
                tick = self._advance_interview_tick()
                record = decide_leave(
                    leave_ref=leave_ref, employment_ref=employment_ref,
                    category=category, decision=decision,
                    start_tick=int(start), end_tick=int(end),
                    authority_ref=authority, policy_ref=policy,
                    actor_ref="npc-director:hr", tick=tick,
                    event_id=f"{leave_ref}:decision", reason=reason,
                )
                self._hr_leave_records[leave_ref] = record
                return CommandResult(True, f"Leave {leave_ref} recorded as {decision}.")
            if action == "leave-show":
                leave_ref = arguments[1]
                self._bp42_require("read", f"leave:{leave_ref}", "bp33_hr:leave-show")
                record = self._hr_leave_records.get(leave_ref)
                if record is None:
                    return CommandResult(False, "Leave record not found.")
                self._bp42_require("read", f"employment:{record.employment_ref}", "bp33_hr:leave-show:employment")
                self._bp42_require("read", f"authority:{record.authority_ref}", "bp33_hr:leave-show:authority")
                self._bp42_require("read", f"policy:{record.policy_ref}", "bp33_hr:leave-show:policy")
                tick = self.kernel.status().world_tick
                active = leave_is_active(record, tick=tick)
                lines = [
                    f"Leave: {record.leave_ref} | {record.status} | active now: {'YES' if active else 'NO'}",
                    f"Employment / category: {record.employment_ref} / {record.category}",
                    f"Interval: {record.start_tick}–{record.end_tick} | cancelled: {record.cancelled_tick if record.cancelled_tick is not None else 'No'}",
                    f"Authority / policy: {record.authority_ref} / {record.policy_ref}",
                ]
                lines.extend(
                    f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}"
                    for e in record.events
                )
                return CommandResult(True, "\n".join(lines))
            if action == "cancel-leave":
                leave_ref, authority, reason = arguments[1:]
                self._bp42_require("bp33.hr.leave.cancel", f"leave:{leave_ref}", "bp33_hr:cancel-leave")
                record = self._hr_leave_records.get(leave_ref)
                if record is None:
                    return CommandResult(False, "Leave record not found.")
                self._bp42_require("read", f"employment:{record.employment_ref}", "bp33_hr:cancel-leave:employment")
                self._bp42_require("read", f"authority:{authority}", "bp33_hr:cancel-leave:authority")
                tick = self._advance_interview_tick()
                updated = cancel_leave(
                    record, authority_ref=authority, actor_ref="npc-director:hr",
                    tick=tick, event_id=f"{leave_ref}:cancel:{tick}", reason=reason,
                )
                self._hr_leave_records[leave_ref] = updated
                return CommandResult(True, f"Leave {leave_ref} cancellation recorded.")
            if action == "attendance":
                attendance_ref, employment_ref, shift_ref, status, verification, start, end, reason = arguments[1:]
                self._bp42_require("bp33.hr.attendance.record", f"employment:{employment_ref}", "bp33_hr:attendance")
                self._bp42_require("read", f"employment:{employment_ref}", "bp33_hr:attendance:employment")
                self._bp42_require("read", f"shift:{shift_ref}", "bp33_hr:attendance:shift")
                if attendance_ref in self._hr_attendance_records:
                    return CommandResult(False, "That attendance reference already exists.")
                tick = self._advance_interview_tick()
                actor = "player" if verification in {"reported", "disputed"} else "npc-director:hr"
                record = record_hr_attendance(
                    attendance_ref=attendance_ref, employment_ref=employment_ref,
                    shift_ref=shift_ref, status=status, verification=verification,
                    actual_start_tick=None if start == "-" else int(start),
                    actual_end_tick=None if end == "-" else int(end),
                    actor_ref=actor, tick=tick, event_id=f"{attendance_ref}:recorded",
                    reason=reason,
                )
                self._hr_attendance_records[attendance_ref] = record
                return CommandResult(True, f"Attendance {attendance_ref} recorded as {status}/{verification}.")
            if action == "attendance-show":
                attendance_ref = arguments[1]
                self._bp42_require("read", f"attendance:{attendance_ref}", "bp33_hr:attendance-show")
                record = self._hr_attendance_records.get(attendance_ref)
                if record is None:
                    return CommandResult(False, "Attendance record not found.")
                self._bp42_require("read", f"employment:{record.employment_ref}", "bp33_hr:attendance-show:employment")
                self._bp42_require("read", f"shift:{record.shift_ref}", "bp33_hr:attendance-show:shift")
                lines = [
                    f"Attendance: {record.attendance_ref} | {record.status} | {record.verification}",
                    f"Employment / shift: {record.employment_ref} / {record.shift_ref}",
                    f"Actual interval: {record.actual_start_tick if record.actual_start_tick is not None else 'not supplied'} – {record.actual_end_tick if record.actual_end_tick is not None else 'not supplied'}",
                    f"Available to BP34 payroll input: {'YES' if attendance_available_for_payroll(record) else 'NO'}",
                ]
                lines.extend(
                    f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}"
                    for e in record.events
                )
                return CommandResult(True, "\n".join(lines))
            if action == "payroll-check":
                attendance_ref = arguments[1]
                self._bp42_require("bp33.hr.payroll-check", f"attendance:{attendance_ref}", "bp33_hr:payroll-check")
                record = self._hr_attendance_records.get(attendance_ref)
                if record is None:
                    return CommandResult(False, "Attendance record not found.")
                self._bp42_require("read", f"employment:{record.employment_ref}", "bp33_hr:payroll-check:employment")
                self._bp42_require("read", f"shift:{record.shift_ref}", "bp33_hr:payroll-check:shift")
                eligible = attendance_available_for_payroll(record)
                return CommandResult(True, f"{record.attendance_ref}: {'VERIFIED INPUT AVAILABLE' if eligible else 'NOT AVAILABLE — attendance is not verified'}. BP33 does not calculate or post pay.")
            return CommandResult(False, "Unsupported HR action.")
        except (HRError, PermissionError, KernelError, ValueError, CivilianRosterStoreError) as exc:
            return CommandResult(False, str(exc))

    def _academy_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """BP32 Academy catalogue, recruit programme and practical game actions."""
        action = arguments[0] if arguments else "overview"
        try:
            # Academy catalogue material is reference data; learner records,
            # assessments, qualifications, conversations and progression are not.
            protected_actions = {
                "instructor", "graduation-summary", "my-training", "fitness-session",
                "enrol", "eligibility", "pathway", "npc-cycle", "calendar",
                "obligations", "obligation-show", "obligation-book", "obligation-result",
                "qualification-action", "handoff-show", "remedial", "appeal",
                "appeal-decision", "credit", "transcript", "notifications",
                "honours-refer", "honours-show", "honours-assess", "honours-issue",
                "exercise", "recruit-start", "recruit-show", "recruit-month",
                "recruit-practical", "recruit-graduate",
            }
            if action in protected_actions:
                self._bp42_require(
                    f"bp32.academy.{action}", f"academy:{action}",
                    f"bp32_academy:{action}",
                )
                person_ref = None
                if action in {"instructor", "fitness-session", "eligibility",
                              "pathway", "obligations", "obligation-show", "obligation-book",
                              "obligation-result", "transcript", "notifications"}:
                    person_ref = arguments[1]
                elif action == "enrol":
                    person_ref = arguments[2]
                elif action == "recruit-start":
                    person_ref = arguments[2]
                elif action == "honours-refer":
                    person_ref = arguments[3]
                elif action in {"qualification-action", "handoff-show", "remedial",
                                "appeal", "credit"}:
                    learner = self._training_records.get(arguments[1])
                    person_ref = getattr(learner, "person_ref", None)
                elif action == "appeal-decision":
                    appeal = self._academy_appeals.get(arguments[1])
                    learner = self._training_records.get(appeal.get("record_id")) if appeal else None
                    person_ref = getattr(learner, "person_ref", None)
                elif action in {"honours-show", "honours-assess", "honours-issue"}:
                    referral = self._academy_honours_referrals.get(arguments[1])
                    person_ref = getattr(referral, "person_ref", None)
                elif action in {"recruit-show", "recruit-month", "recruit-practical",
                                 "recruit-graduate", "graduation-summary"}:
                    cohort = self._recruit_cohorts.get(arguments[1])
                    person_ref = getattr(cohort, "person_ref", None)
                elif action == "my-training" and self.profile.officer_person_id is not None:
                    person_ref = str(self.profile.officer_person_id)
                if person_ref is not None:
                    self._bp42_require(
                        "read", f"person:{person_ref}",
                        f"bp32_academy:{action}:person",
                    )
            if action == "instructor":
                person_ref, activity, student_message = arguments[1:]
                profile = build_student_profile(
                    person_ref, self._training_records, self._recruit_cohorts,
                    self._academy_fitness_records,
                )
                history = self._academy_instructor_conversations.setdefault(person_ref, [])
                instructor_ref, reply = instructor_reply(
                    person_ref, activity, student_message, profile, len(history) + 1,
                )
                history.append({
                    "activity": normalise_activity(activity),
                    "instructor": instructor_ref,
                    "student_message": student_message,
                    "reply": reply,
                })
                return CommandResult(True, f"{profile}\n{reply}")
            if action == "graduation-summary":
                summary = self._academy_graduation_summaries.get(arguments[1])
                return CommandResult(summary is not None, summary or "No graduation summary is recorded for that cohort.")
            if action == "my-training":
                if self.profile.career_stage != "recruit" or self.profile.officer_person_id is None:
                    return CommandResult(False, "Recruit School entry is available only to a player with an active recruit career.")
                person_ref = str(self.profile.officer_person_id)
                cohort_id = f"RECRUIT-PLAYER-{self.profile.officer_person_id}"
                cohort = self._recruit_cohorts.get(cohort_id)
                if cohort is not None:
                    return CommandResult(True, show_recruit_cohort(cohort, self._training_records))
                return self._academy_command(("recruit-start", cohort_id, person_ref))
            if action == "overview":
                return CommandResult(True, academy_overview() + "\n" + academy_catalogue_summary() + "\n" + academy_expansion_summary())
            if action == "schools":
                return CommandResult(True, list_schools())
            if action == "school":
                detail = describe_school(arguments[1])
                if detail is None:
                    return CommandResult(False, f"Unknown Academy school: {arguments[1]}. Use academy schools.")
                return CommandResult(True, detail)
            if action == "curriculum":
                return CommandResult(True, academy_catalogue_summary() + "\n" + academy_expansion_summary())
            if action == "skills":
                department = arguments[1] if len(arguments) > 1 else None
                return CommandResult(True, list_skill_families(department))
            if action == "skill":
                detail = describe_skill(arguments[1])
                return CommandResult(detail is not None, detail or "Skill family not found. Use academy skills.")
            if action == "skill-scenarios":
                return CommandResult(True, list_skill_scenarios(arguments[1]))
            if action == "fitness":
                return CommandResult(True, fitness_catalogue())
            if action == "fitness-session":
                person_ref, programme_ref, score_text = arguments[1:]
                if not score_text.isdigit() or not 0 <= int(score_text) <= 100:
                    return CommandResult(False, "Fitness game score must be a whole number from 0 to 100.")
                programme = next((x for x in FITNESS_PROGRAMMES if x[0] == programme_ref.upper()), None)
                if programme is None:
                    return CommandResult(False, "Fitness programme not found. Use academy fitness.")
                score = int(score_text)
                key = (person_ref, programme[0])
                record = self._academy_fitness_records.setdefault(key, {"sessions": 0, "points": 0, "best": 0, "streak": 0})
                record["sessions"] += 1
                record["points"] += score
                record["best"] = max(record["best"], score)
                record["streak"] += 1
                badge = "FOUNDATION" if record["sessions"] >= 1 else "NONE"
                if record["sessions"] >= 3:
                    badge = "BRONZE"
                if record["sessions"] >= 10:
                    badge = "SILVER"
                if record["sessions"] >= 25:
                    badge = "GOLD"
                xp = max(5, score // 5)
                return CommandResult(True, (
                    f"FITNESS GAME | {person_ref} | {programme[1]} | SESSION {record['sessions']}\n"
                    f"Score: {score}/100 | XP earned: {xp} | Total points: {record['points']}\n"
                    f"Personal best: {record['best']} | Consistency streak: {record['streak']} | Badge: {badge}\n"
                    "NPC cohort standings update from session points. This is fictional game progression."
                ))
            if action == "university-timetable":
                return CommandResult(True, university_timetable())
            if action == "governance":
                return CommandResult(True, academy_governance())
            if action == "courses":
                filt = arguments[1] if len(arguments) > 1 else None
                if not filt:
                    return CommandResult(True, list_courses())
                if filt.upper().startswith("CADRE:"):
                    return CommandResult(True, list_courses(cadre=filt.split(":", 1)[1]))
                if filt.upper().startswith("CATEGORY:"):
                    return CommandResult(True, list_courses(category=filt.split(":", 1)[1]))
                if filt.upper() in {x.school_ref for x in __import__("runtime.bp32_academy", fromlist=["SCHOOLS"]).SCHOOLS}:
                    return CommandResult(True, list_courses(school_ref=filt))
                return CommandResult(True, list_courses(category=filt))
            if action == "course":
                detail = describe_skill_course(arguments[1]) or describe_course(arguments[1])
                return CommandResult(detail is not None, detail or "Course not found. Use academy courses.")
            if action == "enrol":
                record_id, person_ref, course_ref = arguments[1:]
                spec = COURSE_BY_REF.get(course_ref.upper())
                if spec is None:
                    return CommandResult(False, "Course not found. Use academy courses.")
                eligibility = self._academy_eligibility.get(person_ref)
                if eligibility is None or not eligibility_allows(eligibility, spec.cadre):
                    return CommandResult(False, f"Eligibility blocked: {person_ref} needs an approved {spec.cadre} Academy eligibility record.")
                academy_staff_refs = {staff_ref for staff_ref, _ in ACADEMY_STAFF}
                if spec.instructor_ref not in academy_staff_refs or not spec.facility_ref or not spec.equipment_refs:
                    return CommandResult(False, "Course delivery blocked: approved instructor, facility and equipment are required.")
                if spec.level > 1:
                    if spec.course_ref.startswith("SKILL-"):
                        skill_prefix = spec.course_ref.rsplit("-L", 1)[0]
                        required_course = f"{skill_prefix}-L{spec.level - 1}"
                        prior_level_passed = any(
                            learner.person_ref == person_ref
                            and learner.status == "QUALIFIED"
                            and learner.course_ref == required_course
                            for learner in self._training_records.values()
                        )
                    else:
                        prior_level_passed = any(
                            learner.person_ref == person_ref and learner.status == "QUALIFIED"
                            and (prior_spec := COURSE_BY_REF.get(learner.course_ref)) is not None
                            and prior_spec.school_ref == spec.school_ref
                            and prior_spec.level >= spec.level - 1
                            for learner in self._training_records.values()
                        )
                    if not prior_level_passed:
                        return CommandResult(False, f"Pathway prerequisite: complete and qualify at least one Level {spec.level - 1} course in this exact skill family first.")
                if record_id in self._training_records:
                    return CommandResult(False, "That learner record ID already exists.")
                class_size = sum(
                    1 for existing in self._training_records.values()
                    if existing.course_ref == spec.course_ref
                    and existing.course_version == "1"
                    and existing.status in {"ENROLLED", "IN_PROGRESS", "COMPLETED"}
                )
                if class_size >= spec.capacity:
                    return CommandResult(False, f"Class capacity reached for {spec.course_ref}: {spec.capacity} learners.")
                key = (spec.course_ref, "1")
                course = self._training_courses.get(key)
                if course is None:
                    tick = self._advance_interview_tick()
                    course = register_course(
                        course_ref=spec.course_ref, version="1", title=spec.title,
                        approval_ref="BP30-ACADEMIC-BOARD-CATALOGUE",
                        qualification_ref=f"QUAL-{spec.course_ref}",
                        qualification_version="1",
                        actor_ref="npc-director:academy-registrar", tick=tick,
                        event_id=f"{spec.course_ref}:1:catalogue-approved",
                        reason="Academy catalogue course version approved",
                    )
                    self._training_courses[key] = course
                    self._save_training_course(course)
                tick = self._advance_interview_tick()
                learner = enrol(
                    record_id=record_id, person_ref=person_ref, course=course,
                    actor_ref="player", tick=tick, event_id=f"{record_id}:enrolled",
                    reason=f"Academy course enrolment: {spec.title}",
                )
                self._save_training_record(learner)
                return CommandResult(True, f"{person_ref} enrolled on {spec.course_ref} — {spec.title}. Use training attendance, complete, assess and award to finish the shared course workflow.")
            if action == "eligibility":
                person_ref, age_text, service_text, cadre, authority = arguments[1:]
                eligibility = register_academy_eligibility(person_ref, int(age_text), int(service_text), cadre, authority)
                self._academy_eligibility[person_ref] = eligibility
                self._save_academy_eligibility(eligibility)
                return CommandResult(True, f"{person_ref} | {eligibility.cadre} | age {eligibility.age} | service {eligibility.service_years} years | {eligibility.status} | authority {eligibility.authority_ref}")
            if action == "cadres":
                return CommandResult(True, "\n".join(f"{x.cadre_ref} | {x.name} — {x.description}" for x in CADRES))
            if action == "staff":
                if len(arguments) == 1:
                    return CommandResult(True, academy_staff_organization_chart())
                staff_ref = arguments[1]
                person = ACADEMY_PERSONNEL_BY_POST.get(staff_ref)
                if person is None:
                    person = next((row for row in ACADEMY_PERSONNEL if row.npc_ref == staff_ref), None)
                if person is None:
                    return CommandResult(False, "Academy staff member not found. Use an exact Academy staff post or NPC reference.")
                return CommandResult(True, "\n".join((
                    f"{person.display_name} — {person.title}",
                    f"NPC reference: {person.npc_ref}",
                    f"Staff post: {person.staff_ref}",
                    f"Department: {person.department}",
                    f"Reports to: {person.reports_to or 'Academy institutional head'}",
                    f"Remit: {person.remit}",
                    f"Responsibilities: {', '.join(person.responsibility_tags)}",
                    f"Decision scope: {', '.join(person.decision_scope)}",
                    f"Authority limits: {'; '.join(person.authority_limits)}",
                    f"Active: {'yes' if person.active else 'no'} | Player controlled: {'yes' if person.player_controlled else 'no'}",
                )))
            if action == "timetable":
                return CommandResult(True, academy_timetable(arguments[1]))
            if action == "pathway":
                return CommandResult(True, pathway_progress(arguments[1], arguments[2], self._training_records))
            if action == "npc-cycle":
                month = int(arguments[1])
                entry = self._academy_npc_cycles.get(month)
                if entry is None:
                    cycle = run_npc_academy_cycle(month)
                    outcomes = self._run_academy_npc_cycle(month)
                    self._academy_npc_cycles[month] = (cycle, outcomes)
                    self._save_academy_snapshot(
                        "academy_npc_cycle", {"month": month, "outcomes": outcomes},
                        "bp32:npc-director", f"month:{month}",
                    )
                else:
                    cycle, outcomes = entry
                return CommandResult(True, "\n".join((
                    f"NPC DIRECTOR ACADEMY CYCLE | MONTH {cycle.month}",
                    f"Classes run: {cycle.classes_run}",
                    f"NPC learners active: {outcomes['active']}",
                    f"Assessments passed: {outcomes['passed']}",
                    f"Remedial / rebook: {outcomes['remedial']}",
                    f"Instructors active: {cycle.instructor_count}",
                    f"NPC learner records advanced: {outcomes['records']}",
                    cycle.narrative,
                    "Cycle is idempotent for each month; repeat inspection does not duplicate NPC events.",
                )))
            if action == "mandatory":
                return CommandResult(True, "\n".join(
                    f"{x.requirement_ref} | {x.title} | {x.audience} | every {x.interval_months} months | {x.assessment}"
                    for x in MANDATORY_REQUIREMENTS
                ))
            if action == "practicals":
                family = arguments[1] if len(arguments) > 1 else None
                return CommandResult(True, list_practicals(family))
            if action == "calendar":
                self._academy_calendar_month = int(arguments[1])
                return CommandResult(True, f"Academy calendar month set to {self._academy_calendar_month}. Due and overdue obligations are evaluated against this month.")
            if action == "obligations":
                person_ref, cadre = arguments[1:]
                records = obligations_for_person(person_ref, cadre, self._academy_calendar_month)
                for record in records:
                    key = (person_ref, record.requirement_ref)
                    if key not in self._academy_obligations:
                        self._academy_obligations[key] = record
                return CommandResult(True, f"Mandatory learning obligations for {person_ref} ({cadre}):\n" + self._academy_obligation_lines(person_ref))
            if action == "obligation-show":
                return CommandResult(True, self._academy_obligation_lines(arguments[1]))
            if action == "obligation-book":
                person_ref, requirement_ref = arguments[1:]
                key = (person_ref, requirement_ref)
                record = self._academy_obligations.get(key)
                if record is None:
                    return CommandResult(False, "Mandatory obligation not found. Use academy obligations <person-ref> <cadre>.")
                self._academy_obligations[key] = book_obligation(record, self._academy_calendar_month)
                return CommandResult(True, f"{person_ref} | {requirement_ref} | BOOKED for month {self._academy_calendar_month}.")
            if action == "obligation-result":
                person_ref, requirement_ref, outcome = arguments[1:]
                key = (person_ref, requirement_ref)
                record = self._academy_obligations.get(key)
                if record is None:
                    return CommandResult(False, "Mandatory obligation not found.")
                self._academy_obligations[key] = assess_obligation(record, outcome, self._academy_calendar_month)
                updated = self._academy_obligations[key]
                return CommandResult(True, f"{person_ref} | {requirement_ref} | {updated.status} | {updated.last_outcome} | attempts {updated.attempts} | next due {updated.due_month}.")
            if action == "qualification-action":
                record_id, action_name, authority, evidence, reason = arguments[1:]
                learner = self._training_records.get(record_id)
                if learner is None:
                    return CommandResult(False, "Training learner record not found.")
                tick = self._advance_interview_tick()
                updated = change_qualification_status(
                    learner, action=action_name, authority_ref=authority,
                    evidence_ref=evidence, actor_ref="player", tick=tick,
                    event_id=f"{record_id}:qualification-{action_name.lower()}:{tick}",
                    reason=reason,
                )
                self._save_training_record(updated)
                return CommandResult(True, f"{record_id} | qualification {updated.status} | {updated.qualification_action_ref} | {updated.qualification_action_reason}")
            if action == "handoff-show":
                record_id = arguments[1]
                handoff = self._academy_personnel_handoffs.get(record_id)
                if handoff is None:
                    return CommandResult(False, "No BP06/BP08 qualification handoff exists for that learner record.")
                return CommandResult(True, "\n".join(f"{key}: {value}" for key, value in handoff.items()))
            if action == "remedial":
                failed_record_id, new_record_id, authority, reason = arguments[1:]
                old_record = self._training_records.get(failed_record_id)
                if old_record is None or old_record.status not in {"FAILED", "DEFERRED"}:
                    return CommandResult(False, "Remedial enrolment requires a FAILED or DEFERRED learner record.")
                if new_record_id in self._training_records:
                    return CommandResult(False, "Remedial learner record ID already exists.")
                course = self._training_courses[(old_record.course_ref, old_record.course_version)]
                eligibility = self._academy_eligibility.get(old_record.person_ref)
                course_spec = COURSE_BY_REF.get(course.course_ref)
                if eligibility is None or course_spec is None or not eligibility_allows(eligibility, course_spec.cadre):
                    return CommandResult(False, "Remedial enrolment requires current Academy eligibility.")
                tick = self._advance_interview_tick()
                retry = enrol(
                    record_id=new_record_id, person_ref=old_record.person_ref,
                    course=course, actor_ref="player", tick=tick,
                    event_id=f"{new_record_id}:remedial-enrolled",
                    reason=f"Remedial authority {authority}: {reason}",
                )
                self._save_training_record(retry)
                return CommandResult(True, f"Remedial enrolment {new_record_id} opened for {old_record.person_ref} on {old_record.course_ref}. Original result remains unchanged.")
            if action == "appeal":
                record_id, appeal_ref, authority, reason = arguments[1:]
                learner = self._training_records.get(record_id)
                if learner is None or learner.status not in {"FAILED", "DEFERRED"}:
                    return CommandResult(False, "Appeal requires a FAILED or DEFERRED assessment.")
                if appeal_ref in self._academy_appeals:
                    return CommandResult(False, "Appeal reference already exists.")
                self._academy_appeals[appeal_ref] = {
                    "record_id": record_id, "authority": authority,
                    "reason": reason, "status": "FILED",
                }
                return CommandResult(True, f"{appeal_ref} | FILED | learner {record_id} | authority {authority}.")
            if action == "appeal-decision":
                appeal_ref, decision, authority, reason = arguments[1:]
                appeal = self._academy_appeals.get(appeal_ref)
                if appeal is None or appeal["status"] != "FILED":
                    return CommandResult(False, "Open appeal not found.")
                if decision not in {"UPHOLD", "REASSESS", "OVERTURN"}:
                    return CommandResult(False, "Decision must be UPHOLD, REASSESS or OVERTURN.")
                appeal.update({"status": decision, "decision_authority": authority, "decision_reason": reason})
                return CommandResult(True, f"{appeal_ref} | {decision} | authority {authority} | {reason}")
            if action == "credit":
                record_id = arguments[1]
                learner = self._training_records.get(record_id)
                if learner is None or learner.status != "QUALIFIED":
                    return CommandResult(False, "Elective credits require an awarded qualification on a passed learner record.")
                course = COURSE_BY_REF.get(learner.course_ref)
                if course is None:
                    return CommandResult(False, "This course is not in the Academy credit catalogue.")
                if record_id in self._academy_credit_records:
                    return CommandResult(False, "Credit has already been recorded for this learner record.")
                self._academy_credit_records.add(record_id)
                self._academy_credits.setdefault(learner.person_ref, []).append((course.course_ref, course.credits))
                total = sum(x[1] for x in self._academy_credits[learner.person_ref])
                return CommandResult(True, f"{learner.person_ref} | {course.course_ref} | +{course.credits} credits | total {total}.")
            if action == "transcript":
                person_ref = arguments[1]
                rows = self._academy_credits.get(person_ref, [])
                total = sum(x[1] for x in rows)
                detail = "\n".join(f"{ref} | {credits} credits" for ref, credits in rows)
                return CommandResult(True, f"ACADEMY TRANSCRIPT | {person_ref} | {total} credits\n" + (detail or "No credits recorded."))
            if action == "notifications":
                person_ref = arguments[1]
                rows = self._academy_notifications.get(person_ref, [])
                return CommandResult(True, "\n".join(rows) if rows else f"No Academy notifications for {person_ref}.")
            if action == "honours-refer":
                referral_ref, operation_ref, person_ref, award_class, reason = arguments[1:]
                if referral_ref in self._academy_honours_referrals:
                    return CommandResult(False, "Honours referral reference already exists.")
                referral = create_honours_referral(referral_ref, operation_ref, person_ref, award_class, reason)
                self._academy_honours_referrals[referral_ref] = referral
                return CommandResult(True, f"{referral.referral_ref} | {referral.person_ref} | {referral.award_class} | REFERRED from {referral.operation_ref}. Individual assessment required.")
            if action == "honours-show":
                referral = self._academy_honours_referrals.get(arguments[1])
                if referral is None:
                    return CommandResult(False, "Honours referral not found.")
                return CommandResult(True, self._academy_honours_text(referral))
            if action == "honours-assess":
                referral_ref, contribution, criteria, assessor, notes = arguments[1:]
                referral = self._academy_honours_referrals.get(referral_ref)
                if referral is None:
                    return CommandResult(False, "Honours referral not found.")
                referral = assess_honours_referral(referral, int(contribution), int(criteria), assessor, notes)
                self._academy_honours_referrals[referral_ref] = referral
                return CommandResult(True, self._academy_honours_text(referral))
            if action == "honours-issue":
                referral_ref, authority, citation, reason = arguments[1:]
                referral = self._academy_honours_referrals.get(referral_ref)
                if referral is None:
                    return CommandResult(False, "Honours referral not found.")
                referral = issue_honours(referral, authority, citation, reason)
                self._academy_honours_referrals[referral_ref] = referral
                self._academy_notifications.setdefault(referral.person_ref, []).append(
                    f"DECORATION ISSUED | {referral.award_class} | {referral.referral_ref} | {referral.citation}"
                )
                return CommandResult(True, self._academy_honours_text(referral) + "\nIndividual award notification recorded.")
            if action == "exercise":
                family, exercise_ref, score_text, notes = arguments[1:]
                score = int(score_text)
                if not 0 <= score <= 100:
                    return CommandResult(False, "Exercise score must be between 0 and 100.")
                catalogue = RANGE_EXERCISES if family.upper() == "RANGE" else DRONE_EXERCISES if family.upper() == "DRONE" else ()
                exercise = next((x for x in catalogue if x.exercise_ref == exercise_ref.upper()), None)
                if exercise is None:
                    return CommandResult(False, "Exercise not found in that simulator family. Use academy practicals RANGE_SIMULATOR or DRONE_SIMULATOR.")
                if exercise_ref in self._academy_practical_records:
                    return CommandResult(False, "That practical attempt is already recorded; use a new attempt reference.")
                tick = self._advance_interview_tick()
                result = {
                    "exercise_ref": exercise.exercise_ref, "family": exercise.family,
                    "score": score, "outcome": "PASS" if score >= 70 else "REMEDIAL",
                    "assessor": "npc-director:academy-practical-instructor",
                    "tick": tick, "notes": notes,
                }
                self._academy_practical_records[exercise_ref] = result
                return CommandResult(True, f"{exercise.exercise_ref} | {exercise.title} | {score}/100 | {result['outcome']} | assessor {result['assessor']} | tick {tick}\n{notes}")
            if action == "recruit-start":
                cohort_id, person_ref = arguments[1:]
                if cohort_id in self._recruit_cohorts:
                    return CommandResult(False, "That recruit cohort ID already exists.")
                eligibility = self._academy_eligibility.get(person_ref)
                is_active_player_recruit = (
                    self.profile.career_stage == "recruit"
                    and self.profile.officer_person_id is not None
                    and person_ref == str(self.profile.officer_person_id)
                )
                if not is_active_player_recruit and (eligibility is None or eligibility.cadre != "RECRUIT"):
                    return CommandResult(False, "Recruit intake requires an active recruit career or an approved RECRUIT eligibility record.")
                cohort = create_recruit_cohort(cohort_id, person_ref)
                tick = self._advance_interview_tick()
                for module in REQUIRED_RECRUIT_MODULES:
                    key = (module.course_ref, "1")
                    course = self._training_courses.get(key)
                    if course is None:
                        course = register_course(
                            course_ref=module.course_ref, version="1", title=module.title,
                            approval_ref="BP30-ACADEMY-RECRUIT-CURRICULUM",
                            actor_ref="npc-director:academy-registrar", tick=tick,
                            event_id=f"{module.course_ref}:1:academy-approved",
                            reason="Approved mandatory twelve-month Recruit School curriculum",
                        )
                        self._training_courses[key] = course
                    self._save_training_course(course)
                    record_id = f"{cohort_id}-{module.module_ref}"
                    record = enrol(
                        record_id=record_id, person_ref=person_ref, course=course,
                        actor_ref="npc-director:academy-registrar", tick=tick,
                        event_id=f"{record_id}:enrolled",
                        reason="Mandatory Recruit School learning plan",
                    )
                    self._save_training_record(record)
                self._recruit_cohorts[cohort_id] = cohort
                self._save_recruit_cohort(cohort)
                return CommandResult(True, show_recruit_cohort(cohort, self._training_records))
            if action == "recruit-show":
                cohort = self._recruit_cohorts.get(arguments[1])
                if cohort is None:
                    return CommandResult(False, "Recruit cohort not found.")
                return CommandResult(True, show_recruit_cohort(cohort, self._training_records))
            if action == "recruit-month":
                cohort_id, months_text = arguments[1:]
                cohort = self._recruit_cohorts.get(cohort_id)
                if cohort is None:
                    return CommandResult(False, "Recruit cohort not found.")
                cohort = advance_recruit_month(cohort, int(months_text))
                self._recruit_cohorts[cohort_id] = cohort
                self._save_recruit_cohort(cohort)
                return CommandResult(True, show_recruit_cohort(cohort, self._training_records))
            if action == "recruit-practical":
                cohort_id, category, score_text, assessor, notes = arguments[1:]
                cohort = self._recruit_cohorts.get(cohort_id)
                if cohort is None:
                    return CommandResult(False, "Recruit cohort not found.")
                cohort = record_recruit_practical(cohort, category, int(score_text), assessor, notes)
                self._recruit_cohorts[cohort_id] = cohort
                self._save_recruit_cohort(cohort)
                return CommandResult(True, show_recruit_cohort(cohort, self._training_records))
            if action == "recruit-graduate":
                cohort_id, authority_ref, reason = arguments[1:]
                cohort = self._recruit_cohorts.get(cohort_id)
                if cohort is None:
                    return CommandResult(False, "Recruit cohort not found.")
                cohort = graduate_recruit(cohort, self._training_records, authority_ref, reason)
                self._recruit_cohorts[cohort_id] = cohort
                self._academy_career_handoffs[cohort_id] = cohort.career_handoff_ref
                conversation = self._academy_instructor_conversations.pop(cohort.person_ref, [])
                summary = graduation_conversation_summary(cohort.person_ref, conversation)
                self._academy_graduation_summaries[cohort_id] = summary
                self._save_recruit_cohort(cohort)
                return CommandResult(True, show_recruit_cohort(cohort, self._training_records) + "\nGRADUATION CONVERSATION SUMMARY\n" + summary)
            return CommandResult(False, "Use academy, schools, school, curriculum, courses, course, cadres, mandatory, practicals, exercise, or recruit progression commands.")
        except (TrainingError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))

    def _run_academy_npc_cycle(self, month: int) -> dict[str, int]:
        passed = 0
        remedial = 0
        records_advanced = 0
        for index, (person_ref, school_ref, cadre) in enumerate(ACADEMY_NPC_LEARNERS):
            progress = self._academy_npc_progress[person_ref]
            rows = tuple(x for x in COURSES if x.school_ref == school_ref)
            if progress["course_index"] >= len(rows):
                progress["course_index"] = 0
                progress["cycle"] += 1
            spec = rows[progress["course_index"]]
            eligibility = self._academy_eligibility.get(person_ref)
            if eligibility is None or not eligibility_allows(eligibility, spec.cadre):
                remedial += 1
                continue
            key = (spec.course_ref, "1")
            course = self._training_courses.get(key)
            if course is None:
                tick = self._advance_interview_tick()
                course = register_course(
                    course_ref=spec.course_ref, version="1", title=spec.title,
                    approval_ref="BP30-ACADEMIC-BOARD-CATALOGUE",
                    qualification_ref=f"QUAL-{spec.course_ref}",
                    qualification_version="1",
                    actor_ref="npc-director:academy-registrar", tick=tick,
                    event_id=f"{spec.course_ref}:1:catalogue-approved",
                    reason="NPC Director monthly Academy curriculum delivery",
                )
                self._training_courses[key] = course
                self._save_training_course(course)
            record_id = (
                f"{person_ref}-{spec.course_ref}-C{progress['cycle']}-A{progress['attempt']}"
            )
            if record_id in self._training_records:
                continue
            tick = self._advance_interview_tick()
            learner = enrol(
                record_id=record_id, person_ref=person_ref, course=course,
                actor_ref="npc-director:academy-registrar", tick=tick,
                event_id=f"{record_id}:enrolled",
                reason=f"NPC Director assigned {cadre} learner to {school_ref} course",
            )
            tick = self._advance_interview_tick()
            learner = record_attendance(
                learner, session_ref=f"NPC-SESSION-{month}", attended=True,
                actor_ref="npc-director:academy-instructor", tick=tick,
                event_id=f"{record_id}:attendance",
                reason="NPC learner attended scheduled Academy class",
            )
            tick = self._advance_interview_tick()
            learner = complete_course(
                learner, completion_authority_ref="NPC-ACADEMY-TRAINING-STAFF",
                actor_ref="npc-director:academy-instructor", tick=tick,
                event_id=f"{record_id}:completed",
                reason="NPC instructor confirmed class and practical completion",
            )
            score = 60 if (month + index) % 7 == 0 else 75 + ((month * 3 + index * 5) % 26)
            outcome = "PASS" if score >= 70 else "FAIL"
            tick = self._advance_interview_tick()
            learner = assess(
                learner, assessment_ref=f"{record_id}:ASSESSMENT", outcome=outcome,
                evidence_ref=f"NPC-SIM-EVIDENCE-{record_id}",
                assessor_ref=f"npc-director:academy-assessor:{school_ref.lower()}",
                actor_ref="npc-director:academy-assessor", tick=tick,
                event_id=f"{record_id}:assessed",
                reason=f"NPC Director assessment result {score}/100",
            )
            if outcome == "PASS":
                tick = self._advance_interview_tick()
                learner = award_qualification(
                    learner, course=course, award_ref=f"{record_id}:QUALIFICATION",
                    authority_ref="NPC-ACADEMIC-BOARD", issuer_ref="NPC-ACADEMY-REGISTRAR",
                    valid_to_tick=None, actor_ref="npc-director:academy-registrar",
                    tick=tick, event_id=f"{record_id}:awarded",
                    reason="NPC learner passed the course assessment",
                )
                progress["course_index"] += 1
                progress["attempt"] = 1
                passed += 1
            else:
                progress["attempt"] += 1
                remedial += 1
            self._save_training_record(learner)
            records_advanced += 1
        self._save_academy_snapshot(
            "academy_npc_progress", {"progress": self._academy_npc_progress},
            "bp32:npc-director", f"progress:{month}",
        )
        return {
            "active": len(ACADEMY_NPC_LEARNERS),
            "passed": passed,
            "remedial": remedial,
            "records": records_advanced,
        }

    def _save_academy_snapshot(self, record_type: str, payload: dict[str, Any],
                               source_ref: str, event_key: str) -> None:
        tick = self._advance_interview_tick()
        self.training_record_store.create_record(
            owner_domain="bp32", record_type=record_type, schema_version=1,
            payload=payload, references=(), source_ref=source_ref,
            actor_ref="player", recorded_tick=tick,
            idempotency_key=f"{record_type}:{event_key}:{tick}",
        )

    def _save_recruit_cohort(self, cohort: RecruitCohort) -> None:
        self._save_academy_snapshot(
            "recruit_cohort", asdict(cohort), "bp32:recruit-school",
            f"{cohort.cohort_id}:{cohort.status}:{cohort.academy_months}:{cohort.field_months}:{len(cohort.practical_results)}",
        )

    def _save_academy_eligibility(self, eligibility: AcademyEligibility) -> None:
        self._save_academy_snapshot(
            "academy_eligibility", asdict(eligibility), "bp32:academy-runtime",
            f"{eligibility.person_ref}:{eligibility.age}:{eligibility.service_years}:{eligibility.cadre}",
        )

    def _save_training_course(self, course: Course) -> None:
        if not course.events:
            return
        event = course.events[-1]
        self.training_record_store.create_record(
            owner_domain="bp32", record_type="training_course", schema_version=1,
            payload=asdict(course), references=(), source_ref="bp32:training-runtime",
            actor_ref=event.actor_ref, recorded_tick=event.tick,
            idempotency_key=f"course:{course.course_ref}:{course.version}:{event.event_id}",
        )

    def _save_training_record(self, learner: LearnerRecord) -> None:
        if not learner.events:
            return
        event = learner.events[-1]
        self.training_record_store.create_record(
            owner_domain="bp32", record_type="training_learner", schema_version=1,
            payload=asdict(learner), references=(), source_ref="bp32:training-runtime",
            actor_ref=event.actor_ref, recorded_tick=event.tick,
            idempotency_key=f"learner:{learner.record_id}:{event.event_id}",
        )
        self._training_records[learner.record_id] = learner

    def _restore_training_state(self) -> None:
        for stored in self.training_record_store.list_records("bp32", "training_course"):
            payload = stored.payload()
            payload["events"] = tuple(TrainingEvent(**event) for event in payload.get("events", ()))
            course = Course(**payload)
            self._training_courses[(course.course_ref, course.version)] = course
        for stored in self.training_record_store.list_records("bp32", "training_learner"):
            payload = stored.payload()
            payload["events"] = tuple(TrainingEvent(**event) for event in payload.get("events", ()))
            payload["attendance"] = tuple(payload.get("attendance", ()))
            learner = LearnerRecord(**payload)
            previous = self._training_records.get(learner.record_id)
            if previous is None or len(learner.events) > len(previous.events):
                self._training_records[learner.record_id] = learner
        for stored in self.training_record_store.list_records("bp32", "recruit_cohort"):
            payload = stored.payload()
            payload["module_record_ids"] = tuple(tuple(x) for x in payload.get("module_record_ids", ()))
            payload["practical_results"] = tuple(tuple(x) for x in payload.get("practical_results", ()))
            cohort = RecruitCohort(**payload)
            previous = self._recruit_cohorts.get(cohort.cohort_id)
            if previous is None or (cohort.academy_months + cohort.field_months) >= (previous.academy_months + previous.field_months):
                self._recruit_cohorts[cohort.cohort_id] = cohort
            if cohort.career_handoff_ref:
                self._academy_career_handoffs[cohort.cohort_id] = cohort.career_handoff_ref
        for stored in self.training_record_store.list_records("bp32", "academy_eligibility"):
            eligibility = AcademyEligibility(**stored.payload())
            self._academy_eligibility[eligibility.person_ref] = eligibility
        for stored in self.training_record_store.list_records("bp32", "academy_npc_progress"):
            self._academy_npc_progress.update(stored.payload().get("progress", {}))
        for stored in self.training_record_store.list_records("bp32", "academy_npc_cycle"):
            payload = stored.payload()
            month = int(payload["month"])
            self._academy_npc_cycles[month] = (run_npc_academy_cycle(month), payload["outcomes"])
        for learner in self._training_records.values():
            if learner.qualification_award_ref and learner.status in {"QUALIFIED", "SUSPENDED", "REVOKED"}:
                course = self._training_courses.get((learner.course_ref, learner.course_version))
                if course is not None:
                    self._academy_personnel_handoffs[learner.record_id] = {
                        "BP06 qualification register": f"BP06-QUAL-HANDOFF-{learner.record_id}",
                        "person": learner.person_ref,
                        "qualification": course.qualification_ref or "NONE",
                        "course": course.course_ref,
                        "BP08 authorised-post eligibility": f"BP08-ELIGIBILITY-REF-{learner.record_id}",
                        "authority": learner.qualification_authority_ref or "RECOVERED",
                    }

    def _academy_obligation_lines(self, person_ref: str) -> str:
        rows = [record for (person, _), record in self._academy_obligations.items() if person == person_ref]
        if not rows:
            return "No mandatory learning obligations registered for this officer."
        return "\n".join(
            f"{r.requirement_ref} | {obligation_status(r, self._academy_calendar_month)} | due month {r.due_month} | attempts {r.attempts}"
            for r in rows
        )

    @staticmethod
    def _academy_honours_text(referral: Any) -> str:
        return "\n".join((
            f"Referral: {referral.referral_ref} | {referral.status}",
            f"Operation: {referral.operation_ref} | Nominee: {referral.person_ref}",
            f"Award class: {referral.award_class}",
            f"Contribution / criteria: {referral.contribution_score if referral.contribution_score is not None else 'pending'} / {referral.criteria_score if referral.criteria_score is not None else 'pending'}",
            f"Assessor: {referral.assessor_ref or 'pending'}",
            f"Citation: {referral.citation or 'not issued'}",
            f"Authority: {referral.authority_ref or 'not issued'}",
        ))

    def _training_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP32 course-to-qualification workflow."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "training:register", "bp32_training:list")
                lines = [
                    f"COURSE {c.course_ref}@{c.version} | {c.title} | qualification {c.qualification_ref or 'none'}"
                    for c in self._training_courses.values()
                ]
                for record in self._training_records.values():
                    if (
                        self._bp42_allowed("read", f"training-record:{record.record_id}",
                                           "bp32_training:list:record")
                        and self._bp42_allowed("read", f"person:{record.person_ref}",
                                               "bp32_training:list:person")
                    ):
                        lines.append(
                            f"LEARNER {record.record_id} | {record.person_ref} | "
                            f"{record.course_ref}@{record.course_version} | {record.status}"
                        )
                return CommandResult(True, "\n".join(lines) if lines else "No training courses or learner records.")
            if action == "course":
                self._bp42_require(
                    "bp32.training.course.register", "training:catalogue",
                    "bp32_training:course_registration",
                )
                course_ref, version, title, approval_ref, qualification_ref, qualification_version, reason = arguments[1:]
                key = (course_ref, version)
                if key in self._training_courses:
                    return CommandResult(False, "That course version is already registered.")
                tick = self._advance_interview_tick()
                course = register_course(
                    course_ref=course_ref, version=version, title=title,
                    approval_ref=approval_ref,
                    qualification_ref=None if qualification_ref == "-" else qualification_ref,
                    qualification_version=None if qualification_version == "-" else qualification_version,
                    actor_ref="npc-director:training-authority", tick=tick,
                    event_id=f"{course_ref}:{version}:registered", reason=reason,
                )
                self._training_courses[key] = course
                self._save_training_course(course)
                return CommandResult(True, f"Course {course_ref} version {version} registered.")
            if action == "enrol":
                record_id, person_ref, course_ref, version, reason = arguments[1:]
                self._bp42_require(
                    "bp32.training.enrol", f"person:{person_ref}", "bp32_training:enrol"
                )
                self._bp42_require(
                    "read", f"person:{person_ref}", "bp32_training:enrol:person"
                )
                if record_id in self._training_records:
                    return CommandResult(False, "That learner record ID already exists.")
                course = self._training_courses.get((course_ref, version))
                if course is None:
                    return CommandResult(False, "Exact approved course version not found.")
                tick = self._advance_interview_tick()
                record = enrol(
                    record_id=record_id, person_ref=person_ref, course=course,
                    actor_ref="player", tick=tick, event_id=f"{record_id}:enrolled",
                    reason=reason,
                )
                self._save_training_record(record)
                return CommandResult(True, f"{person_ref} enrolled on {course_ref} version {version}.")
            if action not in {"show", "attendance", "complete", "assess", "award", "withdraw"}:
                return CommandResult(False, "Unsupported training action.")
            record_id = arguments[1]
            if action == "show":
                self._bp42_require(
                    "read", f"training-record:{record_id}", "bp32_training:show"
                )
            else:
                self._bp42_require(
                    f"bp32.training.{action}", f"training-record:{record_id}",
                    f"bp32_training:{action}",
                )
            learner = self._training_records.get(record_id)
            if learner is None:
                return CommandResult(False, "Training learner record not found.")
            self._bp42_require(
                "read", f"person:{learner.person_ref}", "bp32_training:learner"
            )
            if action == "show":
                course = self._training_courses[(learner.course_ref, learner.course_version)]
                valid = qualification_is_valid(learner, tick=learner.events[-1].tick)
                lines = [
                    f"Learner: {learner.record_id} | {learner.person_ref} | {learner.status}",
                    f"Course: {course.course_ref} version {course.version} | {course.title}",
                    f"Attendance: {', '.join(learner.attendance) or 'None'}",
                    f"Completion authority: {learner.completion_authority_ref or 'None'}",
                    f"Assessment: {learner.assessment_ref or 'None'} | {learner.assessment_outcome or 'None'}",
                    f"Assessor / evidence: {learner.assessor_ref or 'None'} / {learner.assessment_evidence_ref or 'None'}",
                    f"Qualification award: {learner.qualification_award_ref or 'None'} | valid now: {'YES' if valid else 'NO'}",
                    f"Award authority / issuer: {learner.qualification_authority_ref or 'None'} / {learner.qualification_issuer_ref or 'None'}",
                    f"Valid to tick: {learner.qualification_valid_to_tick if learner.qualification_valid_to_tick is not None else 'No expiry'}",
                ]
                lines.extend(
                    f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}"
                    for e in learner.events
                )
                return CommandResult(True, "\n".join(lines))
            tick = self._advance_interview_tick()
            if action == "attendance":
                session_ref, attendance, reason = arguments[2:]
                updated = record_attendance(
                    learner, session_ref=session_ref, attended=attendance == "ATTENDED",
                    actor_ref="player", tick=tick,
                    event_id=f"{record_id}:attendance:{tick}", reason=reason,
                )
            elif action == "complete":
                authority_ref, reason = arguments[2:]
                updated = complete_course(
                    learner, completion_authority_ref=authority_ref,
                    actor_ref="npc-director:instructor", tick=tick,
                    event_id=f"{record_id}:completed:{tick}", reason=reason,
                )
            elif action == "assess":
                assessment_ref, outcome, evidence_ref, assessor_ref, reason = arguments[2:]
                updated = assess(
                    learner, assessment_ref=assessment_ref, outcome=outcome,
                    evidence_ref=evidence_ref, assessor_ref=assessor_ref,
                    actor_ref="npc-director:assessor", tick=tick,
                    event_id=f"{record_id}:assessment:{tick}", reason=reason,
                )
            elif action == "award":
                award_ref, authority_ref, issuer_ref, expiry, reason = arguments[2:]
                course = self._training_courses[(learner.course_ref, learner.course_version)]
                updated = award_qualification(
                    learner, course=course, award_ref=award_ref,
                    authority_ref=authority_ref, issuer_ref=issuer_ref,
                    valid_to_tick=None if expiry == "-" else int(expiry),
                    actor_ref="npc-director:qualification-authority", tick=tick,
                    event_id=f"{record_id}:award:{tick}", reason=reason,
                )
                self._academy_personnel_handoffs[record_id] = {
                    "BP06 qualification register": f"BP06-QUAL-HANDOFF-{record_id}",
                    "person": updated.person_ref,
                    "qualification": course.qualification_ref or "NONE",
                    "course": course.course_ref,
                    "BP08 authorised-post eligibility": f"BP08-ELIGIBILITY-REF-{record_id}",
                    "authority": authority_ref,
                }
            elif action == "withdraw":
                authority_ref, reason = arguments[2:]
                updated = withdraw_enrolment(
                    learner, authority_ref=authority_ref, actor_ref="player",
                    tick=tick, event_id=f"{record_id}:withdrawn:{tick}", reason=reason,
                )
            else:
                return CommandResult(False, "Unsupported training action.")
            self._save_training_record(updated)
            return CommandResult(True, f"Training record {record_id} is now {updated.status}.")
        except (TrainingError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))

    def _standards_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP31 complaint-to-finding workflow; standards officers are NPCs."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "standards:register", "bp31_standards:list")
                visible = []
                for item in self._standards_matters.values():
                    if not self._bp42_allowed(
                        "read", f"standards:{item.matter_id}", "bp31_standards:list:matter"
                    ):
                        continue
                    if not all(self._bp42_allowed(
                        "read", f"person:{subject}", "bp31_standards:list:subject"
                    ) for subject in item.subject_refs):
                        continue
                    if not all(self._bp42_allowed(
                        "read", source if source.casefold().startswith("source:") else f"source:{source}",
                        "bp31_standards:list:source",
                    ) for source in item.source_refs):
                        continue
                    visible.append(
                        f"{item.matter_id} | {item.matter_type} | {item.status} | "
                        f"subjects {','.join(item.subject_refs)}"
                    )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible professional-standards matters.")
            if action == "create":
                self._bp42_require(
                    "bp31.standards.create", "standards:register", "bp31_standards:create"
                )
                matter_id, matter_type, subjects, reason = arguments[1:]
                if matter_id in self._standards_matters:
                    return CommandResult(False, "That professional-standards matter ID already exists.")
                tick = self._advance_interview_tick()
                matter = create_matter(
                    matter_id=matter_id, matter_type=matter_type,
                    subject_refs=tuple(subjects.split(",")), actor_ref="player",
                    tick=tick, event_id=f"{matter_id}:received", reason=reason,
                )
                self._standards_matters[matter_id] = matter
                return CommandResult(True, f"Professional-standards matter {matter_id} received.")
            matter_id = arguments[1]
            if action == "show":
                self._bp42_require(
                    "read", f"standards:{matter_id}", "bp31_standards:show"
                )
            elif action in {"allegation", "source", "status", "finding", "outcome"}:
                self._bp42_require(
                    f"bp31.standards.{action}", f"standards:{matter_id}",
                    f"bp31_standards:{action}",
                )
            else:
                return CommandResult(False, "Unsupported professional-standards action.")
            matter = self._standards_matters.get(matter_id)
            if matter is None:
                return CommandResult(False, "Professional-standards matter not found.")
            if action == "show":
                for subject in matter.subject_refs:
                    self._bp42_require(
                        "read", f"person:{subject}", "bp31_standards:show:subject"
                    )
                self._bp42_sources(matter.source_refs, "bp31_standards:show")
                lines = [
                    f"Matter: {matter.matter_id} | {matter.matter_type} | {matter.status}",
                    f"Subjects: {', '.join(matter.subject_refs)}",
                    f"Allegations: {', '.join(matter.allegations) or 'None'}",
                    f"Sources: {', '.join(matter.source_refs) or 'None'}",
                    f"Findings: {len(matter.findings)} | Outcome: {matter.outcome or 'None'}",
                ]
                lines.extend(
                    f"{finding.allegation_ref} | {finding.finding} | {finding.rationale} | sources {','.join(finding.source_refs)}"
                    for finding in matter.findings
                )
                lines.extend(
                    f"{event.event_id} | {event.kind} | {event.actor_ref} | tick {event.tick} | {event.reason}"
                    for event in matter.events
                )
                return CommandResult(True, "\n".join(lines))
            tick = self._advance_interview_tick()
            if action == "allegation":
                updated = add_allegation(
                    matter, allegation_ref=arguments[2], actor_ref="player",
                    tick=tick, event_id=f"{matter_id}:allegation:{tick}", reason=arguments[3],
                )
            elif action == "source":
                self._bp42_sources((arguments[2],), "bp31_standards:source")
                updated = add_source_reference(
                    matter, source_ref=arguments[2], actor_ref="player",
                    tick=tick, event_id=f"{matter_id}:source:{tick}", reason=arguments[3],
                )
            elif action == "status":
                status, reason = arguments[2:]
                updated = set_standards_status(
                    matter, status=status, actor_ref="npc-director:standards-officer",
                    tick=tick, event_id=f"{matter_id}:status:{tick}", reason=reason,
                )
            elif action == "finding":
                allegation_ref, finding, source_refs, rationale, reason = arguments[2:]
                self._bp42_sources(tuple(source_refs.split(",")), "bp31_standards:finding")
                updated = record_finding(
                    matter, allegation_ref=allegation_ref, finding=finding,
                    rationale=rationale, source_refs=tuple(source_refs.split(",")),
                    actor_ref="npc-director:standards-reviewer", tick=tick,
                    event_id=f"{matter_id}:finding:{tick}", reason=reason,
                )
            elif action == "outcome":
                outcome, authority_ref, reason = arguments[2:]
                updated = record_outcome(
                    matter, outcome=outcome, authority_ref=authority_ref,
                    actor_ref="npc-director:standards-authority", tick=tick,
                    event_id=f"{matter_id}:outcome:{tick}", reason=reason,
                )
            else:
                return CommandResult(False, "Unsupported professional-standards action.")
            self._standards_matters[matter_id] = updated
            return CommandResult(True, f"Professional-standards matter {matter_id} updated.")
        except (StandardsError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))

    def _governance_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP30 decision register; institutional decisions are NPC-led."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "governance:register", "bp30_governance:list")
                visible = []
                for item in self._governance_decisions.values():
                    if self._bp42_allowed(
                        "read", f"governance:{item.decision_id}", "bp30_governance:list:record"
                    ) and self._bp42_allowed(
                        "read", f"scope:{item.scope_ref}", "bp30_governance:list:scope"
                    ):
                        visible.append(
                            f"{item.decision_id} | {item.decision_type} | {item.scope_ref} | {item.status}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible governance decisions.")
            if action == "record":
                self._bp42_require(
                    "bp30.governance.record", "governance:register", "bp30_governance:record"
                )
                decision_id, decision_type, scope_ref, status, authority_ref, reason = arguments[1:]
                self._bp42_require("read", f"scope:{scope_ref}", "bp30_governance:record:scope")
                if decision_id in self._governance_decisions:
                    return CommandResult(False, "That governance decision ID already exists.")
                tick = self._advance_interview_tick()
                decision = record_decision(
                    decision_id=decision_id, decision_type=decision_type,
                    scope_ref=scope_ref, status=status, authority_ref=authority_ref,
                    effective_tick=tick, actor_ref="npc-director:governor",
                    event_id=f"{decision_id}:recorded", reason=reason,
                )
                self._governance_decisions[decision_id] = decision
                return CommandResult(True, f"Governance decision {decision_id} recorded as {status}.")
            decision_id = arguments[1]
            if action == "show":
                self._bp42_require("read", f"governance:{decision_id}", "bp30_governance:show")
            elif action == "status":
                self._bp42_require(
                    "bp30.governance.status", f"governance:{decision_id}",
                    "bp30_governance:status",
                )
            else:
                return CommandResult(False, "Unsupported governance action.")
            decision = self._governance_decisions.get(decision_id)
            if decision is None:
                return CommandResult(False, "Governance decision not found.")
            self._bp42_require(
                "read", f"scope:{decision.scope_ref}", f"bp30_governance:{action}:scope"
            )
            if action == "show":
                active = decision_is_active(decision, tick=decision.events[-1].tick)
                lines = [
                    f"Decision: {decision.decision_id} | {decision.status}",
                    f"Type / scope: {decision.decision_type} / {decision.scope_ref}",
                    f"Authority: {decision.authority_ref}",
                    f"Effective tick: {decision.effective_tick} | Active: {'YES' if active else 'NO'}",
                ]
                lines.extend(
                    f"{event.event_id} | {event.kind} | {event.actor_ref} | tick {event.tick} | {event.reason}"
                    for event in decision.events
                )
                return CommandResult(True, "\n".join(lines))
            if action == "status":
                new_status, authority_ref, reason = arguments[2:]
                tick = self._advance_interview_tick()
                updated = change_decision_status(
                    decision, status=new_status, authority_ref=authority_ref,
                    actor_ref="npc-director:governor", tick=tick,
                    event_id=f"{decision_id}:status:{tick}", reason=reason,
                )
                self._governance_decisions[decision_id] = updated
                return CommandResult(True, f"Governance decision {decision_id} changed to {new_status}.")
            return CommandResult(False, "Unsupported governance action.")
        except (GovernanceError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))

    def _corrections_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP29 sentence execution; correctional staff are NPC Director actors."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "corrections:register", "bp29_corrections:list")
                visible = []
                for item in self._corrections.values():
                    if (
                        self._bp42_allowed("read", f"corrections:{item.execution_id}", "bp29_corrections:list:record")
                        and self._bp42_allowed("read", f"person:{item.person_ref}", "bp29_corrections:list:person")
                        and self._bp42_allowed("read", f"court:{item.proceeding_ref}", "bp29_corrections:list:court")
                    ):
                        visible.append(
                            f"{item.execution_id} | {item.sentence_type} | {item.status} | person {item.person_ref}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible correctional sentence records.")
            if action == "receive":
                self._bp42_require("bp29.corrections.receive", "corrections:register", "bp29_corrections:receive")
                execution_id, proceeding_id, person_ref, sentence_ref, sentence_type, facility_ref, reason = arguments[1:]
                self._bp42_require("read", f"court:{proceeding_id}", "bp29_corrections:receive:court")
                self._bp42_require("read", f"person:{person_ref}", "bp29_corrections:receive:person")
                if execution_id in self._corrections:
                    return CommandResult(False, "That correctional execution ID already exists.")
                court = self._court_proceedings.get(proceeding_id)
                if court is None:
                    return CommandResult(False, "BP28 court proceeding not found in this game session.")
                if court.verdict != "GUILTY" or court.sentence_ref != sentence_ref:
                    return CommandResult(False, "BP29 can receive only the exact sentence issued after a BP28 guilty verdict.")
                if court.person_ref != person_ref:
                    return CommandResult(False, "Person reference does not match the BP28 sentence.")
                if sentence_type == "CUSTODIAL" and not facility_ref.strip():
                    return CommandResult(False, "Custodial sentence requires a receiving facility.")
                if sentence_type == "COMMUNITY" and facility_ref != "-":
                    return CommandResult(False, "Community supervision does not use a custodial facility.")
                tick = self._advance_interview_tick()
                record = receive_sentence(
                    execution_id=execution_id, person_ref=person_ref,
                    proceeding_ref=proceeding_id, court_sentence_ref=sentence_ref,
                    court_verdict=court.verdict, sentence_type=sentence_type,
                    institution_ref=None if facility_ref == "-" else facility_ref,
                    actor_ref="npc-director:corrections-clerk", tick=tick,
                    event_id=f"{execution_id}:received", reason=reason,
                )
                self._corrections[execution_id] = record
                return CommandResult(True, f"BP28 sentence {sentence_ref} received by BP29 as {execution_id}.")
            execution_id = arguments[1]
            if action == "show":
                self._bp42_require("read", f"corrections:{execution_id}", "bp29_corrections:show")
            elif action in {"admit", "supervise", "complete", "release"}:
                self._bp42_require(
                    f"bp29.corrections.{action}", f"corrections:{execution_id}",
                    f"bp29_corrections:{action}",
                )
            else:
                return CommandResult(False, "Unsupported corrections action.")
            record = self._corrections.get(execution_id)
            if record is None:
                return CommandResult(False, "Correctional sentence record not found.")
            self._bp42_require("read", f"person:{record.person_ref}", f"bp29_corrections:{action}:person")
            self._bp42_require("read", f"court:{record.proceeding_ref}", f"bp29_corrections:{action}:court")
            if action == "show":
                lines = [
                    f"Execution: {record.execution_id} | {record.status}",
                    f"Person / proceeding / sentence: {record.person_ref} / {record.proceeding_ref} / {record.court_sentence_ref}",
                    f"Type / institution: {record.sentence_type} / {record.institution_ref or 'not applicable'}",
                    f"Admission: {record.admission_ref or 'None'}",
                    f"Supervision: {record.supervision_ref or 'None'}",
                    f"Release: {record.release_ref or 'None'}",
                ]
                lines.extend(
                    f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}"
                    for e in record.events
                )
                return CommandResult(True, "\n".join(lines))
            tick = self._advance_interview_tick()
            if action == "admit":
                updated = admit_custodial_sentence(
                    record, admission_ref=arguments[2], receiving_acknowledged=True,
                    actor_ref="npc-director:receiving-officer", tick=tick,
                    event_id=f"{execution_id}:admit:{tick}", reason=arguments[3],
                )
            elif action == "supervise":
                updated = start_community_supervision(
                    record, supervision_ref=arguments[2],
                    actor_ref="npc-director:supervisor", tick=tick,
                    event_id=f"{execution_id}:supervise:{tick}", reason=arguments[3],
                )
            elif action == "complete":
                updated = complete_execution(
                    record, completion_authority_ref=arguments[2],
                    actor_ref="npc-director:corrections-officer", tick=tick,
                    event_id=f"{execution_id}:complete:{tick}", reason=arguments[3],
                )
            elif action == "release":
                order_ref = arguments[3]
                court = self._court_proceedings.get(record.proceeding_ref)
                if court is None or order_ref not in court.order_refs or not any(
                    event.kind == "COURT_ORDER_RELEASE"
                    and f"order_ref: {order_ref}" in event.reason
                    for event in court.events
                ):
                    return CommandResult(False, "Release requires a BP28 RELEASE order from the linked proceeding.")
                updated = record_release(
                    record, release_ref=arguments[2],
                    court_release_order_ref=order_ref,
                    actor_ref="npc-director:receiving-officer", tick=tick,
                    event_id=f"{execution_id}:release:{tick}", reason=arguments[4],
                )
            else:
                return CommandResult(False, "Unsupported corrections action.")
            self._corrections[execution_id] = updated
            return CommandResult(True, f"Correctional execution {execution_id} is now {updated.status}.")
        except (CorrectionsError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Corrections command unavailable.")

    def _court_values(self):
        if self.court_store is not None:
            return self.court_store.list()
        return tuple(self._court_proceedings.values())

    def _court_get(self, proceeding_id: str):
        if self.court_store is not None:
            return self.court_store.get(proceeding_id)
        return self._court_proceedings.get(proceeding_id)

    def _court_save(self, proceeding):
        if self.court_store is not None:
            return self.court_store.save(proceeding)
        self._court_proceedings[proceeding.proceeding_id] = proceeding
        return proceeding

    def _court_resolve_order(self, order_ref: str):
        if self.court_store is not None:
            return self.court_store.resolve_order(order_ref)
        return next((
            item for item in self._court_proceedings.values()
            if order_ref in item.order_refs
        ), None)

    def _court_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP28 court workflow; judges and clerks are NPC Director actors."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "court:register", "bp28_court:list")
                visible = []
                for item in self._court_values():
                    if (
                        self._bp42_allowed("read", f"court:{item.proceeding_id}", "bp28_court:list:record")
                        and self._bp42_allowed("read", f"case:{item.case_ref}", "bp28_court:list:case")
                        and self._bp42_allowed("read", f"person:{item.person_ref}", "bp28_court:list:person")
                        and all(self._bp42_allowed(
                            "read", source if source.casefold().startswith("source:") else f"source:{source}",
                            "bp28_court:list:source",
                        ) for source in item.material_refs)
                    ):
                        visible.append(
                            f"{item.proceeding_id} | {item.status} | {item.verdict or 'NO VERDICT'} | case {item.case_ref}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible court proceedings.")
            if action == "receive":
                self._bp42_require("bp28.court.receive", "court:register", "bp28_court:receive")
                proceeding_id, referral_id, filing_ref = arguments[1:]
                if self._court_get(proceeding_id) is not None:
                    return CommandResult(False, "That court proceeding ID already exists.")
                self._bp42_require("read", f"legal:{referral_id}", "bp28_court:receive:legal")
                referral = self._legal_get(referral_id)
                if referral is None:
                    return CommandResult(False, "BP27 legal referral not found in this game session.")
                if referral.status != "FILED" or not referral.court_ref or not referral.filing_ref:
                    return CommandResult(False, "Court can receive only a BP27 filing already marked FILED.")
                if filing_ref != referral.filing_ref:
                    return CommandResult(False, "BP28 filing reference must exactly match the durable BP27 filing.")
                self._bp42_require("read", f"case:{referral.case_ref}", "bp28_court:receive:case")
                self._bp42_require("read", f"person:{referral.person_ref}", "bp28_court:receive:person")
                self._bp42_sources(referral.source_refs, "bp28_court:receive")
                tick = self._advance_interview_tick()
                record = receive_filing(
                    proceeding_id=proceeding_id, court_ref=referral.court_ref,
                    legal_filing_ref=filing_ref, legal_status=referral.status,
                    charge_ref=referral.charge_ref or "", case_ref=referral.case_ref,
                    person_ref=referral.person_ref, actor_ref="npc-director:court-clerk",
                    tick=tick, event_id=f"{proceeding_id}:received",
                    reason=f"Received filed BP27 referral {referral_id}",
                )
                self._court_save(record)
                return CommandResult(True, f"Court proceeding {proceeding_id} registered from BP27 filing {referral_id}.")
            proceeding_id = arguments[1]
            if action == "show":
                self._bp42_require("read", f"court:{proceeding_id}", "bp28_court:show")
            elif action in {"hearing", "hear", "material", "verdict", "order"}:
                self._bp42_require(
                    f"bp28.court.{action}", f"court:{proceeding_id}",
                    f"bp28_court:{action}",
                )
            else:
                return CommandResult(False, "Unsupported court action.")
            record = self._court_get(proceeding_id)
            if record is None:
                return CommandResult(False, "Court proceeding not found.")
            self._bp42_require("read", f"case:{record.case_ref}", f"bp28_court:{action}:case")
            self._bp42_require("read", f"person:{record.person_ref}", f"bp28_court:{action}:person")
            self._bp42_sources(record.material_refs, f"bp28_court:{action}")
            if action == "show":
                lines = [
                    f"Proceeding: {record.proceeding_id} | {record.status}",
                    f"Court / filing / charge: {record.court_ref} / {record.legal_filing_ref} / {record.charge_ref}",
                    f"Case / person: {record.case_ref} / {record.person_ref}",
                    f"Hearings: {', '.join(record.hearing_refs) or 'None'}",
                    f"Material: {', '.join(record.material_refs) or 'None'}",
                    f"Rulings: {', '.join(record.rulings) or 'None'}",
                    f"Verdict: {record.verdict or 'None'}",
                    f"Sentence: {record.sentence_ref or 'None'}",
                    f"Orders: {', '.join(record.order_refs) or 'None'}",
                ]
                lines.extend(
                    f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}"
                    for e in record.events
                )
                return CommandResult(True, "\n".join(lines))
            tick = self._advance_interview_tick()
            if action == "hearing":
                updated = list_hearing(
                    record, hearing_ref=arguments[2], actor_ref="player",
                    tick=tick, event_id=f"{proceeding_id}:hearing:{tick}",
                    reason=arguments[3],
                )
            elif action == "hear":
                updated = record_hearing(
                    record, outcome=arguments[2], actor_ref="npc-director:judge",
                    tick=tick, event_id=f"{proceeding_id}:hearing-outcome:{tick}",
                    reason=arguments[3],
                )
            elif action == "material":
                self._bp42_sources((arguments[2],), "bp28_court:material")
                updated = receive_material(
                    record, source_ref=arguments[2], treatment=arguments[3],
                    actor_ref="npc-director:judge", tick=tick,
                    event_id=f"{proceeding_id}:material:{tick}", reason=arguments[4],
                )
            elif action == "verdict":
                updated = record_verdict(
                    record, verdict=arguments[2], judicial_decision_ref=arguments[3],
                    actor_ref="npc-director:judge", tick=tick,
                    event_id=f"{proceeding_id}:verdict:{tick}", reason=arguments[4],
                )
            elif action == "order":
                updated = issue_order(
                    record, order_ref=arguments[2], order_type=arguments[3],
                    sentence_ref=None if arguments[4] == "-" else arguments[4],
                    actor_ref="npc-director:judge", tick=tick,
                    event_id=f"{proceeding_id}:order:{tick}", reason=arguments[5],
                )
            else:
                return CommandResult(False, "Unsupported court action.")
            self._court_save(updated)
            return CommandResult(True, f"Court proceeding {proceeding_id} is now {updated.status}.")
        except (CourtError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Court command unavailable.")

    def _legal_values(self):
        if self.legal_store is not None:
            return self.legal_store.list(actor_ref=self.bp27_actor_ref)
        return tuple(self._legal_processes.values())

    def _legal_get(self, referral_id: str):
        if self.legal_store is not None:
            return self.legal_store.get(referral_id, actor_ref=self.bp27_actor_ref)
        return self._legal_processes.get(referral_id)

    def _legal_save(self, record):
        if self.legal_store is not None:
            self.legal_store.save(record, actor_ref=self.bp27_actor_ref)
        self._legal_processes[record.referral_id] = record
        return record

    def _legal_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP27 legal referral workflow; NPC Director controls legal decisions."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "legal:register", "bp27_legal:list")
                visible = []
                for item in self._legal_values():
                    if (
                        self._bp42_allowed("read", f"legal:{item.referral_id}", "bp27_legal:list:record")
                        and self._bp42_allowed("read", f"case:{item.case_ref}", "bp27_legal:list:case")
                        and self._bp42_allowed("read", f"person:{item.person_ref}", "bp27_legal:list:person")
                        and all(self._bp42_allowed(
                            "read", source if source.casefold().startswith("source:") else f"source:{source}",
                            "bp27_legal:list:source",
                        ) for source in item.source_refs)
                    ):
                        visible.append(
                            f"{item.referral_id} | {item.status} | case {item.case_ref} | person {item.person_ref}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible legal referrals.")
            if action == "create":
                self._bp42_require("bp27.legal.create", "legal:register", "bp27_legal:create")
                referral_id, case_ref, person_ref, offence_ref, source_text, reason = arguments[1:]
                self._bp42_require("read", f"case:{case_ref}", "bp27_legal:create:case")
                self._bp42_require("read", f"person:{person_ref}", "bp27_legal:create:person")
                self._bp42_require("read", f"offence:{offence_ref}", "bp27_legal:create:offence")
                self._bp42_sources(tuple(source_text.split(",")), "bp27_legal:create")
                if referral_id in self._legal_processes:
                    return CommandResult(False, "That legal referral ID already exists.")
                tick = self._advance_interview_tick()
                record = create_referral(
                    referral_id=referral_id, case_ref=case_ref, person_ref=person_ref,
                    offence_ref=offence_ref, source_refs=tuple(source_text.split(",")),
                    actor_ref="player", tick=tick, event_id=f"{referral_id}:created",
                    reason=reason,
                )
                self._legal_save(record)
                return CommandResult(True, f"Legal referral {referral_id} created.")
            referral_id = arguments[1]
            if action == "show":
                self._bp42_require("read", f"legal:{referral_id}", "bp27_legal:show")
            elif action in {"submit", "decide", "disclose", "file"}:
                self._bp42_require(
                    f"bp27.legal.{action}", f"legal:{referral_id}",
                    f"bp27_legal:{action}",
                )
            else:
                return CommandResult(False, "Unsupported legal action.")
            record = self._legal_get(referral_id)
            if record is None:
                return CommandResult(False, "Legal referral not found.")
            self._bp42_require("read", f"case:{record.case_ref}", f"bp27_legal:{action}:case")
            self._bp42_require("read", f"person:{record.person_ref}", f"bp27_legal:{action}:person")
            if action == "show" and record.court_ref:
                self._bp42_require("read", f"court:{record.court_ref}", "bp27_legal:show:court")
            self._bp42_sources(record.source_refs, f"bp27_legal:{action}")
            if action == "show":
                lines = [
                    f"Referral: {record.referral_id} | {record.status}",
                    f"Case / person / offence: {record.case_ref} / {record.person_ref} / {record.offence_ref}",
                    f"Sources: {', '.join(record.source_refs)}",
                    f"Decision / charge: {record.decision_ref or 'None'} / {record.charge_ref or 'None'}",
                    f"Disclosure references: {', '.join(record.disclosure_refs) or 'None'}",
                    f"Court / filing: {record.court_ref or 'Not filed'} / {record.filing_ref or 'Not filed'}",
                ]
                lines.extend(f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}" for e in record.events)
                return CommandResult(True, "\n".join(lines))
            tick = self._advance_interview_tick()
            if action == "submit":
                updated = submit_referral(record, actor_ref="player", tick=tick,
                    event_id=f"{referral_id}:submitted:{tick}", reason=arguments[2])
            elif action == "decide":
                decision, decision_ref, charge_ref, reason = arguments[2:]
                updated = decide_referral(record, decision=decision, decision_ref=decision_ref,
                    charge_ref=None if charge_ref == "-" else charge_ref,
                    actor_ref="npc-director:legal-officer", tick=tick,
                    event_id=f"{referral_id}:decision:{tick}", reason=reason)
            elif action == "disclose":
                self._bp42_sources((arguments[2],), "bp27_legal:disclose")
                updated = add_disclosure_reference(record, source_ref=arguments[2],
                    actor_ref="npc-director:disclosure-clerk", tick=tick,
                    event_id=f"{referral_id}:disclosure:{tick}", reason=arguments[3])
            elif action == "file":
                self._bp42_require("read", f"court:{arguments[2]}", "bp27_legal:file:court")
                updated = file_with_court(record, court_ref=arguments[2], filing_ref=arguments[3],
                    actor_ref="npc-director:prosecutor", tick=tick,
                    event_id=f"{referral_id}:filed:{tick}", reason=arguments[4])
            else:
                return CommandResult(False, "Unsupported legal action.")
            self._legal_save(updated)
            return CommandResult(True, f"Legal referral {referral_id} is now {updated.status}.")
        except (LegalProcessError, BP27LegalStoreError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Legal command unavailable.")

    def _bp26_values(self):
        if self.bp26_store is not None:
            return self.bp26_store.list(actor_ref=self.bp26_actor_ref)
        return tuple(self._custody_records.values())

    def _bp26_get(self, identity: str):
        if self.bp26_store is not None:
            return self.bp26_store.get(identity, actor_ref=self.bp26_actor_ref)
        return self._custody_records.get(identity)

    def _bp26_save(self, record):
        if self.bp26_store is not None:
            return self.bp26_store.save(record, actor_ref=self.bp26_actor_ref)
        self._custody_records[record.custody_id] = record
        return record

    def _bp25_values(self, kind: str):
        if self.bp25_store is not None:
            method = {"arrest": "list_arrests", "warrant": "list_warrants", "search": "list_searches"}[kind]
            return getattr(self.bp25_store, method)(actor_ref=self.bp25_actor_ref)
        return tuple({"arrest": self._arrests, "warrant": self._warrants, "search": self._searches}[kind].values())

    def _bp25_get(self, kind: str, identity: str):
        if self.bp25_store is not None:
            method = {"arrest": "get_arrest", "warrant": "get_warrant", "search": "get_search"}[kind]
            return getattr(self.bp25_store, method)(identity, actor_ref=self.bp25_actor_ref)
        return {"arrest": self._arrests, "warrant": self._warrants, "search": self._searches}[kind].get(identity)

    def _bp25_save(self, kind: str, record):
        if self.bp25_store is not None:
            method = {"arrest": "save_arrest", "warrant": "save_warrant", "search": "save_search"}[kind]
            return getattr(self.bp25_store, method)(record, actor_ref=self.bp25_actor_ref)
        identity_field = {"arrest": "arrest_id", "warrant": "warrant_id", "search": "search_id"}[kind]
        identity = getattr(record, identity_field)
        {"arrest": self._arrests, "warrant": self._warrants, "search": self._searches}[kind][identity] = record
        return record

    def _arrest_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """Simple BP25 player workflow; BP23 retains ownership of exhibit custody."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "arrest:register", "bp25_arrest:list")
                rows = []
                for item in self._bp25_values("arrest"): 
                    if (
                        self._bp42_allowed("read", f"arrest:{item.arrest_id}", "bp25_arrest:list:record")
                        and self._bp42_allowed("read", f"case:{item.case_ref}", "bp25_arrest:list:case")
                        and self._bp42_allowed("read", f"person:{item.person_ref}", "bp25_arrest:list:person")
                        and all(self._bp42_allowed("read", f"ground:{g}", "bp25_arrest:list:ground") for g in item.grounds_refs)
                    ):
                        rows.append(f"Arrest {item.arrest_id} | {item.status} | person {item.person_ref}")
                for item in self._bp25_values("warrant"): 
                    if (
                        self._bp42_allowed("read", f"warrant:{item.warrant_id}", "bp25_warrant:show")
                        and self._bp42_allowed("read", f"case:{item.case_ref}", "bp25_arrest:list:case")
                        and self._bp42_allowed("read", (f"person:{item.target_ref}" if item.target_kind.upper() == "PERSON" else f"target:{item.target_kind.lower()}:{item.target_ref}"), "bp25_arrest:list:target")
                        and all(self._bp42_allowed("read", f"scope:{s}", "bp25_warrant:warrant-show:scope") for s in item.scope)
                    ):
                        rows.append(f"Warrant {item.warrant_id} | {item.status} | target {item.target_ref}")
                for item in self._bp25_values("search"): 
                    if (
                        self._bp42_allowed("read", f"search:{item.search_id}", "bp25_search:search-show")
                        and self._bp42_allowed("read", f"case:{item.case_ref}", "bp25_arrest:list:case")
                        and self._bp42_allowed("read", f"target:{item.target_kind.lower()}:{item.target_ref}", "bp25_arrest:list:target")
                        and all(self._bp42_allowed("read", f"scope:{s}", "bp25_search:search-show:scope") for s in item.scope)
                    ):
                        rows.append(f"Search {item.search_id} | {item.status} | target {item.target_ref}")
                return CommandResult(True, "\n".join(rows) if rows else "No accessible arrest, warrant or search records.")
            if action == "consider":
                self._bp42_require("bp25.arrest.consider", "arrest:register", "bp25_arrest:consider")
                arrest_id, case_ref, person_ref, grounds, authority, purpose = arguments[1:]
                self._bp42_require("read", f"case:{case_ref}", "bp25_arrest:consider:case")
                self._bp42_require("read", f"person:{person_ref}", "bp25_arrest:consider:person")
                for ground in grounds.split(","):
                    self._bp42_require("read", f"ground:{ground}", "bp25_arrest:consider:ground")
                if self._bp25_get("arrest", arrest_id) is not None:
                    return CommandResult(False, "That arrest ID already exists.")
                tick = self._advance_interview_tick()
                record = consider_arrest(
                    arrest_id=arrest_id, case_ref=case_ref, person_ref=person_ref,
                    grounds_refs=tuple(grounds.split(",")), authority_ref=authority,
                    purpose=purpose, actor_ref="player", tick=tick,
                    event_id=f"{arrest_id}:considered",
                )
                self._bp25_save("arrest", record)
                return CommandResult(True, f"Arrest {arrest_id} considered. NPC Director can record the decision.")
            if action in {"show", "decide", "execute"}:
                arrest_id = arguments[1]
                if action == "show":
                    self._bp42_require("read", f"arrest:{arrest_id}", "bp25_arrest:show")
                else:
                    self._bp42_require(
                        f"bp25.arrest.{action}", f"arrest:{arrest_id}",
                        f"bp25_arrest:{action}",
                    )
                record = self._bp25_get("arrest", arrest_id)
                if record is None:
                    return CommandResult(False, "Arrest record not found.")
                self._bp42_require("read", f"case:{record.case_ref}", f"bp25_arrest:{action}:case")
                self._bp42_require("read", f"person:{record.person_ref}", f"bp25_arrest:{action}:person")
                for ground in record.grounds_refs:
                    self._bp42_require("read", f"ground:{ground}", f"bp25_arrest:{action}:ground")
                if action == "show":
                    lines = [
                        f"Arrest: {record.arrest_id} | {record.status}",
                        f"Case / person: {record.case_ref} / {record.person_ref}",
                        f"Grounds: {', '.join(record.grounds_refs)}",
                        f"Authority / purpose: {record.authority_ref} / {record.purpose}",
                        f"Decision / execution: {record.decision_ref or 'None'} / {record.execution_outcome or 'Not attempted'}",
                        f"Safeguard notices / support: {', '.join(record.safeguard_notice_refs) or 'Not recorded'} / {', '.join(record.safeguard_support_refs) or 'None'}",
                        f"Interpreter / welfare: {record.interpreter_ref or 'None'} / {record.welfare_ref or 'None'}",
                        f"Execution location / persons: {record.execution_location_ref or 'Not recorded'} / {', '.join(record.execution_person_refs) or 'Not recorded'}",
                        f"Execution deviations: {', '.join(record.execution_deviations) or 'None'}",
                        f"Personal property (BP25 refs; BP23 exhibits remain separate): {', '.join(record.personal_property_refs) or 'None'}",
                    ]
                    lines.extend(f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}" for e in record.events)
                    return CommandResult(True, "\n".join(lines))
                tick = self._advance_interview_tick()
                if action == "decide":
                    _, _, decision, decision_ref, reason = arguments
                    updated = decide_arrest(record, decision=decision, decision_ref=decision_ref,
                        actor_ref="npc-director:decision-maker", tick=tick,
                        event_id=f"{arrest_id}:decision:{tick}", reason=reason)
                else:
                    _, _, outcome, reason = arguments
                    updated = record_arrest_execution(record, outcome=outcome,
                        actor_ref="npc-director:arresting-officer", tick=tick,
                        event_id=f"{arrest_id}:execution:{tick}", reason=reason)
                self._bp25_save("arrest", updated)
                return CommandResult(True, f"Arrest {arrest_id} is now {updated.status}.")
            if action == "warrant":
                self._bp42_require("bp25.warrant.create", "warrant:register", "bp25_warrant:create")
                warrant_id, case_ref, target_ref, target_kind, scope, authority, expiry = arguments[1:]
                self._bp42_require("read", f"case:{case_ref}", "bp25_warrant:create:case")
                self._bp42_target(target_kind, target_ref, "bp25_warrant:create")
                for scope_ref in scope.split(","):
                    self._bp42_require("read", f"scope:{scope_ref}", "bp25_warrant:create:scope")
                if self._bp25_get("warrant", warrant_id) is not None:
                    return CommandResult(False, "That warrant ID already exists.")
                tick = self._advance_interview_tick()
                record = create_warrant(warrant_id=warrant_id, case_ref=case_ref,
                    target_ref=target_ref, target_kind=target_kind,
                    scope=tuple(scope.split(",")), authority_ref=authority,
                    expiry_ref=expiry, actor_ref="player", tick=tick,
                    event_id=f"{warrant_id}:drafted")
                self._bp25_save("warrant", record)
                return CommandResult(True, f"Warrant {warrant_id} drafted; it is not yet issued.")
            if action in {"safeguards", "execution-detail", "property"}:
                arrest_id = arguments[1]
                self._bp42_require("bp25.arrest.execute", f"arrest:{arrest_id}", "bp25_arrest:execute")
                record = self._bp25_get("arrest", arrest_id)
                if record is None:
                    return CommandResult(False, "Arrest record not found.")
                self._bp42_require("read", f"case:{record.case_ref}", "bp25_arrest:show:case")
                self._bp42_require("read", f"person:{record.person_ref}", "bp25_arrest:show:person")
                for ground in record.grounds_refs:
                    self._bp42_require("read", f"ground:{ground}", "bp25_arrest:show:ground")
                tick = self._advance_interview_tick()
                if action == "safeguards":
                    _, _, notices, supports, interpreter, welfare, reason = arguments
                    updated = record_arrest_safeguards(
                        record, notice_refs=tuple(notices.split(",")),
                        support_refs=() if supports == "-" else tuple(supports.split(",")),
                        interpreter_ref=None if interpreter == "-" else interpreter,
                        welfare_ref=None if welfare == "-" else welfare,
                        actor_ref="npc-director:arresting-officer", tick=tick,
                        event_id=f"{arrest_id}:safeguards:{tick}", reason=reason,
                    )
                elif action == "execution-detail":
                    _, _, location, people, deviations, reason = arguments
                    person_refs = tuple(people.split(","))
                    self._bp42_require("read", f"target:location:{location}", "bp25_arrest:list:target")
                    for person_ref in person_refs:
                        self._bp42_require("read", f"target:person:{person_ref}", "bp25_arrest:list:target")
                    updated = record_arrest_execution_detail(
                        record, location_ref=location, persons_present_refs=person_refs,
                        deviations=() if deviations == "-" else tuple(deviations.split(",")),
                        actor_ref="npc-director:arresting-officer", tick=tick,
                        event_id=f"{arrest_id}:execution-detail:{tick}", reason=reason,
                    )
                else:
                    _, _, property_ref, reason = arguments
                    self._bp42_require("read", f"target:property:{property_ref}", "bp25_arrest:list:target")
                    updated = record_personal_property(
                        record, property_ref=property_ref,
                        actor_ref="npc-director:arresting-officer", tick=tick,
                        event_id=f"{arrest_id}:property:{tick}", reason=reason,
                    )
                self._bp25_save("arrest", updated)
                return CommandResult(True, f"Arrest {arrest_id}: {action} recorded.")
            if action in {"warrant-show", "warrant-submit", "warrant-decide", "warrant-update", "warrant-serve", "warrant-execute"}:
                warrant_id = arguments[1]
                if action == "warrant-show":
                    self._bp42_require("read", f"warrant:{warrant_id}", "bp25_warrant:show")
                elif action == "warrant-decide":
                    self._bp42_require("bp25.warrant.decide", f"warrant:{warrant_id}", "bp25_warrant:decide")
                else:
                    self._bp42_require("bp25.warrant.update", f"warrant:{warrant_id}", "bp25_warrant:update")
                record = self._bp25_get("warrant", warrant_id)
                if record is None:
                    return CommandResult(False, "Warrant not found.")
                self._bp42_require("read", f"case:{record.case_ref}", f"bp25_warrant:{action}:case")
                self._bp42_target(record.target_kind, record.target_ref, f"bp25_warrant:{action}")
                for scope_ref in record.scope:
                    self._bp42_require("read", f"scope:{scope_ref}", f"bp25_warrant:{action}:scope")
                if action == "warrant-show":
                    lines = [f"Warrant: {record.warrant_id} | {record.status} | v{record.version}",
                        f"Case / target: {record.case_ref} / {record.target_kind} {record.target_ref}",
                        f"Scope: {', '.join(record.scope)}",
                        f"Authority / expiry: {record.authority_ref} / {record.expiry_ref}",
                        f"Conditions: {', '.join(record.conditions) or 'None'}",
                        f"Service / execution location: {record.service_ref or 'Not served'} / {record.execution_location_ref or 'Not executed'}",
                        f"Persons present: {', '.join(record.execution_person_refs) or 'Not recorded'}",
                        f"Deviations: {', '.join(record.execution_deviations) or 'None'}"]
                    lines.extend(f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}" for e in record.events)
                    return CommandResult(True, "\n".join(lines))
                tick = self._advance_interview_tick()
                if action == "warrant-submit":
                    _, _, reason = arguments
                    updated = submit_warrant(record, actor_ref="player", tick=tick,
                        event_id=f"{warrant_id}:submitted:{tick}", reason=reason)
                elif action == "warrant-decide":
                    _, _, decision, reason = arguments
                    updated = decide_warrant(record, decision=decision,
                        actor_ref="npc-director:warrant-issuer", tick=tick,
                        event_id=f"{warrant_id}:decision:{tick}", reason=reason)
                elif action == "warrant-serve":
                    _, _, service_ref, reason = arguments
                    updated = record_warrant_service(record, service_ref=service_ref,
                        actor_ref="npc-director:warrant-server", tick=tick,
                        event_id=f"{warrant_id}:served:{tick}", reason=reason)
                elif action == "warrant-execute":
                    _, _, outcome, location_ref, people, reason = arguments
                    person_refs = tuple(people.split(","))
                    for person_ref in person_refs:
                        self._bp42_require("read", f"target:person:{person_ref}", "bp25_warrant:warrant-show:target")
                    self._bp42_require("read", f"target:location:{location_ref}", "bp25_warrant:warrant-show:target")
                    updated = record_warrant_execution(record, outcome=outcome,
                        location_ref=location_ref, persons_present_refs=person_refs,
                        actor_ref="npc-director:warrant-officer", tick=tick,
                        event_id=f"{warrant_id}:executed:{tick}", reason=reason)
                else:
                    _, _, new_status, expiry, reason = arguments
                    updated = update_warrant(record, new_status=new_status,
                        new_expiry_ref=None if expiry == "-" else expiry,
                        actor_ref="npc-director:warrant-issuer", tick=tick,
                        event_id=f"{warrant_id}:update:{tick}", reason=reason)
                self._bp25_save("warrant", updated)
                return CommandResult(True, f"Warrant {warrant_id} is now {updated.status} (v{updated.version}).")
            if action == "search":
                self._bp42_require("bp25.search.create", "search:register", "bp25_search:create")
                search_id, case_ref, target_ref, target_kind, authority, scope = arguments[1:]
                self._bp42_require("read", f"case:{case_ref}", "bp25_search:create:case")
                self._bp42_target(target_kind, target_ref, "bp25_search:create")
                for scope_ref in scope.split(","):
                    self._bp42_require("read", f"scope:{scope_ref}", "bp25_search:create:scope")
                if self._bp25_get("search", search_id) is not None:
                    return CommandResult(False, "That search ID already exists.")
                tick = self._advance_interview_tick()
                record = create_search(search_id=search_id, case_ref=case_ref,
                    target_ref=target_ref, target_kind=target_kind,
                    authority_ref=authority, scope=tuple(scope.split(",")),
                    actor_ref="player", tick=tick, event_id=f"{search_id}:planned")
                self._bp25_save("search", record)
                return CommandResult(True, f"Search {search_id} planned; it is not yet authorised.")
            if action in {"search-show", "search-state", "seizure"}:
                search_id = arguments[1]
                if action == "search-show":
                    self._bp42_require("read", f"search:{search_id}", "bp25_search:show")
                else:
                    permission = "bp25.search.state" if action == "search-state" else "bp25.search.seizure"
                    self._bp42_require(permission, f"search:{search_id}", f"bp25_search:{action}")
                record = self._bp25_get("search", search_id)
                if record is None:
                    return CommandResult(False, "Search record not found.")
                self._bp42_require("read", f"case:{record.case_ref}", f"bp25_search:{action}:case")
                self._bp42_target(record.target_kind, record.target_ref, f"bp25_search:{action}")
                for scope_ref in record.scope:
                    self._bp42_require("read", f"scope:{scope_ref}", f"bp25_search:{action}:scope")
                self._bp42_exhibits(record.seized_exhibit_refs, f"bp25_search:{action}")
                if action == "search-show":
                    lines = [f"Search: {record.search_id} | {record.status}",
                        f"Case / target: {record.case_ref} / {record.target_kind} {record.target_ref}",
                        f"Authority / scope: {record.authority_ref} / {', '.join(record.scope)}",
                        f"BP23 exhibits: {', '.join(record.seized_exhibit_refs) or 'None'}"]
                    lines.extend(f"{e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}" for e in record.events)
                    return CommandResult(True, "\n".join(lines))
                tick = self._advance_interview_tick()
                if action == "search-state":
                    _, _, new_status, reason = arguments
                    actor = "npc-director:search-authoriser" if new_status == "AUTHORISED" else "npc-director:search-officer"
                    updated = update_search(record, new_status=new_status, actor_ref=actor,
                        tick=tick, event_id=f"{search_id}:{new_status.lower()}:{tick}", reason=reason)
                else:
                    _, _, exhibit_ref, authority, reason = arguments
                    self._bp42_exhibits((exhibit_ref,), "bp25_search:seizure")
                    updated = record_seizure(record, exhibit_ref=exhibit_ref,
                        authority_ref=authority, actor_ref="npc-director:search-officer",
                        tick=tick, event_id=f"{search_id}:seizure:{tick}", reason=reason)
                self._bp25_save("search", updated)
                return CommandResult(True, f"Search {search_id} updated. BP23 exhibit custody remains separate.")
            return CommandResult(False, "Unsupported arrest/warrant action.")
        except (ActionError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Arrest/warrant command unavailable.")

    def _forensics_command(self, arguments: tuple[str, ...]) -> CommandResult:
        """BP24 forensic workflow backed by BP38 durable canonical records."""
        action = arguments[0]
        try:
            if action == "list":
                self._bp42_require("list", "forensics:register", "bp24_forensics:list")
                visible = []
                for item in self._bp24_forensic_values():
                    if (
                        self._bp42_allowed("read", f"forensic:{item.examination_id}", "bp24_forensics:list:record")
                        and self._bp42_allowed("read", f"case:{item.case_ref}", "bp24_forensics:list:case")
                        and all(self._bp42_allowed("read", f"exhibit:{ref}", "bp24_forensics:list:exhibit") for ref in item.exhibit_refs)
                        and all(self._bp42_allowed("read_field", f"forensic:{item.examination_id}/field/{field}", "bp24_forensics:list")
                                for field in ("examination_id", "status", "discipline", "case_ref"))
                    ):
                        visible.append(
                            f"{item.examination_id} | {item.status} | {item.discipline} | case {item.case_ref}"
                        )
                return CommandResult(True, "\n".join(visible) if visible else "No accessible forensic examinations.")

            if action == "request":
                self._bp42_require("bp24.forensics.request", "forensics:register", "bp24_forensics:request")
                examination_id, case_ref, exhibit_refs, purpose, question, discipline, method_ref, authority_ref = arguments[1:]
                self._bp42_require("read", f"case:{case_ref}", "bp24_forensics:request:case")
                self._bp42_require("read", authority_ref if authority_ref.startswith("authority:") else f"authority:{authority_ref}", "bp24_forensics:linked_record")
                self._bp42_require("read", method_ref if method_ref.startswith("method:") else f"method:{method_ref}", "bp24_forensics:linked_record")
                refs = tuple(dict.fromkeys(exhibit_refs.split(",")))
                if not refs or any(not ref.strip() for ref in refs):
                    return CommandResult(False, "One or more exact BP23 exhibit references are required.")
                if self._bp24_forensic_get(examination_id) is not None:
                    return CommandResult(False, "That examination ID already exists.")
                submissions, versions, conditions = [], [], []
                for ref in refs:
                    self._bp42_exhibits((ref,), "bp24_forensics:request")
                    exhibit = self._bp23_evidence_get(ref)
                    if exhibit is None:
                        return CommandResult(False, f"BP23 exhibit {ref} does not exist.")
                    if case_ref not in exhibit.case_refs:
                        return CommandResult(False, f"BP23 exhibit {ref} is not linked to case {case_ref}.")
                    if exhibit.state != "IN_FORENSICS":
                        return CommandResult(False, f"BP23 exhibit {ref} has not been submitted to forensics.")
                    pending = [link for link in exhibit.forensic_links if link.status == "PENDING"]
                    if not pending:
                        return CommandResult(False, f"BP23 exhibit {ref} has no pending forensic submission.")
                    link = pending[-1]
                    lab_resource = link.lab_ref if link.lab_ref.startswith("lab:") else f"lab:{link.lab_ref}"
                    self._bp42_require("read", lab_resource, "bp24_forensics:linked_record")
                    if link.authority_ref != authority_ref:
                        return CommandResult(False, f"BP23 submission authority does not match for exhibit {ref}.")
                    if not exhibit.conditions:
                        return CommandResult(False, f"BP23 exhibit {ref} has no recorded condition assessment.")
                    if self.evidence_store is None:
                        return CommandResult(False, "BP24 requires the durable BP23/BP38 exhibit store.")
                    submissions.append(link.submission_ref)
                    versions.append(self.evidence_store.exhibit_version_ref(
                        ref, actor_ref=self.evidence_actor_ref
                    ))
                    conditions.append(exhibit.conditions[-1].condition_id)
                tick = self._advance_interview_tick()
                exam = request_examination(
                    examination_id=examination_id, case_ref=case_ref,
                    exhibit_refs=refs, purpose=purpose, question=question,
                    discipline=discipline, method_ref=method_ref,
                    authority_ref=authority_ref, actor_ref="player", tick=tick,
                    event_id=f"{examination_id}:requested",
                    submission_refs=tuple(submissions),
                    exhibit_version_refs=tuple(versions),
                    condition_refs=tuple(conditions),
                )
                self._bp24_forensic_save(exam)
                return CommandResult(True, f"Forensic examination {examination_id} requested and linked to {len(refs)} submitted BP23 exhibit(s). NPC Director can assign a competent examiner.")

            examination_id = arguments[1]
            if action == "show":
                self._bp42_require("read", f"forensic:{examination_id}", "bp24_forensics:show")
            elif action in {"status", "finding", "sample", "qa", "report", "addendum", "correct"}:
                self._bp42_require(
                    f"bp24.forensics.{action}", f"forensic:{examination_id}",
                    f"bp24_forensics:{action}",
                )
            else:
                return CommandResult(False, "Unsupported forensic action.")
            exam = self._bp24_forensic_get(examination_id)
            if exam is None:
                return CommandResult(False, "Forensic examination not found.")
            self._bp42_require("read", f"case:{exam.case_ref}", f"bp24_forensics:{action}:case")
            self._bp42_exhibits(exam.exhibit_refs, f"bp24_forensics:{action}")
            if action == "show":
                for field in (
                    "examination_id", "status", "case_ref", "exhibit_refs", "purpose",
                    "question", "discipline", "requested_method_ref", "authority_ref",
                    "submission_refs", "exhibit_version_refs", "examiner_ref",
                    "accepted_method_ref", "method_record", "samples", "findings",
                    "quality_reviews", "reports", "report_corrections", "events",
                ):
                    self._bp42_require(
                        "read_field", f"forensic:{exam.examination_id}/field/{field}",
                        "bp24_forensics:show",
                    )
                lines = [
                    f"Examination: {exam.examination_id} | {exam.status}",
                    f"Case: {exam.case_ref} | bp23 exhibits: {', '.join(exam.exhibit_refs)}",
                    f"Purpose: {exam.purpose}",
                    f"Question: {exam.question}",
                    f"Discipline / requested method: {exam.discipline} / {exam.requested_method_ref}",
                    f"Authority: {exam.authority_ref}",
                    f"Submissions: {', '.join(exam.submission_refs) or 'Not recorded'}",
                    f"Exact BP23 versions: {', '.join(exam.exhibit_version_refs) or 'Not recorded'}",
                    f"Examiner / accepted method: {exam.examiner_ref or 'Unassigned'} / {exam.accepted_method_ref or 'Not accepted'}",
                ]
                if exam.method_record:
                    m = exam.method_record
                    lines.append(f"Method {m.method_ref} v{m.method_version} | equipment {m.equipment_ref} | standard {m.reference_standard_ref} | competence {m.competence_ref} | validation {m.validation_ref} | limitations {m.limitations}")
                lines.extend(
                    f"Sample {s.sample_id} | {s.action} | {s.quantity_before} {s.unit} -> {s.quantity_remaining} remaining | {s.condition_before} -> {s.condition_after} | {s.limitation}"
                    for s in exam.samples
                )
                lines.extend(
                    f"Finding {f.finding_id} | {f.kind} | {f.text} | uncertainty {f.uncertainty} | scope {f.interpretation_scope} | method {f.method_ref} | limitation {f.limitation}"
                    for f in exam.findings
                )
                lines.extend(
                    f"Quality review {q.review_id} | {q.result} | reviewer {q.reviewer_ref} | checklist {q.checklist_ref} | deviations {q.deviations} | corrective action {q.corrective_action}"
                    for q in exam.quality_reviews
                )
                lines.extend(
                    f"Report {r.report_id} v{r.version} | {r.status} | source versions {', '.join(r.source_exhibit_version_refs)} | method {r.method_ref} v{r.method_version} | reviewer {r.quality_review_ref} | addenda: {'; '.join(r.addenda) or 'None'}"
                    for r in exam.reports
                )
                lines.extend(
                    f"Report correction {r.correction_id} | {r.report_id} v{r.previous_version} -> v{r.superseding_version} | {r.reason}"
                    for r in exam.report_corrections
                )
                lines.extend(
                    f"Event {e.event_id} | {e.kind} | {e.actor_ref} | tick {e.tick} | {e.reason}"
                    for e in exam.events
                )
                return CommandResult(True, "\n".join(lines))

            tick = self._advance_interview_tick()
            if action == "status":
                if len(arguments) == 12 and arguments[2] == "ACCEPTED":
                    (_, _, new_status, examiner_ref, method_ref, method_version,
                     equipment_ref, standard_ref, competence_ref, validation_ref,
                     limitations, reason) = arguments
                else:
                    if len(arguments) != 6:
                        return CommandResult(False, "Use status <id> <state> <examiner|-> <method|-> <reason>; ACCEPTED additionally requires method version, equipment, reference standard, competence and validation references.")
                    _, _, new_status, examiner_ref, method_ref, reason = arguments
                    method_version = equipment_ref = standard_ref = competence_ref = validation_ref = limitations = None
                if new_status == "ACCEPTED":
                    for prefix, ref in (
                        ("method", method_ref), ("equipment", equipment_ref),
                        ("standard", standard_ref), ("personnel", competence_ref),
                        ("validation", validation_ref),
                    ):
                        resource = ref if ref.startswith(prefix + ":") else f"{prefix}:{ref}"
                        self._bp42_require("read", resource, "bp24_forensics:linked_record")
                updated = set_forensic_status(
                    exam, new_status=new_status, actor_ref="player", tick=tick,
                    event_id=f"{examination_id}:{new_status.lower()}:{tick}",
                    reason=reason,
                    examiner_ref=None if examiner_ref == "-" else examiner_ref,
                    method_ref=None if method_ref == "-" else method_ref,
                    method_version=method_version, equipment_ref=equipment_ref,
                    reference_standard_ref=standard_ref, competence_ref=competence_ref,
                    validation_ref=validation_ref, method_limitations=limitations,
                )
                self._bp24_forensic_save(updated)
                return CommandResult(True, f"Examination {examination_id} is now {new_status}.")

            if action == "finding":
                if len(arguments) != 10:
                    return CommandResult(False, "Use finding <id> <finding-id> <kind> \"text\" \"limitation\" <raw-result|-> \"uncertainty\" <interpretation-scope> <source-ref[,source-ref]|->.")
                _, _, finding_id, kind, finding_text, limitation, raw_result, uncertainty, scope, source_refs = arguments
                if source_refs != "-":
                    self._bp42_sources(tuple(source_refs.split(",")), "bp24_forensics:finding")
                updated = add_finding(
                    exam, finding_id=finding_id, kind=kind, text=finding_text,
                    limitation=limitation, actor_ref=exam.examiner_ref or "",
                    tick=tick, event_id=f"{examination_id}:finding:{tick}",
                    raw_result=None if raw_result == "-" else raw_result,
                    uncertainty=uncertainty,
                    interpretation_scope=scope,
                    source_refs=() if source_refs == "-" else tuple(source_refs.split(",")),
                )
                self._bp24_forensic_save(updated)
                return CommandResult(True, f"Finding {finding_id} recorded by the assigned examiner.")

            if action == "sample":
                if len(arguments) != 16:
                    return CommandResult(False, "Use sample <id> <sample-id> <exhibit-ref> <parent-sample|-> <SUBDIVIDE|TRANSFER|CONSUME|RETURN> <before> <transferred> <consumed> <unit> <from> <to> <authority> \"condition-before\" \"condition-after\" \"limitation\".")
                (_, _, sample_id, exhibit_ref, parent_ref, sample_action,
                 before, transferred, consumed, unit, from_ref, to_ref,
                 authority_ref, condition_before, condition_after, limitation) = arguments
                if self.evidence_store is None:
                    return CommandResult(False, "BP24 sample continuity requires the durable BP23 exhibit store.")
                exhibit = self._bp23_evidence_get(exhibit_ref)
                if exhibit is None:
                    return CommandResult(False, "BP23 exhibit not found.")
                self._bp42_require("read", authority_ref if authority_ref.startswith("authority:") else f"authority:{authority_ref}", "bp24_forensics:linked_record")
                updated = record_sample(
                    exam, sample_id=sample_id, exhibit_ref=exhibit_ref,
                    parent_sample_ref=None if parent_ref == "-" else parent_ref,
                    action=sample_action, quantity_before=before,
                    quantity_transferred=transferred, quantity_consumed=consumed,
                    unit=unit, from_ref=from_ref, to_ref=to_ref,
                    authority_ref=authority_ref, condition_before=condition_before,
                    condition_after=condition_after, actor_ref=exam.examiner_ref or "",
                    tick=tick, event_id=f"{examination_id}:sample:{tick}",
                    limitation=limitation,
                )
                if sample_action != "NOT_REQUIRED":
                    from runtime.bp23_evidence_management import record_exhibit_access
                    bp23_updated = record_exhibit_access(
                        exhibit, access_id=sample_id, action="SAMPLE",
                        authority_ref=authority_ref, purpose=f"BP24 {sample_action} {sample_id}",
                        condition_before=condition_before, condition_after=condition_after,
                        limitation=limitation, actor_ref=exam.examiner_ref or "", tick=tick,
                    )
                    self._bp23_evidence_save(bp23_updated)
                    latest_version_ref = self.evidence_store.exhibit_version_ref(
                        exhibit_ref, actor_ref=self.evidence_actor_ref
                    )
                    updated = link_exhibit_version(
                        updated, exhibit_ref=exhibit_ref,
                        version_ref=latest_version_ref,
                        actor_ref=exam.examiner_ref or "", tick=tick,
                        event_id=f"{examination_id}:source-version:{tick}",
                    )
                self._bp24_forensic_save(updated)
                return CommandResult(True, f"Sample {sample_id} recorded; BP23 continuity updated where physical sampling occurred.")

            if action == "qa":
                if len(arguments) != 9:
                    return CommandResult(False, "Use qa <id> <review-id> <independent-reviewer> <checklist> <PASS|CONDITIONAL_PASS|FAIL> <validation-ref[,ref]> \"deviations\" \"corrective-action\".")
                _, _, review_id, reviewer_ref, checklist_ref, result, validation_refs, deviations, corrective_action = arguments
                for validation_ref in validation_refs.split(","):
                    self._bp42_require("read", f"validation:{validation_ref}", "bp24_forensics:linked_record")
                updated = record_quality_review(
                    exam, review_id=review_id, reviewer_ref=reviewer_ref,
                    checklist_ref=checklist_ref, result=result,
                    validation_refs=tuple(validation_refs.split(",")),
                    deviations=deviations, corrective_action=corrective_action,
                    tick=tick, event_id=f"{examination_id}:qa:{tick}",
                )
                self._bp24_forensic_save(updated)
                return CommandResult(True, f"Independent quality review {review_id} recorded: {result}.")

            if action == "report":
                report_id = arguments[2]
                updated = issue_report(
                    exam, report_id=report_id, actor_ref="player", tick=tick,
                    event_id=f"{examination_id}:report:{tick}",
                )
                self._bp24_forensic_save(updated)
                return CommandResult(True, f"Forensic report {report_id} issued with exact BP23 source-version and QA provenance.")

            if action == "addendum":
                report_id, addendum_text = arguments[2:]
                updated = add_report_addendum(
                    exam, report_id=report_id, text=addendum_text,
                    actor_ref="player", tick=tick,
                    event_id=f"{examination_id}:addendum:{tick}",
                )
                self._bp24_forensic_save(updated)
                return CommandResult(True, f"Addendum added to report {report_id}; prior canonical version retained.")

            if action == "correct":
                _, _, report_id, correction_id, corrected_text, reason, source_ref = arguments
                self._bp42_sources((source_ref,), "bp24_forensics:correct")
                updated = correct_report(
                    exam, report_id=report_id, correction_id=correction_id,
                    corrected_text=corrected_text, reason=reason,
                    source_ref=source_ref, actor_ref="player", tick=tick,
                    event_id=f"{examination_id}:correction:{tick}",
                )
                self._bp24_forensic_save(updated)
                return CommandResult(True, f"Report correction {correction_id} recorded as a superseding version.")

            return CommandResult(False, "Unsupported forensic action.")
        except (ForensicError, PermissionError, KernelError, ValueError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Forensic examination command unavailable.")

    def _interview(self, arguments: tuple[str, ...]) -> CommandResult:
        """Player-facing BP19 commands backed by the injected BP38 record store."""
        action = arguments[0]
        try:
            if action == "list":
                if self.interview_store is not None:
                    self._bp42_require(
                        "bp19.interview.list", "interviews:register", "interview_list"
                    )
                records = self.interview_store.list() if self.interview_store is not None else tuple(self._interviews.values())
                if self.interview_store is not None:
                    records = tuple(
                        item for item in records
                        if self._bp42_allowed(
                            "read", f"interview:{item.interview_id}", "interview_list"
                        )
                        and self._bp42_allowed(
                            "read", f"case:{item.case_id}", "interview_list"
                        )
                    )
                if not records:
                    return CommandResult(True, "No accessible interviews have been recorded.")
                lines = [
                    f"{item.interview_id} | case {item.case_id} | {item.state} | {item.purpose}"
                    for item in records
                ]
                return CommandResult(True, "\n".join(lines))

            if action == "create":
                interview_id, case_id, participant_ref, purpose = arguments[1:]
                if self.interview_store is not None:
                    self._bp42_require(
                        "bp19.interview.create", "interviews:register", "interview_create"
                    )
                    self._bp42_sources(
                        (case_id, participant_ref), "interview_create"
                    )
                existing = (
                    self.interview_store.get(interview_id)
                    if self.interview_store is not None
                    else self._interviews.get(interview_id)
                )
                if existing is not None:
                    return CommandResult(False, "That interview ID already exists.")
                tick = self._advance_interview_tick()
                record = create_interview(
                    interview_id=interview_id, case_id=case_id,
                    participants=(participant_ref,), purpose=purpose,
                    actor="player", tick=tick, event_id=f"{interview_id}:created",
                )
                if self.interview_store is not None:
                    self.interview_store.save(record)
                else:
                    self._interviews[interview_id] = record
                return CommandResult(True, f"Interview {interview_id} created for case {case_id}. State: PLANNED.")

            interview_id = arguments[1]
            if self.interview_store is not None:
                if action == "show":
                    self._bp42_require(
                        "read", f"interview:{interview_id}", "interview_view"
                    )
                else:
                    action_rules = {
                        "start": ("bp19.interview.update_state", "interview_lifecycle"),
                        "pause": ("bp19.interview.update_state", "interview_lifecycle"),
                        "resume": ("bp19.interview.update_state", "interview_lifecycle"),
                        "complete": ("bp19.interview.update_state", "interview_lifecycle"),
                        "turn": ("bp19.interview.record_turn", "interview_recording"),
                        "npc-turn": ("bp19.interview.record_turn", "interview_recording"),
                        "role": ("bp19.interview.assign_role", "interview_roles"),
                        "notice": ("bp19.interview.record_notice", "interview_notice"),
                        "derivative": ("bp19.interview.create_derivative", "interview_derivative"),
                        "translation": ("bp19.interview.create_derivative", "interview_derivative"),
                        "dispute": ("bp19.interview.record_dispute", "interview_dispute"),
                    }
                    if action in action_rules:
                        bp_action, purpose = action_rules[action]
                        self._bp42_require(bp_action, f"interview:{interview_id}", purpose)
            record = (
                self.interview_store.get(interview_id)
                if self.interview_store is not None
                else self._interviews.get(interview_id)
            )
            if record is None:
                return CommandResult(False, "Interview not found.")

            if action == "show":
                if self.interview_store is not None:
                    self._bp42_sources(
                        (record.case_id,) + tuple(record.participants)
                        + tuple(turn.source_ref for turn in record.turns if turn.source_ref),
                        "interview_view",
                    )
                    payload = {
                        "interview_id": record.interview_id,
                        "case_id": record.case_id,
                        "purpose": record.purpose,
                        "state": record.state,
                        "participants": record.participants,
                        "turns": record.turns,
                        "participant_roles": record.participant_roles,
                        "derivatives": record.derivatives,
                        "events": record.events,
                    }
                    visible = self._bp42_filter_fields(
                        payload, action="interview.read_field",
                        resource=f"interview:{interview_id}", purpose="interview_view",
                    )
                    for required in ("interview_id", "case_id", "state"):
                        if required not in visible:
                            raise PermissionError("BP42 interview fields are restricted.")
                    lines = [
                        f"Interview: {visible['interview_id']}",
                        f"Case: {visible['case_id']}",
                        f"State: {visible['state']}",
                    ]
                    if "purpose" in visible:
                        lines.append(f"Purpose: {visible['purpose']}")
                    if "participants" in visible:
                        lines.append(f"Participants: {', '.join(visible['participants'])}")
                    if "participant_roles" in visible:
                        lines.append(
                            f"Roles: {', '.join(f'{person}={role}' for person, role in visible['participant_roles']) or 'not assigned'}"
                        )
                    if "turns" in visible:
                        lines.append(f"Turns: {len(visible['turns'])}")
                        lines.extend(
                            f"{turn.turn_id} | {turn.speaker_ref} | {turn.kind} | {turn.content}"
                            + (f" | source: {turn.source_ref}" if turn.source_ref else "")
                            for turn in visible["turns"]
                        )
                    if "derivatives" in visible:
                        lines.append(f"Derivatives: {len(visible['derivatives'])}")
                        lines.extend(
                            f"{item.derivative_id} | {item.kind} | sources={','.join(item.source_turn_ids)} | {item.content}"
                            for item in visible["derivatives"]
                        )
                    if "events" in visible:
                        lines.extend(
                            f"Event {event.event_id} | {event.action} | {event.detail}"
                            for event in visible["events"]
                        )
                    return CommandResult(True, "\n".join(lines))

                lines = [
                    f"Interview: {record.interview_id}",
                    f"Case: {record.case_id}",
                    f"Purpose: {record.purpose}",
                    f"State: {record.state}",
                    f"Participants: {', '.join(record.participants)}",
                    f"Turns: {len(record.turns)}",
                    f"Roles: {', '.join(f'{person}={role}' for person, role in record.participant_roles) or 'not assigned'}",
                    f"Derivatives: {len(record.derivatives)}",
                ]
                lines.extend(
                    f"{turn.turn_id} | {turn.speaker_ref} | {turn.kind} | {turn.content}" + (f" | source: {turn.source_ref}" if turn.source_ref else "")
                    for turn in record.turns
                )
                lines.extend(
                    f"{item.derivative_id} | {item.kind} | sources={','.join(item.source_turn_ids)} | {item.content}"
                    for item in record.derivatives
                )
                lines.extend(
                    f"Event {event.event_id} | {event.action} | {event.detail}"
                    for event in record.events
                )
                return CommandResult(True, "\n".join(lines))

            if action in {"start", "pause", "resume", "complete"}:
                target = {
                    "start": "ACTIVE", "pause": "PAUSED",
                    "resume": "ACTIVE", "complete": "COMPLETED",
                }[action]
                tick = self._advance_interview_tick()
                updated = change_state(
                    record, state=target, actor="player", tick=tick,
                    event_id=f"{interview_id}:{target.lower()}:{tick}",
                )
                if self.interview_store is not None:
                    self.interview_store.save(updated)
                else:
                    self._interviews[interview_id] = updated
                return CommandResult(True, f"Interview {interview_id} is now {target}.")

            if action == "role":
                _, _, person_ref, role = arguments
                tick = self._advance_interview_tick()
                updated = assign_participant_role(
                    record, person_ref=person_ref, role=role, actor="player",
                    tick=tick, event_id=f"{interview_id}:role:{tick}",
                )
                if self.interview_store is not None:
                    self.interview_store.save(updated)
                else:
                    self._interviews[interview_id] = updated
                return CommandResult(True, f"Recorded {role} role for {person_ref}.")

            if action == "notice":
                _, _, recipient_ref, status, authority_ref, notice = arguments
                tick = self._advance_interview_tick()
                updated = record_notice(
                    record, notice=notice, recipient_ref=recipient_ref,
                    authority_ref=authority_ref, actor="player", tick=tick,
                    event_id=f"{interview_id}:notice:{tick}", status=status,
                )
                if self.interview_store is not None:
                    self.interview_store.save(updated)
                else:
                    self._interviews[interview_id] = updated
                return CommandResult(True, f"Recorded {status} notice for {recipient_ref}.")

            if action in {"derivative", "translation"}:
                if action == "derivative":
                    _, _, derivative_id, kind, source_ids, content = arguments
                    source_language = target_language = None
                else:
                    _, _, derivative_id, source_ids, source_language, target_language, content = arguments
                    kind = "TRANSLATION"
                tick = self._advance_interview_tick()
                updated = record_derivative(
                    record, derivative_id=derivative_id, kind=kind,
                    content=content, source_turn_ids=tuple(source_ids.split(",")),
                    actor="player", tick=tick,
                    source_language=source_language, target_language=target_language,
                )
                if self.interview_store is not None:
                    self.interview_store.save(updated)
                else:
                    self._interviews[interview_id] = updated
                return CommandResult(True, f"Recorded {kind} derivative {derivative_id}.")

            if action == "dispute":
                _, _, dispute_id, target_ref, status, reason = arguments
                tick = self._advance_interview_tick()
                updated = record_dispute(
                    record, dispute_id=dispute_id, target_ref=target_ref,
                    reason=reason, status=status, actor="player", tick=tick,
                )
                if self.interview_store is not None:
                    self.interview_store.save(updated)
                else:
                    self._interviews[interview_id] = updated
                return CommandResult(True, f"Recorded {status} dispute {dispute_id}.")

            if action == "npc-turn":
                if self.npc_interview_responder is None:
                    return CommandResult(False, "NPC Director interview response is not connected.")
                if self.npc_source_authorizer is None:
                    return CommandResult(False, "NPC source authorization is not connected.")
                _, _, npc_ref, kind, question = arguments
                if not npc_ref.startswith("npc:"):
                    return CommandResult(False, "NPC speaker must use an npc: reference.")
                tick = self._advance_interview_tick()
                try:
                    known_facts = ()
                    if self.npc_interview_context_provider is not None:
                        supplied_facts = self.npc_interview_context_provider(npc_ref, tick)
                        if not isinstance(supplied_facts, (tuple, list)):
                            return CommandResult(False, "NPC known information could not be verified.")
                        known_facts = tuple(
                            item for item in supplied_facts if isinstance(item, dict)
                        )
                    prompt = NPCInterviewPrompt(
                        interview_id=record.interview_id,
                        state=record.state,
                        current_tick=tick,
                        known_facts=known_facts,
                    )
                    response = self.npc_interview_responder(
                        prompt, npc_ref, kind, question, tick
                    )
                    if not isinstance(response, dict):
                        return CommandResult(False, "NPC Director returned no usable interview response.")
                    response_kind = response.get("kind", kind)
                    source_ref = response.get("source_ref")
                    known_source_refs = response.get("known_source_refs", ())
                    if response_kind == "NON_ANSWER":
                        if source_ref is not None or known_source_refs not in ((), [], set(), frozenset()):
                            return CommandResult(False, "NPC non-answer must not claim a supporting source.")
                    else:
                        if (not isinstance(source_ref, str) or not source_ref.strip()
                                or not isinstance(known_source_refs, (tuple, list, set, frozenset))
                                or not known_source_refs):
                            return CommandResult(False, "NPC response source knowledge could not be verified.")
                        for known_source_ref in known_source_refs:
                            if (not isinstance(known_source_ref, str) or not known_source_ref.strip()
                                    or self.npc_source_authorizer(npc_ref, known_source_ref, tick) is not True):
                                return CommandResult(False, "NPC response source knowledge could not be verified.")
                    updated = add_npc_turn(
                        record, turn_id=f"{interview_id}:turn:{len(record.turns) + 1}",
                        speaker_ref=npc_ref, kind=response_kind,
                        content=response.get("content"),
                        tick=tick,
                        source_ref=source_ref,
                        known_source_refs=known_source_refs,
                    )
                except InterviewError as exc:
                    return CommandResult(False, str(exc))
                except Exception:
                    return CommandResult(False, "NPC Director response was unavailable.")
                if self.interview_store is not None:
                    self.interview_store.save(updated)
                else:
                    self._interviews[interview_id] = updated
                return CommandResult(True, f"Recorded NPC {kind} in interview {interview_id}.")

            if action == "turn":
                _, _, speaker_ref, kind, exact_text = arguments
                tick = self._advance_interview_tick()
                updated = add_turn(
                    record, turn_id=f"{interview_id}:turn:{len(record.turns) + 1}",
                    speaker_ref=speaker_ref, kind=kind, content=exact_text, tick=tick,
                )
                if self.interview_store is not None:
                    self.interview_store.save(updated)
                else:
                    self._interviews[interview_id] = updated
                return CommandResult(True, f"Recorded {kind} in interview {interview_id}.")

            return CommandResult(False, "Unsupported interview action.")
        except PermissionError:
            return CommandResult(False, "Access denied.")
        except (InterviewError, KernelError) as exc:
            return CommandResult(False, str(exc))
        except Exception:
            return CommandResult(False, "Interview storage is unavailable. Check the interview record before retrying.")

    def _notify_bp41_custody_event(self, event_code: str, idempotency_scope: str, due_tick: int, world_tick: int) -> bool:
        mailbox = getattr(self, "bp41_mailbox", None)
        notify = getattr(mailbox, "notify_completed_event", None)
        if not callable(notify):
            return False
        digest = hashlib.sha256(
            f"saltwater:bp26:bp41:{event_code}:{idempotency_scope}:{due_tick}".encode("utf-8")
        ).digest()
        event_id = int.from_bytes(digest[:8], "big") & 0x7FFFFFFFFFFFFFFF
        if event_id == 0:
            event_id = 1
        work = SimpleNamespace(
            event_code=event_code,
            event_id=event_id,
            due_tick=due_tick,
        )
        try:
            notify(work, world_tick, actor_ref="npc-director:main")
            return True
        except Exception:
            # The durable BP26 escalation remains authoritative. The same
            # deterministic BP41 event is retried on the next canonical tick.
            return False

    def _process_bp26_safeguarding_escalations(self, tick: int) -> None:
        """Persist one NPC-supervisor escalation when an open safeguarding review becomes overdue.

        The canonical custody episode is updated before the next command reads it.
        """
        for record in self._bp26_values():
            if record.status not in {"HELD", "TRANSFER_PENDING"}:
                continue
            updated = record
            for safeguarding in tuple(updated.control_records):
                if safeguarding.get("kind") != "SAFEGUARDING":
                    continue
                event_ref = safeguarding["reference"]
                reviews = [
                    item for item in updated.control_records
                    if item.get("kind") == "SAFEGUARDING_REVIEW"
                    and item.get("value", {}).get("event_ref") == event_ref
                ]
                if reviews and reviews[-1]["value"].get("decision") == "CLOSE":
                    continue
                due_tick = (
                    reviews[-1]["value"].get("next_review_due_tick")
                    if reviews else safeguarding["value"].get("review_due_tick")
                )
                if due_tick is None or tick < due_tick:
                    continue
                escalation_ref = f"{event_ref}:{due_tick}"
                if any(
                    item.get("kind") == "SAFEGUARDING_ESCALATION"
                    and item.get("reference") == escalation_ref
                    for item in updated.control_records
                ):
                    continue
                updated = record_control(
                    updated, control_kind="SAFEGUARDING_ESCALATION",
                    payload={
                        "escalation_ref": escalation_ref,
                        "event_ref": event_ref,
                        "actor_ref": "npc-director:safeguarding-supervisor",
                        "escalated_tick": tick, "due_tick": due_tick,
                        "reason_ref": "safeguarding-review-overdue",
                    },
                    actor_ref="npc-director:safeguarding-supervisor", tick=tick,
                    event_id=f"{updated.custody_id}:safeguarding-escalation:{event_ref}:{due_tick}",
                )
            # Detention review and expiry are also owned by the canonical tick.
            # Only the latest authority snapshot for each reference may transition.
            for authority in tuple(updated.control_records):
                if authority.get("kind") != "AUTHORITY":
                    continue
                value = authority.get("value", {})
                authority_ref = value.get("authority_ref")
                latest = next((
                    item for item in reversed(updated.control_records)
                    if item.get("kind") == "AUTHORITY"
                    and item.get("reference") == authority_ref
                ), None)
                if latest is not authority:
                    continue
                status = value.get("status")
                expiry_tick = value.get("expiry_tick")
                next_status = None
                if status in {"ACTIVE", "REVIEW_DUE"} and expiry_tick is not None and tick >= expiry_tick:
                    next_status = "EXPIRED"
                elif status == "ACTIVE" and tick >= value.get("review_due_tick", tick + 1):
                    next_status = "REVIEW_DUE"
                if next_status is None:
                    continue
                payload = dict(value)
                payload["status"] = next_status
                updated = record_control(
                    updated, control_kind="AUTHORITY", payload=payload,
                    actor_ref="npc-director:detention-supervisor", tick=tick,
                    event_id=f"{updated.custody_id}:authority-schedule:{authority_ref}:{next_status}:{tick}",
                )
            if updated is not record:
                self._bp26_save(updated)

            # BP41 notifications are derived from durable BP26 control records.
            # The BP41 event id is deterministic, so a failed send can be retried
            # on later ticks without creating duplicate mailbox entries.
            notified_escalations = set()
            notified_authorities = set()
            for control in tuple(updated.control_records):
                if control.get("kind") == "SAFEGUARDING_ESCALATION":
                    value = control.get("value", {})
                    escalation_ref = value.get("escalation_ref")
                    if not escalation_ref or escalation_ref in notified_escalations:
                        continue
                    notified_escalations.add(escalation_ref)
                    self._notify_bp41_custody_event(
                        "CUSTODY_SAFEGUARDING_ESCALATED",
                        f"{updated.custody_id}:{escalation_ref}",
                        value.get("due_tick", tick), tick,
                    )
                elif control.get("kind") == "AUTHORITY":
                    value = control.get("value", {})
                    authority_ref = value.get("authority_ref")
                    if not authority_ref or authority_ref in notified_authorities:
                        continue
                    latest = next((
                        item for item in reversed(updated.control_records)
                        if item.get("kind") == "AUTHORITY"
                        and item.get("reference") == authority_ref
                    ), None)
                    if latest is not control:
                        continue
                    notified_authorities.add(authority_ref)
                    status = value.get("status")
                    if status == "REVIEW_DUE":
                        self._notify_bp41_custody_event(
                            "CUSTODY_AUTHORITY_REVIEW_DUE",
                            f"{updated.custody_id}:{authority_ref}:review",
                            value.get("review_due_tick", tick), tick,
                        )
                    elif status == "EXPIRED":
                        self._notify_bp41_custody_event(
                            "CUSTODY_AUTHORITY_EXPIRED",
                            f"{updated.custody_id}:{authority_ref}:expiry",
                            value.get("expiry_tick", tick), tick,
                        )

    def _advance_interview_tick(self) -> int:
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            raise KernelError("Start active play before changing a record.")
        tick = self.kernel.advance_tick().world_tick
        try:
            self._process_bp26_safeguarding_escalations(tick)
        except Exception as exc:
            raise KernelError("BP26 custody review or safeguarding scheduler could not be persisted; the action was stopped.") from exc
        return tick

    def _help(self) -> CommandResult:
        return CommandResult(True, HELP.rstrip())

    def _status(self) -> CommandResult:
        state = self.kernel.status()
        return CommandResult(
            True,
            "\n".join((
                f"Runtime: {state.lifecycle.value}",
                f"Player present: {'yes' if state.player_present else 'no'}",
                f"World tick: {state.world_tick}",
                f"Calendar: day {state.calendar_day}, minute {state.minute_of_day}",
            )),
        )

    def _profile(self) -> CommandResult:
        p = self.profile
        return CommandResult(
            True,
            "\n".join((
                f"Player: {p.display_name}",
                f"Player ID: {p.player_id}",
                f"Career: {p.career_stage}",
                f"Officer person ID: {p.officer_person_id if p.officer_person_id is not None else 'not assigned'}",
                f"Career ID: {p.career_id or 'not started'}",
            )),
        )


    def _recruit(self) -> CommandResult:
        if self.recruitment is None:
            return CommandResult(False, "Recruitment service is not connected.")
        try:
            player_id = UUID(self.profile.player_id)
            intake_id = self.recruitment.request_intake(
                player_id, self.profile.display_name,
                f"recruit-request:{player_id}",
            )
        except (ValueError, RecruitmentError) as exc:
            return CommandResult(False, "Recruit request unavailable.")
        return CommandResult(
            True,
            f"Recruit intake {intake_id} is pending. No police appointment or career is active yet.",
        )

    def _career(self) -> CommandResult:
        if self.recruitment is None:
            return CommandResult(False, "Recruitment service is not connected.")
        try:
            player_id = UUID(self.profile.player_id)
            records = self.recruitment.status(player_id)
        except (ValueError, RecruitmentError) as exc:
            return CommandResult(False, "Career status unavailable.")
        if not records:
            return CommandResult(True, "No recruit intake or police career has been recorded.")
        lines = []
        for item in records:
            lines.append(
                f"Intake: {item.intake_status} (requested tick {item.requested_tick})"
            )
            if item.career_id is None:
                lines.append("Career: not active; appointment outcome is pending")
            else:
                lines.append(
                    f"Career: {item.career_stage}/{item.career_status}; "
                    f"service {item.service_number}; standing {item.service_standing}"
                )
        return CommandResult(True, "\n".join(lines))

    def _start(self) -> CommandResult:
        state = self.kernel.status()
        if state.lifecycle == Lifecycle.PAUSED:
            return CommandResult(False, "Simulation is paused. Use resume to continue.")
        if state.lifecycle == Lifecycle.STOPPED:
            # Re-entry is explicit: move through READY first. This does not
            # restore player presence or advance time; the RUNNING transition
            # below is the only operation that makes the player present.
            self.kernel.transition(Lifecycle.READY, player_present=False)
            state = self.kernel.status()
        state = self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        return CommandResult(True, f"Active play started at world tick {state.world_tick}.")

    def _pause(self) -> CommandResult:
        self.kernel.transition(Lifecycle.PAUSED, player_present=True)
        return CommandResult(True, "Simulation paused. World time is frozen.")

    def _resume(self) -> CommandResult:
        state = self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        return CommandResult(True, f"Simulation resumed at world tick {state.world_tick}.")

    def _quit(self) -> CommandResult:
        state = self.kernel.status()
        if state.lifecycle == Lifecycle.STOPPED:
            return CommandResult(True, "Game is already stopped.", quit_requested=True)
        self.kernel.transition(Lifecycle.STOPPED, player_present=False)
        return CommandResult(True, "Game closed. Player absent; world time is frozen.", quit_requested=True)
