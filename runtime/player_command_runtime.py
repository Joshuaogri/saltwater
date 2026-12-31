"""Authenticated PostgreSQL-backed player command execution (PKG-005).

The opaque session is the sole identity input. Player identity/profile/career are
resolved from immutable database records; command authorization is re-evaluated
by the existing gateway for every command.
"""
from __future__ import annotations

from dataclasses import dataclass
import logging
from typing import Any, Callable

from runtime.application import (
    AuthorizedPlayerCommandGateway,
    bind_authorized_player_commands,
    create_postgres_player_application,
)
from runtime.player_interface import CommandResult, PlayerProfile, PlayerCommandInterface
from runtime.kernel import PostgresRuntimeStore, RuntimeKernel
from runtime.bp02_player_road_navigation import BP02PlayerRoadNavigation
from runtime.bp02_standalone_player_travel import (
    PostgresStandaloneRoadTravelReader,
    PostgresStandalonePlayerRoadTravelService,
)
from runtime.security import AuthorizationService, PrincipalKind, SessionVerifier
from runtime.bp04_lookup import BP04Lookup
from runtime.bp38_record_store import InMemoryRecordStore
from runtime.player_case_selection import InMemoryPlayerCaseSelectionStore
from runtime.bp44_change_control_postgres import PostgresBP44ControlRegister


logger = logging.getLogger(__name__)


def _authorize_registered_runtime_event(work: Any, spec: Any) -> bool:
    """Allow only exact registered owner-handler events; constrain BP03 NPC actors.

    The event queue is written through the role-gated PostgreSQL owner API.
    Each registered handler still revalidates its own domain facts and writes.
    BP03 NPC actions additionally require a canonical non-player person actor
    and the fixed NPC action catalogue source.
    """
    if not all((
        getattr(work, "owner_domain", None) == getattr(spec, "owner_domain", None),
        getattr(work, "handler_key", None) == getattr(spec, "handler_key", None),
        getattr(work, "handler_version", None) == getattr(spec, "handler_version", None),
        getattr(work, "event_code", None) in getattr(spec, "event_codes", ()),
        getattr(work, "schema_version", None) in getattr(spec, "schema_versions", ()),
    )):
        return False
    if getattr(work, "owner_domain", None) == "npc_actions":
        actor_ref = getattr(work, "actor_ref", None)
        if not isinstance(actor_ref, str):
            return False
        prefix, separator, raw_person_id = actor_ref.partition(":")
        return (
            getattr(work, "event_code", None) == "NPC_ACTION_REQUESTED"
            and getattr(work, "handler_key", None) == "npc.actions.execute"
            and getattr(work, "source_division", None) == "npc_action_catalogue"
            and prefix == "person" and separator == "" or False
        ) if False else (
            getattr(work, "event_code", None) == "NPC_ACTION_REQUESTED"
            and getattr(work, "handler_key", None) == "npc.actions.execute"
            and getattr(work, "source_division", None) == "npc_action_catalogue"
            and prefix == "person" and bool(separator)
            and raw_person_id.isdecimal() and int(raw_person_id) > 0
        )
    return True


class PlayerContextError(RuntimeError):
    """Authenticated principal has no single consistent player context."""


@dataclass(frozen=True, slots=True)
class ResolvedPlayerContext:
    profile: PlayerProfile
    person_id: int


