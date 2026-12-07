"""BP11 dispatch lifecycle orchestration over the canonical BP08 deployment port.

The service deliberately does not create a second assignment store. A trusted
BP08 gateway owns persistence, event creation, idempotency and transactionality.
"""
from __future__ import annotations

from typing import Any
from uuid import UUID

from runtime.security import AuthorizationService, PrincipalKind


class DispatchLifecycleError(RuntimeError):
    """A dispatch lifecycle command could not be completed."""


_TRANSITIONS = {
    "authorised": {"issue": ("issued", "issued")},
    "issued": {
        "acknowledge": ("acknowledged", "acknowledged"),
        "refuse": ("rejected", "rejected"),
        "cancel": ("cancelled", "cancelled"),
        "reassign": ("reassigned", "reassigned"),
    },
    "acknowledged": {
        "mobilise": ("mobilising", "mobilising"),
        "refuse": ("rejected", "rejected"),
        "cancel": ("cancelled", "cancelled"),
        "reassign": ("reassigned", "reassigned"),
    },
    "mobilising": {
        "start": ("active", "started"),
        "cancel": ("cancelled", "cancelled"),
        "reassign": ("reassigned", "reassigned"),
    },
    "active": {
        "complete": ("completed", "completed"),
        "cancel": ("cancelled", "cancelled"),
        "reassign": ("reassigned", "reassigned"),
        "stand_down": ("stood_down", "stood_down"),
    },
}


