"""BP41 durable report snapshot integration tests on disposable PostgreSQL."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp38_record_store import PostgresRecordStore
from runtime.bp41_notifications_reporting import (
    BP41Error, DeliveryState, NotificationReportService, Priority, ReportState,
)


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP41PostgresReportIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.player = f"player:{uuid4()}"
        self.case_key = str(uuid4())
        self.scope = f"department:{self.case_key}"
        self.store = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor, action, resource, purpose: True,
        )
        self.source_allowed = True
        self.service = self.new_service()

    def new_service(self, authorize=None):
        def policy(actor, action, resource, purpose):
            if action == "report.source.read":
                return self.source_allowed
            return True
        return NotificationReportService(
            authorize=authorize or policy,
            authorize_service=lambda actor, action, resource: True,
            record_store=self.store,
        )

    def issue(self, *, tick=20, key="daily-report-20", content="Raw confidential detail"):
        return self.service.issue_report(
            report_type="daily-operations", scope=self.scope,
            period_label=f"world tick {tick}", source_refs=("incident:12", "case:7"),
            source_versions=("incident:12:v3", "case:7:v2"), query_definition="approved daily report query v1",
            content=content, actor_ref=self.player, generated_tick=tick,
            template_version=1, idempotency_key=f"{self.case_key}:{key}", reconciliation_state="reconciled",
            authorize=lambda scope, refs: scope == self.scope and len(refs) == 2,
            redact=lambda raw, refs: raw.replace("confidential", "[REDACTED]"),
        )

    def test_report_snapshot_is_durable_redacted_and_recoverable_after_service_restart(self):
        report = self.issue()
        self.assertEqual(report.content, "Raw [REDACTED] detail")
        self.assertEqual(report.state, ReportState.ISSUED)
        self.assertEqual(len(report.output_sha256), 64)
        restarted = self.new_service()
        recovered = restarted.get_report(report.report_id, actor_ref=self.player)
        self.assertEqual(recovered, report)
        self.assertEqual(recovered.source_versions, ("incident:12:v3", "case:7:v2"))
        self.assertEqual(recovered.query_definition, "approved daily report query v1")
        self.assertIn(report, restarted.list_reports(actor_ref=self.player))

    def test_report_versions_keep_supersession_history_and_idempotent_replay(self):
        first = self.issue()
        replay = self.issue()
        self.assertEqual(replay.report_id, first.report_id)
        second = self.issue(tick=21, key="daily-report-21", content="New confidential summary")
        self.assertEqual(second.supersedes_report_id, first.report_id)
        history = self.new_service().report_history(
            "daily-operations", self.scope, actor_ref=self.player,
        )
        self.assertEqual(history, (first, second))
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute(
                "SELECT count(*),count(DISTINCT idempotency_key) "
                "FROM sw_core.canonical_record WHERE owner_domain='bp41' "
                "AND record_type='report_snapshot' AND payload_json->>'scope'=%s",
                (self.scope,),
            ).fetchone()
        self.assertEqual(rows, (2, 2))

    def test_report_reads_recheck_source_access_and_do_not_leak_revoked_source(self):
        report = self.issue()
        self.source_allowed = False
        restarted = self.new_service()
        with self.assertRaises(BP41Error):
            restarted.get_report(report.report_id, actor_ref=self.player)
        self.assertEqual(restarted.list_reports(actor_ref=self.player), ())

    def test_provider_delivery_receipt_is_durable_without_notification_content(self):
        actor = "service:bp41-delivery"
        service = NotificationReportService(
            authorize=lambda _actor, _action, _resource, _purpose: True,
            authorize_service=lambda service_actor, _action, _resource: service_actor == actor,
            record_store=self.store,
            tick_provider=lambda: 45,
        )
        notification = service.create_notification(
            source_ref="incident:provider-receipt-test", rule_id="rule:provider-test",
            recipient_ref="npc:officer:7", priority=Priority.INFORMATIONAL,
            title="Provider receipt test", body="This body must not enter receipt storage.",
            channel="external", actor_ref="npc-director:main", created_tick=40,
            idempotency_key=f"{self.case_key}:provider-notification",
        )
        result = service.record_delivery(
            notification.notification_id, DeliveryState.DELIVERED,
            "provider:receipt:45", actor_ref=actor, provider_ref="provider:mail-gateway",
        )
        restarted = NotificationReportService(
            authorize=lambda _actor, _action, _resource, _purpose: True,
            authorize_service=lambda service_actor, _action, _resource: service_actor == actor,
            record_store=self.store,
            tick_provider=lambda: 46,
        )
        replay = restarted.record_delivery(
            notification.notification_id, DeliveryState.DELIVERED,
            "provider:receipt:45", actor_ref=actor, provider_ref="provider:mail-gateway",
        )
        self.assertEqual(replay, result)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            row = conn.execute(
                "SELECT count(*),min(payload_json->>'service_actor_ref'),"
                "min(payload_json->>'provider_ref'),min(payload_json->>'receipt_ref'),"
                "bool_or(payload_json ? 'body') "
                "FROM sw_core.canonical_record WHERE owner_domain='bp41' "
                "AND record_type='notification_delivery' "
                "AND payload_json->>'notification_id'=%s",
                (str(notification.notification_id),),
            ).fetchone()
        self.assertEqual(row, (1, actor, "provider:mail-gateway", "provider:receipt:45", False))

    def test_failed_and_unknown_delivery_outcomes_are_durable_and_never_claim_success(self):
        actor = "service:bp41-delivery"
        service = NotificationReportService(
            authorize=lambda _actor, _action, _resource, _purpose: True,
            authorize_service=lambda service_actor, _action, _resource: service_actor == actor,
            record_store=self.store,
            tick_provider=lambda: 52,
        )
        outcomes = {}
        for state in (DeliveryState.FAILED, DeliveryState.UNKNOWN):
            notification = service.create_notification(
                source_ref=f"incident:provider-{state.value}",
                rule_id="rule:provider-terminal-test",
                recipient_ref="npc:officer:7",
                priority=Priority.INFORMATIONAL,
                title="Provider outcome test",
                body="This content must not enter the delivery ledger.",
                channel="external",
                actor_ref="npc-director:main",
                created_tick=50,
                idempotency_key=f"{self.case_key}:provider-{state.value}",
            )
            outcomes[notification.notification_id] = state
            result = service.record_delivery(
                notification.notification_id, state,
                actor_ref=actor, provider_ref="provider:mail-gateway",
            )
            self.assertEqual(result.delivery_state, state)
            self.assertIsNone(result.delivery_receipt_ref)

        restarted = NotificationReportService(
            authorize=lambda _actor, _action, _resource, _purpose: True,
            authorize_service=lambda service_actor, _action, _resource: service_actor == actor,
            record_store=self.store,
            tick_provider=lambda: 53,
        )
        for notification_id, state in outcomes.items():
            recovered = restarted.get_delivery_result(notification_id, actor_ref=actor)
            self.assertEqual(recovered.delivery_state, state)
            self.assertIsNone(recovered.delivery_receipt_ref)
            with self.assertRaises(BP41Error):
                restarted.record_delivery(
                    notification_id, DeliveryState.DELIVERED, "provider:late-success",
                    actor_ref=actor, provider_ref="provider:mail-gateway",
                )

        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute(
                "SELECT count(*),count(*) FILTER (WHERE payload_json->>'delivery_state' IN ('failed','unknown')),"
                "bool_or(payload_json ? 'body'),bool_or(payload_json->>'receipt_ref' IS NOT NULL) "
                "FROM sw_core.canonical_record WHERE owner_domain='bp41' "
                "AND record_type='notification_delivery' "
                "AND payload_json->>'service_actor_ref'=%s "
                "AND payload_json->>'notification_id' = ANY(%s)",
                (actor, [str(item) for item in outcomes]),
            ).fetchone()
        self.assertEqual(rows, (2, 2, False, False))

    def test_report_export_requires_a_separate_explicit_grant(self):
        report = self.issue()
        denied = self.new_service(
            authorize=lambda actor, action, resource, purpose: action != "report.export",
        )
        with self.assertRaises(BP41Error):
            denied.export_report(report.report_id, actor_ref=self.player)


if __name__ == "__main__":
    unittest.main()
