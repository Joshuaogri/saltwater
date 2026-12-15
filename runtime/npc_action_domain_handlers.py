"""Fail-closed routing for the additional NPC action domains."""
from __future__ import annotations

from typing import Any, Mapping
from uuid import NAMESPACE_URL, uuid5

from runtime.event_engine import HandlerReceipt
from runtime.npc_action_extension_catalogue import (
    NPC_ACTION_EXTENSIONS, NPCActionExtensionDefinition,
)


class NPCActionExtensionRouter:
    """Routes extension actions only to registered authoritative domain owners.

    Eligibility is cached only within a single world tick and by requirement.
    Each executor must still re-read its authoritative state before writing.
    Missing domain handlers are ineligible; they are never replaced by a
    generic success or a catalogue-only outcome.
    """

    def __init__(self, handlers: Mapping[str, Any]):
        if not isinstance(handlers, Mapping):
            raise TypeError("domain handlers must be supplied as a mapping")
        known_domains = {item.domain for item in NPC_ACTION_EXTENSIONS}
        unknown = set(handlers) - known_domains
        if unknown:
            raise ValueError(f"unknown NPC action domains: {', '.join(sorted(unknown))}")
        for domain, handler in handlers.items():
            if not callable(getattr(handler, "check", None)) or not callable(
                getattr(handler, "execute", None)
            ):
                raise TypeError(f"domain handler {domain} must implement check and execute")
        self._handlers = dict(handlers)
        self._eligibility_domain = {
            item.prerequisites[0]: item.domain for item in NPC_ACTION_EXTENSIONS
        }
        self._cache_tick: int | None = None
        self._cache: dict[tuple[str, str], bool] = {}

    def check(self, subject, world_tick: int, requirement: str) -> bool:
        if type(world_tick) is not int or world_tick < 0:
            return False
        if not isinstance(requirement, str) or not requirement:
            return False
        if self._cache_tick != world_tick:
            self._cache_tick = world_tick
            self._cache.clear()
        if requirement.startswith("action:"):
            parts = requirement.split(":", 2)
            if len(parts) != 3:
                return False
            domain = parts[1]
        else:
            domain = self._eligibility_domain.get(requirement)
        handler = self._handlers.get(domain) if domain else None
        if handler is None:
            return False
        key = (subject.npc_ref, requirement)
        if key not in self._cache:
            try:
                self._cache[key] = handler.check(subject, world_tick, requirement) is True
            except Exception:
                self._cache[key] = False
        return self._cache[key]

    def execute(self, npc_ref: str, action: NPCActionExtensionDefinition,
                world_tick: int) -> HandlerReceipt:
        if not isinstance(action, NPCActionExtensionDefinition):
            return HandlerReceipt(False, error_code="invalid_extension_action", retryable=False)
        handler = self._handlers.get(action.domain)
        if handler is None:
            return HandlerReceipt(False, error_code="npc_action_domain_unavailable", retryable=False)
        expected_handler = getattr(handler, "outcome_handler", None)
        if action.runtime_status != "implemented" or (
            expected_handler is not None and action.outcome_handler != expected_handler
        ):
            return HandlerReceipt(False, error_code="npc_action_handler_contract_mismatch",
                                  retryable=False)
        try:
            result = handler.execute(npc_ref, action, world_tick)
        except Exception:
            return HandlerReceipt(False, error_code="npc_action_domain_execution_failed",
                                  retryable=False)
        if not isinstance(result, HandlerReceipt):
            return HandlerReceipt(False, error_code="npc_action_domain_invalid_receipt",
                                  retryable=False)
        return result


