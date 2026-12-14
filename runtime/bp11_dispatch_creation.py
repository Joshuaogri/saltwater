"""Officer-authorised BP11 creation of incident-response deployments."""
from __future__ import annotations

import re
from typing import Any
from uuid import UUID

from runtime.security import AuthorizationService, PrincipalKind


class DispatchCreationError(RuntimeError):
    """An incident-response deployment could not be created."""


class PostgresDispatchCreationService:
    def __init__(self, authorization: AuthorizationService, principal_id: UUID, deployment_port: Any, *, principal_kind: PrincipalKind = PrincipalKind.OFFICER):
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide a decide method")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if not callable(getattr(deployment_port, "create_deployment", None)):
            raise TypeError("deployment port must implement create_deployment")
        self._authorization = authorization
        self._principal_id = principal_id
        if principal_kind not in {PrincipalKind.OFFICER, PrincipalKind.SERVICE}:
            raise ValueError("dispatch principal must be an officer or trusted service")
        self._principal_kind = principal_kind
        self._port = deployment_port

    def create(
        self, credential: str, *, unit_id: str, capability_code: str, incident_id: int,
        membership_ids: list[UUID], objective: str, priority: int,
        authority_ref: str, source_ref: str, idempotency_key: str,
        effective_tick: int, route_evidence: dict,
    ) -> dict:
        if not isinstance(unit_id, str) or not unit_id.strip():
            raise ValueError("unit_id is required")
        if not isinstance(capability_code,str) or not re.fullmatch(r'[a-z][a-z0-9_]{1,63}',capability_code):
            raise ValueError('capability_code must be an explicit canonical capability code')
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("incident_id must be positive")
        if not isinstance(membership_ids, list) or not membership_ids or not all(
            isinstance(value, UUID) for value in membership_ids
        ):
            raise ValueError("At least one valid crew membership ID is required")
        if not isinstance(objective, str) or not objective.strip() or len(objective)>1000:
            raise ValueError("objective is required")
        if type(priority) is not int or priority not in range(1,6):
            raise ValueError("priority must be between 1 and 5")
        for value, name in ((authority_ref,"authority_ref"),(source_ref,"source_ref"),
                            (idempotency_key,"idempotency_key")):
            if not isinstance(value,str) or not value.strip() or len(value)>200:
                raise ValueError(f"{name} is required")
        if type(effective_tick) is not int or effective_tick<0:
            raise ValueError("effective_tick must be non-negative")
        required_route_fields = {
            "feasible", "release_id", "graph_version", "policy_ref", "policy_version",
            "mode", "origin_node_ref", "destination_node_ref", "route_edge_refs",
            "route_leg_ticks", "total_ticks", "world_tick",
        }
        if not isinstance(route_evidence, dict) or not required_route_fields.issubset(route_evidence):
            raise ValueError("A complete BP02/BP10 route assessment is required.")
        if route_evidence.get("feasible") is not True or route_evidence.get("world_tick") != effective_tick:
            raise ValueError("Route assessment must be feasible at the current dispatch tick.")
        if type(route_evidence.get("total_ticks")) is not int or route_evidence["total_ticks"] < 0:
            raise ValueError("Route assessment must include non-negative travel ticks.")
        if not isinstance(route_evidence.get("route_edge_refs"), (tuple, list)) or not isinstance(
            route_evidence.get("route_leg_ticks"), (tuple, list)
        ):
            raise ValueError("Route assessment path evidence is invalid.")
        decision=self._authorization.decide(
            credential,action="bp11.dispatch.create",
            resource=f"dispatch-incident:{incident_id}",
            purpose="police_workflow",expected_principal_id=self._principal_id,
            expected_principal_kind=self._principal_kind,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        if self._principal_kind == PrincipalKind.OFFICER and (
            type(decision.active_person_id) is not int or decision.active_person_id < 1
        ):
            raise PermissionError("Access denied.")
        try:
            result=self._port.create_deployment(
                unit_id=unit_id.strip(),capability_code=capability_code,incident_id=incident_id,
                membership_ids=membership_ids,objective=objective.strip(),
                priority=priority,actor_ref=(
                    f"officer-person:{decision.active_person_id}"
                    if self._principal_kind == PrincipalKind.OFFICER
                    else f"npc-director:{self._principal_id}"
                ),
                authority_ref=authority_ref.strip(),source_ref=source_ref.strip(),
                idempotency_key=idempotency_key.strip(),effective_tick=effective_tick,
                route_evidence=route_evidence,
            )
            if not isinstance(result,dict) or result.get("status") not in {
                "authorised", "issued", "acknowledged", "mobilising", "active",
                "paused", "completed", "cancelled", "stood_down", "rejected",
                "reassigned", "expired",
            }:
                raise DispatchCreationError("Deployment writer returned an invalid result.")
            return result
        except (PermissionError,ValueError,DispatchCreationError):
            raise
        except Exception as exc:
            raise DispatchCreationError("Incident-response deployment was not created.") from exc
