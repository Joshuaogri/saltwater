"""BP44 compact configuration and change-control register for Saltwater.

This is an in-memory game/project governance contract. It does not alter canon,
activate production configuration, apply migrations or authorize database writes.
"""
from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum
from hashlib import sha256
import json
from threading import RLock


class ChangeControlError(ValueError):
    pass


class ChangeStatus(StrEnum):
    PROPOSED = "proposed"
    IMPACT_ASSESSED = "impact_assessed"
    PENDING_APPROVAL = "pending_approval"
    APPROVED = "approved"
    REJECTED = "rejected"
    IMPLEMENTED = "implemented"
    VERIFIED = "verified"
    RELEASED = "released"
    WITHDRAWN = "withdrawn"


@dataclass(frozen=True, slots=True)
class ConfigValue:
    key: str
    value: str | int | float | bool
    owner: str
    description: str
    allowed_values: tuple[str | int | float | bool, ...] = ()
    minimum: int | float | None = None
    maximum: int | float | None = None

    def __post_init__(self):
        if not all((self.key, self.owner, self.description)):
            raise ChangeControlError("configuration key, owner and description are required")
        if isinstance(self.value, (dict, list)) or self.value is None:
            raise ChangeControlError("configuration values must be scalar and explicit")
        if self.allowed_values and self.value not in self.allowed_values:
            raise ChangeControlError("configuration value is outside its allow-list")
        if isinstance(self.value, (int, float)) and not isinstance(self.value, bool):
            if self.minimum is not None and self.value < self.minimum:
                raise ChangeControlError("configuration value is below its minimum")
            if self.maximum is not None and self.value > self.maximum:
                raise ChangeControlError("configuration value is above its maximum")


@dataclass(frozen=True, slots=True)
class ConfigSnapshot:
    snapshot_id: str
    environment: str
    schema_version: str
    source_commit: str
    values: tuple[ConfigValue, ...]
    content_hash: str


@dataclass(frozen=True, slots=True)
class ChangeRequest:
    change_id: str
    requester: str
    reason: str
    change_class: str
    scope: tuple[str, ...]
    affected_divisions: tuple[str, ...]
    status: ChangeStatus
    content_hash: str
    approval_actor: str | None = None
    approval_hash: str | None = None
    history: tuple[str, ...] = ()
    impact_refs: tuple[str, ...] = ()


def _digest(payload: object) -> str:
    raw = json.dumps(payload, sort_keys=True, separators=(",", ":"), default=str)
    return sha256(raw.encode("utf-8")).hexdigest()


