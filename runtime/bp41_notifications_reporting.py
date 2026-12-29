"""BP41 notification and report services over authoritative source-domain records.

Source domains retain authoritative facts. This module stores derived notifications and
redacted report snapshots only; it never creates incidents, cases, tasks, findings or personnel actions.
Report snapshots use the injected BP38 record store when configured.
"""
from __future__ import annotations

from dataclasses import dataclass, field, replace
import hashlib
import json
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
    delivery_provider_ref: str | None = None


@dataclass(frozen=True, slots=True)
class DeliveryResult:
    """Provider-facing delivery metadata; deliberately excludes notification content."""
    notification_id: UUID
    delivery_state: DeliveryState
    interaction_state: InteractionState
    delivery_receipt_ref: str | None = None
    provider_ref: str | None = None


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
    idempotency_key: str = ""
    source_versions: tuple[str, ...] = ()
    query_definition: str = ""
    output_sha256: str = ""
    reconciliation_state: str = "unverified"


class NotificationReportService:
    """Notification reference service with optional durable BP38 report snapshots."""

    def __init__(
        self,
        authorize: Callable[[str, str, str, str], bool] | None = None,
        authorize_service: Callable[[str, str, str], bool] | None = None,
        record_store=None,
        tick_provider: Callable[[], int] | None = None,
    ) -> None:
        self._authorize = authorize
        self._authorize_service = authorize_service
        self._record_store = record_store
        self._tick_provider = tick_provider
        self._lock = RLock()
        self._notifications: dict[UUID, Notification] = {}
        self._notification_keys: dict[str, UUID] = {}
        self._delivery_receipts: dict[UUID, DeliveryResult] = {}
        self._reports: dict[UUID, ReportSnapshot] = {}
        self._latest_report: dict[tuple[str, str], UUID] = {}

    @staticmethod
    def _store_actor(actor_ref: str) -> str:
        if actor_ref.startswith("player:"):
            return "player"
        if actor_ref.startswith("npc-director:"):
            return actor_ref
        # Named BP42 services are audited through the NPC Director's
        # bounded reporting authority; the original service remains in payload.
        return "npc-director:main"

    @staticmethod
    def _store_authority_actor(actor_ref: str) -> str:
        return actor_ref if actor_ref.startswith(("player:", "npc-director:")) else "npc-director:main"

    @staticmethod
    def _record_idempotency_key(value: str) -> str:
        return "bp41-report:" + hashlib.sha256(value.encode("utf-8")).hexdigest()

    @staticmethod
    def _report_payload(item: ReportSnapshot) -> dict:
        return {
            "report_id": str(item.report_id),
            "report_type": item.report_type,
            "scope": item.scope,
            "period_label": item.period_label,
            "source_refs": list(item.source_refs),
            "source_versions": list(item.source_versions),
            "query_definition": item.query_definition,
            "content": item.content,
            "state": item.state.value,
            "limitations": list(item.limitations),
            "template_version": item.template_version,
            "actor_ref": item.actor_ref,
            "generated_tick": item.generated_tick,
            "supersedes_report_id": str(item.supersedes_report_id) if item.supersedes_report_id else None,
            "idempotency_key": item.idempotency_key,
            "output_sha256": item.output_sha256,
            "reconciliation_state": item.reconciliation_state,
        }

    @staticmethod
    def _report_from_payload(payload: dict) -> ReportSnapshot:
        try:
            item = ReportSnapshot(
                UUID(payload["report_id"]), payload["report_type"], payload["scope"],
                payload["period_label"], tuple(payload["source_refs"]), payload["content"],
                ReportState(payload["state"]), tuple(payload["limitations"]),
                int(payload["template_version"]), payload["actor_ref"],
                int(payload["generated_tick"]),
                UUID(payload["supersedes_report_id"]) if payload.get("supersedes_report_id") else None,
                payload["idempotency_key"], tuple(payload.get("source_versions", ())),
                payload.get("query_definition", ""), payload["output_sha256"],
                payload.get("reconciliation_state", "unverified"),
            )
            digest_payload = json.dumps(
                [item.report_type, item.scope, item.period_label, item.source_refs,
                 item.source_versions, item.content, item.template_version,
                 item.limitations, item.query_definition, item.reconciliation_state],
                ensure_ascii=False, sort_keys=True, separators=(",", ":"),
            )
            expected_digest = hashlib.sha256(digest_payload.encode("utf-8")).hexdigest()
            if expected_digest != item.output_sha256:
                raise BP41Error("stored report snapshot digest mismatch")
            return item
        except (KeyError, TypeError, ValueError) as exc:
            raise BP41Error("stored report snapshot is malformed") from exc

    def _load_reports(self, actor_ref: str) -> None:
        if self._record_store is None:
            return
        authority_actor = self._store_authority_actor(actor_ref)
        try:
            records = self._record_store.list_records(
                "bp41", "report_snapshot", actor_ref=authority_actor,
            )
            decoded = [self._report_from_payload(record.payload()) for record in records]
        except Exception as exc:
            raise BP41Error("durable report store is unavailable") from exc
        with self._lock:
            for item in decoded:
                self._reports[item.report_id] = item
            for item in decoded:
                key = (item.report_type, item.scope)
                current_id = self._latest_report.get(key)
                if item.supersedes_report_id is not None and (
                    current_id is None or current_id == item.supersedes_report_id
                ):
                    self._latest_report[key] = item.report_id
                elif current_id is None:
                    self._latest_report[key] = item.report_id

    def _persist_report(self, item: ReportSnapshot) -> None:
        if self._record_store is None:
            return
        try:
            self._record_store.create_record(
                owner_domain="bp41", record_type="report_snapshot", schema_version=1,
                payload=self._report_payload(item), references=(),
                source_ref=f"report:{item.report_id}",
                actor_ref=self._store_actor(item.actor_ref),
                recorded_tick=item.generated_tick,
                idempotency_key=self._record_idempotency_key(item.idempotency_key),
                authorization_actor_ref=self._store_authority_actor(item.actor_ref),
            )
        except Exception as exc:
            raise BP41Error("report snapshot could not be persisted") from exc

    def list_reports(self, *, actor_ref: str) -> tuple[ReportSnapshot, ...]:
        self._require_access(actor_ref, "report.list", "reports:all", "report_access")
        self._load_reports(actor_ref)
        with self._lock:
            items = tuple(sorted(self._reports.values(),
                                 key=lambda item: (item.generated_tick, str(item.report_id)),
                                 reverse=True))
        visible = []
        for item in items:
            try:
                self._require_access(actor_ref, "report.read", f"report:{item.report_id}", "report_access")
                self._require_report_sources(item, actor_ref, "report_access")
            except BP41Error:
                continue
            visible.append(item)
        return tuple(visible)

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

    @staticmethod
    def _delivery_from_payload(payload: dict, actor_ref: str) -> DeliveryResult:
        required = {
            "notification_id", "delivery_state", "provider_ref", "receipt_ref",
            "service_actor_ref", "recorded_tick", "idempotency_key",
        }
        if not isinstance(payload, dict) or set(payload) != required:
            raise BP41Error("stored provider receipt fields do not match the BP41 contract")
        try:
            notification_id = UUID(payload["notification_id"])
            if str(notification_id) != payload["notification_id"]:
                raise ValueError("non-canonical notification UUID")
            state = DeliveryState(payload["delivery_state"])
            if state == DeliveryState.QUEUED:
                raise ValueError("queued is not a terminal delivery result")
            provider_ref = _required(payload["provider_ref"], "provider reference", 160)
            service_actor_ref = _actor(payload["service_actor_ref"])
            if not service_actor_ref.startswith("service:") or service_actor_ref != actor_ref:
                raise ValueError("receipt belongs to a different service actor")
            tick = payload["recorded_tick"]
            if type(tick) is not int or tick < 0:
                raise ValueError("invalid receipt tick")
            if payload["idempotency_key"] != f"bp41-delivery:{notification_id}":
                raise ValueError("invalid receipt idempotency key")
            receipt_ref = payload["receipt_ref"]
            if state == DeliveryState.DELIVERED:
                receipt_ref = _required(receipt_ref or "", "provider delivery receipt")
            elif receipt_ref is not None:
                raise ValueError("non-delivered outcome cannot carry a success receipt")
            return DeliveryResult(
                notification_id, state, InteractionState.UNREAD, receipt_ref, provider_ref,
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise BP41Error("stored provider receipt is malformed") from exc

    def _load_delivery_receipts(self, actor_ref: str) -> None:
        if self._record_store is None:
            return
        try:
            records = self._record_store.list_records(
                "bp41", "notification_delivery",
                actor_ref=self._store_authority_actor(actor_ref),
            )
            decoded = {}
            for record in records:
                item = self._delivery_from_payload(record.payload(), actor_ref)
                prior = decoded.get(item.notification_id)
                if prior is not None and prior != item:
                    raise BP41Error("conflicting durable provider receipts share a notification ID")
                decoded[item.notification_id] = item
        except BP41Error:
            raise
        except Exception as exc:
            raise BP41Error("durable provider receipt store is unavailable") from exc
        with self._lock:
            for notification_id, item in decoded.items():
                prior = self._delivery_receipts.get(notification_id)
                if prior is not None and prior != item:
                    raise BP41Error("durable provider receipt conflicts with cached outcome")
            self._delivery_receipts.update(decoded)

    def record_delivery(self, notification_id: UUID, state: DeliveryState,
                        receipt_ref: str | None = None, *, actor_ref: str,
                        provider_ref: str | None = None) -> DeliveryResult:
        if not isinstance(notification_id, UUID):
            raise BP41Error("notification ID must be a UUID")
        if not isinstance(state, DeliveryState) or state == DeliveryState.QUEUED:
            raise BP41Error("delivery result must be delivered, failed or unknown")
        if state == DeliveryState.DELIVERED:
            receipt_ref = _required(receipt_ref or "", "provider delivery receipt")
        elif receipt_ref is not None:
            raise BP41Error("only confirmed delivery may carry a provider receipt")
        self._require_service_access(actor_ref, "notification.delivery.record",
                                     f"notification:{notification_id}")
        if self._record_store is not None:
            provider_ref = _required(provider_ref or "", "provider reference", 160)
            self._load_delivery_receipts(actor_ref)
            with self._lock:
                prior = self._delivery_receipts.get(notification_id)
                if prior is not None:
                    if (prior.delivery_state, prior.delivery_receipt_ref, prior.provider_ref) == (
                        state, receipt_ref, provider_ref,
                    ):
                        return prior
                    raise BP41Error("delivery outcome is already recorded; reconcile before retry")
                item = self._get_notification(notification_id)
                if item.delivery_state != DeliveryState.QUEUED:
                    raise BP41Error("delivery outcome is already recorded; reconcile before retry")
            if not callable(self._tick_provider):
                raise BP41Error("durable provider receipts require a trusted simulation tick provider")
            tick = self._tick_provider()
            if type(tick) is not int or tick < 0:
                raise BP41Error("provider receipt tick is unavailable")
            payload = {
                "notification_id": str(notification_id),
                "delivery_state": state.value,
                "provider_ref": provider_ref,
                "receipt_ref": receipt_ref,
                "service_actor_ref": actor_ref,
                "recorded_tick": tick,
                "idempotency_key": f"bp41-delivery:{notification_id}",
            }
            try:
                self._record_store.create_record(
                    owner_domain="bp41", record_type="notification_delivery",
                    schema_version=1, payload=payload, references=(),
                    source_ref=f"notification:{notification_id}",
                    actor_ref=self._store_actor(actor_ref), recorded_tick=tick,
                    idempotency_key=f"bp41-delivery:{notification_id}",
                    authorization_actor_ref=self._store_authority_actor(actor_ref),
                )
            except Exception as exc:
                raise BP41Error("provider delivery receipt could not be persisted") from exc
            result = DeliveryResult(
                notification_id, state, item.interaction_state, receipt_ref, provider_ref,
            )
            with self._lock:
                self._delivery_receipts[notification_id] = result
                self._notifications[notification_id] = replace(
                    item, delivery_state=state, delivery_receipt_ref=receipt_ref,
                    delivery_provider_ref=provider_ref,
                )
            return result

        with self._lock:
            item = self._get_notification(notification_id)
            if item.delivery_state != DeliveryState.QUEUED:
                if (item.delivery_state, item.delivery_receipt_ref) == (state, receipt_ref):
                    return DeliveryResult(item.notification_id, item.delivery_state,
                                          item.interaction_state, item.delivery_receipt_ref,
                                          provider_ref)
                raise BP41Error("delivery outcome is already recorded; reconcile before retry")
            updated = replace(
                item, delivery_state=state, delivery_receipt_ref=receipt_ref,
                delivery_provider_ref=provider_ref,
            )
            self._notifications[notification_id] = updated
            return DeliveryResult(updated.notification_id, updated.delivery_state,
                                  updated.interaction_state, updated.delivery_receipt_ref,
                                  provider_ref)

    def get_delivery_result(self, notification_id: UUID, *, actor_ref: str) -> DeliveryResult:
        if not isinstance(notification_id, UUID):
            raise BP41Error("notification ID must be a UUID")
        self._require_service_access(actor_ref, "notification.delivery.read",
                                     f"notification:{notification_id}")
        self._load_delivery_receipts(actor_ref)
        with self._lock:
            if self._record_store is not None:
                try:
                    return self._delivery_receipts[notification_id]
                except KeyError as exc:
                    raise BP41Error("provider delivery receipt not found") from exc
            item = self._get_notification(notification_id)
            return DeliveryResult(
                item.notification_id, item.delivery_state, item.interaction_state,
                item.delivery_receipt_ref, item.delivery_provider_ref,
            )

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
        idempotency_key: str | None = None,
        source_versions: tuple[str, ...] = (),
        query_definition: str = "",
        reconciliation_state: str = "unverified",
    ) -> ReportSnapshot:
        report_type = _required(report_type, "report type", 80)
        scope = _required(scope, "report scope", 200)
        period_label = _required(period_label, "report period", 100)
        actor_ref = _actor(actor_ref)
        if not source_refs or any(not isinstance(x, str) or not x.strip() for x in source_refs):
            raise BP41Error("report requires explicit source references")
        source_refs = tuple(_required(x, "source reference") for x in source_refs)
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
        source_versions = tuple(_required(x, "source version", 200) for x in source_versions)
        safe_limitations = tuple(_required(x, "limitation", 500) for x in limitations)
        if len(source_versions) not in (0, len(source_refs)):
            raise BP41Error("source versions must be omitted or align one-to-one with source references")
        query_definition = query_definition.strip() if isinstance(query_definition, str) else ""
        if len(query_definition) > 2000:
            raise BP41Error("report query definition is too long")
        reconciliation_state = _required(reconciliation_state, "reconciliation state", 40)
        if reconciliation_state not in {"unverified", "reconciled", "partial"}:
            raise BP41Error("invalid report reconciliation state")
        stable_key = _required(
            idempotency_key or hashlib.sha256(json.dumps(
                [report_type, scope, period_label, source_refs, generated_tick, template_version],
                sort_keys=True, separators=(",", ":"),
            ).encode("utf-8")).hexdigest(),
            "report idempotency key", 200,
        )
        digest_payload = json.dumps(
            [report_type, scope, period_label, source_refs, source_versions,
             safe_content, template_version, safe_limitations, query_definition,
             reconciliation_state],
            ensure_ascii=False, sort_keys=True, separators=(",", ":"),
        )
        output_sha256 = hashlib.sha256(digest_payload.encode("utf-8")).hexdigest()
        key = (report_type, scope)
        self._load_reports(actor_ref)
        with self._lock:
            existing = next((item for item in self._reports.values()
                             if item.idempotency_key == stable_key), None)
            if existing is not None:
                expected = (report_type, scope, period_label, tuple(source_refs), safe_content,
                            ReportState.PARTIAL if partial else ReportState.ISSUED,
                            template_version, safe_limitations, source_versions,
                            query_definition, reconciliation_state, output_sha256,
                            actor_ref, generated_tick)
                actual = (existing.report_type, existing.scope, existing.period_label,
                          existing.source_refs, existing.content, existing.state,
                          existing.template_version, existing.limitations, existing.source_versions,
                          existing.query_definition, existing.reconciliation_state, existing.output_sha256,
                          existing.actor_ref, existing.generated_tick)
                if actual != expected:
                    raise BP41Error("report idempotency key conflicts with existing snapshot")
                return existing
            prior = self._latest_report.get(key)
            item = ReportSnapshot(
                uuid4(), report_type, scope, period_label, tuple(source_refs), safe_content,
                ReportState.PARTIAL if partial else ReportState.ISSUED,
                safe_limitations,
                template_version, actor_ref, generated_tick, prior, stable_key,
                source_versions, query_definition, output_sha256, reconciliation_state,
            )
            self._persist_report(item)
            self._reports[item.report_id] = item
            self._latest_report[key] = item.report_id
            return item

    def _require_report_sources(self, report: ReportSnapshot, actor_ref: str, purpose: str) -> None:
        for source_ref in report.source_refs:
            self._require_access(actor_ref, "report.source.read", source_ref, purpose)

    def get_report(self, report_id: UUID, *, actor_ref: str) -> ReportSnapshot:
        self._require_access(actor_ref, "report.read", f"report:{report_id}", "report_access")
        self._load_reports(actor_ref)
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
        self._load_reports(actor_ref)
        with self._lock:
            current = self._latest_report.get((report_type, scope))
            chain: list[ReportSnapshot] = []
            seen: set[UUID] = set()
            while current is not None and current not in seen:
                seen.add(current)
                item = self._reports[current]
                chain.append(item)
                current = item.supersedes_report_id
            ordered = tuple(reversed(chain))
        # History is content-bearing: authorize every historical source before
        # returning any snapshot, not just the report-series identifier.
        for report in ordered:
            self._require_report_sources(report, actor_ref, "report_access")
        return ordered
