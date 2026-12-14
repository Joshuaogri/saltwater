"""Compact BP41 notification and reporting services (text-first, in-memory reference adapter).

Source domains retain authoritative facts. This module stores derived notification/report
records only; it never creates incidents, cases, tasks, findings or personnel actions.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from threading import RLock
from typing import Callable
from uuid import UUID, uuid4


class BP41Error(ValueError):
    pass


class Priority(str, Enum):
    INFORMATIONAL = "informational"
    ADVISORY = "advisory"
    WARNING = "warning"
    URGENT = "urgent"


class DeliveryState(str, Enum):
    QUEUED = "queued"
    DELIVERED = "delivered"
    FAILED = "failed"
    UNKNOWN = "unknown"


class InteractionState(str, Enum):
    UNREAD = "unread"
    READ = "read"
    ACKNOWLEDGED = "acknowledged"
    DISMISSED = "dismissed"
    ARCHIVED = "archived"


class ReportState(str, Enum):
    ISSUED = "issued"
    PARTIAL = "partial"


def _required(value: str, label: str, limit: int = 240) -> str:
    if not isinstance(value, str) or not value.strip() or len(value) > limit:
        raise BP41Error(f"invalid {label}")
    return value.strip()


def _source_resource(value: str) -> str:
    source = _required(value, "source reference")
    return source if source.startswith("source:") else f"source:{source}"


def _actor(value: str) -> str:
    value = _required(value, "actor reference", 200)
    if not value.startswith(("player:", "npc-director:", "service:")):
        raise BP41Error("actor must be the player, NPC Director or a named service")
    return value


@dataclass(frozen=True, slots=True)
class Notification:
    notification_id: UUID
    source_ref: str
    rule_id: str
    recipient_ref: str
    priority: Priority
    title: str
    body: str
    channel: str
    actor_ref: str
    created_tick: int
    idempotency_key: str
    delivery_state: DeliveryState = DeliveryState.QUEUED
    interaction_state: InteractionState = InteractionState.UNREAD
    delivery_receipt_ref: str | None = None


@dataclass(frozen=True, slots=True)
class DeliveryResult:
    """Provider-facing delivery metadata; deliberately excludes notification content."""
    notification_id: UUID
    delivery_state: DeliveryState
    interaction_state: InteractionState
    delivery_receipt_ref: str | None = None


@dataclass(frozen=True, slots=True)
class ReportSnapshot:
    report_id: UUID
    report_type: str
    scope: str
    period_label: str
    source_refs: tuple[str, ...]
    content: str
    state: ReportState
    limitations: tuple[str, ...]
    template_version: int
    actor_ref: str
    generated_tick: int
    supersedes_report_id: UUID | None = None


class NotificationReportService:
    """Small reference service; persistence and provider delivery are injected elsewhere."""

    def __init__(
        self,
        authorize: Callable[[str, str, str, str], bool] | None = None,
        authorize_service: Callable[[str, str, str], bool] | None = None,
    ) -> None:
        self._authorize = authorize
        self._authorize_service = authorize_service
        self._lock = RLock()
        self._notifications: dict[UUID, Notification] = {}
        self._notification_keys: dict[str, UUID] = {}
        self._reports: dict[UUID, ReportSnapshot] = {}
        self._latest_report: dict[tuple[str, str], UUID] = {}

    def _require_access(self, actor_ref: str, action: str, resource: str, purpose: str) -> None:
        actor_ref = _actor(actor_ref)
        if not callable(self._authorize):
            raise BP41Error("BP42 authorization provider is not connected")
        try:
            allowed = self._authorize(actor_ref, action, resource, purpose)
        except Exception as exc:
            raise BP41Error("BP42 authorization is unavailable") from exc
        if allowed is not True:
            raise BP41Error("notification/report access denied")

    def _require_service_access(self, actor_ref: str, action: str, resource: str) -> None:
        actor_ref = _actor(actor_ref)
        if not actor_ref.startswith("service:"):
            raise BP41Error("provider delivery requires a named service actor")
        if not callable(self._authorize_service):
            raise BP41Error("BP42 service authorization provider is not connected")
        try:
            allowed = self._authorize_service(actor_ref, action, resource)
        except Exception as exc:
            raise BP41Error("service authorization is unavailable") from exc
        if allowed is not True:
            raise BP41Error("provider service action denied")

    def create_notification(
        self, *, source_ref: str, rule_id: str, recipient_ref: str,
        priority: Priority, title: str, body: str, channel: str,
        actor_ref: str, created_tick: int, idempotency_key: str,
    ) -> Notification:
        source_ref = _required(source_ref, "source reference")
        rule_id = _required(rule_id, "rule ID", 100)
        recipient_ref = _required(recipient_ref, "recipient reference")
        title = _required(title, "title", 200)
        body = _required(body, "body", 8000)
        channel = _required(channel, "channel", 40)
        actor_ref = _actor(actor_ref)
        idempotency_key = _required(idempotency_key, "idempotency key", 200)
        if not isinstance(priority, Priority):
            raise BP41Error("priority must be a registered Priority")
        if type(created_tick) is not int or created_tick < 0:
            raise BP41Error("created tick must be a nonnegative integer")
        self._require_access(actor_ref, "read", _source_resource(source_ref), "notification_source")
        self._require_access(actor_ref, "notification.create", recipient_ref, "notification_dispatch")
        with self._lock:
            existing_id = self._notification_keys.get(idempotency_key)
            if existing_id is not None:
                existing = self._notifications[existing_id]
                expected = (source_ref, rule_id, recipient_ref, priority, title, body, channel, actor_ref, created_tick)
                actual = (existing.source_ref, existing.rule_id, existing.recipient_ref, existing.priority,
                          existing.title, existing.body, existing.channel, existing.actor_ref, existing.created_tick)
                if actual != expected:
                    raise BP41Error("idempotency key conflicts with existing notification")
                return existing
            item = Notification(uuid4(), source_ref, rule_id, recipient_ref, priority,
                                title, body, channel, actor_ref, created_tick, idempotency_key)
            self._notifications[item.notification_id] = item
            self._notification_keys[idempotency_key] = item.notification_id
            return item

    def record_delivery(self, notification_id: UUID, state: DeliveryState,
                        receipt_ref: str | None = None, *, actor_ref: str) -> DeliveryResult:
        if not isinstance(state, DeliveryState) or state == DeliveryState.QUEUED:
            raise BP41Error("delivery result must be delivered, failed or unknown")
        if state == DeliveryState.DELIVERED:
            receipt_ref = _required(receipt_ref or "", "provider delivery receipt")
        elif receipt_ref is not None:
            raise BP41Error("only confirmed delivery may carry a provider receipt")
        self._require_service_access(actor_ref, "notification.delivery.record",
                                     f"notification:{notification_id}")
        with self._lock:
            item = self._get_notification(notification_id)
            if item.delivery_state != DeliveryState.QUEUED:
                if (item.delivery_state, item.delivery_receipt_ref) == (state, receipt_ref):
                    return DeliveryResult(item.notification_id, item.delivery_state,
                                          item.interaction_state, item.delivery_receipt_ref)
                raise BP41Error("delivery outcome is already recorded; reconcile before retry")
            updated = Notification(**{**item.__dict__, "delivery_state": state,
                                      "delivery_receipt_ref": receipt_ref}) if hasattr(item, "__dict__") else None
            if updated is None:
                from dataclasses import replace
                updated = replace(item, delivery_state=state, delivery_receipt_ref=receipt_ref)
            self._notifications[notification_id] = updated
            return DeliveryResult(updated.notification_id, updated.delivery_state,
                                  updated.interaction_state, updated.delivery_receipt_ref)

    def interact(self, notification_id: UUID, recipient_ref: str,
                 state: InteractionState, *, actor_ref: str) -> Notification:
        recipient_ref = _required(recipient_ref, "recipient reference")
        if not isinstance(state, InteractionState) or state == InteractionState.UNREAD:
            raise BP41Error("interaction must be read, acknowledged, dismissed or archived")
        self._require_access(actor_ref, "notification.interact",
                             f"notification:{notification_id}", "recipient_interaction")
        with self._lock:
            item = self._get_notification(notification_id)
            if item.recipient_ref != recipient_ref:
                raise BP41Error("notification belongs to a different recipient")
        self._require_access(actor_ref, "notification.interact.recipient",
                             recipient_ref, "recipient_interaction")
        with self._lock:
            item = self._get_notification(notification_id)
            if item.recipient_ref != recipient_ref:
                raise BP41Error("notification recipient changed during interaction")
        self._require_access(actor_ref, "read", _source_resource(item.source_ref), "notification_source")
        with self._lock:
            item = self._get_notification(notification_id)
            if item.recipient_ref != recipient_ref:
                raise BP41Error("notification recipient changed during interaction")
            from dataclasses import replace
            updated = replace(item, interaction_state=state)
            self._notifications[notification_id] = updated
            return updated

    def get_notification(self, notification_id: UUID, *, actor_ref: str) -> Notification:
        # Check the opaque identifier first, then enforce the recipient scope
        # before returning any notification fields. The second decision prevents
        # a broad notification-read grant from silently becoming cross-recipient access.
        self._require_access(actor_ref, "notification.read",
                             f"notification:{notification_id}", "notification_access")
        with self._lock:
            item = self._get_notification(notification_id)
        self._require_access(actor_ref, "notification.read.recipient",
                             item.recipient_ref, "notification_access")
        # Source access can be revoked after delivery; notification read
        # permission must not become a durable copy of the original source grant.
        self._require_access(actor_ref, "read", f"source:{item.source_ref}", "notification_source")
        return item

    def _get_notification(self, notification_id: UUID) -> Notification:
        try:
            return self._notifications[notification_id]
        except KeyError as exc:
            raise BP41Error("notification not found") from exc

    def issue_report(
        self, *, report_type: str, scope: str, period_label: str,
        source_refs: tuple[str, ...], content: str, actor_ref: str,
        generated_tick: int, template_version: int = 1,
        limitations: tuple[str, ...] = (), partial: bool = False,
        authorize: Callable[[str, tuple[str, ...]], bool],
        redact: Callable[[str, tuple[str, ...]], str],
    ) -> ReportSnapshot:
        report_type = _required(report_type, "report type", 80)
        scope = _required(scope, "report scope", 200)
        period_label = _required(period_label, "report period", 100)
        actor_ref = _actor(actor_ref)
        if not source_refs or any(not isinstance(x, str) or not x.strip() for x in source_refs):
            raise BP41Error("report requires explicit source references")
        if len(set(source_refs)) != len(source_refs):
            raise BP41Error("report source references must be unique")
        if type(generated_tick) is not int or generated_tick < 0:
            raise BP41Error("generated tick must be a nonnegative integer")
        if type(template_version) is not int or template_version < 1:
            raise BP41Error("template version must be positive")
        self._require_access(actor_ref, "report.issue", scope, "report_generation")
        # A report-level permission does not imply permission to read every source.
        # Check each source through the same BP42 boundary before caller-side
        # domain checks or redaction can expose it to report generation.
        for source_ref in source_refs:
            self._require_access(actor_ref, "report.source.read", source_ref, "report_generation")
        if not callable(authorize) or authorize(scope, tuple(source_refs)) is not True:
            raise BP41Error("report access denied")
        if not callable(redact):
            raise BP41Error("approved redaction function is required")
        safe_content = redact(content, tuple(source_refs))
        safe_content = _required(safe_content, "redacted report content", 50000)
        key = (report_type, scope)
        with self._lock:
            prior = self._latest_report.get(key)
            item = ReportSnapshot(uuid4(), report_type, scope, period_label,
                                  tuple(source_refs), safe_content,
                                  ReportState.PARTIAL if partial else ReportState.ISSUED,
                                  tuple(_required(x, "limitation", 500) for x in limitations),
                                  template_version, actor_ref, generated_tick, prior)
            self._reports[item.report_id] = item
            self._latest_report[key] = item.report_id
            return item

    def _require_report_sources(self, report: ReportSnapshot, actor_ref: str, purpose: str) -> None:
        for source_ref in report.source_refs:
            self._require_access(actor_ref, "report.source.read", source_ref, purpose)

    def get_report(self, report_id: UUID, *, actor_ref: str) -> ReportSnapshot:
        self._require_access(actor_ref, "report.read", f"report:{report_id}", "report_access")
        with self._lock:
            try:
                item = self._reports[report_id]
            except KeyError as exc:
                raise BP41Error("report not found") from exc
        self._require_report_sources(item, actor_ref, "report_access")
        return item

    def export_report(self, report_id: UUID, *, actor_ref: str) -> ReportSnapshot:
        """Return an exportable snapshot only after a distinct export grant and source rechecks.

        This is the service boundary for export adapters; it does not create a public
        download URL or bypass the host's own authorization and response controls.
        """
        self._require_access(actor_ref, "report.export", f"report:{report_id}", "report_export")
        return self.get_report(report_id, actor_ref=actor_ref)

    def report_history(self, report_type: str, scope: str, *, actor_ref: str) -> tuple[ReportSnapshot, ...]:
        self._require_access(actor_ref, "report.history", f"{report_type}:{scope}", "report_access")
        with self._lock:
            current = self._latest_report.get((report_type, scope))
            chain: list[ReportSnapshot] = []
            while current is not None:
                item = self._reports[current]
                chain.append(item)
                current = item.supersedes_report_id
            ordered = tuple(reversed(chain))
        # History is content-bearing: authorize every historical source before
        # returning any snapshot, not just the report-series identifier.
        for report in ordered:
            self._require_report_sources(report, actor_ref, "report_access")
        return ordered
