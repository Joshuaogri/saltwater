"""BP11 read-only dispatch board over canonical BP12 and BP08 records.

The board never creates assignments or treats staffing eligibility as full
operational readiness. BP08's dispatch_eligible projection remains authoritative.
"""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.security import AuthorizationService, PrincipalKind
from runtime.redaction import FieldAccessRule, redact_record


_INCIDENT_FIELDS = (
    "incident_id", "incident_ref", "status", "source_type", "category_code",
    "priority", "severity_code", "priority_rationale", "received_tick",
    "created_tick", "updated_tick", "location_count", "source_count",
    "lead_unit_id", "owning_function",
)
_UNIT_FIELDS = (
    "unit_id", "official_name", "unit_type_code", "functional_domain",
    "dispatchable", "minimum_crew_size", "target_crew_size",
    "maximum_crew_size", "active_members", "operational_status",
    "staffing_eligible", "dispatch_eligible", "readiness_reason",
    "resources_ready", "capability_codes", "active_deployment_count",
    "active_deployment_refs", "deployment_in_progress", "commitment_state",
)


def _field_rules(fields: tuple[str, ...]) -> dict[str, FieldAccessRule]:
    return {
        field: FieldAccessRule(action="bp11.dispatch.read_field")
        for field in fields
    }


_INCIDENT_FIELD_RULES = _field_rules(_INCIDENT_FIELDS)
_UNIT_FIELD_RULES = _field_rules(_UNIT_FIELDS)
_ROUTE_UPDATE_FIELDS = (
    "assessment_id", "deployment_id", "unit_id", "incident_ref",
    "destination_node_ref", "effective_tick", "total_ticks",
    "graph_version", "policy_ref",
)
_ROUTE_UPDATE_FIELD_RULES = _field_rules(_ROUTE_UPDATE_FIELDS)


class DispatchBoardError(RuntimeError):
    """Dispatch board could not be read."""