class PostgresDispatchLifecycle:
    """Authorised command boundary for BP08 deployment lifecycle transitions.

    The injected BP08 port implements get_deployment(deployment_id) and
    transition_deployment(**command). It owns atomic compare-and-transition,
    BP35 event creation, BP08 append-only history, idempotency and transactions.
    """

    def __init__(
        self,
        authorization: AuthorizationService,
        principal_id: UUID,
        deployment_port: Any,
        *,
        purpose: str = "police_workflow",
        principal_kind: PrincipalKind = PrincipalKind.OFFICER,
    ):
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if not all(callable(getattr(deployment_port, name, None)) for name in (
            "get_deployment", "transition_deployment"
        )):
            raise TypeError("deployment_port must implement the BP08 deployment contract")
        if purpose != "police_workflow":
            raise ValueError("dispatch lifecycle purpose must be police_workflow")
        self._authorization = authorization
        self._principal_id = principal_id
        self._port = deployment_port
        if principal_kind not in {PrincipalKind.OFFICER, PrincipalKind.SERVICE}:
            raise ValueError("dispatch principal must be an officer or trusted service")
        self._principal_kind = principal_kind
        self._purpose = purpose

    @staticmethod
    def _deployment_id(value: UUID) -> UUID:
        if not isinstance(value, UUID):
            raise ValueError("A deployment UUID is required.")
        return value

    @staticmethod
    def _required_text(value: str, name: str, maximum: int = 500) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ValueError(f"{name} is required.")
        return value.strip()

    def _require(self, credential: str, action: str, deployment_id: UUID) -> None:
        decision = self._authorization.decide(
            credential,
            action=action,
            resource=f"dispatch-deployment:{deployment_id}",
            purpose=self._purpose,
            expected_principal_id=self._principal_id,
            expected_principal_kind=self._principal_kind,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        return decision

    def reassess_route(
        self,
        credential: str,
        deployment_id: UUID,
        *,
        incident_id: int,
        unit_id: str,
        route_evidence: dict,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        """Append a fresh BP02/BP10 route assessment after a destination correction."""
        deployment_id = self._deployment_id(deployment_id)
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("incident_id must be a positive integer.")
        unit_id = self._required_text(unit_id, "unit_id", 100)
        idempotency_key = self._required_text(idempotency_key, "idempotency_key", 128)
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        if not isinstance(route_evidence, dict):
            raise ValueError("route_evidence must be a verified object.")
        if route_evidence.get("feasible") is not True or route_evidence.get("world_tick") != effective_tick:
            raise ValueError("A feasible route assessment at the current tick is required.")
        if not isinstance(route_evidence.get("destination_node_ref"), str) or not route_evidence["destination_node_ref"].strip():
            raise ValueError("A corrected route destination is required.")
        for field, maximum in (
            ("destination_location_ref", 200),
            ("destination_location_type", 40),
            ("destination_description", 500),
            ("destination_confidence", 40),
            ("destination_source_ref", 200),
        ):
            self._required_text(route_evidence.get(field), field, maximum)
        decision = self._require(
            credential, "bp11.dispatch.reassign", deployment_id
        )
        if self._principal_kind == PrincipalKind.OFFICER:
            if type(decision.active_person_id) is not int or decision.active_person_id < 1:
                raise PermissionError("Access denied.")
            actor_ref = f"officer-person:{decision.active_person_id}"
        else:
            actor_ref = f"npc-director:{self._principal_id}"
        try:
            writer = getattr(self._port, "record_route_correction", None)
            if not callable(writer):
                raise DispatchLifecycleError("BP08/BP12 port does not expose atomic route correction recording.")
            result = writer(
                deployment_id=deployment_id,
                incident_id=incident_id,
                unit_id=unit_id,
                actor_ref=actor_ref,
                effective_tick=effective_tick,
                route_evidence=route_evidence,
                idempotency_key=idempotency_key,
            )
            if (
                not isinstance(result, dict)
                or not result.get("assessment_id")
                or not result.get("location_id")
            ):
                raise DispatchLifecycleError("BP11 route correction writer returned an invalid result.")
            return result
        except (PermissionError, ValueError, DispatchLifecycleError):
            raise
        except Exception as exc:
            raise DispatchLifecycleError("Dispatch route reassessment failed.") from exc

    def link_reassignment_handover(
        self,
        credential: str,
        prior_deployment_id: UUID,
        replacement_deployment_id: UUID,
        *,
        reason: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        """Link the reassigned deployment to its acknowledged replacement unit."""
        prior_deployment_id = self._deployment_id(prior_deployment_id)
        replacement_deployment_id = self._deployment_id(replacement_deployment_id)
        if prior_deployment_id == replacement_deployment_id:
            raise ValueError("Prior and replacement deployments must differ.")
        reason = self._required_text(reason, "reason")
        source_ref = self._required_text(source_ref, "source_ref", 200)
        idempotency_key = self._required_text(idempotency_key, "idempotency_key", 128)
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        decision = self._require(
            credential, "bp11.dispatch.reassign", prior_deployment_id
        )
        if self._principal_kind == PrincipalKind.OFFICER:
            if type(decision.active_person_id) is not int or decision.active_person_id < 1:
                raise PermissionError("Access denied.")
            actor_ref = f"officer-person:{decision.active_person_id}"
        else:
            actor_ref = f"npc-director:{self._principal_id}"
        try:
            writer = getattr(self._port, "record_reassignment_handover", None)
            if not callable(writer):
                raise DispatchLifecycleError("BP08 port does not expose reassignment handover recording.")
            result = writer(
                prior_deployment_id=prior_deployment_id,
                replacement_deployment_id=replacement_deployment_id,
                actor_ref=actor_ref,
                reason=reason,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=effective_tick,
            )
            if not isinstance(result, dict) or result.get("prior_deployment_id") != prior_deployment_id:
                raise DispatchLifecycleError("BP11 reassignment handover writer returned an invalid result.")
            if result.get("replacement_deployment_id") != replacement_deployment_id:
                raise DispatchLifecycleError("BP11 reassignment handover writer returned an invalid replacement.")
            return result
        except (PermissionError, ValueError, DispatchLifecycleError):
            raise
        except Exception as exc:
            raise DispatchLifecycleError("Dispatch reassignment handover failed.") from exc

    def acknowledge_route_update(
        self,
        credential: str,
        assessment_id: UUID,
        *,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        """Record receipt of the latest corrected route by a current assigned crew member."""
        if not isinstance(assessment_id, UUID):
            raise ValueError("assessment_id must be a UUID")
        source_ref = self._required_text(source_ref, "source_ref", 200)
        idempotency_key = self._required_text(idempotency_key, "idempotency_key", 128)
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        if self._principal_kind != PrincipalKind.OFFICER:
            raise PermissionError("Only an assigned NPC crew member can acknowledge a route update.")
        decision = self._require(
            credential, "bp11.dispatch.route_update.acknowledge",
            f"dispatch-deployment:route-update:{assessment_id}",
        )
        if type(decision.active_person_id) is not int or decision.active_person_id < 1:
            raise PermissionError("Access denied.")
        actor_ref = f"officer-person:{decision.active_person_id}"
        try:
            writer = getattr(self._port, "record_route_update_acknowledgement", None)
            if not callable(writer):
                raise DispatchLifecycleError(
                    "BP08 port does not expose route update acknowledgement recording."
                )
            result = writer(
                assessment_id=assessment_id,
                actor_ref=actor_ref,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=effective_tick,
            )
            if not isinstance(result, dict) or result.get("assessment_id") != assessment_id:
                raise DispatchLifecycleError(
                    "BP11 route update acknowledgement writer returned an invalid result."
                )
            return result
        except (PermissionError, ValueError, DispatchLifecycleError):
            raise
        except Exception as exc:
            raise DispatchLifecycleError(
                "Dispatch route update acknowledgement failed."
            ) from exc

    def transition(
        self,
        credential: str,
        deployment_id: UUID,
        *,
        command: str,
        expected_status: str,
        reason: str,
        source_ref: str,
        idempotency_key: str,
        effective_tick: int,
    ) -> dict:
        """Apply one allowed dispatch command against the expected BP08 state."""
        deployment_id = self._deployment_id(deployment_id)
        if command not in {
            "issue", "acknowledge", "refuse", "cancel", "reassign",
            "mobilise", "start", "complete", "stand_down",
        }:
            raise ValueError("Unsupported dispatch lifecycle command.")
        reason = self._required_text(reason, "reason")
        source_ref = self._required_text(source_ref, "source_ref", 200)
        idempotency_key = self._required_text(idempotency_key, "idempotency_key", 200)
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer.")
        if not isinstance(expected_status, str) or not expected_status:
            raise ValueError("expected_status is required.")

        decision = self._require(
            credential, f"bp11.dispatch.{command}", deployment_id
        )
        if self._principal_kind == PrincipalKind.OFFICER:
            if type(decision.active_person_id) is not int or decision.active_person_id < 1:
                raise PermissionError("Access denied.")
            actor_ref = f"officer-person:{decision.active_person_id}"
        else:
            actor_ref = f"npc-director:{self._principal_id}"
        try:
            current = self._port.get_deployment(deployment_id)
            if current is None:
                raise LookupError("Deployment was not found.")
            # The database writer owns the atomic compare-and-transition.
            # It checks an exact idempotent replay before comparing current status,
            # so retrying a command after a later state change can return its
            # original event without weakening stale-write protection.
            allowed = _TRANSITIONS.get(expected_status, {})
            if command not in allowed:
                raise DispatchLifecycleError(
                    f"Command {command!r} is not valid from status {expected_status!r}."
                )
            resulting_status, event_kind = allowed[command]
            result = self._port.transition_deployment(
                deployment_id=deployment_id,
                expected_status=expected_status,
                resulting_status=resulting_status,
                event_kind=event_kind,
                actor_ref=actor_ref,
                reason=reason,
                source_ref=source_ref,
                idempotency_key=idempotency_key,
                effective_tick=effective_tick,
            )
            if not isinstance(result, dict):
                raise DispatchLifecycleError("BP08 deployment port returned an invalid result.")
            return result
        except (PermissionError, LookupError, ValueError, DispatchLifecycleError):
            raise
        except Exception as exc:
            raise DispatchLifecycleError("Dispatch lifecycle command failed.") from exc
