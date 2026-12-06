"""Execute BP10 route legs through the authorised movement command boundary."""
from __future__ import annotations

from typing import Any
from uuid import UUID

from runtime.bp10_patrol_routing import PatrolRoute, next_patrol_route_leg


class PatrolRouteExecutionError(RuntimeError):
    """A planned patrol route leg could not be recorded safely."""


class PostgresPatrolRouteExecutor:
    """Advance one route edge per call and persist it through BP10 movement."""

    def __init__(self, field_activity_service: Any, trusted_credential: str):
        if not callable(getattr(field_activity_service, "record_movement", None)):
            raise TypeError("field_activity_service must expose authorised movement recording")
        if not isinstance(trusted_credential, str) or not trusted_credential.strip():
            raise ValueError("trusted officer credential is required")
        self._service = field_activity_service
        self._credential = trusted_credential

    def advance(
        self,
        *,
        route: PatrolRoute,
        route_execution_ref: str,
        field_activity_id: UUID,
        completed_edge_count: int,
        current_location_ref: str,
        current_tick: int,
        reason: str,
    ) -> dict | None:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        if not isinstance(route_execution_ref, str) or not route_execution_ref.strip():
            raise ValueError("route_execution_ref is required")
        if not isinstance(reason, str) or not reason.strip():
            raise ValueError("reason is required")
        leg = next_patrol_route_leg(
            route,
            completed_edge_count=completed_edge_count,
            current_location_ref=current_location_ref,
            current_tick=current_tick,
        )
        if leg is None:
            return None
        source_ref = f"bp10-route:{route_execution_ref}:{leg.edge_ref}"
        key = f"bp10-route:{route_execution_ref}:{route.graph_version}:{completed_edge_count}"
        try:
            result = self._service.record_movement(
                self._credential,
                field_activity_id=field_activity_id,
                from_location_ref=leg.from_location_ref,
                to_location_ref=leg.to_location_ref,
                reason=reason.strip(),
                source_ref=source_ref,
                idempotency_key=key,
                effective_tick=leg.arrival_tick,
            )
        except Exception as exc:
            raise PatrolRouteExecutionError("The next patrol route movement was not recorded.") from exc
        if (not isinstance(result, dict)
            or result.get("field_activity_id") != field_activity_id
            or result.get("from_location_ref") != leg.from_location_ref
            or result.get("to_location_ref") != leg.to_location_ref):
            raise PatrolRouteExecutionError("BP10 movement writer returned conflicting route progress.")
        return {
            "route_execution_ref": route_execution_ref,
            "graph_version": route.graph_version,
            "completed_edge_count": completed_edge_count + 1,
            "route_complete": completed_edge_count + 1 == len(route.edge_refs),
            "leg": leg,
            "movement": result,
        }
