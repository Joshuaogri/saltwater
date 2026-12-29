import unittest

from runtime.bp41_notifications_reporting import (
    BP41Error, DeliveryState, InteractionState, NotificationReportService, Priority, ReportState,
)


class BP41Tests(unittest.TestCase):
    def setUp(self):
        self.service = NotificationReportService(
            authorize=lambda actor, action, resource, purpose: True,
            authorize_service=lambda actor, action, resource: actor == "service:bp41-delivery",
        )

    def notification(self, **overrides):
        values = dict(source_ref="source:incident:12", rule_id="rule:incident-update",
                      recipient_ref="npc:officer:7", priority=Priority.WARNING,
                      title="Incident update", body="A source-referenced update.",
                      channel="in_game", actor_ref="npc-director:main",
                      created_tick=8, idempotency_key="incident12:officer7")
        values.update(overrides)
        return self.service.create_notification(**values)

    def test_notification_source_and_recipient_are_both_gated_by_real_bp42_policy(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
        )
        actor = "npc-director:main"
        grants = (
            GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                      "source:incident:12", "notification_source"),
            GameGrant(GameActorKind.NPC_DIRECTOR, "notification.create",
                      "npc:officer:7", "notification_dispatch"),
        )
        policy = GameAccessPolicy(grants, InMemoryGameAccessAudit(), "bp41-real-bp42")
        service = NotificationReportService(
            authorize=policy.authorizer(),
            authorize_service=lambda actor_ref, action, resource: False,
        )
        item = service.create_notification(
            source_ref="incident:12", rule_id="rule:incident-update",
            recipient_ref="npc:officer:7", priority=Priority.WARNING,
            title="Incident update", body="Source-authorised update.",
            channel="in_game", actor_ref=actor, created_tick=8,
            idempotency_key="bp42-notification-source",
        )
        self.assertEqual(item.source_ref, "incident:12")
        denied_policy = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "notification.create",
                      "npc:officer:7", "notification_dispatch"),
        ), InMemoryGameAccessAudit(), "bp41-deny-source")
        denied_service = NotificationReportService(
            authorize=denied_policy.authorizer(),
            authorize_service=lambda actor_ref, action, resource: False,
        )
        with self.assertRaises(BP41Error):
            denied_service.create_notification(
                source_ref="incident:12", rule_id="rule:incident-update",
                recipient_ref="npc:officer:7", priority=Priority.WARNING,
                title="Incident update", body="No source authority.",
                channel="in_game", actor_ref=actor, created_tick=8,
                idempotency_key="bp42-notification-denied",
            )

    def test_notification_creation_and_idempotent_replay(self):
        first = self.notification()
        self.assertEqual(self.notification(), first)
        self.assertEqual(first.delivery_state, DeliveryState.QUEUED)

    def test_idempotency_conflict_rejected(self):
        self.notification()
        with self.assertRaises(BP41Error):
            self.notification(body="Different content")

    def test_delivery_requires_provider_receipt_and_is_not_acknowledgement(self):
        item = self.notification()
        with self.assertRaises(BP41Error):
            self.service.record_delivery(item.notification_id, DeliveryState.DELIVERED, actor_ref="service:bp41-delivery")
        delivered = self.service.record_delivery(item.notification_id, DeliveryState.DELIVERED, "provider:receipt:1", actor_ref="service:bp41-delivery")
        self.assertEqual(delivered.interaction_state, InteractionState.UNREAD)
        self.assertEqual(delivered.delivery_state, DeliveryState.DELIVERED)
        self.assertEqual(delivered.notification_id, item.notification_id)
        self.assertFalse(hasattr(delivered, "body"))
        self.assertFalse(hasattr(delivered, "source_ref"))
        replay = self.service.record_delivery(
            item.notification_id, DeliveryState.DELIVERED, "provider:receipt:1",
            actor_ref="service:bp41-delivery",
        )
        self.assertEqual(replay, delivered)

    def test_provider_delivery_receipt_is_durable_and_replayable_after_service_restart(self):
        from runtime.bp38_record_store import InMemoryRecordStore

        store = InMemoryRecordStore()
        authorize_service = lambda actor, action, resource: actor == "service:bp41-delivery"
        service = NotificationReportService(
            authorize=lambda actor, action, resource, purpose: True,
            authorize_service=authorize_service,
            record_store=store,
            tick_provider=lambda: 44,
        )
        item = service.create_notification(
            source_ref="incident:durable", rule_id="rule:durable",
            recipient_ref="npc:officer:7", priority=Priority.INFORMATIONAL,
            title="Delivery status", body="Provider metadata only.",
            channel="external", actor_ref="npc-director:main", created_tick=40,
            idempotency_key="durable-provider-receipt",
        )
        delivered = service.record_delivery(
            item.notification_id, DeliveryState.DELIVERED, "provider:receipt:44",
            actor_ref="service:bp41-delivery", provider_ref="provider:mail-gateway",
        )
        self.assertEqual(delivered.delivery_state, DeliveryState.DELIVERED)
        self.assertEqual(delivered.provider_ref, "provider:mail-gateway")
        self.assertEqual(delivered.delivery_receipt_ref, "provider:receipt:44")
        self.assertFalse(hasattr(delivered, "body"))

        restarted = NotificationReportService(
            authorize=lambda actor, action, resource, purpose: True,
            authorize_service=authorize_service,
            record_store=store,
            tick_provider=lambda: 45,
        )
        replay = restarted.record_delivery(
            item.notification_id, DeliveryState.DELIVERED, "provider:receipt:44",
            actor_ref="service:bp41-delivery", provider_ref="provider:mail-gateway",
        )
        self.assertEqual(replay, delivered)
        self.assertEqual(
            restarted.get_delivery_result(
                item.notification_id, actor_ref="service:bp41-delivery",
            ), delivered,
        )
        records = store.list_records(
            "bp41", "notification_delivery", actor_ref="npc-director:main",
        )
        self.assertEqual(len(records), 1)
        payload = records[0].payload()
        self.assertEqual(payload["service_actor_ref"], "service:bp41-delivery")
        self.assertNotIn("body", payload)

    def test_durable_receipt_reload_rejects_malformed_contract_payloads(self):
        from types import SimpleNamespace
        from uuid import uuid4

        notification_id = str(uuid4())
        valid = {
            "notification_id": notification_id,
            "delivery_state": "delivered",
            "provider_ref": "provider:mail-gateway",
            "receipt_ref": "provider:receipt:valid",
            "service_actor_ref": "service:bp41-delivery",
            "recorded_tick": 44,
            "idempotency_key": f"bp41-delivery:{notification_id}",
        }

        class Store:
            def __init__(self, payload):
                self.payload = payload

            def list_records(self, *args, **kwargs):
                return [SimpleNamespace(payload=lambda: self.payload)]

        invalid_payloads = []
        queued = dict(valid, delivery_state="queued")
        invalid_payloads.append(queued)
        invalid_payloads.append(dict(valid, recorded_tick=True))
        invalid_payloads.append(dict(valid, recorded_tick=-1))
        invalid_payloads.append(dict(valid, service_actor_ref="service:other"))
        invalid_payloads.append(dict(valid, idempotency_key="wrong-key"))
        invalid_payloads.append(dict(valid, receipt_ref=None))
        invalid_payloads.append(dict(valid, unexpected="extra"))
        invalid_payloads.append(dict(valid, delivery_state="failed"))
        for payload in invalid_payloads:
            with self.subTest(payload=payload):
                service = NotificationReportService(
                    authorize=lambda *args: True,
                    authorize_service=lambda actor, action, resource: actor == "service:bp41-delivery",
                    record_store=Store(payload),
                    tick_provider=lambda: 45,
                )
                with self.assertRaises(BP41Error):
                    service.get_delivery_result(
                        __import__("uuid").UUID(notification_id),
                        actor_ref="service:bp41-delivery",
                    )

    def test_durable_receipt_reload_rejects_conflicting_duplicate_outcomes(self):
        from types import SimpleNamespace
        from uuid import uuid4

        notification_id = str(uuid4())
        first = {
            "notification_id": notification_id,
            "delivery_state": "delivered",
            "provider_ref": "provider:mail-gateway",
            "receipt_ref": "provider:receipt:first",
            "service_actor_ref": "service:bp41-delivery",
            "recorded_tick": 44,
            "idempotency_key": f"bp41-delivery:{notification_id}",
        }
        second = dict(first, delivery_state="failed", receipt_ref=None)

        class Store:
            def list_records(self, *args, **kwargs):
                return [
                    SimpleNamespace(payload=lambda: first),
                    SimpleNamespace(payload=lambda: second),
                ]

        service = NotificationReportService(
            authorize=lambda *args: True,
            authorize_service=lambda actor, action, resource: actor == "service:bp41-delivery",
            record_store=Store(),
        )
        with self.assertRaises(BP41Error):
            service.get_delivery_result(
                __import__("uuid").UUID(notification_id),
                actor_ref="service:bp41-delivery",
            )

    def test_durable_provider_receipt_requires_provider_identity_and_trusted_tick(self):
        from runtime.bp38_record_store import InMemoryRecordStore

        store = InMemoryRecordStore()
        service = NotificationReportService(
            authorize=lambda actor, action, resource, purpose: True,
            authorize_service=lambda actor, action, resource: True,
            record_store=store,
            tick_provider=None,
        )
        item = service.create_notification(
            source_ref="incident:durable2", rule_id="rule:durable",
            recipient_ref="npc:officer:7", priority=Priority.INFORMATIONAL,
            title="Delivery status", body="No external provider configured.",
            channel="external", actor_ref="npc-director:main", created_tick=40,
            idempotency_key="durable-provider-receipt-2",
        )
        with self.assertRaises(BP41Error):
            service.record_delivery(
                item.notification_id, DeliveryState.FAILED,
                actor_ref="service:bp41-delivery",
            )
        with self.assertRaises(BP41Error):
            service.record_delivery(
                item.notification_id, DeliveryState.FAILED,
                actor_ref="service:bp41-delivery", provider_ref="provider:mail-gateway",
            )
        self.assertEqual(store.list_records(
            "bp41", "notification_delivery", actor_ref="npc-director:main",
        ), ())

    def test_test_delivery_fixture_cannot_open_external_network_connections(self):
        import socket
        from unittest.mock import patch

        item = self.notification()
        with patch("socket.socket.connect", side_effect=AssertionError("test fixture attempted network access")), \
             patch("socket.create_connection", side_effect=AssertionError("test fixture attempted network access")):
            delivered = self.service.record_delivery(
                item.notification_id, DeliveryState.DELIVERED,
                "provider:fixture-only-receipt", actor_ref="service:bp41-delivery",
            )
            self.assertEqual(delivered.delivery_state, DeliveryState.DELIVERED)
            self.assertEqual(delivered.interaction_state, InteractionState.UNREAD)

    def test_unknown_delivery_is_not_reported_as_success_or_retried_blindly(self):
        item = self.notification()
        unknown = self.service.record_delivery(item.notification_id, DeliveryState.UNKNOWN, actor_ref="service:bp41-delivery")
        self.assertEqual(unknown.delivery_state, DeliveryState.UNKNOWN)
        with self.assertRaises(BP41Error):
            self.service.record_delivery(item.notification_id, DeliveryState.DELIVERED, "receipt", actor_ref="service:bp41-delivery")

    def test_recipient_interaction_is_separate_and_recipient_scoped(self):
        item = self.notification()
        with self.assertRaises(BP41Error):
            self.service.interact(item.notification_id, "npc:officer:8", InteractionState.ACKNOWLEDGED, actor_ref="npc-director:main")
        ack = self.service.interact(item.notification_id, "npc:officer:7", InteractionState.ACKNOWLEDGED, actor_ref="npc-director:main")
        self.assertEqual(ack.interaction_state, InteractionState.ACKNOWLEDGED)
        self.assertEqual(ack.delivery_state, DeliveryState.QUEUED)

    def test_report_requires_authorisation_and_redaction(self):
        args = dict(report_type="incident-summary", scope="district:1", period_label="tick 1-8",
                    source_refs=("incident:12",), content="raw", actor_ref="player:1",
                    generated_tick=8, authorize=lambda scope, refs: False,
                    redact=lambda content, refs: content)
        with self.assertRaises(BP41Error):
            self.service.issue_report(**args)
        args["authorize"] = lambda scope, refs: True
        args["redact"] = lambda content, refs: "[REDACTED]"
        report = self.service.issue_report(**args)
        self.assertEqual(report.content, "[REDACTED]")
        self.assertEqual(report.state, ReportState.ISSUED)

    def test_reports_are_versioned_by_supersession_and_partial_is_explicit(self):
        common = dict(report_type="staffing", scope="division:2", period_label="today",
                      source_refs=("roster:2",), content="summary", actor_ref="service:reports",
                      generated_tick=10, authorize=lambda scope, refs: True,
                      redact=lambda content, refs: content)
        first = self.service.issue_report(**common)
        second = self.service.issue_report(**{**common, "generated_tick": 11, "partial": True,
                                               "limitations": ("one source unavailable",)})
        self.assertEqual(second.supersedes_report_id, first.report_id)
        self.assertEqual(second.state, ReportState.PARTIAL)
        self.assertEqual(self.service.report_history("staffing", "division:2", actor_ref="player:1"), (first, second))

    def test_report_list_is_authorized_and_returns_latest_snapshots_first(self):
        first = self.service.issue_report(
            report_type="staffing", scope="division:2", period_label="morning",
            source_refs=("roster:2",), content="first", actor_ref="player:1",
            generated_tick=10, authorize=lambda scope, refs: True,
            redact=lambda content, refs: content,
        )
        second = self.service.issue_report(
            report_type="staffing", scope="division:2", period_label="afternoon",
            source_refs=("roster:2",), content="second", actor_ref="player:1",
            generated_tick=11, authorize=lambda scope, refs: True,
            redact=lambda content, refs: content,
        )
        self.assertEqual(self.service.list_reports(actor_ref="player:1"), (second, first))

    def test_report_rejects_missing_sources_bad_actor_and_nonmonotonic_inputs(self):
        base = dict(report_type="cases", scope="all", period_label="today",
                    source_refs=(), content="summary", actor_ref="random:actor",
                    generated_tick=-1, authorize=lambda scope, refs: True,
                    redact=lambda content, refs: content)
        with self.assertRaises(BP41Error):
            self.service.issue_report(**base)

    def test_notification_and_report_reads_require_bp42_authorization(self):
        item = self.notification()
        report = self.service.issue_report(
            report_type="cases", scope="district:1", period_label="today",
            source_refs=("case:1",), content="summary", actor_ref="player:1",
            generated_tick=1, authorize=lambda scope, refs: True,
            redact=lambda content, refs: "[REDACTED]",
        )
        self.assertEqual(self.service.get_notification(item.notification_id, actor_ref="player:1"), item)
        self.assertEqual(self.service.get_report(report.report_id, actor_ref="player:1"), report)
        denied = NotificationReportService(authorize=lambda actor, action, resource, purpose: False)
        with self.assertRaises(BP41Error):
            denied.get_notification(item.notification_id, actor_ref="player:1")
        with self.assertRaises(BP41Error):
            denied.get_report(report.report_id, actor_ref="player:1")
        with self.assertRaises(BP41Error):
            denied.report_history("cases", "district:1", actor_ref="player:1")

    def test_missing_or_failed_bp42_authorizer_fails_closed_before_mutation(self):
        unconfigured = NotificationReportService()
        args = dict(source_ref="incident:13", rule_id="rule:1",
            recipient_ref="npc:officer:8", priority=Priority.INFORMATIONAL,
            title="Restricted", body="Do not leak", channel="in_game",
            actor_ref="npc-director:main", created_tick=9,
            idempotency_key="incident13:officer8")
        with self.assertRaises(BP41Error):
            unconfigured.create_notification(**args)
        denied = NotificationReportService(authorize=lambda actor, action, resource, purpose: False)
        with self.assertRaises(BP41Error):
            denied.create_notification(**args)
        self.assertEqual(denied._notifications, {})
    def test_report_requires_approved_redaction_result(self):
        args = dict(report_type="cases", scope="all", period_label="today",
                    source_refs=("case:1",), content="raw", actor_ref="player:1",
                    generated_tick=1, authorize=lambda scope, refs: True,
                    redact=lambda content, refs: "")
        with self.assertRaises(BP41Error):
            self.service.issue_report(**args)

    def test_notification_read_rechecks_source_after_source_grant_is_revoked(self):
        source_allowed = True

        def authorize(actor, action, resource, purpose):
            if action == "read" and resource == "source:incident:12":
                return source_allowed
            return True

        service = NotificationReportService(authorize=authorize)
        item = service.create_notification(
            source_ref="incident:12", rule_id="rule:incident-update",
            recipient_ref="npc:officer:7", priority=Priority.WARNING,
            title="Incident update", body="Previously authorised content.",
            channel="in_game", actor_ref="npc-director:main", created_tick=8,
            idempotency_key="bp42-source-revocation",
        )
        source_allowed = False
        with self.assertRaises(BP41Error):
            service.get_notification(item.notification_id, actor_ref="player:1")

    def test_notification_interaction_rechecks_source_before_returning_content(self):
        source_allowed = True

        def authorize(actor, action, resource, purpose):
            if action == "read" and resource == "source:incident:12":
                return source_allowed
            return True

        service = NotificationReportService(authorize=authorize)
        item = service.create_notification(
            source_ref="incident:12", rule_id="rule:incident-update",
            recipient_ref="npc:officer:7", priority=Priority.WARNING,
            title="Incident update", body="Previously authorised content.",
            channel="in_game", actor_ref="npc-director:main", created_tick=8,
            idempotency_key="bp42-interaction-source-revocation",
        )
        source_allowed = False
        with self.assertRaises(BP41Error):
            service.interact(
                item.notification_id, item.recipient_ref,
                InteractionState.READ, actor_ref="player:1",
            )

    def test_notification_read_enforces_recipient_scope_after_id_permission(self):
        item = self.notification()
        calls = []
        def authorize(actor, action, resource, purpose):
            calls.append((action, resource))
            return action != "notification.read.recipient" or resource != "npc:officer:7"
        service = NotificationReportService(authorize=authorize)
        # Seed through a separate permissive service, then exercise the read boundary.
        service._notifications[item.notification_id] = item
        with self.assertRaises(BP41Error):
            service.get_notification(item.notification_id, actor_ref="player:1")
        self.assertIn(("notification.read", f"notification:{item.notification_id}"), calls)
        self.assertIn(("notification.read.recipient", "npc:officer:7"), calls)

    def test_provider_delivery_requires_separate_named_service_authority(self):
        item = self.notification()
        no_service = NotificationReportService(authorize=lambda *args: True)
        no_service._notifications[item.notification_id] = item
        with self.assertRaises(BP41Error):
            no_service.record_delivery(item.notification_id, DeliveryState.FAILED,
                                       actor_ref="service:bp41-delivery")
        wrong_service = NotificationReportService(
            authorize=lambda *args: True,
            authorize_service=lambda actor, action, resource: False,
        )
        wrong_service._notifications[item.notification_id] = item
        with self.assertRaises(BP41Error):
            wrong_service.record_delivery(item.notification_id, DeliveryState.FAILED,
                                           actor_ref="service:bp41-delivery")
        with self.assertRaises(BP41Error):
            self.service.record_delivery(item.notification_id, DeliveryState.FAILED,
                                         actor_ref="npc-director:main")

    def test_recipient_interaction_requires_recipient_level_authority(self):
        item = self.notification()
        calls = []
        def authorize(actor, action, resource, purpose):
            calls.append((action, resource))
            return action != "notification.interact.recipient" or resource != item.recipient_ref
        service = NotificationReportService(authorize=authorize)
        service._notifications[item.notification_id] = item
        with self.assertRaises(BP41Error):
            service.interact(item.notification_id, item.recipient_ref,
                             InteractionState.READ, actor_ref="npc-director:main")
        self.assertIn(("notification.interact.recipient", item.recipient_ref), calls)

    def test_report_export_requires_distinct_export_permission_and_rechecks_sources(self):
        report = self.service.issue_report(
            report_type="case-summary", scope="district:5", period_label="today",
            source_refs=("case:exportable",), content="approved summary",
            actor_ref="player:1", generated_tick=5,
            authorize=lambda scope, refs: True,
            redact=lambda content, refs: "[REDACTED SUMMARY]",
        )
        calls = []
        def policy(actor, action, resource, purpose):
            calls.append((action, resource, purpose))
            return action != "report.export"
        service = NotificationReportService(authorize=policy)
        service._reports[report.report_id] = report
        with self.assertRaises(BP41Error):
            service.export_report(report.report_id, actor_ref="player:1")
        self.assertIn(("report.export", f"report:{report.report_id}", "report_export"), calls)

        allowed_calls = []
        def allow_export_deny_source(actor, action, resource, purpose):
            allowed_calls.append((action, resource))
            return action != "report.source.read"
        restricted = NotificationReportService(authorize=allow_export_deny_source)
        restricted._reports[report.report_id] = report
        with self.assertRaises(BP41Error):
            restricted.export_report(report.report_id, actor_ref="player:1")
        self.assertIn(("report.source.read", "case:exportable"), allowed_calls)

        permitted = NotificationReportService(authorize=lambda *args: True)
        permitted._reports[report.report_id] = report
        self.assertEqual(
            permitted.export_report(report.report_id, actor_ref="player:1").content,
            "[REDACTED SUMMARY]",
        )

    def test_report_read_and_history_recheck_each_source_permission(self):
        report = self.service.issue_report(
            report_type="case-summary", scope="district:4", period_label="today",
            source_refs=("case:restricted",), content="redacted summary",
            actor_ref="player:1", generated_tick=4,
            authorize=lambda scope, refs: True,
            redact=lambda content, refs: "[REDACTED]",
        )
        calls = []
        def deny_source(actor, action, resource, purpose):
            calls.append((action, resource))
            return action != "report.source.read"
        restricted = NotificationReportService(authorize=deny_source)
        restricted._reports[report.report_id] = report
        restricted._latest_report[("case-summary", "district:4")] = report.report_id
        with self.assertRaises(BP41Error):
            restricted.get_report(report.report_id, actor_ref="player:1")
        with self.assertRaises(BP41Error):
            restricted.report_history("case-summary", "district:4", actor_ref="player:1")
        self.assertEqual(calls.count(("report.source.read", "case:restricted")), 2)

    def test_report_source_reads_are_individually_authorized_before_redaction(self):
        calls = []
        def bp42(actor, action, resource, purpose):
            calls.append((actor, action, resource, purpose))
            return action != "report.source.read" or resource != "case:restricted"
        service = NotificationReportService(authorize=bp42)
        redacted = []
        args = dict(report_type="cases", scope="district:1", period_label="today",
                    source_refs=("case:allowed", "case:restricted"), content="raw",
                    actor_ref="player:1", generated_tick=1,
                    authorize=lambda scope, refs: True,
                    redact=lambda content, refs: redacted.append(refs) or "[REDACTED]")
        with self.assertRaises(BP41Error):
            service.issue_report(**args)
        self.assertIn(("player:1", "report.source.read", "case:restricted", "report_generation"), calls)
        self.assertEqual(redacted, [])
        self.assertEqual(service._reports, {})


if __name__ == "__main__":
    unittest.main()