class PostgresDispatchBoard:
    def __init__(
        self,
        connect: Callable[[], Any],
        authorization: AuthorizationService,
        principal_id: UUID,
        *,
        purpose: str = "police_workflow",
        field_activity_reader: Any | None = None,
    ):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("dispatch board purpose must be police_workflow")
        self._connect = connect
        self._authorization = authorization
        self._principal_id = principal_id
        if field_activity_reader is not None and not callable(
            getattr(field_activity_reader, "read_current", None)
        ):
            raise TypeError("field_activity_reader must implement read_current")
        self._purpose = purpose
        self._field_activity_reader = field_activity_reader

    def _require(self, credential: str, action: str, resource: str) -> None:
        decision = self._authorization.decide(
            credential,
            action=action,
            resource=resource,
            purpose=self._purpose,
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")

    def _linked_access(self, credential: str, resources: tuple[str, ...]) -> bool:
        for resource in resources:
            if not isinstance(resource, str) or not resource.strip():
                return False
            decision = self._authorization.decide(
                credential, action="read", resource=resource,
                purpose=self._purpose, expected_principal_id=self._principal_id,
                expected_principal_kind=PrincipalKind.OFFICER,
            )
            if not decision.allowed:
                return False
        return True

    @staticmethod
    def _present_resource(kind: str, value: Any) -> str | None:
        if value is None:
            return None
        text = str(value).strip()
        return f"{kind}:{text}" if text else None

    @staticmethod
    def _limit(limit: int) -> int:
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Dispatch board limit must be between 1 and 100.")
        return limit

    def incident_queue(self, credential: str, *, limit: int = 25) -> list[dict]:
        """List live, non-terminal incidents for dispatcher review."""
        limit = self._limit(limit)
        self._require(
            credential, "bp11.dispatch.board.read", "dispatch-board:incidents"
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT incident_id, incident_ref, status, source_type,
                               category_code, priority, severity_code,
                               priority_rationale, received_tick, created_tick,
                               updated_tick, location_count, source_count,
                               lead_unit_id, owning_function
                        FROM sw_incident.incident_current
                        WHERE status NOT IN
                          ('CLOSED','CANCELLED','DUPLICATE_LINKED')
                        ORDER BY priority ASC NULLS LAST, received_tick,
                                 incident_id
                        LIMIT %s
                        """,
                        (limit,),
                    )
                    rows = cur.fetchall()
            keys = (
                "incident_id", "incident_ref", "status", "source_type",
                "category_code", "priority", "severity_code",
                "priority_rationale", "received_tick", "created_tick",
                "updated_tick", "location_count", "source_count",
                "lead_unit_id", "owning_function",
            )
            records = [dict(zip(keys, row, strict=True)) for row in rows]
            output = []
            for record in records:
                linked = [f"incident:{record['incident_id']}"]
                incident_ref = self._present_resource("incident", record.get("incident_ref"))
                if incident_ref:
                    linked.append(incident_ref)
                unit_ref = self._present_resource("unit", record.get("lead_unit_id"))
                if unit_ref:
                    linked.append(unit_ref)
                if not self._linked_access(credential, tuple(linked)):
                    continue
                output.append(redact_record(
                    record,
                    credential=credential,
                    resource=f"dispatch-board:incident:{record['incident_id']}",
                    purpose=self._purpose,
                    authorization=self._authorization,
                    field_rules=_INCIDENT_FIELD_RULES,
                ))
            return output
        except PermissionError:
            raise
        except Exception as exc:
            raise DispatchBoardError("Dispatch incident queue is unavailable.") from exc

    def unit_readiness(self, credential: str) -> list[dict]:
        """Read BP08 unit readiness, preserving every reason for ineligibility."""
        self._require(
            credential, "bp11.dispatch.units.read", "dispatch-board:units"
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT r.unit_id, r.official_name, r.unit_type_code,
                               r.functional_domain, r.dispatchable,
                               r.minimum_crew_size, r.target_crew_size,
                               r.maximum_crew_size, r.active_members,
                               r.operational_status, r.staffing_eligible,
                               r.dispatch_eligible, r.readiness_reason,
                               r.resources_ready, p.capability_codes,
                               coalesce(d.active_deployment_count,0)::integer,
                               coalesce(d.active_deployment_refs,ARRAY[]::text[]),
                               coalesce(d.deployment_in_progress,false)
                        FROM sw_police.unit_readiness r
                        JOIN sw_police.unit_profile p USING(unit_id)
                        LEFT JOIN LATERAL (
                          SELECT count(*) AS active_deployment_count,
                                 array_agg(x.deployment_id::text
                                   ORDER BY x.start_tick,x.deployment_id)
                                   AS active_deployment_refs,
                                 bool_or(x.status IN ('mobilising','active','paused'))
                                   AS deployment_in_progress
                          FROM sw_police.unit_deployment x
                          WHERE x.unit_id=r.unit_id
                            AND x.status IN
                              ('authorised','issued','acknowledged','mobilising','active','paused')
                        ) d ON true
                        WHERE r.dispatchable=true
                        ORDER BY r.functional_domain, r.official_name, r.unit_id
                        """
                    )
                    rows = cur.fetchall()
            keys = (
                "unit_id", "official_name", "unit_type_code",
                "functional_domain", "dispatchable", "minimum_crew_size",
                "target_crew_size", "maximum_crew_size", "active_members",
                "operational_status", "staffing_eligible", "dispatch_eligible",
                "readiness_reason", "resources_ready", "capability_codes",
                "active_deployment_count", "active_deployment_refs",
                "deployment_in_progress",
            )
            records = [dict(zip(keys, row, strict=True)) for row in rows]
            authorised_records = []
            for record in records:
                # The canonical deployment rows take precedence over a stale
                # unit status event. Only open, authorised deployments commit
                # the unit; proposed/awaiting-approval work does not.
                status = record.get("operational_status")
                active_count = record.get("active_deployment_count")
                if type(active_count) is int and active_count > 0:
                    record["commitment_state"] = (
                        "deployed" if record.get("deployment_in_progress") is True
                        else "committed"
                    )
                    record["dispatch_eligible"] = False
                    record["readiness_reason"] = "active_deployment_commitment"
                else:
                    record["commitment_state"] = (
                        status if status in {"available", "committed", "deployed"}
                        else "restricted_or_unavailable" if status is not None
                        else "unknown"
                    )
                linked = [f"unit:{record['unit_id']}"]
                for deployment_ref in record.get("active_deployment_refs") or ():
                    deployment_resource = self._present_resource("deployment", deployment_ref)
                    if deployment_resource:
                        linked.append(deployment_resource)
                if not self._linked_access(credential, tuple(linked)):
                    continue
                authorised_records.append(
                    redact_record(
                        record,
                        credential=credential,
                        resource=f"dispatch-board:unit:{record['unit_id']}",
                        purpose=self._purpose,
                        authorization=self._authorization,
                        field_rules=_UNIT_FIELD_RULES,
                    )
                )
            return authorised_records
        except PermissionError:
            raise
        except Exception as exc:
            raise DispatchBoardError("Dispatch unit readiness is unavailable.") from exc

    def route_update_queue(
        self, credential: str, *, limit: int = 25
    ) -> list[dict]:
        """Read corrected routes awaiting acknowledgement by their assigned unit crew."""
        limit = self._limit(limit)
        self._require(
            credential, "bp11.dispatch.board.read", "dispatch-board:incidents"
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT assessment_id,deployment_id,unit_id,incident_ref,
                               destination_node_ref,effective_tick,total_ticks,
                               graph_version,policy_ref
                        FROM sw_police.dispatch_route_update_queue
                        ORDER BY effective_tick,deployment_id,assessment_id
                        LIMIT %s
                        """,
                        (limit,),
                    )
                    rows = cur.fetchall()
            output = []
            for row in rows:
                record = dict(zip(_ROUTE_UPDATE_FIELDS, row, strict=True))
                linked = (
                    f"route-assessment:{record['assessment_id']}",
                    f"deployment:{record['deployment_id']}",
                    f"unit:{record['unit_id']}",
                    f"incident:{record['incident_ref']}",
                    f"location:{record['destination_node_ref']}",
                    f"policy:{record['policy_ref']}",
                )
                if not self._linked_access(credential, linked):
                    continue
                output.append(redact_record(
                    record,
                    credential=credential,
                    resource=f"dispatch-board:incident:{record['incident_ref']}",
                    purpose=self._purpose,
                    authorization=self._authorization,
                    field_rules=_ROUTE_UPDATE_FIELD_RULES,
                ))
            return output
        except PermissionError:
            raise
        except Exception as exc:
            raise DispatchBoardError("Pending route updates are unavailable.") from exc

    def snapshot(
        self, credential: str, *, incident_limit: int = 25
    ) -> dict:
        """Compose an incident queue and actual BP08 unit readiness snapshot."""
        incidents = self.incident_queue(credential, limit=incident_limit)
        units = self.unit_readiness(credential)
        field_activities = (
            self._field_activity_reader.read_current(credential)
            if self._field_activity_reader is not None else []
        )
        route_updates = self.route_update_queue(credential)
        return {
            "incidents": incidents,
            "dispatchable_unit_profiles": units,
            "field_activities": field_activities,
            "pending_route_updates": route_updates,
            "field_activity_count": len(field_activities),
            "incident_count": len(incidents),
            "unit_profile_count": len(units),
            "pending_route_update_count": len(route_updates),
            "eligible_unit_count": sum(
                1 for unit in units if unit.get("dispatch_eligible") is True
            ),
            "snapshot_is_read_only": True,
            "assignments_created": 0,
        }