class PostgresPlayerContextResolver:
    """Resolve one immutable player binding and its authoritative career view."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def resolve(self, principal_id, active_person_id: int) -> ResolvedPlayerContext:
        if active_person_id is None or not isinstance(active_person_id, int) or active_person_id <= 0:
            raise PlayerContextError("active player person is not bound to this session")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT b.player_id, b.person_id, p.person_id,
                               profile.display_name,
                               career.career_id, career.career_stage,
                               career.career_status, career.service_status
                        FROM sw_player.identity_binding b
                        JOIN sw_auth.principal p ON p.principal_id=b.principal_id
                        JOIN sw_player.profile profile ON profile.player_id=b.player_id
                        LEFT JOIN LATERAL (
                            SELECT c.career_id, c.career_stage, c.career_status,
                                   personnel.service_status
                            FROM sw_police.career_episode c
                            JOIN sw_police.personnel personnel
                              ON personnel.personnel_id=c.personnel_id
                            WHERE c.player_id=b.player_id
                            ORDER BY c.episode_no DESC, c.started_tick DESC, c.career_id
                            LIMIT 1
                        ) career ON TRUE
                        WHERE b.principal_id=%s
                        """,
                        (principal_id,),
                    )
                    rows = cur.fetchall()
        except Exception as exc:
            raise PlayerContextError("player context could not be resolved") from exc

        if len(rows) != 1:
            raise PlayerContextError("player identity binding is missing or ambiguous")
        (player_id, bound_person_id, principal_person_id, display_name,
         career_id, career_stage, career_status, service_status) = rows[0]
        if bound_person_id != active_person_id or principal_person_id != bound_person_id:
            raise PlayerContextError("session and immutable player identity do not match")
        if not display_name or not str(display_name).strip():
            raise PlayerContextError("authoritative player display name is invalid")

        if career_id is None:
            resolved_career_id = None
            resolved_stage = "not_started"
        else:
            resolved_career_id = str(career_id)
            if career_status == "ended" or service_status == "separated":
                resolved_stage = "former"
            else:
                resolved_stage = career_stage

        try:
            profile = PlayerProfile(
                player_id=str(player_id),
                display_name=str(display_name),
                officer_person_id=int(bound_person_id),
                career_id=resolved_career_id,
                career_stage=resolved_stage,
            )
        except (TypeError, ValueError) as exc:
            raise PlayerContextError("authoritative player profile is inconsistent") from exc
        return ResolvedPlayerContext(profile=profile, person_id=int(bound_person_id))


