import unittest

from runtime.bp41_notifications_reporting import (
    BP41Error, DeliveryState, InteractionState, NotificationReportService, Priority, ReportState,
)


class BP41Tests(unittest.TestCase):
    def setUp(self):
        self.service = NotificationReportService()

    def notification(self, **overrides):
        values = dict(source_ref="incident:12", rule_id="rule:incident-update",
                      recipient_ref="npc:officer:7", priority=Priority.WARNING,
                      title="Incident update", body="A source-referenced update.",
                      channel="in_game", actor_ref="npc-director:main",
                      created_tick=8, idempotency_key="incident12:officer7")
        values.update(overrides)
        return self.service.create_notification(**values)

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
            self.service.record_delivery(item.notification_id, DeliveryState.DELIVERED)
        delivered = self.service.record_delivery(item.notification_id, DeliveryState.DELIVERED, "provider:receipt:1")
        self.assertEqual(delivered.interaction_state, InteractionState.UNREAD)
        self.assertEqual(delivered.delivery_state, DeliveryState.DELIVERED)

    def test_unknown_delivery_is_not_reported_as_success_or_retried_blindly(self):
        item = self.notification()
        unknown = self.service.record_delivery(item.notification_id, DeliveryState.UNKNOWN)
        self.assertEqual(unknown.delivery_state, DeliveryState.UNKNOWN)
        with self.assertRaises(BP41Error):
            self.service.record_delivery(item.notification_id, DeliveryState.DELIVERED, "receipt")

    def test_recipient_interaction_is_separate_and_recipient_scoped(self):
        item = self.notification()
        with self.assertRaises(BP41Error):
            self.service.interact(item.notification_id, "npc:officer:8", InteractionState.ACKNOWLEDGED)
        ack = self.service.interact(item.notification_id, "npc:officer:7", InteractionState.ACKNOWLEDGED)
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
        self.assertEqual(self.service.report_history("staffing", "division:2"), (first, second))

    def test_report_rejects_missing_sources_bad_actor_and_nonmonotonic_inputs(self):
        base = dict(report_type="cases", scope="all", period_label="today",
                    source_refs=(), content="summary", actor_ref="random:actor",
                    generated_tick=-1, authorize=lambda scope, refs: True,
                    redact=lambda content, refs: content)
        with self.assertRaises(BP41Error):
            self.service.issue_report(**base)

    def test_report_requires_approved_redaction_result(self):
        args = dict(report_type="cases", scope="all", period_label="today",
                    source_refs=("case:1",), content="raw", actor_ref="player:1",
                    generated_tick=1, authorize=lambda scope, refs: True,
                    redact=lambda content, refs: "")
        with self.assertRaises(BP41Error):
            self.service.issue_report(**args)


if __name__ == "__main__":
    unittest.main()