class PostgresNPCActionPoliceResponseHandler:
    """BP11 dispatch-lifecycle adapter for acknowledging an issued deployment."""

    DOMAIN_REQUIREMENT = "authorised_police_response_task_available"
    ACTION_NAME = "Acknowledge a dispatched incident"
    outcome_handler = "saltwater_police_response_outcome"

    def __init__(self, connect, authorize_bp42, lifecycle_provider, credential_provider):
        if not all(callable(value) for value in (
            connect, authorize_bp42, lifecycle_provider, credential_provider,
        )):
            raise TypeError("database, BP42, BP11 lifecycle and credential providers are required")
        self._connect = connect
        self._authorize = authorize_bp42
        self._lifecycle = lifecycle_provider
        self._credential = credential_provider

    def _require_bp42(self, action: str, resource: str, purpose: str) -> None:
        if self._authorize(action, resource, purpose) is not True:
            raise PermissionError("BP42 denied the NPC dispatch operation")

    @staticmethod
    def _person_id(npc_ref: str) -> int | None:
        if not isinstance(npc_ref, str) or not npc_ref.startswith("person:"):
            return None
        try:
            value = int(npc_ref.split(":", 1)[1])
        except (TypeError, ValueError):
            return None
        return value if value > 0 else None

    @staticmethod
    def _resource(kind: str, value: Any) -> str:
        text = str(value).strip()
        return text if text.startswith(f"{kind}:") else f"{kind}:{text}"

    def _read_issued_deployment(self, conn, person_id: int, world_tick: int):
        from runtime.bp10_npc_patrol_postgres import PostgresNPCPatrolInputReader
        self._require_bp42("npc.act", "npc/simulation/dispatch_input", "simulation_cycle")
        sql = PostgresNPCPatrolInputReader._ELIGIBLE_SQL.replace(
            "d.status='active'", "d.status='issued'"
        ).replace(
            "ORDER BY d.start_tick,d.deployment_id,m.personnel_id",
            "AND p.person_id=%s\n        ORDER BY d.start_tick,d.deployment_id,m.personnel_id",
        )
        with conn.cursor() as cur:
            cur.execute("SELECT to_regclass('sw_police.unit_deployment') IS NOT NULL")
            exists = cur.fetchone()
            if not exists or exists[0] is not True:
                return None
            cur.execute(sql, (world_tick,) * 12 + (person_id,))
            row = cur.fetchone()
        if not row or len(row) != 10 or row[5] != person_id or not row[2]:
            return None
        if row[6] is not True or row[7] is not True:
            return None
        for kind, value in (
            ("deployment", row[0]), ("unit", row[1]), ("unit-resource", row[1]),
            ("location", row[2]), ("authority", row[3]),
            ("personnel", row[4]), ("person", row[5]),
        ):
            if value is not None:
                self._require_bp42("read", self._resource(kind, value), "npc_dispatch_input")
        for capability in row[9] or ():
            self._require_bp42("read", self._resource("capability", capability), "npc_dispatch_input")
        return {"deployment_id": row[0], "person_id": row[5]}

    def check(self, subject, world_tick: int, requirement: str) -> bool:
        person_id = self._person_id(subject.npc_ref)
        if person_id is None or "police_officer" not in subject.eligible_roles:
            return False
        if requirement.startswith("action:police_response:"):
            if requirement.split(":", 2)[2] != self.ACTION_NAME:
                return False
            if self._lifecycle() is None or not self._credential():
                return False
            try:
                with self._connect() as conn:
                    return self._read_issued_deployment(conn, person_id, world_tick) is not None
            except Exception:
                return False
        if requirement != self.DOMAIN_REQUIREMENT:
            return False
        if self._lifecycle() is None or not self._credential():
            return False
        try:
            with self._connect() as conn:
                return self._read_issued_deployment(conn, person_id, world_tick) is not None
        except Exception:
            return False

    def execute(self, npc_ref: str, action: NPCActionExtensionDefinition,
                world_tick: int) -> HandlerReceipt:
        person_id = self._person_id(npc_ref)
        if action.domain != "police_response" or action.base_action != self.ACTION_NAME:
            return HandlerReceipt(False, error_code="police_response_action_not_supported",
                                  retryable=False)
        lifecycle = self._lifecycle()
        credential = self._credential()
        if person_id is None or lifecycle is None or not credential:
            return HandlerReceipt(False, error_code="bp11_dispatch_service_unavailable",
                                  retryable=False)
        try:
            self._require_bp42("npc.act", "npc/simulation/dispatch_execute", "simulation_cycle")
            with self._connect() as conn:
                context = self._read_issued_deployment(conn, person_id, world_tick)
            if context is None:
                return HandlerReceipt(False, error_code="bp11_issued_deployment_unavailable",
                                      retry_after_tick=world_tick + 1, retryable=True)
            idempotency_key = f"npcact-{action.action_id}-{person_id}-{world_tick}"
            source_ref = f"npc-action:{action.action_id}:{world_tick}"
            reason = f"{action.base_action} ({action.context})"
            result = lifecycle.transition(
                credential, context["deployment_id"], command="acknowledge",
                expected_status="issued", reason=reason[:500], source_ref=source_ref,
                idempotency_key=idempotency_key, effective_tick=world_tick,
            )
            if (not isinstance(result, dict) or result.get("status") != "acknowledged"
                    or type(result.get("event_id")) is not int):
                return HandlerReceipt(False, error_code="bp11_dispatch_acknowledgement_invalid_result",
                                      retryable=False)
            return HandlerReceipt(
                True, outcome_ref=f"bp11-dispatch-acknowledgement:{context['deployment_id']}"
            )
        except PermissionError:
            return HandlerReceipt(False, error_code="bp42_or_bp36_access_denied", retryable=False)
        except Exception:
            return HandlerReceipt(False, error_code="bp11_dispatch_acknowledgement_rejected",
                                  retryable=False)


