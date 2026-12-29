"""Bounded BP43 scale acceptance for real event and reporting services."""

import unittest

from runtime.event_engine import (
    EventEngine, EventWorkDefinition, HandlerReceipt, HandlerSpec,
    InMemoryEventWorkStore,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.bp41_notifications_reporting import NotificationReportService


class BP43ScaleAcceptanceTests(unittest.TestCase):
    def test_event_queue_accepts_and_dispatches_1000_distinct_work_items(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        store = InMemoryEventWorkStore()
        handled = []
        engine = EventEngine(kernel, store, lambda work, spec: True)

        def handle(work, world_tick):
            handled.append(work.event_id)
            return HandlerReceipt(True, outcome_ref=f"scale-result:{work.event_id}")

        engine.register(HandlerSpec(
            owner_domain="geography",
            handler_key="geo.scale",
            handler_version=1,
            event_codes=frozenset({"GEO_CREATED"}),
            schema_versions=frozenset({1}),
            permission_action="geography.event.execute",
            handle=handle,
        ))

        event_ids = []
        for number in range(1000):
            definition = EventWorkDefinition(
                event_code="GEO_CREATED",
                owner_domain="geography",
                handler_key="geo.scale",
                handler_version=1,
                schema_version=1,
                due_tick=0,
                idempotency_key=f"bp43-scale:event:{number}",
                source_ref=f"bp43-scale:source:{number}",
            )
            event_ids.append(engine.submit(definition))

        self.assertEqual(len(set(event_ids)), 1000)
        self.assertEqual(len({engine.submit(EventWorkDefinition(
            event_code="GEO_CREATED", owner_domain="geography",
            handler_key="geo.scale", handler_version=1, schema_version=1,
            due_tick=0, idempotency_key=f"bp43-scale:event:{number}",
            source_ref=f"bp43-scale:source:{number}",
        )) for number in range(1000)}), 1000)

        dispatched = []
        while True:
            result = engine.dispatch_one()
            if result is None:
                break
            dispatched.append(result.event_id)
            self.assertEqual(result.status, "completed")

        self.assertEqual(len(dispatched), 1000)
        self.assertEqual(set(dispatched), set(event_ids))
        self.assertEqual(len(handled), 1000)
        self.assertEqual(len(set(handled)), 1000)
        self.assertTrue(all(store.inspect(event_id)["status"] == "completed"
                            for event_id in event_ids))

    def test_reporting_service_issues_and_lists_500_distinct_report_snapshots(self):
        actor = "npc-director:bp43-scale"
        service = NotificationReportService(
            authorize=lambda actor_ref, action, resource, purpose: True,
            authorize_service=lambda actor_ref, action, resource: False,
        )

        report_ids = []
        for number in range(500):
            report = service.issue_report(
                report_type="scale_acceptance",
                scope=f"district:{number:04d}",
                period_label="BP43 synthetic scale fixture",
                source_refs=(f"synthetic:source:{number}",),
                content=f"Synthetic report payload {number}",
                actor_ref=actor,
                generated_tick=number,
                authorize=lambda scope, sources: True,
                redact=lambda content, sources: content,
                idempotency_key=f"bp43-scale:report:{number}",
                source_versions=("fixture-v1",),
                query_definition="BP43 bounded synthetic report volume acceptance",
                reconciliation_state="reconciled",
            )
            report_ids.append(report.report_id)

        self.assertEqual(len(set(report_ids)), 500)
        reports = service.list_reports(actor_ref=actor)
        self.assertEqual(len(reports), 500)
        self.assertEqual({item.report_id for item in reports}, set(report_ids))
        self.assertTrue(all(item.reconciliation_state == "reconciled" for item in reports))


if __name__ == "__main__":
    unittest.main(verbosity=2)
