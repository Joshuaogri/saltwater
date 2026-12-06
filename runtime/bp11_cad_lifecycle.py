"""BP11-to-BP12 CAD bridge commands.

A triaged contact may be converted into one canonical BP12 incident, or a
player may explicitly link it to an existing incident as supporting, related
or duplicate evidence. Duplicate links never merge or close incidents.
"""
from __future__ import annotations

import re
from typing import Any
from uuid import UUID

from runtime.security import PrincipalKind
from runtime.bp11_readiness_contracts import assert_operator_action_available, require_operator_capacity


_KEY = re.compile(r"^[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}$")
_SEVERITIES = frozenset({"critical", "high", "moderate", "low", "unassessed"})
_LINK_TYPES = frozenset({"supporting", "related", "duplicate"})


class CadLifecycleError(RuntimeError):
    """A BP11 CAD lifecycle command was invalid or unauthorised."""


class PostgresCadLifecycle:
    def __init__(self, authorization: Any, principal_id: UUID, cad_port: Any, *, operator_capacity: Any):
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if any(not callable(getattr(cad_port, name, None)) for name in (
            "create_incident_from_contact", "link_contact_to_incident"
        )):
            raise TypeError("cad_port does not implement the BP11/BP12 bridge contract")
        require_operator_capacity(operator_capacity)
        self._authorization = authorization
        self._principal_id = principal_id
        self._port = cad_port
        self._operator_capacity = operator_capacity

    def _require(self, credential: str, action: str, resource: str) -> Any:
        if not isinstance(credential, str) or not credential.strip():
            raise CadLifecycleError("an authenticated officer credential is required")
        decision = self._authorization.decide(
            credential, action=action, resource=resource,
            purpose="police_workflow", expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not getattr(decision, "allowed", False):
            raise PermissionError(f"not authorised for {action}")
        return decision

    @staticmethod
    def _actor_ref(decision: Any) -> str:
        person_id = getattr(decision, "active_person_id", None)
        if type(person_id) is not int or person_id < 1:
            raise CadLifecycleError("authenticated officer identity is unavailable")
        return f"officer-person:{person_id}"

    @staticmethod
    def _tick(value: int) -> int:
        if type(value) is not int or value < 0:
            raise CadLifecycleError("effective simulation tick must be non-negative")
        return value

    @staticmethod
    def _key(value: str) -> str:
        if not isinstance(value, str) or not _KEY.fullmatch(value):
            raise CadLifecycleError("a valid idempotency key is required")
        return value

    @staticmethod
    def _uuid(value: UUID) -> UUID:
        if not isinstance(value, UUID):
            raise CadLifecycleError("a contact UUID is required")
        return value

    @staticmethod
    def _text(value: str, name: str, maximum: int = 500) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise CadLifecycleError(f"{name} must be non-empty text")
        return value.strip()

    def create_incident_from_contact(
        self, credential: str, contact_id: UUID, *,
        category_code: str, priority: int, severity_code: str,
        operator_summary: str | None, reason: str,
        effective_tick: int, idempotency_key: str,
    ) -> dict:
        contact_id = self._uuid(contact_id)
        if type(priority) is not int or not 1 <= priority <= 5:
            raise CadLifecycleError("incident priority must be from 1 to 5")
        if severity_code not in _SEVERITIES:
            raise CadLifecycleError("unsupported incident severity")
        if operator_summary is not None:
            operator_summary = self._text(operator_summary, "operator_summary", 8000)
        reason = self._text(reason, "reason")
        decision = self._require(
            credential, "bp11.cad.create_incident", f"contact:{contact_id}"
        )
        actor_ref = self._actor_ref(decision)
        tick = self._tick(effective_tick)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code="cad.create_incident", effective_tick=tick,
        )
        result = self._port.create_incident_from_contact(
            contact_id, actor_ref=actor_ref,
            category_code=self._text(category_code, "category_code", 80),
            priority=priority, severity_code=severity_code,
            operator_summary=operator_summary, reason=reason,
            effective_tick=tick,
            idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(result, dict) or not result.get("incident_id"):
            raise CadLifecycleError("BP12 incident bridge returned no canonical incident identity")
        return result

    def link_contact_to_incident(
        self, credential: str, contact_id: UUID, incident_id: int, *,
        link_type: str, reason: str, effective_tick: int,
        idempotency_key: str,
    ) -> dict:
        contact_id = self._uuid(contact_id)
        if type(incident_id) is not int or incident_id < 1:
            raise CadLifecycleError("a canonical BP12 incident ID is required")
        if link_type not in _LINK_TYPES:
            raise CadLifecycleError("link type must be supporting, related or duplicate")
        reason = self._text(reason, "reason")
        decision = self._require(
            credential, "bp11.cad.link_incident", f"incident:{incident_id}"
        )
        actor_ref = self._actor_ref(decision)
        tick = self._tick(effective_tick)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code="cad.link_incident", effective_tick=tick,
        )
        result = self._port.link_contact_to_incident(
            contact_id, incident_id, link_type=link_type,
            actor_ref=actor_ref, reason=reason,
            effective_tick=tick, idempotency_key=self._key(idempotency_key),
        )
        if not isinstance(result, dict) or result.get("incident_id") != incident_id:
            raise CadLifecycleError("BP12 incident link returned an invalid identity")
        return result
