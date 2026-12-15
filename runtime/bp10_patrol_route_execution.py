"""Execute BP10 route legs through the authorised movement command boundary."""
from __future__ import annotations

from typing import Any
from uuid import UUID

from runtime.bp10_patrol_routing import PatrolRoute, next_patrol_route_leg


class PatrolRouteExecutionError(RuntimeError):
    """A planned patrol route leg could not be recorded safely."""


class PostgresPatrolRouteExecutor:
    """Advance one route edge per call and persist it through BP10 movement."""

    def __init__(
        self, field_activity_service: Any, trusted_credential: str,
        movement_history_reader: Any,
    ):
        if not callable(getattr(field_activity_service, "record_movement", None)):
            raise TypeError("field_activity_service must expose authorised movement recording")
        if not isinstance(trusted_credential, str) or not trusted_credential.strip():
            raise ValueError("trusted officer credential is required")
        if not callable(getattr(movement_history_reader, "read_history", None)):
            raise TypeError("movement_history_reader must expose authorised read_history")
        self._service = field_activity_service
        self._credential = trusted_credential
        self._movement_history_reader = movement_history_reader

    def _durable_progress(self, route: PatrolRoute, route_execution_ref: str,
                          field_activity_id: UUID) -> tuple[int, str]:
        """Reconstruct route progress from the complete authorised movement ledger."""
        rows = self._movement_history_reader.read_history(
            self._credential, field_activity_id, limit=100
        )
        if not isinstance(rows, list) or len(rows) > 100:
            raise PatrolRouteExecutionError("BP10 movement history is invalid or exceeds its safe read limit.")
        if not rows:
            return 0, route.origin_ref

        chronological = list(reversed(rows))
        sequences = []
        for row in chronological:
            if (
                not isinstance(row, dict)
                or row.get("field_activity_id") != field_activity_id
                or type(row.get("sequence_no")) is not int
                or row["sequence_no"] < 1
                or not all(isinstance(row.get(key), str) and row[key].strip()
                           for key in ("from_location_ref", "to_location_ref", "source_ref"))
            ):
                raise PatrolRouteExecutionError("BP10 movement history lacks verifiable route fields.")
            sequences.append(row["sequence_no"])
        if sequences != list(range(1, len(sequences) + 1)):
            raise PatrolRouteExecutionError(
                "BP10 movement history is incomplete; route progress cannot be reconstructed safely."
            )

        prefix = f"bp10-route:{route_execution_ref}:"
        route_positions = [
            index for index, row in enumerate(chronological)
            if row["source_ref"].startswith(prefix)
        ]
        if not route_positions:
            if chronological[-1]["to_location_ref"] != route.origin_ref:
                raise PatrolRouteExecutionError(
                    "The persisted field-activity location does not match this route's origin."
                )
            return 0, route.origin_ref

        first = route_positions[0]
        if route_positions != list(range(first, len(chronological))):
            raise PatrolRouteExecutionError(
                "Non-route movement follows or interrupts this route; progress is ambiguous."
            )
        if first and chronological[first - 1]["to_location_ref"] != route.origin_ref:
            raise PatrolRouteExecutionError(
                "The persisted location before this route does not match its origin."
            )

        route_rows = chronological[first:]
        if len(route_rows) > len(route.edge_refs):
            raise PatrolRouteExecutionError("Persisted route history exceeds the planned route.")
        for index, row in enumerate(route_rows):
            expected_source = f"{prefix}{route.edge_refs[index]}"
            if (
                row["source_ref"] != expected_source
                or row["from_location_ref"] != route.location_refs[index]
                or row["to_location_ref"] != route.location_refs[index + 1]
            ):
                raise PatrolRouteExecutionError(
                    "Persisted movement does not match the planned route; refusing to advance."
                )
        completed = len(route_rows)
        return completed, route.location_refs[completed]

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
        # Caller-supplied progress is never authoritative. Reconstruct it from
        # the authorised persisted movement ledger on every advancement.
        completed_edge_count, current_location_ref = self._durable_progress(
            route, route_execution_ref, field_activity_id
        )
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
