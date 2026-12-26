"""Player-facing BP16 investigation commands backed by durable game records.

This service is deliberately narrow: it exposes player-directed case work while
keeping BP15 case state, BP17-BP27 source records, BP30 authority and BP42 access
with their owning systems. It never reads BP14 hidden occurrence truth.
"""
from __future__ import annotations

from typing import Any, Callable, Mapping
import json

from runtime.bp16_access import prepare_investigation_output, require_investigation_access
from runtime.bp16_investigation import (
    InvestigationError, add_lead, add_task, create_investigation,
    submit_specialist_request, investigation_completion_state, investigation_snapshot,
    task_deadline_status,
)
from runtime.bp42_game_access import (
    GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit,
)
from runtime.postgres_investigation_port import (
    PostgresInvestigationPort, PostgresInvestigationPortError,
)
from runtime.kernel import Lifecycle


class BP16PlayerServiceError(RuntimeError):
    """A player investigation command could not be completed."""


def player_investigation_access_policy() -> GameAccessPolicy:
    """Explicit game grants for the single player; all unspecified access denies."""
    player_purposes = {
        "read": ("view_investigation",),
        "write": ("create_investigation", "edit_investigation",
                  "assign_investigative_task"),
        "dispatch_specialist": ("specialist_request",),
        "review": ("supervisory_review",),
        "export": ("prepare_investigation_output",),
    }
    grants = [
        GameGrant(GameActorKind.PLAYER, action, "investigation:*", purpose)
        for action, action_purposes in player_purposes.items()
        for purpose in action_purposes
    ]
    grants.extend((
        GameGrant(GameActorKind.NPC_DIRECTOR, "write",
            "investigation:*", "npc_task_assignment"),
        GameGrant(GameActorKind.NPC_DIRECTOR, "write",
            "investigation:*", "assign_investigative_task"),
        GameGrant(GameActorKind.NPC_DIRECTOR, "write",
            "investigation:*", "record_npc_task_result"),
        GameGrant(GameActorKind.NPC_DIRECTOR, "write",
            "investigation:*", "start_npc_task"),
        GameGrant(GameActorKind.NPC_DIRECTOR, "dispatch_specialist",
            "investigation:*", "specialist_request"),
        GameGrant(GameActorKind.PLAYER, "read", "source:INV-*",
            "investigation_output_source:search"),
        GameGrant(GameActorKind.PLAYER, "read", "source:BP*",
            "investigation_output_source:report"),
        GameGrant(GameActorKind.PLAYER, "read", "source:BP*",
            "investigation_output_source:dialogue"),
        GameGrant(GameActorKind.PLAYER, "read", "source:*",
            "specialist_owner_record_read"),
        # Player-directed specialist workflows may read only explicitly referenced
        # BP source records, with dispatch/progression purpose kept separate.
        GameGrant(GameActorKind.PLAYER, "read", "source:BP*",
            "specialist_dispatch_source"),
        GameGrant(GameActorKind.PLAYER, "read", "source:BP*",
            "specialist_progress_source"),
    ))
    return GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
        "saltwater-bp16-player-v3")


