import unittest
from uuid import uuid4

from runtime.bp08_deployment_event_handler import (
    BP08DeploymentEventReconciler, bp08_deployment_event_handler_spec,
)
from runtime.event_engine import EventWork, HandlerReceipt
from runtime.postgres_deployment_port import PostgresDeploymentPort


class DeploymentPort:
    def __init__(self, event):
        self.event = event
        self.calls = []

    def get_deployment_event(self, deployment_id, event_id):
        self.calls.append((deployment_id, event_id))
        return self.event


def work(**changes):
    values = dict(
        event_id=901, event_code="UNIT_DEPLOYMENT_ACKNOWLEDGED",
        owner_domain="police", handler_key="bp08:deployment:transition",
        handler_version=1, schema_version=1, due_tick=10, priority=0,
        attempt_count=1, claim_token=uuid4(), idempotency_key="ack:901",
        actor_ref="officer:1", source_division="bp08", source_ref="CAD:CALL-1",
        causation_event_id=None, correlation_id=uuid4(),
        visibility_class="police_operational", prerequisite_event_ids=(),
        max_attempts=5,
    )
    values.update(changes)
    return EventWork(**values)


class BP08DeploymentEventHandlerTests(unittest.TestCase):
    def test_reconciles_exact_immutable_event_without_transition(self):
        item = work()
        port = DeploymentPort({
            "event_kind": "acknowledged", "source_ref": item.source_ref,
        })
        receipt = BP08DeploymentEventReconciler(port).handle(item, 10)
        self.assertEqual(receipt, HandlerReceipt(
            True, outcome_ref="bp08:deployment-event:901"
        ))
        self.assertEqual(port.calls, [(item.correlation_id, 901)])

    def test_missing_event_is_nonretryable_invariant_failure(self):
        receipt = BP08DeploymentEventReconciler(DeploymentPort(None)).handle(work(), 10)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "deployment_event_not_found")
        self.assertEqual(receipt.retry_after_tick, 10)
        self.assertFalse(receipt.retryable)

    def test_event_kind_or_source_mismatch_is_not_reconciled(self):
        item = work()
        for event in (
            {"event_kind": "issued", "source_ref": item.source_ref},
            {"event_kind": "acknowledged", "source_ref": "OTHER"},
        ):
            receipt = BP08DeploymentEventReconciler(DeploymentPort(event)).handle(item, 10)
            self.assertFalse(receipt.success)
            self.assertFalse(receipt.retryable)

    def test_wrong_handler_contract_is_rejected_without_database_read(self):
        port = DeploymentPort(None)
        receipt = BP08DeploymentEventReconciler(port).handle(
            work(source_division="bp11"), 10
        )
        self.assertEqual(receipt.error_code, "deployment_event_contract_invalid")
        self.assertEqual(port.calls, [])

    def test_handler_spec_covers_all_bp08_transition_event_codes(self):
        port = PostgresDeploymentPort(lambda: None)
        spec = bp08_deployment_event_handler_spec(port)
        self.assertEqual(spec.handler_key, "bp08:deployment:transition")
        self.assertEqual(spec.event_codes, frozenset({
            "UNIT_DEPLOYMENT_ISSUED", "UNIT_DEPLOYMENT_ACKNOWLEDGED",
            "UNIT_DEPLOYMENT_CHANGED", "UNIT_DEPLOYMENT_STARTED",
            "UNIT_DEPLOYMENT_COMPLETED", "UNIT_DEPLOYMENT_CANCELLED",
        }))


if __name__ == "__main__":
    unittest.main()
