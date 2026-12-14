"""BP28-to-BP29 court sentence execution bridge for fictional Saltwater.

BP28 remains authoritative for verdicts and orders; BP29 owns sentence execution.
The bridge validates the actual court proceeding before creating execution records.
"""
from __future__ import annotations
from dataclasses import dataclass
from typing import Any

from runtime import bp28_courts_outcomes as bp28, bp29_corrections as bp29
from runtime.bp16_investigation import Investigation
from runtime.bp16_access import require_investigation_access
from runtime.bp42_game_access import GameAccessPolicy


class CourtExecutionBridgeError(ValueError):
    """A court sentence cannot be handed to BP29."""


@dataclass(frozen=True, slots=True)
class CourtExecution:
    request_id: str
    proceeding_ref: str
    source_record: Any


@dataclass(frozen=True, slots=True)
class CourtExecutionRegistry:
    executions: tuple[CourtExecution, ...] = ()


def _access(investigation: Investigation, policy: GameAccessPolicy, actor_ref: str) -> None:
    try:
        require_investigation_access(policy, actor_ref=actor_ref,
            action="dispatch_specialist", investigation_id=investigation.investigation_id,
            purpose="specialist_request")
    except PermissionError as exc:
        raise CourtExecutionBridgeError("BP42 denied court sentence execution") from exc


def receive_bp28_sentence(investigation: Investigation, registry: CourtExecutionRegistry, *,
                          request_id: str, proceeding: bp28.CourtProceeding,
                          sentence_type: str, institution_ref: str | None,
                          actor_ref: str, tick: int, event_id: str,
                          reason: str, access_policy: GameAccessPolicy
                          ) -> tuple[CourtExecutionRegistry, bp29.SentenceExecution]:
    """Accept only an actual BP28 guilty sentence and its recorded sentence order."""
    _access(investigation, access_policy, actor_ref)
    if not isinstance(proceeding, bp28.CourtProceeding):
        raise CourtExecutionBridgeError("an authoritative BP28 court proceeding is required")
    if proceeding.status != "SENTENCED" or proceeding.verdict != "GUILTY":
        raise CourtExecutionBridgeError("BP29 requires a BP28 guilty verdict and sentence")
    if not proceeding.sentence_ref or not any(
        event.kind == "COURT_ORDER_SENTENCE" for event in proceeding.events
    ):
        raise CourtExecutionBridgeError("BP28 sentence order is missing")
    if any(x.request_id == request_id for x in registry.executions):
        raise CourtExecutionBridgeError("execution request ID already exists")
    if not isinstance(request_id, str) or not request_id.strip():
        raise CourtExecutionBridgeError("request_id is required")
    try:
        execution = bp29.receive_sentence(
            execution_id=request_id, person_ref=proceeding.person_ref,
            proceeding_ref=proceeding.proceeding_id,
            court_sentence_ref=proceeding.sentence_ref,
            court_verdict=proceeding.verdict, sentence_type=sentence_type,
            institution_ref=institution_ref, actor_ref=actor_ref,
            tick=tick, event_id=event_id, reason=reason)
    except Exception as exc:
        raise CourtExecutionBridgeError("BP29 rejected the court sentence") from exc
    link = CourtExecution(request_id, proceeding.proceeding_id, execution)
    return CourtExecutionRegistry(registry.executions + (link,)), execution


def progress_bp29_execution(investigation: Investigation, registry: CourtExecutionRegistry, *,
                            request_id: str, operation: str, actor_ref: str,
                            tick: int, event_id: str, reason: str,
                            access_policy: GameAccessPolicy,
                            admission_ref: str | None = None,
                            receiving_acknowledged: bool = False,
                            supervision_ref: str | None = None,
                            completion_authority_ref: str | None = None,
                            release_ref: str | None = None,
                            court_release_order_ref: str | None = None,
                            court_proceeding: bp28.CourtProceeding | None = None
                            ) -> tuple[CourtExecutionRegistry, bp29.SentenceExecution]:
    """Record admission, community supervision, completion or court-authorised release."""
    _access(investigation, access_policy, actor_ref)
    link = next((x for x in registry.executions if x.request_id == request_id), None)
    if link is None or not isinstance(link.source_record, bp29.SentenceExecution):
        raise CourtExecutionBridgeError("a BP29 sentence execution is required")
    sentence = link.source_record
    common = {"actor_ref": actor_ref, "tick": tick, "event_id": event_id, "reason": reason}
    try:
        if operation == "ADMIT":
            if not admission_ref:
                raise CourtExecutionBridgeError("admission_ref is required")
            changed = bp29.admit_custodial_sentence(sentence,
                admission_ref=admission_ref, receiving_acknowledged=receiving_acknowledged,
                **common)
        elif operation == "SUPERVISION":
            if not supervision_ref:
                raise CourtExecutionBridgeError("supervision_ref is required")
            changed = bp29.start_community_supervision(sentence,
                supervision_ref=supervision_ref, **common)
        elif operation == "COMPLETE":
            if not completion_authority_ref:
                raise CourtExecutionBridgeError("completion_authority_ref is required")
            changed = bp29.complete_execution(sentence,
                completion_authority_ref=completion_authority_ref, **common)
        elif operation == "RELEASE":
            if (not release_ref or not court_release_order_ref or
                not isinstance(court_proceeding, bp28.CourtProceeding) or
                court_proceeding.proceeding_id != link.proceeding_ref or
                court_release_order_ref not in court_proceeding.order_refs or
                not any(e.kind == "COURT_ORDER_RELEASE" for e in court_proceeding.events)):
                raise CourtExecutionBridgeError("release requires a BP28 RELEASE order for this proceeding")
            changed = bp29.record_release(sentence, release_ref=release_ref,
                court_release_order_ref=court_release_order_ref, **common)
        else:
            raise CourtExecutionBridgeError("operation must be ADMIT, SUPERVISION, COMPLETE or RELEASE")
    except CourtExecutionBridgeError:
        raise
    except Exception as exc:
        raise CourtExecutionBridgeError("BP29 rejected sentence execution progression") from exc
    updated = CourtExecution(request_id, link.proceeding_ref, changed)
    return CourtExecutionRegistry(tuple(updated if x.request_id == request_id else x
        for x in registry.executions)), changed