class PostgresBP16PlayerService:
    """Durable command service called only after the player command gateway."""

    def __init__(self, connect: Callable[[], Any], kernel: Any, player_id: str,
                 access_policy: GameAccessPolicy | None = None,
                 specialist_workflow: Any | None = None,
                 location_validator: Any | None = None):
        if not callable(connect):
            raise TypeError("trusted PostgreSQL connection factory required")
        if not player_id or not isinstance(player_id, str):
            raise ValueError("player ID is required")
        self._connect = connect
        self._kernel = kernel
        self._player_id = player_id
        self._port = (
            PostgresInvestigationPort(connect)
            if location_validator is None else
            PostgresInvestigationPort(connect, location_validator=location_validator)
        )
        self._policy = access_policy or player_investigation_access_policy()
        self._specialist_workflow = specialist_workflow

    @property
    def access_policy(self) -> GameAccessPolicy:
        """Expose the same BP42 policy to trusted composed BP16 services."""
        return self._policy

    def attach_specialist_workflow(self, workflow: Any) -> None:
        if not callable(getattr(workflow, 'dispatch', None)) or not callable(
            getattr(workflow, 'progress', None)
        ):
            raise TypeError('specialist workflow must provide dispatch and progress')
        self._specialist_workflow = workflow

    def request_specialist(self, investigation_id: str, request_id: str,
                           owner_division: str, requested_action: str,
                           scope: str, purpose: str, authority_ref: str) -> str:
        require_investigation_access(self._policy, actor_ref='player',
            action='dispatch_specialist', investigation_id=investigation_id,
            purpose='specialist_request')
        inv, record_version = self._read_versioned(investigation_id)
        tick = self._tick()
        try:
            changed = submit_specialist_request(inv, request_id=request_id,
                owner_division=owner_division, requested_action=requested_action,
                scope=scope, purpose=purpose, authority_ref=authority_ref,
                actor_ref='player', tick=tick, reason='Player requested specialist work')
            saved = self._port.save(changed, expected_version=record_version,
                actor_ref='player', authority_ref=authority_ref, tick=tick,
                reason='Persist player specialist request',
                idempotency_key=f'bp16-player:specialist-request:{investigation_id}:{request_id}')
            return f'Specialist request {request_id} submitted to {owner_division}. Durable record version {saved["record_version"]}.'
        except (InvestigationError, PostgresInvestigationPortError, ValueError) as exc:
            raise BP16PlayerServiceError(str(exc)) from exc

    def dispatch_specialist(self, investigation_id: str, request_id: str,
                            payload_json: str) -> str:
        if self._specialist_workflow is None:
            raise BP16PlayerServiceError('Durable specialist workflow is not connected.')
        require_investigation_access(self._policy, actor_ref='player',
            action='dispatch_specialist', investigation_id=investigation_id,
            purpose='specialist_request')
        try:
            payload = json.loads(payload_json)
        except (TypeError, ValueError) as exc:
            raise BP16PlayerServiceError('Specialist payload must be valid JSON.') from exc
        if not isinstance(payload, Mapping):
            raise BP16PlayerServiceError('Specialist payload must be a JSON object.')
        tick = self._tick()
        try:
            result = self._specialist_workflow.dispatch(
                investigation_id, request_id, payload, actor_ref='player', tick=tick,
                event_id=f'{request_id}:DISPATCH',
                reason='Player directed specialist dispatch',
                investigation_idempotency_key=f'bp16-player:specialist-dispatch:{investigation_id}:{request_id}',
                owner_event_id=f'{request_id}:OWNER-CREATE',
                owner_idempotency_key=f'bp16-player:specialist-owner:{investigation_id}:{request_id}',
            )
            return (f'Specialist request {request_id} dispatched to {result["owner_division"]} '
                    f'as {result["owner_record_ref"]}. Owner version {result["owner_record_version"]}.')
        except (InvestigationError, PostgresInvestigationPortError, ValueError, PermissionError) as exc:
            raise BP16PlayerServiceError(str(exc)) from exc
        except Exception as exc:
            raise BP16PlayerServiceError('Specialist dispatch was not committed.') from exc
    def progress_specialist(self, investigation_id: str, request_id: str,
                            owner_workflow: str, operation: str,
                            authority_ref: str, fields_json: str) -> str:
        if self._specialist_workflow is None:
            raise BP16PlayerServiceError("Durable specialist workflow is not connected.")
        require_investigation_access(self._policy, actor_ref="player",
            action="dispatch_specialist", investigation_id=investigation_id,
            purpose="specialist_request")
        try:
            fields = json.loads(fields_json)
        except (TypeError, ValueError) as exc:
            raise BP16PlayerServiceError("Owner progression fields must be valid JSON.") from exc
        if not isinstance(fields, dict):
            raise BP16PlayerServiceError("Owner progression fields must be a JSON object.")
        tick = self._tick()
        event_id = f"{request_id}:{owner_workflow}:{operation}:{tick}"
        try:
            result = self._specialist_workflow.progress(
                investigation_id, request_id, owner_workflow, operation=operation,
                actor_ref="player", authority_ref=authority_ref, tick=tick,
                reason="Player directed specialist owner progression",
                event_id=event_id, idempotency_key=f"bp16-player:{event_id}",
                **fields,
            )
            return (f"{owner_workflow} {operation} recorded for {request_id}. "
                    f"Owner version {result['owner_record_version']}.")
        except Exception as exc:
            raise BP16PlayerServiceError("Specialist owner progression was not committed.") from exc

    def _tick(self) -> int:
        state = self._kernel.status()
        tick = getattr(state, "world_tick", None)
        if type(tick) is not int or tick < 0:
            raise BP16PlayerServiceError("canonical game tick is unavailable")
        lifecycle = getattr(state, "lifecycle", None)
        player_present = getattr(state, "player_present", None)
        if lifecycle != Lifecycle.RUNNING or player_present is not True:
            raise BP16PlayerServiceError(
                "investigative work cannot advance while the simulation is paused, stopped, recovering or the player is absent"
            )
        return tick

    def _read_versioned(self, investigation_id: str):
        require_investigation_access(self._policy, actor_ref="player",
            action="read", investigation_id=investigation_id,
            purpose="view_investigation")
        result = self._port.get_versioned(investigation_id)
        if result is None:
            raise BP16PlayerServiceError("Investigation not found.")
        return result

    def _read(self, investigation_id: str):
        return self._read_versioned(investigation_id)[0]

    def list_investigations(self) -> str:
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT investigation_id
                           FROM sw_police.investigation_record
                           ORDER BY investigation_id"""
                    )
                    rows = cur.fetchall()
            visible = []
            for (investigation_id,) in rows:
                try:
                    require_investigation_access(self._policy, actor_ref="player",
                        action="read", investigation_id=str(investigation_id),
                        purpose="view_investigation")
                    inv = self._port.get(str(investigation_id))
                    if inv is not None:
                        visible.append((inv.investigation_id, inv.case_id, inv.title, inv.status))
                except PermissionError:
                    continue
            if not visible:
                # Match the same response whether no records exist or every
                # candidate is inaccessible; never expose hidden record counts.
                return "No accessible investigations are recorded."
            payload = {"investigations": [
                {"investigation_id": iid, "case_id": case_id,
                 "status": status, "title": title}
                for iid, case_id, title, status in visible
            ]}
            safe = prepare_investigation_output(self._policy, actor_ref="player",
                investigation_id="register", channel="search",
                purpose="view_investigation", payload=payload,
                source_refs=tuple(item[0] for item in visible))
            if not safe["investigations"]:
                return "No accessible investigations are recorded."
            return chr(10).join(
                f"{item['investigation_id']} | {item['case_id']} | {item['status']} | {item['title']}"
                for item in safe["investigations"]
            )
        except Exception as exc:
            if isinstance(exc, BP16PlayerServiceError):
                raise
            raise BP16PlayerServiceError("Investigation register is unavailable.") from exc

    def create(self, investigation_id: str, case_id: str, title: str) -> str:
        require_investigation_access(self._policy, actor_ref="player",
            action="write", investigation_id=investigation_id,
            purpose="create_investigation")
        tick = self._tick()
        try:
            inv = create_investigation(investigation_id=investigation_id,
                case_id=case_id, title=title, actor_ref="player", tick=tick)
            result = self._port.save(inv, expected_version=0, actor_ref="player", authority_ref="BP42:game_access:investigation.write",
                tick=tick, reason="Player opened an investigation against an existing BP15 case",
                idempotency_key=f"bp16-player:create:{investigation_id}")
            return f"Investigation {investigation_id} opened for case {case_id}. Durable record version {result['record_version']}."
        except (InvestigationError, PostgresInvestigationPortError, ValueError) as exc:
            raise BP16PlayerServiceError(str(exc)) from exc

    def show_report(self, investigation_id: str, report_id: str) -> str:
        """Render an authorised BP16 assessment draft without copying source content."""
        inv = self._read(investigation_id)
        report = next((item for item in inv.items
            if item.record_id == report_id and item.kind == "CHRONOLOGY_NOTE"
            and dict(item.attributes).get("record_type") == "INTERNAL_ASSESSMENT_DRAFT"), None)
        if report is None:
            raise BP16PlayerServiceError("Investigation report not found or not accessible.")
        attributes = dict(report.attributes)
        raw_versions = attributes.get("source_versions")
        if isinstance(raw_versions, Mapping):
            versions = dict(raw_versions)
        elif isinstance(raw_versions, tuple):
            try:
                versions = dict(raw_versions)
            except (TypeError, ValueError) as exc:
                raise BP16PlayerServiceError(
                    "Investigation report has an invalid source-version basis."
                ) from exc
        else:
            versions = {}
        if not versions or any(not isinstance(k, str) or not isinstance(v, str)
                               or not k.strip() or not v.strip()
                               for k, v in versions.items()):
            raise BP16PlayerServiceError("Investigation report has no verified source-version basis.")
        representations = []
        representation_source_refs = set(versions)
        for item in inv.items:
            item_attributes = dict(item.attributes)
            if (item.kind != "CHRONOLOGY_NOTE"
                    or item_attributes.get("record_type") != "SOURCE_REPRESENTATION"):
                continue
            source_ref = item_attributes.get("source_ref")
            derived_from_ref = item_attributes.get("derived_from_ref")
            kind = item_attributes.get("representation_kind")
            source_version = item_attributes.get("source_version")
            if (kind not in {"ORIGINAL", "SUMMARY"}
                    or not isinstance(source_ref, str) or not source_ref.strip()
                    or not isinstance(source_version, str) or not source_version.strip()
                    or (kind == "ORIGINAL" and derived_from_ref is not None)
                    or (kind == "SUMMARY" and (
                        not isinstance(derived_from_ref, str) or not derived_from_ref.strip()
                    ))
                    or source_ref not in versions
                    or versions.get(source_ref) != source_version
                    or (derived_from_ref is not None and derived_from_ref not in versions)
                    or item_attributes.get("content_copied") is not False):
                raise BP16PlayerServiceError(
                    "Investigation report contains an invalid source-representation record."
                )
            if source_ref not in versions and derived_from_ref not in versions:
                continue
            representation_source_refs.add(source_ref)
            if derived_from_ref:
                representation_source_refs.add(derived_from_ref)
            representations.append({
                "representation_id": item.record_id,
                "representation_kind": kind,
                "source_ref": source_ref,
                "source_version": source_version,
                "derived_from_ref": derived_from_ref,
                "content_copied": False,
            })
        represented_source_refs = {
            item["source_ref"] for item in representations
        }
        if represented_source_refs != set(versions):
            raise BP16PlayerServiceError(
                "Every report source version must be explicitly labelled ORIGINAL or SUMMARY."
            )
        payload = {
            "report_id": report.record_id,
            "author_ref": attributes.get("author_ref"),
            "as_of_tick": attributes.get("as_of_tick"),
            "scope": attributes.get("scope"),
            "summary": attributes.get("summary"),
            "source_versions": dict(versions),
            "source_representations": tuple(representations),
            "limitations": tuple(attributes.get("limitations", ())),
            "classification": attributes.get("classification"),
            "adjudicated_fact": False,
            "derived_assessment": True,
        }
        safe = prepare_investigation_output(
            self._policy, actor_ref="player", investigation_id=investigation_id,
            channel="report", purpose="prepare_investigation_output", payload=payload,
            source_refs=tuple(sorted(representation_source_refs)),
        )
        lines = [
            f"Report {safe['report_id']} | {safe['classification']} | Derived assessment",
            f"Author: {safe['author_ref']} | As of tick: {safe['as_of_tick']}",
            f"Scope: {safe['scope']}",
            f"Summary: {safe['summary']}",
            "Source versions:",
        ]
        lines.extend(f"- {source_ref} @ {version}"
                     for source_ref, version in sorted(safe["source_versions"].items()))
        lines.append("Source representation types:")
        if safe["source_representations"]:
            for representation in safe["source_representations"]:
                if representation["representation_kind"] == "ORIGINAL":
                    lines.append(
                        f"- ORIGINAL: {representation['source_ref']} @ "
                        f"{representation['source_version']} (owner-held source; not copied)"
                    )
                else:
                    lines.append(
                        f"- SUMMARY: {representation['source_ref']} @ "
                        f"{representation['source_version']} derived from "
                        f"{representation['derived_from_ref']} (derived; not original source)"
                    )
        else:
            lines.append("- No explicit original/summary representation labels recorded.")
        lines.append("Limitations:")
        lines.extend(f"- {limitation}" for limitation in safe["limitations"])
        lines.append("This is an internal assessment, not a finding of truth or guilt.")
        return chr(10).join(lines)

    def show_interview(self, investigation_id: str, request_id: str) -> str:
        """Display BP19 interview turns and the exact owner snapshot version."""
        if self._specialist_workflow is None or not callable(
            getattr(self._specialist_workflow, "read_interview_versioned", None)
        ):
            raise BP16PlayerServiceError("Versioned BP19 interview reader is not connected.")
        try:
            interview, owner_record_version = self._specialist_workflow.read_interview_versioned(
                investigation_id, request_id, actor_ref="player"
            )
        except Exception as exc:
            raise BP16PlayerServiceError("BP19 interview could not be read.") from exc
        payload = {
            "interview_id": interview.interview_id,
            "owner_record_version": owner_record_version,
            "case_id": interview.case_id,
            "state": interview.state,
            "purpose": interview.purpose,
            "turns": [
                {"turn_id": turn.turn_id, "speaker_ref": turn.speaker_ref,
                 "kind": turn.kind, "content": turn.content, "tick": turn.tick,
                 "source_ref": turn.source_ref}
                for turn in interview.turns
            ],
        }
        interview_sources = tuple(dict.fromkeys(
            (interview.interview_id,)
            + tuple(turn.source_ref for turn in interview.turns if turn.source_ref)
        ))
        safe = prepare_investigation_output(
            self._policy, actor_ref="player", investigation_id=investigation_id,
            channel="dialogue", purpose="view_investigation", payload=payload,
            source_refs=interview_sources,
        )
        lines = [
            f"Interview {safe['interview_id']} | Case {safe['case_id']} | State {safe['state']}",
            f"BP19 owner record version: {safe['owner_record_version']}",
            f"Purpose: {safe['purpose']}",
            "Recorded turns:",
        ]
        for turn in safe["turns"]:
            lines.append(
                f"- Tick {turn['tick']} | {turn['speaker_ref']} | "
                f"{turn['kind']}: {turn['content']}"
            )
        if not safe["turns"]:
            lines.append("- No turns have been recorded.")
        return chr(10).join(lines)

    def show(self, investigation_id: str) -> str:
        inv = self._read(investigation_id)
        deadline_statuses = {}
        if any(task.due_tick is not None for task in inv.tasks):
            try:
                game_state = self._kernel.status()
                current_tick = getattr(game_state, "world_tick", None)
                if type(current_tick) is not int or current_tick < 0:
                    raise BP16PlayerServiceError("canonical simulation tick is unavailable")
                simulation_paused = (
                    getattr(game_state, "lifecycle", None) != Lifecycle.RUNNING
                    or getattr(game_state, "player_present", None) is not True
                )
                deadline_statuses = task_deadline_status(
                    inv, current_tick=current_tick,
                    simulation_paused=simulation_paused,
                )
            except BP16PlayerServiceError:
                raise
            except Exception as exc:
                raise BP16PlayerServiceError(
                    "task deadline status is unavailable without canonical game time"
                ) from exc
        # Expose only player-facing work fields. Source material and specialist-
        # owned content remain with their authoritative BP17-BP27 owners.
        item_fields = {
            "LEAD": ("description", "basis", "priority", "evidential_direction"),
            "HYPOTHESIS": ("proposition", "subjective_confidence", "confidence_rationale"),
            "DECISION": ("question", "decision", "rationale", "uncertainty"),
            "SPECIALIST_REQUEST": ("owner_division", "requested_action", "scope", "purpose"),
        }
        withdrawn_source_notices = []
        withdrawn_source_refs = set()
        for item in inv.items:
            attributes = dict(item.attributes)
            if (item.kind != "CHRONOLOGY_NOTE"
                    or attributes.get("record_type") != "SOURCE_WITHDRAWAL"):
                continue
            source_ref = attributes.get("source_ref")
            source_version = attributes.get("source_version")
            disposition = attributes.get("disposition")
            policy_ref = attributes.get("policy_ref")
            source_owner_ref = attributes.get("source_owner_ref")
            authority_ref = attributes.get("authority_ref")
            if (not isinstance(source_ref, str) or not source_ref.strip()
                    or not isinstance(source_version, str) or not source_version.strip()
                    or disposition not in {"WITHDRAWN", "RESTRICTED"}
                    or not isinstance(policy_ref, str) or not policy_ref.strip()
                    or not isinstance(source_owner_ref, str) or not source_owner_ref.strip()
                    or not isinstance(authority_ref, str) or not authority_ref.strip()
                    or attributes.get("content_copied") is not False
                    or attributes.get("notification_required") is not True):
                raise BP16PlayerServiceError("Investigation contains an invalid source-withdrawal record.")
            withdrawn_source_refs.add(source_ref)
            withdrawn_source_notices.append({
                "notice_id": item.record_id, "created_tick": item.created_tick,
                "source_ref": source_ref, "source_version": source_version,
                "disposition": disposition, "policy_ref": policy_ref,
                "source_owner_ref": source_owner_ref,
                "authority_ref": authority_ref,
                "reason": attributes.get("withdrawal_reason"),
            })
        event_sources_by_subject = {}
        for event in inv.events:
            if event.subject_ref:
                event_sources_by_subject.setdefault(event.subject_ref, set()).update(
                    event.source_refs
                )
        visible_items = []
        source_correction_notices = []
        time_conflicts = []
        for item in inv.items:
            attributes = dict(item.attributes)
            lead_source_versions = attributes.get("source_versions", ())
            try:
                lead_source_refs = set(dict(lead_source_versions))
            except (TypeError, ValueError):
                lead_source_refs = set()
            lead_source_refs.update(event_sources_by_subject.get(item.record_id, set()))
            affected_withdrawals = tuple(sorted(lead_source_refs & withdrawn_source_refs))
            if item.kind == "LEAD" and affected_withdrawals:
                visible_status = "SOURCE_REVIEW_REQUIRED"
                visible_details = {
                    "source_review_required": True,
                    "withdrawn_source_refs": affected_withdrawals,
                }
            else:
                visible_status = item.status
                visible_details = {key: attributes[key]
                    for key in item_fields.get(item.kind, ()) if key in attributes}
            visible_items.append({
                "record_id": item.record_id, "kind": item.kind,
                "status": visible_status, "created_tick": item.created_tick,
                "details": visible_details,
            })
            if (item.kind == "CHRONOLOGY_NOTE"
                    and attributes.get("record_type") == "TIME_CONFLICT"):
                raw_observations = attributes.get("observations")
                if (not isinstance(raw_observations, tuple) or len(raw_observations) < 2
                        or attributes.get("resolution_state") != "UNRESOLVED"
                        or attributes.get("winner_selected") is not False):
                    raise BP16PlayerServiceError("Investigation contains an invalid time-conflict record.")
                try:
                    observations = tuple(
                        dict(observation) if isinstance(observation, tuple) else dict(observation)
                        for observation in raw_observations
                    )
                except (TypeError, ValueError) as exc:
                    raise BP16PlayerServiceError(
                        "Investigation contains malformed time observations."
                    ) from exc
                time_conflicts.append({
                    "conflict_id": item.record_id,
                    "observations": observations,
                    "resolution_state": "UNRESOLVED",
                    "winner_selected": False,
                })
            if (item.kind == "CHRONOLOGY_NOTE"
                and attributes.get("record_type") == "SOURCE_SUPERSESSION"
                and attributes.get("notification_required") is True):
                source_correction_notices.append({
                    "notice_id": item.record_id,
                    "created_tick": item.created_tick,
                    "old_source_ref": attributes.get("old_source_ref"),
                    "old_source_version": attributes.get("old_source_version"),
                    "new_source_ref": attributes.get("new_source_ref"),
                    "new_source_version": attributes.get("new_source_version"),
                    "affected_lead_ids": attributes.get("affected_lead_ids", ()),
                    "prior_decisions_unchanged": attributes.get("prior_decisions_unchanged") is True,
                })
        payload = {
            "investigation_id": inv.investigation_id, "case_id": inv.case_id,
            "title": inv.title, "status": inv.status, "version": inv.version,
            "tasks": [
                {"task_id": task.task_id,
                 "status": ("SOURCE_REVIEW_REQUIRED" if
                     set(task.knowledge_refs) & withdrawn_source_refs else task.status),
                 "owner_ref": task.owner_ref,
                 "priority": task.priority, "due_tick": task.due_tick,
                 "description": ("Source withdrawn/restricted; task requires review"
                     if set(task.knowledge_refs) & withdrawn_source_refs else task.description),
                 "deadline_status": deadline_statuses.get(task.task_id, "NO_DEADLINE"),
                 "required_capabilities": task.required_capabilities,
                 "required_authorities": task.required_authorities,
                 "dependencies": task.dependencies,
                 "result_category": task.result_category,
                 "result_summary": task.result_summary}
                for task in inv.tasks
            ],
            "items": visible_items,
            "source_correction_notices": source_correction_notices,
            "source_withdrawal_notices": withdrawn_source_notices,
            "time_conflicts": time_conflicts,
            "completion": investigation_completion_state(inv),
            "event_count": len(inv.events),
        }
        # Every source-backed field in the rendered investigation must be
        # independently readable; investigation access alone is not source access.
        output_source_refs = list(inv.source_refs)
        for task in inv.tasks:
            output_source_refs.extend(task.knowledge_refs)
        for event in inv.events:
            output_source_refs.extend(event.source_refs)
        for item in inv.items:
            output_source_refs.extend(dict(item.attributes).get("source_refs", ()))
        output_source_refs = tuple(
            ref for ref in dict.fromkeys(output_source_refs)
            if ref not in withdrawn_source_refs
        )
        if not output_source_refs:
            output_source_refs = (f"BP16:INVESTIGATION:{investigation_id}",)
        safe = prepare_investigation_output(self._policy, actor_ref="player",
            investigation_id=investigation_id, channel="dialogue",
            purpose="view_investigation", payload=payload,
            source_refs=output_source_refs)
        lines = [
            f"{safe['investigation_id']} — {safe['title']}",
            f"Case: {safe['case_id']} | State: {safe['status']} | Version: {safe['version']}",
            f"Administrative completeness: {'yes' if safe['completion']['administratively_complete'] else 'no'}",
            f"Tasks ({len(safe['tasks'])}):",
        ]
        for task in safe["tasks"]:
            owner = task["owner_ref"] or "unassigned"
            due = task["due_tick"] if task["due_tick"] is not None else "none"
            lines.append(
                f"- {task['task_id']} | {task['status']} | {task['priority']} | "
                f"owner {owner} | due tick {due} | deadline {task['deadline_status']} | "
                f"{task['description']}"
            )
            for field, label in (
                ("required_capabilities", "Capabilities"),
                ("required_authorities", "Authorities"),
                ("dependencies", "Depends on"),
            ):
                if task[field]:
                    lines.append(f"  {label}: {', '.join(task[field])}")
            if task["result_category"] or task["result_summary"]:
                lines.append(
                    f"  Result: {task['result_category'] or 'uncategorised'} — "
                    f"{task['result_summary'] or 'no summary'}"
                )
        withdrawal_notices = safe.get("source_withdrawal_notices", ())
        if withdrawal_notices:
            lines.append("Source withdrawal/restriction notifications:")
            for notice in withdrawal_notices:
                lines.append(
                    f"- Tick {notice['created_tick']}: {notice['source_ref']} "
                    f"v{notice['source_version']} is {notice['disposition']} by "
                    f"{notice['source_owner_ref']} under {notice['policy_ref']} "
                    f"(authority {notice['authority_ref']}); affected content is held for review. "
                    f"Reason: {notice['reason']}"
                )
        notices = safe.get("source_correction_notices", ())
        if notices:
            lines.append("Source correction notifications:")
            for notice in notices:
                affected = ", ".join(notice["affected_lead_ids"]) or "No lead links recorded"
                decisions = ("Prior decisions unchanged" if notice["prior_decisions_unchanged"]
                             else "Decision impact requires review")
                lines.append(
                    f"- Tick {notice['created_tick']}: {notice['old_source_ref']} "
                    f"v{notice['old_source_version']} corrected by "
                    f"{notice['new_source_ref']} v{notice['new_source_version']}; "
                    f"affected leads: {affected}. {decisions}."
                )
        if safe["time_conflicts"]:
            lines.append("Conflicting time sources (not reconciled):")
            for conflict in safe["time_conflicts"]:
                lines.append(f"- {conflict['conflict_id']} | UNRESOLVED; no winning time selected")
                for observation in conflict["observations"]:
                    lines.append(
                        f"  {observation['source_ref']}: {observation['reported_time']} "
                        f"| basis: {observation['time_basis']} "
                        f"| uncertainty: {observation['uncertainty']}"
                    )
        lines.append(f"Work records ({len(safe['items'])}):")
        for item in safe["items"]:
            lines.append(
                f"- {item['record_id']} | {item['kind']} | {item['status']} | "
                f"created tick {item['created_tick']}"
            )
            for key, value in item["details"].items():
                lines.append(f"  {key.replace('_', ' ').title()}: {value}")
        lines.append(f"Recorded events: {safe['event_count']}")
        return chr(10).join(lines)

    def add_lead(self, investigation_id: str, lead_id: str,
                 description: str, basis: str) -> str:
        require_investigation_access(self._policy, actor_ref="player",
            action="write", investigation_id=investigation_id,
            purpose="edit_investigation")
        inv, record_version = self._read_versioned(investigation_id)
        tick = self._tick()
        try:
            changed = add_lead(inv, lead_id=lead_id, description=description,
                basis=basis, actor_ref="player", tick=tick,
                reason="Player recorded an investigative lead",
                disposition="UNASSESSED", evidential_direction="NEUTRAL")
            saved = self._port.save(changed, expected_version=record_version,
                actor_ref="player", authority_ref="BP42:game_access:investigation.write",
                tick=tick, reason="Persist player-created investigative lead",
                idempotency_key=f"bp16-player:lead:{investigation_id}:{lead_id}")
            return f"Lead {lead_id} recorded as UNASSESSED. Durable record version {saved['record_version']}."
        except (InvestigationError, PostgresInvestigationPortError, ValueError) as exc:
            raise BP16PlayerServiceError(str(exc)) from exc

    def add_task(self, investigation_id: str, task_id: str, description: str) -> str:
        require_investigation_access(self._policy, actor_ref="player",
            action="write", investigation_id=investigation_id,
            purpose="edit_investigation")
        inv, record_version = self._read_versioned(investigation_id)
        tick = self._tick()
        try:
            changed = add_task(inv, task_id=task_id, description=description,
                actor_ref="player", tick=tick, reason="Player created investigative work",
                priority="NORMAL")
            saved = self._port.save(changed, expected_version=record_version,
                actor_ref="player", authority_ref="BP42:game_access:investigation.write",
                tick=tick, reason="Persist player-created investigative task",
                idempotency_key=f"bp16-player:task:{investigation_id}:{task_id}")
            return f"Task {task_id} recorded OPEN. NPC Director assignment remains explicit. Durable record version {saved['record_version']}."
        except (InvestigationError, PostgresInvestigationPortError, ValueError) as exc:
            raise BP16PlayerServiceError(str(exc)) from exc
