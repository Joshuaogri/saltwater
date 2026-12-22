"""BP08 read-only reconciliation for BP35 deployment transition events."""
from __future__ import annotations

from runtime.event_engine import EventWork, HandlerReceipt, HandlerSpec
from runtime.postgres_deployment_port import PostgresDeploymentPort


_EVENT_KINDS = {
    "UNIT_DEPLOYMENT_ISSUED": frozenset({"issued"}),
    "UNIT_DEPLOYMENT_ACKNOWLEDGED": frozenset({"acknowledged"}),
    "UNIT_DEPLOYMENT_CHANGED": frozenset({
        "rejected", "mobilising", "reassigned", "stood_down",
    }),
    "UNIT_DEPLOYMENT_STARTED": frozenset({"started"}),
    "UNIT_DEPLOYMENT_COMPLETED": frozenset({"completed"}),
    "UNIT_DEPLOYMENT_CANCELLED": frozenset({"cancelled"}),
}


class BP08DeploymentEventReconciler:
    """Confirms the exact immutable BP08 event; never replays a transition."""

    def __init__(self, deployment_port: PostgresDeploymentPort):
        if not callable(getattr(deployment_port, "get_deployment_event", None)):
            raise TypeError("deployment_port must expose the BP08 event lookup contract")
        self.deployment_port = deployment_port

    def handle(self, work: EventWork, world_tick: int) -> HandlerReceipt:
        if (
            work.owner_domain != "police"
            or work.handler_key != "bp08:deployment:transition"
            or work.handler_version != 1
            or work.schema_version != 1
            or work.source_division != "bp08"
            or work.correlation_id is None
            or work.event_code not in _EVENT_KINDS
        ):
            return HandlerReceipt(
                False, error_code="deployment_event_contract_invalid",
                retry_after_tick=world_tick, retryable=False,
            )
        event = self.deployment_port.get_deployment_event(
            work.correlation_id, work.event_id
        )
        if event is None:
            return HandlerReceipt(
                False, error_code="deployment_event_not_found",
                retry_after_tick=world_tick, retryable=False,
            )
        if (
            event["event_kind"] not in _EVENT_KINDS[work.event_code]
            or event["source_ref"] != work.source_ref
        ):
            return HandlerReceipt(
                False, error_code="deployment_event_mismatch",
                retry_after_tick=world_tick, retryable=False,
            )
        return HandlerReceipt(
            True, outcome_ref=f"bp08:deployment-event:{work.event_id}"
        )


def bp08_deployment_event_handler_spec(
    deployment_port: PostgresDeploymentPort,
) -> HandlerSpec:
    reconciler = BP08DeploymentEventReconciler(deployment_port)
    return HandlerSpec(
        owner_domain="police",
        handler_key="bp08:deployment:transition",
        handler_version=1,
        event_codes=frozenset(_EVENT_KINDS),
        schema_versions=frozenset({1}),
        permission_action="reconcile_deployment_event",
        handle=reconciler.handle,
    )
