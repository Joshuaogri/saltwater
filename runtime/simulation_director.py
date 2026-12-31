"""One shared coordinator for all routine Saltwater NPC activity.

BP-35 event work and BP-37 recurring/tick schedules remain distinct durable
queues with different purposes. The Simulation Director is their single
runtime coordinator; blueprint handlers retain domain ownership and truth.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING, Any

from runtime.kernel import Lifecycle, RuntimeKernel
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActor, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)

if TYPE_CHECKING:
    from runtime.event_engine import DispatchResult, EventEngine
    from runtime.scheduling import TickScheduler


class SimulationDirectorError(RuntimeError):
    """A Director configuration or execution request is invalid."""


@dataclass(frozen=True, slots=True)
class DirectorCycleResult:
    world_tick: int
    event_results: tuple[object, ...]
    schedules_dispatched: int
    schedule_results: tuple[bool, ...]
    runtime_running: bool
    incident_supervision_result: object | None = None
    investigation_supervision_result: object | None = None
    academy_recruitment_supervision_result: object | None = None
    civilian_employment_supervision_result: object | None = None
    civilian_roster_supervision_result: object | None = None
    npc_action_supervision_result: object | None = None
    crime_generation_supervision_result: object | None = None
    business_lifecycle_supervision_result: object | None = None
    supervision_errors: tuple[str, ...] = ()
    event_errors: tuple[str, ...] = ()

    @property
    def activities_dispatched(self) -> int:
        return len(self.event_results) + self.schedules_dispatched


class SimulationDirector:
    """Coordinate bounded NPC work across all registered blueprint handlers.

    The Director never advances time, invents NPCs, or writes domain outcomes.
    The kernel owns time/lifecycle; BP-35/BP-37 own durable work eligibility;
    each blueprint handler owns its domain validation and atomic outcome.
    """

    def __init__(
        self,
        kernel: RuntimeKernel,
        scheduler: TickScheduler,
        event_engine: EventEngine | None = None,
        *,
        max_schedules_per_cycle: int = 1,
        max_events_per_cycle: int = 1,
        game_access_policy: GameAccessPolicy | None = None,
        director_actor: GameActor | None = None,
        game_access_audit: InMemoryGameAccessAudit | None = None,
        incident_supervisor: object | None = None,
        investigation_supervisor: object | None = None,
        academy_recruitment_supervisor: object | None = None,
        civilian_employment_supervisor: object | None = None,
        civilian_roster_supervisor: object | None = None,
        npc_action_supervisor: object | None = None,
        crime_generation_supervisor: object | None = None,
        business_lifecycle_supervisor: object | None = None,
        bp41_mailbox: Any | None = None,
        bp41_reports: Any | None = None,
    ) -> None:
        if not callable(getattr(kernel, "status", None)):
            raise TypeError("kernel must expose the canonical runtime status interface")
        if scheduler is None or scheduler.kernel is not kernel:
            raise SimulationDirectorError("scheduler must use the canonical runtime kernel")
        if event_engine is not None and event_engine.kernel is not kernel:
            raise SimulationDirectorError("event engine must use the canonical runtime kernel")
        for name, value in (
            ("max_schedules_per_cycle", max_schedules_per_cycle),
            ("max_events_per_cycle", max_events_per_cycle),
        ):
            if type(value) is not int or not 0 <= value <= 100:
                raise SimulationDirectorError(f"{name} must be an integer from 0 to 100")
        if max_schedules_per_cycle + max_events_per_cycle == 0:
            raise SimulationDirectorError("at least one activity budget must be positive")
        self.kernel = kernel
        self.scheduler = scheduler
        self.event_engine = event_engine
        if incident_supervisor is not None and not callable(
            getattr(incident_supervisor, "run_cycle", None)
        ):
            raise SimulationDirectorError(
                "incident_supervisor must provide run_cycle(world_tick=...)"
            )
        if investigation_supervisor is not None and not callable(getattr(investigation_supervisor, "run_cycle", None)):
            raise SimulationDirectorError("investigation_supervisor must provide run_cycle(world_tick=...)")
        if academy_recruitment_supervisor is not None and not callable(
            getattr(academy_recruitment_supervisor, "run_cycle", None)
        ):
            raise SimulationDirectorError(
                "academy_recruitment_supervisor must provide run_cycle(world_tick=...)"
            )
        self.incident_supervisor = incident_supervisor
        self.investigation_supervisor = investigation_supervisor
        self.academy_recruitment_supervisor = academy_recruitment_supervisor
        if civilian_employment_supervisor is not None and not callable(
            getattr(civilian_employment_supervisor, "run_cycle", None)
        ):
            raise SimulationDirectorError(
                "civilian_employment_supervisor must provide run_cycle(world_tick=...)"
            )
        self.civilian_employment_supervisor = civilian_employment_supervisor
        if civilian_roster_supervisor is not None and not callable(
            getattr(civilian_roster_supervisor, "run_cycle", None)
        ):
            raise SimulationDirectorError(
                "civilian_roster_supervisor must provide run_cycle(world_tick=...)"
            )
        self.civilian_roster_supervisor = civilian_roster_supervisor
        if npc_action_supervisor is not None and not callable(getattr(npc_action_supervisor, "run_cycle", None)):
            raise SimulationDirectorError("npc_action_supervisor must provide run_cycle(world_tick=...)")
        if npc_action_supervisor is not None and getattr(npc_action_supervisor, "event_engine", None) is not event_engine:
            raise SimulationDirectorError("NPC action supervisor must use the Director's canonical event engine")
        self.npc_action_supervisor = npc_action_supervisor
        if crime_generation_supervisor is not None and not callable(
            getattr(crime_generation_supervisor, "run_cycle", None)
        ):
            raise SimulationDirectorError(
                "crime_generation_supervisor must provide run_cycle(world_tick=...)"
            )
        self.crime_generation_supervisor = crime_generation_supervisor
        if business_lifecycle_supervisor is not None and not callable(
            getattr(business_lifecycle_supervisor, "run_cycle", None)
        ):
            raise SimulationDirectorError(
                "business_lifecycle_supervisor must provide run_cycle(world_tick=...)"
            )
        self.business_lifecycle_supervisor = business_lifecycle_supervisor
        if bp41_mailbox is not None and not callable(getattr(bp41_mailbox, "receive_from_npc", None)):
            raise SimulationDirectorError("bp41_mailbox must expose receive_from_npc")
        self.bp41_mailbox = bp41_mailbox
        if bp41_reports is not None and not all(callable(getattr(bp41_reports, name, None))
                                                for name in ("issue_report", "list_reports", "get_report")):
            raise SimulationDirectorError("bp41_reports must expose authorised report operations")
        self.bp41_reports = bp41_reports
        self.max_schedules_per_cycle = max_schedules_per_cycle
        self.max_events_per_cycle = max_events_per_cycle
        if (game_access_policy is None) != (director_actor is None):
            raise SimulationDirectorError(
                "BP42 game access policy and Director actor must be supplied together"
            )
        if director_actor is not None and director_actor.kind != GameActorKind.NPC_DIRECTOR:
            raise SimulationDirectorError("the shared Simulation Director requires an NPC Director actor")
        self.game_access_audit = game_access_audit or InMemoryGameAccessAudit()
        self.director_actor = director_actor or GameActor(
            "npc-director:main", GameActorKind.NPC_DIRECTOR
        )
        self.game_access_policy = game_access_policy or GameAccessPolicy(
            (
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "crime_classification:*",
                    "npc_classification",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "write",
                    "crime_classification:*",
                    "npc_classification",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.act",
                    "npc/simulation/activity",
                    "simulation_cycle",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.act",
                    "npc/simulation/patrol_input",
                    "simulation_cycle",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.act",
                    "npc/simulation/patrol_execute",
                    "simulation_cycle",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.act",
                    "npc/simulation/roster_plan",
                    "simulation_cycle",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.employment.process",
                    "npc/simulation/civilian_employment",
                    "simulation_cycle",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.business.lifecycle.persist",
                    "business:*",
                    "bp04_business_lifecycle",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.employment.roster",
                    "employment:*",
                    "bp33_civilian_roster",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.employment.assign",
                    "person:*",
                    "bp33_civilian_hiring",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.employment.assign",
                    "employer:*",
                    "bp33_civilian_hiring",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.employment.persist",
                    "employment:*",
                    "bp33_civilian_hiring",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.employment.persist",
                    "requisition:*",
                    "bp33_civilian_hiring",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "npc.employment.requisition.open",
                    "employer:*",
                    "bp33_staffing_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "deployment:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "unit:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "person:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "personnel:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "location:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "authority:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "coverage-plan:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "beat:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "unit-resource:*",
                    "npc_patrol_input",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "capability:*",
                    "npc_patrol_input",
                ),
                # Academy recruitment may discover only files carrying the
                # pending queue reference. It cannot list the Personnel File
                # collection or search arbitrary person references.
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "find",
                    "reference:academy-hr-queue:pending",
                    "canonical_record_lookup",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "academy.recruit.appoint",
                    "academy-application:*",
                    "academy_appointment",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "record:police_personnel:personnel.file:*/academy-queue/pending*",
                    "canonical_record_read",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read_field",
                    "record:police_personnel:personnel.file:*/academy-queue/pending*",
                    "canonical_record_field",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "correct",
                    "record:police_personnel:personnel.file:*/academy-queue/pending*",
                    "canonical_record_correct",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "source:recruitment-application",
                    "canonical_record_source",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "reference:person:*",
                    "canonical_record_reference",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "reference:academy-application:*",
                    "canonical_record_reference",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "reference:academy-hr-queue:pending",
                    "canonical_record_reference",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "bp11.emergency_override.review",
                    "bp11/emergency_override/*",
                    "post_event_review",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "bp41.message.deliver",
                    "mailbox:*",
                    "npc_message_delivery",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "bp41.notification.deliver",
                    "notifications:*",
                    "event_notification",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.issue",
                    "*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.list",
                    "reports:all",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.read",
                    "report:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.history",
                    "*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "incident:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp12:incident:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "case:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "chief-term:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp05:chief-term:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp16-task-overdue:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "deployment:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp10:deployment:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "field-activity:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "command-handover:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "custody:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp26:custody:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp30:command-handover:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "event:*",
                    "report_access",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "incident:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp12:incident:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "case:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "chief-term:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp05:chief-term:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp16-task-overdue:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "deployment:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp10:deployment:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "field-activity:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "command-handover:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "custody:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp26:custody:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "bp30:command-handover:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "report.source.read",
                    "event:*",
                    "report_generation",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "create",
                    "record-set:bp41:report_snapshot",
                    "canonical_record_create",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "create",
                    "record-set:bp41:notification_delivery",
                    "canonical_record_create",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "list",
                    "record-set:bp41:notification_delivery",
                    "canonical_record_list",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "record:bp41:notification_delivery:*",
                    "canonical_record_read",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "list",
                    "record-set:bp41:report_snapshot",
                    "canonical_record_list",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "record:bp41:report_snapshot:*",
                    "canonical_record_read",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "source:report:*",
                    "canonical_record_source",
                ),
                # BP19 may project only the NPC's existing BP03 knowledge and
                # exact BP20 observation records. These grants do not permit
                # the Director to write knowledge or read other BP38 domains.
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "social_context.person_knowledge.read",
                    "person:*",
                    "npc_knowledge_projection",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "BP20:*",
                    "npc_knowledge_projection:information",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "source:*",
                    "npc_knowledge_projection:source",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "event:*",
                    "npc_knowledge_projection:source",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "person:*",
                    "npc_knowledge_projection:source_person",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "find",
                    "reference:bp20:surveillance:*",
                    "canonical_record_lookup",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "record:investigations:surveillance.operation:*",
                    "canonical_record_read",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "source:*",
                    "canonical_record_source",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read_field",
                    "record:investigations:surveillance.operation:*/field/*",
                    "canonical_record_field",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "reference:*",
                    "canonical_record_reference",
                ),
                # BP26 custody occupancy and handover review are read-only
                # NPC Director responsibilities. Player writes remain BP36/BP42
                # session-authorized through the durable BP38 record store.
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "list",
                    "record-set:custody:custody.episode",
                    "canonical_record_list",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "record:custody:custody.episode:*",
                    "canonical_record_read",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read_field",
                    "record:custody:custody.episode:*/field/*",
                    "canonical_record_field",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "find",
                    "reference:bp26:custody:*",
                    "canonical_record_lookup",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "list",
                    "record-set:custody:custody.handover_offer",
                    "canonical_record_list",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "record:custody:custody.handover_offer:*",
                    "canonical_record_read",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read_field",
                    "record:custody:custody.handover_offer:*/field/*",
                    "canonical_record_field",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "find",
                    "reference:bp26:handover:*",
                    "canonical_record_lookup",
                ),
                # BP26 may consume only the owner-backed BP29 execution
                # snapshot needed to validate a corrections transfer.
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "find",
                    "reference:bp29:sentence-execution:*",
                    "canonical_record_lookup",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read",
                    "record:corrections:sentence.execution:*",
                    "canonical_record_read",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "read_field",
                    "record:corrections:sentence.execution:*/field/*",
                    "canonical_record_field",
                ),
                GameGrant(
                    GameActorKind.NPC_DIRECTOR,
                    "list",
                    "record-set:corrections:sentence.execution",
                    "canonical_record_list",
                ),
            ),
            self.game_access_audit,
            policy_version="bp42-director-baseline-6",
        )

    def deliver_player_message(self, sender_person_ref: str, subject: str, body: str):
        """Deliver a real NPC-authored message under BP42 Director authority."""
        if self.bp41_mailbox is None:
            raise SimulationDirectorError("BP41 mailbox is not connected")
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            raise SimulationDirectorError("NPC message delivery is paused while the player is absent or runtime is stopped")
        self.game_access_policy.require(
            self.director_actor,
            action="bp41.message.deliver",
            resource="mailbox:player",
            purpose="npc_message_delivery",
        )
        return self.bp41_mailbox.receive_from_npc(
            sender_person_ref, subject, body, actor_ref=self.director_actor.ref
        )

    def issue_report_snapshot(self, *, authorize, redact, **report_fields):
        """Issue a redacted BP41 report through the Director's bounded report policy."""
        if self.bp41_reports is None:
            raise SimulationDirectorError("BP41 report service is not configured")
        actor_ref = self.director_actor.ref
        try:
            self.game_access_policy.require(
                self.director_actor,
                action="report.issue",
                resource=report_fields.get("scope", ""),
                purpose="report_generation",
            )
            return self.bp41_reports.issue_report(
                **report_fields, actor_ref=actor_ref,
                authorize=authorize, redact=redact,
            )
        except Exception as exc:
            raise SimulationDirectorError("BP41 report issue was denied or unavailable") from exc

    def deliver_completed_event_notification(self, work, world_tick, receipt) -> None:
        """Persist an allow-listed event alert before its event work is committed."""
        if self.bp41_mailbox is None:
            raise SimulationDirectorError("BP41 mailbox is not connected")
        if not self.bp41_mailbox.supports_completed_event(work):
            return
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            raise SimulationDirectorError("event notification is paused while the player is absent or runtime is stopped")
        self.game_access_policy.require(
            self.director_actor,
            action="bp41.notification.deliver",
            resource=f"notifications:event:{work.event_id}",
            purpose="event_notification",
        )
        self.bp41_mailbox.notify_completed_event(
            work, world_tick, actor_ref=self.director_actor.ref
        )

    def run_cycle(self) -> DirectorCycleResult:
        """Run a bounded batch at the current committed tick; never advance time."""
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            return DirectorCycleResult(
                world_tick=state.world_tick,
                event_results=(),
                schedules_dispatched=0,
                schedule_results=(),
                runtime_running=False,
            )

        # BP42 authorizes the shared NPC Director at the execution boundary.
        # This grants no police-command power and does not bypass domain handlers.
        self.game_access_policy.require(
            self.director_actor,
            action="npc.act",
            resource="npc/simulation/activity",
            purpose="simulation_cycle",
        )

        supervision_errors = []

        def supervise(name, operation):
            try:
                return operation()
            except Exception as exc:
                # Each supervisor owns its own durable domain writes. A failed
                # supervisor is reported without aborting unrelated game work.
                supervision_errors.append(f"{name}:{type(exc).__name__}")
                return None

        crime_generation_supervision_result = (
            supervise("crime_generation", lambda: self.crime_generation_supervisor.run_cycle(
                world_tick=state.world_tick
            )) if self.crime_generation_supervisor is not None else None
        )
        incident_supervision_result = (
            supervise("incident", lambda: self.incident_supervisor.run_cycle(
                world_tick=state.world_tick
            )) if self.incident_supervisor is not None else None
        )
        investigation_supervision_result = (
            supervise("investigation", lambda: self.investigation_supervisor.run_cycle(
                world_tick=state.world_tick
            )) if self.investigation_supervisor is not None else None
        )
        academy_recruitment_supervision_result = (
            supervise("academy_recruitment", lambda: self.academy_recruitment_supervisor.run_cycle(
                world_tick=state.world_tick
            )) if self.academy_recruitment_supervisor is not None else None
        )
        civilian_employment_supervision_result = (
            supervise("civilian_employment", lambda: (
                self.game_access_policy.require(
                    self.director_actor,
                    action="npc.employment.process",
                    resource="npc/simulation/civilian_employment",
                    purpose="simulation_cycle",
                ),
                self.civilian_employment_supervisor.run_cycle(
                    world_tick=state.world_tick
                ),
            )[1]) if self.civilian_employment_supervisor is not None else None
        )
        civilian_roster_supervision_result = (
            supervise("civilian_roster", lambda: (
                self.game_access_policy.require(
                    self.director_actor,
                    action="npc.employment.process",
                    resource="npc/simulation/civilian_employment",
                    purpose="simulation_cycle",
                ),
                self.civilian_roster_supervisor.run_cycle(
                    world_tick=state.world_tick
                ),
            )[1]) if self.civilian_roster_supervisor is not None else None
        )
        business_lifecycle_supervision_result = (
            supervise("business_lifecycle", lambda: (
                self.game_access_policy.require(
                    self.director_actor,
                    action="npc.business.lifecycle.persist",
                    resource="business:*",
                    purpose="bp04_business_lifecycle",
                ),
                self.business_lifecycle_supervisor.run_cycle(
                    world_tick=state.world_tick
                ),
            )[1]) if self.business_lifecycle_supervisor is not None else None
        )
        npc_action_supervision_result = (
            supervise("npc_action", lambda: (
                self.game_access_policy.require(
                    self.director_actor,
                    action="npc.act",
                    resource="npc/simulation/activity",
                    purpose="simulation_cycle",
                ),
                self.npc_action_supervisor.run_cycle(
                    world_tick=state.world_tick
                ),
            )[1]) if self.npc_action_supervisor is not None else None
        )

        event_results = []
        event_errors = []
        schedules_dispatched = 0
        schedule_results = []

        # Both work types receive an independent bounded budget each cycle.
        # This prevents a busy event queue from starving recurring NPC duties,
        # and prevents recurring schedules from starving one-off event work.
        if self.event_engine is not None:
            for _ in range(self.max_events_per_cycle):
                state = self.kernel.status()
                if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
                    break
                try:
                    result = self.event_engine.dispatch_one()
                except Exception as exc:
                    event_errors.append(type(exc).__name__)
                    break
                if result is None:
                    break
                event_results.append(result)

        for _ in range(self.max_schedules_per_cycle):
            state = self.kernel.status()
            if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
                break
            if not self.scheduler.dispatch_one():
                break
            schedules_dispatched += 1
            succeeded = self.scheduler.last_dispatch_succeeded is True
            schedule_results.append(succeeded)
            # A failed owner task ends this bounded batch. The coordinator can
            # then isolate that task and continue with unrelated due work.
            if not succeeded:
                break

        final_state = self.kernel.status()
        return DirectorCycleResult(
            world_tick=final_state.world_tick,
            event_results=tuple(event_results),
            schedules_dispatched=schedules_dispatched,
            schedule_results=tuple(schedule_results),
            runtime_running=(
                final_state.lifecycle == Lifecycle.RUNNING and final_state.player_present
            ),
            incident_supervision_result=incident_supervision_result,
            investigation_supervision_result=investigation_supervision_result,
            academy_recruitment_supervision_result=academy_recruitment_supervision_result,
            civilian_employment_supervision_result=civilian_employment_supervision_result,
            civilian_roster_supervision_result=civilian_roster_supervision_result,
            npc_action_supervision_result=npc_action_supervision_result,
            crime_generation_supervision_result=crime_generation_supervision_result,
            business_lifecycle_supervision_result=business_lifecycle_supervision_result,
            supervision_errors=tuple(supervision_errors),
            event_errors=tuple(event_errors),
        )