class PostgresPlayerCommandRuntime:
    """Single trusted in-process entry point for an authenticated player."""

    def __init__(
        self,
        connect: Callable[[], Any],
        verifier: SessionVerifier,
        authorization: AuthorizationService,
        bp04_lookup: BP04Lookup | None = None,
        hidden_truth_revealer: Callable[[str, str], str] | None = None,
        npc_investigation_proposal_provider: Callable[[int], Any] | None = None,
        npc_investigation_context_provider: Callable[[str, str, int], Any] | None = None,
        npc_investigation_task_action_provider: Callable[[int], Any] | None = None,
        npc_interview_responder: Callable[[Any, str, str, str, int], Any] | None = None,
        npc_source_authorizer: Callable[[str, str, int], bool] | None = None,
        allow_test_principals: bool = False,
        context_resolver: Any | None = None,
        case_selection_store: Any | None = None,
        bp14_crime_candidate_provider: Callable[[int], Any] | None = None,
        bp04_business_economy_signal_provider: Callable[..., Any] | None = None,
    ):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if type(allow_test_principals) is not bool:
            raise TypeError("allow_test_principals must be a boolean")
        if context_resolver is not None and not callable(getattr(context_resolver, "resolve", None)):
            raise TypeError("context_resolver must provide resolve(principal_id, active_person_id)")
        if allow_test_principals and context_resolver is None:
            raise ValueError("test principals require an explicit isolated test context resolver")
        if not callable(getattr(verifier, "verify", None)):
            raise TypeError("verifier must provide verify(credential)")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if hidden_truth_revealer is not None and not callable(hidden_truth_revealer):
            raise TypeError("hidden_truth_revealer must be a trusted callable")
        if case_selection_store is not None and any(
            not callable(getattr(case_selection_store, name, None))
            for name in ("get_selected", "select", "clear")
        ):
            raise TypeError("case_selection_store must provide get_selected, select and clear")
        if npc_interview_responder is not None and not callable(npc_interview_responder):
            raise TypeError("npc_interview_responder must be a trusted callable")
        if npc_source_authorizer is not None and not callable(npc_source_authorizer):
            raise TypeError("npc_source_authorizer must be a trusted BP42 source validator")
        if (npc_investigation_proposal_provider is None) != (npc_investigation_context_provider is None):
            raise TypeError("NPC Director proposal and context providers must be supplied together")
        if npc_investigation_proposal_provider is not None and not callable(npc_investigation_proposal_provider):
            raise TypeError("NPC Director proposal provider must be a trusted callable")
        if npc_investigation_context_provider is not None and not callable(npc_investigation_context_provider):
            raise TypeError("NPC Director context provider must be a trusted callable")
        if npc_investigation_task_action_provider is not None:
            if not callable(npc_investigation_task_action_provider):
                raise TypeError("NPC Director task-action provider must be a trusted callable")
            if npc_investigation_proposal_provider is None:
                raise TypeError("NPC Director task-action provider requires assignment and context providers")
        self._connect = connect
        # BP44 governance records persist through the restricted BP44 Neon role.
        # This service is server-side only and is not exposed as a player command.
        self.bp44_control = PostgresBP44ControlRegister(connect)
        self._verifier = verifier
        self._authorization = authorization
        self._bp04_lookup = bp04_lookup
        self._hidden_truth_revealer = hidden_truth_revealer
        # Case selection is session UI context, not world data. Reuse one store
        # across the fresh command application composed for each request.
        self._case_selection_store = (
            case_selection_store if case_selection_store is not None
            else InMemoryPlayerCaseSelectionStore()
        )
        if bp14_crime_candidate_provider is not None and not callable(bp14_crime_candidate_provider):
            raise TypeError("BP14 crime candidate provider must be callable")
        if bp04_business_economy_signal_provider is not None and not callable(bp04_business_economy_signal_provider):
            raise TypeError("BP04 business economy signal provider must be callable")
        self._bp14_crime_candidate_provider = bp14_crime_candidate_provider
        # Until a canonical business-economy signal source is configured, the
        # Director still runs the BP04 lifecycle supervisor as a safe no-op.
        self._bp04_business_economy_signal_provider = (
            bp04_business_economy_signal_provider or self._no_verified_business_economy_signal
        )
        self._npc_investigation_proposal_provider = npc_investigation_proposal_provider
        self._npc_investigation_context_provider = npc_investigation_context_provider
        self._npc_investigation_task_action_provider = npc_investigation_task_action_provider
        self._npc_interview_responder = npc_interview_responder
        self._npc_source_authorizer = npc_source_authorizer
        # BP32 is intentionally process-local until durable BP38/Neon writes are approved.
        # Reuse one store because a fresh command application is composed per HTTP request.
        self._bp32_training_record_store = InMemoryRecordStore()
        self._allow_test_principals = allow_test_principals
        self._resolver = context_resolver or PostgresPlayerContextResolver(connect)

    @staticmethod
    def _no_verified_business_economy_signal(*, world_tick: int):
        """Do not infer economic conditions from schedules or missing records."""
        return None

    def _bp04_business_command_connect(self):
        """Open the dedicated, least-privilege BP04 lifecycle writer role."""
        conn = self._connect()
        try:
            conn.execute("SET ROLE sw_game_command")
            return conn
        except Exception:
            conn.close()
            raise

    def _execute_standalone_player(self, credential: str, session, command_text: str) -> CommandResult:
        """Run pre-recruit commands without resolving or creating a canonical person."""
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT profile.player_id,profile.display_name,
                              profile.player_record_id,principal.person_id
                       FROM sw_auth.player_profile profile
                       JOIN sw_auth.principal principal
                         ON principal.principal_id=profile.principal_id
                       WHERE profile.principal_id=%s
                         AND principal.principal_kind='player'
                         AND principal.status='active'""",
                    (session.principal_id,),
                )
                row = cur.fetchone()
        if row is None or row[3] is not None or session.active_person_id is not None:
            return CommandResult(False, "Access denied.")
        player_id, display_name, player_record_id, _person_id = row
        profile = PlayerProfile(
            player_id=str(player_id), display_name=str(display_name),
            officer_person_id=None, career_id=None, career_stage="not_started",
        )
        kernel = RuntimeKernel(PostgresRuntimeStore(self._connect))
        navigation = BP02PlayerRoadNavigation.postgres(self._connect)
        travel = PostgresStandalonePlayerRoadTravelService(
            kernel=kernel, navigation=navigation,
            reader=PostgresStandaloneRoadTravelReader(self._connect, int(player_record_id)),
            player_record_id=int(player_record_id), player_id=str(player_id),
        )
        commands = PlayerCommandInterface(kernel, profile, road_navigation=navigation, road_travel=travel)
        gateway = AuthorizedPlayerCommandGateway(
            commands=commands, authorization=self._authorization,
            principal_id=session.principal_id, player_resource=f"player:{player_id}",
        )
        return gateway.execute(credential, command_text)

    def _get_bp04_lookup(self):
        """Lazily load archives only after the authorised command router dispatches."""
        if self._bp04_lookup is None:
            with self._connect() as conn:
                self._bp04_lookup = BP04Lookup(conn, connection_factory=self._connect)
        return self._bp04_lookup

    def execute(self, credential: str, command_text: str) -> CommandResult:
        """Resolve the session identity, then authorize and dispatch one command."""
        if not isinstance(credential, str) or not credential:
            return CommandResult(False, "Access denied.")
        try:
            session = self._verifier.verify(credential)
            if session is None or not (
                session.principal_kind == PrincipalKind.PLAYER
                or (self._allow_test_principals and session.principal_kind == PrincipalKind.TEST)
            ):
                return CommandResult(False, "Access denied.")
            if session.principal_kind == PrincipalKind.PLAYER and session.active_person_id is None:
                return self._execute_standalone_player(credential, session, command_text)
            context = self._resolver.resolve(
                session.principal_id, session.active_person_id
            )
            player_actor_ref = f"player:{context.profile.player_id}"

            # Reuse the credential that authenticated this exact HTTP command.
            # This composes BP36/BP38 player record access, BP41 mailbox access
            # and BP12 incident referrals without storing or minting another
            # credential. The callback is session-scoped and fails closed for
            # every other actor.
            def bp36_credential_for_player(actor_ref: str) -> str | None:
                return credential if actor_ref == player_actor_ref else None

            def bp12_incident_credential_for_actor(actor_ref: str) -> str | None:
                return credential if actor_ref == player_actor_ref else None

            application = create_postgres_player_application(
                self._connect, context.profile, bp04_lookup=self._get_bp04_lookup,
                hidden_truth_revealer=self._hidden_truth_revealer,
                case_selection_store=self._case_selection_store,
                case_selection_key=str(session.session_id),
                npc_investigation_proposal_provider=self._npc_investigation_proposal_provider,
                npc_investigation_context_provider=self._npc_investigation_context_provider,
                npc_investigation_task_action_provider=self._npc_investigation_task_action_provider,
                npc_interview_responder=self._npc_interview_responder,
                npc_source_authorizer=self._npc_source_authorizer,
                training_record_store=self._bp32_training_record_store,
                bp14_crime_candidate_provider=self._bp14_crime_candidate_provider,
                bp04_business_economy_signal_provider=self._bp04_business_economy_signal_provider,
                bp04_business_command_connect=self._bp04_business_command_connect,
                bp36_credential_for_player=bp36_credential_for_player,
                bp12_incident_authorization=self._authorization,
                bp12_incident_principal_id=session.principal_id,
                bp12_incident_credential_for_actor=bp12_incident_credential_for_actor,
                bp44_control=self.bp44_control,
                event_authorizer=_authorize_registered_runtime_event,
                npc_action_bp03_sleep_cycle_enabled=True,
            )
            gateway: AuthorizedPlayerCommandGateway = bind_authorized_player_commands(
                application, self._authorization, session.principal_id
            )
            # The gateway independently re-verifies the credential and reloads
            # grants; revocation between context resolution and dispatch denies.
            return gateway.execute(credential, command_text)
        except PlayerContextError:
            return CommandResult(False, "Access denied.")
        except Exception as exc:
            # Do not place exception text or traceback locals in ordinary logs:
            # database/provider errors can contain secrets or protected values.
            logger.error(
                "Authenticated player command execution failed (type=%s)",
                type(exc).__name__,
            )
            return CommandResult(False, "Command unavailable.")