class BP44ControlRegister:
    """Small append-only decisions/changes and immutable configuration snapshots."""

    PROTECTED_CLASSES = frozenset({"canon", "division_structure", "population_policy",
                                   "city_boundary", "player_agency", "pause_semantics",
                                   "hidden_truth_rule", "neon_write", "migration",
                                   "seed_import", "bulk_write", "upload", "credential_change"})

    def __init__(self):
        self._changes: dict[str, ChangeRequest] = {}
        self._snapshots: dict[str, ConfigSnapshot] = {}
        self._decisions: dict[str, tuple[str, str, str]] = {}
        self._lock = RLock()

    def record_decision(self, decision_id: str, question: str, outcome: str,
                        authority: str) -> None:
        if not all((decision_id, question, outcome, authority)):
            raise ChangeControlError("decision ID, question, outcome and authority are required")
        with self._lock:
            entry = (question, outcome, authority)
            if decision_id in self._decisions and self._decisions[decision_id] != entry:
                raise ChangeControlError("decision records are immutable")
            self._decisions[decision_id] = entry

    def create_change(self, change_id: str, requester: str, reason: str,
                      change_class: str, scope: tuple[str, ...],
                      affected_divisions: tuple[str, ...]) -> ChangeRequest:
        if not all((change_id, requester, reason, change_class)) or not scope or not affected_divisions:
            raise ChangeControlError("change identity, reason, scope and affected divisions are required")
        digest = _digest((change_id, requester, reason, change_class, scope, affected_divisions))
        item = ChangeRequest(change_id, requester, reason, change_class, tuple(scope),
                             tuple(affected_divisions), ChangeStatus.PROPOSED, digest,
                             history=("proposed",))
        with self._lock:
            if change_id in self._changes:
                raise ChangeControlError("change ID already exists")
            self._changes[change_id] = item
        return item

    def assess_impact(self, change_id: str, impact_refs: tuple[str, ...]) -> ChangeRequest:
        if not impact_refs or any(not ref for ref in impact_refs):
            raise ChangeControlError("impact assessment references are required")
        with self._lock:
            item = self._get(change_id)
            if item.status != ChangeStatus.PROPOSED:
                raise ChangeControlError("impact assessment must follow a proposal")
            updated = ChangeRequest(item.change_id, item.requester, item.reason,
                item.change_class, item.scope, item.affected_divisions,
                ChangeStatus.IMPACT_ASSESSED, item.content_hash, item.approval_actor,
                item.approval_hash, item.history + ("impact_assessed",), tuple(impact_refs))
            self._changes[change_id] = updated
            return updated

    def submit_for_approval(self, change_id: str) -> ChangeRequest:
        with self._lock:
            item = self._get(change_id)
            if not item.impact_refs:
                raise ChangeControlError("documented impact assessment is required")
        return self._transition(change_id, ChangeStatus.PENDING_APPROVAL, "pending_approval",
                                required=ChangeStatus.IMPACT_ASSESSED)

    def approve(self, change_id: str, approver: str, approved_hash: str,
                *, explicit_user_approval: bool = False) -> ChangeRequest:
        with self._lock:
            item = self._get(change_id)
            if item.status != ChangeStatus.PENDING_APPROVAL:
                raise ChangeControlError("change must be pending approval")
            if not approver or approved_hash != item.content_hash:
                raise ChangeControlError("approval must identify the exact change hash and approver")
            if item.change_class in self.PROTECTED_CLASSES and not explicit_user_approval:
                raise ChangeControlError("protected change requires explicit user approval")
            updated = ChangeRequest(**{**item.__dict__, "status": ChangeStatus.APPROVED}) if hasattr(item, "__dict__") else ChangeRequest(
                item.change_id, item.requester, item.reason, item.change_class, item.scope,
                item.affected_divisions, ChangeStatus.APPROVED, item.content_hash, approver,
                approved_hash, item.history + ("approved",), item.impact_refs)
            self._changes[change_id] = updated
            return updated

    def mark_implemented(self, change_id: str) -> ChangeRequest:
        return self._transition(change_id, ChangeStatus.IMPLEMENTED, "implemented",
                                required=ChangeStatus.APPROVED)

    def mark_verified(self, change_id: str, evidence_ref: str) -> ChangeRequest:
        if not evidence_ref:
            raise ChangeControlError("verification evidence is required")
        return self._transition(change_id, ChangeStatus.VERIFIED, "verified",
                                required=ChangeStatus.IMPLEMENTED)

    def mark_released(self, change_id: str, release_ref: str) -> ChangeRequest:
        if not release_ref:
            raise ChangeControlError("release evidence is required")
        return self._transition(change_id, ChangeStatus.RELEASED, "released",
                                required=ChangeStatus.VERIFIED)

    def create_snapshot(self, snapshot_id: str, environment: str, schema_version: str,
                        source_commit: str, values: tuple[ConfigValue, ...],
                        mandatory_keys: tuple[str, ...] = ()) -> ConfigSnapshot:
        if not all((snapshot_id, environment, schema_version, source_commit)):
            raise ChangeControlError("snapshot metadata is required")
        keys = [v.key for v in values]
        if len(set(keys)) != len(keys):
            raise ChangeControlError("configuration keys must be unique")
        missing = set(mandatory_keys) - set(keys)
        if missing:
            raise ChangeControlError("mandatory configuration keys are missing")
        digest = _digest([(v.key, v.value, v.owner, v.description, v.allowed_values,
                           v.minimum, v.maximum) for v in sorted(values, key=lambda x: x.key)])
        snapshot = ConfigSnapshot(snapshot_id, environment, schema_version, source_commit,
                                  tuple(values), digest)
        with self._lock:
            if snapshot_id in self._snapshots:
                raise ChangeControlError("snapshot IDs are immutable and cannot be reused")
            self._snapshots[snapshot_id] = snapshot
        return snapshot

    def get_change(self, change_id: str) -> ChangeRequest:
        with self._lock:
            return self._get(change_id)

    def get_snapshot(self, snapshot_id: str) -> ConfigSnapshot:
        with self._lock:
            try:
                return self._snapshots[snapshot_id]
            except KeyError as exc:
                raise ChangeControlError("unknown configuration snapshot") from exc

    def _get(self, change_id: str) -> ChangeRequest:
        try:
            return self._changes[change_id]
        except KeyError as exc:
            raise ChangeControlError("unknown change request") from exc

    def _transition(self, change_id: str, status: ChangeStatus, event: str,
                    required: ChangeStatus = ChangeStatus.PROPOSED) -> ChangeRequest:
        with self._lock:
            item = self._get(change_id)
            if item.status != required:
                raise ChangeControlError(f"change must be {required.value}")
            updated = ChangeRequest(item.change_id, item.requester, item.reason,
                item.change_class, item.scope, item.affected_divisions, status,
                item.content_hash, item.approval_actor, item.approval_hash,
                item.history + (event,), item.impact_refs)
            self._changes[change_id] = updated
            return updated