class PostgresNPCActionPolicePatrolHandler:
    """BP10 field-activity adapter for supported police-patrol action families."""

    ACTIVITY_TYPES = {
        "Conduct a directed patrol": "directed_patrol",
    }
    DOMAIN_REQUIREMENT = "authorised_police_patrol_task_available"
    outcome_handler = "saltwater_police_patrol_outcome"

    def __init__(self, connect, authorize_bp42):
        if not callable(connect) or not callable(authorize_bp42):
            raise TypeError("trusted database and BP42 authorizer are required")
        self._connect = connect
        self._authorize = authorize_bp42

    def _require_bp42(self, action: str, resource: str, purpose: str) -> None:
        if self._authorize(action, resource, purpose) is not True:
            raise PermissionError("BP42 denied the NPC police-patrol operation")

    @staticmethod
    def _person_id(npc_ref: str) -> int | None:
        if not isinstance(npc_ref, str) or not npc_ref.startswith("person:"):
            return None
        try:
            value = int(npc_ref.split(":", 1)[1])
        except (TypeError, ValueError):
            return None
        return value if value > 0 else None

    @staticmethod
    def _resource(kind: str, value: Any) -> str:
        text = str(value).strip()
        return text if text.startswith(f"{kind}:") else f"{kind}:{text}"

    def _read_context(self, conn, person_id: int, world_tick: int) -> dict | None:
        from runtime.bp10_npc_patrol_postgres import PostgresNPCPatrolInputReader
        self._require_bp42("npc.act", "npc/simulation/patrol_input", "simulation_cycle")
        sql = PostgresNPCPatrolInputReader._ELIGIBLE_SQL.replace(
            "ORDER BY d.start_tick,d.deployment_id,m.personnel_id",
            "AND p.person_id=%s\n        ORDER BY d.start_tick,d.deployment_id,m.personnel_id",
        )
        with conn.cursor() as cur:
            cur.execute("SELECT to_regclass('sw_police.unit_deployment') IS NOT NULL")
            exists = cur.fetchone()
            if not exists or exists[0] is not True:
                return None
            cur.execute(sql, (world_tick,) * 12 + (person_id,))
            row = cur.fetchone()
        if not row or len(row) != 10 or row[5] != person_id or not row[2]:
            return None
        deployment_id, unit_id, location_ref, authority_ref, personnel_id, resolved_person_id, qualified, resources_ready, unit_type_code, capability_codes = row
        if qualified is not True or resources_ready is not True:
            return None
        for kind, value in (
            ("deployment", deployment_id), ("unit", unit_id),
            ("unit-resource", unit_id), ("location", location_ref),
            ("authority", authority_ref), ("personnel", personnel_id),
            ("person", resolved_person_id),
        ):
            if value is not None:
                self._require_bp42("read", self._resource(kind, value), "npc_patrol_input")
        for capability in capability_codes or ():
            self._require_bp42("read", self._resource("capability", capability), "npc_patrol_input")
        return {
            "deployment_id": deployment_id, "unit_id": unit_id,
            "location_ref": location_ref, "authority_ref": authority_ref,
            "personnel_id": personnel_id, "person_id": resolved_person_id,
            "unit_type_code": unit_type_code,
            "capability_codes": tuple(capability_codes or ()),
        }

    def check(self, subject, world_tick: int, requirement: str) -> bool:
        person_id = self._person_id(subject.npc_ref)
        if person_id is None or "police_officer" not in subject.eligible_roles:
            return False
        if requirement.startswith("action:police_patrol:"):
            base_action = requirement.split(":", 2)[2]
            if base_action not in self.ACTIVITY_TYPES:
                return False
            try:
                with self._connect() as conn:
                    return self._read_context(conn, person_id, world_tick) is not None
            except Exception:
                return False
        if requirement != self.DOMAIN_REQUIREMENT:
            return False
        try:
            with self._connect() as conn:
                return self._read_context(conn, person_id, world_tick) is not None
        except Exception:
            return False

    def execute(self, npc_ref: str, action: NPCActionExtensionDefinition,
                world_tick: int) -> HandlerReceipt:
        person_id = self._person_id(npc_ref)
        activity_type = self.ACTIVITY_TYPES.get(action.base_action)
        if action.domain != "police_patrol" or person_id is None or activity_type is None:
            return HandlerReceipt(False, error_code="police_patrol_action_not_supported",
                                  retryable=False)
        try:
            self._require_bp42("npc.act", "npc/simulation/patrol_execute", "simulation_cycle")
            with self._connect() as conn:
                context = self._read_context(conn, person_id, world_tick)
                if context is None:
                    return HandlerReceipt(False, error_code="police_patrol_readiness_changed",
                                          retry_after_tick=world_tick + 1, retryable=True)
                idempotency_key = f"npcact-{action.action_id}-{person_id}-{world_tick}"
                source_ref = f"npc-action:{action.action_id}:{world_tick}"
                reason = f"{action.base_action} ({action.context}); target: {action.operational_object}"
                activity_id = uuid5(NAMESPACE_URL, idempotency_key)
                actor_ref = f"officer-person:{person_id}"
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT field_activity_id,status,event_id
                           FROM sw_police.start_field_activity(%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                        (
                            activity_id, context["deployment_id"], activity_type,
                            actor_ref, context["location_ref"], reason[:500],
                            source_ref, idempotency_key, world_tick,
                        ),
                    )
                    row = cur.fetchone()
            if not row or row[0] != activity_id or row[1] != "en_route" or type(row[2]) is not int:
                return HandlerReceipt(False, error_code="bp10_field_activity_invalid_result",
                                      retryable=False)
            return HandlerReceipt(True, outcome_ref=f"bp10-field-activity:{activity_id}")
        except PermissionError:
            return HandlerReceipt(False, error_code="bp42_access_denied", retryable=False)
        except Exception:
            return HandlerReceipt(False, error_code="bp10_field_activity_rejected",
                                  retryable=False)
