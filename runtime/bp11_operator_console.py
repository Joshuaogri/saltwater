"""BP11 operator console session boundary; BP09 owns device readiness."""
from __future__ import annotations

from typing import Any
from uuid import UUID

from runtime.bp11_readiness_contracts import (
    assert_operator_action_available,
    assert_operator_can_sign_off,
    assert_operator_console_available,
    require_console_readiness,
    require_operator_capacity,
    require_operator_signoff_readiness,
)
from runtime.security import PrincipalKind


class OperatorConsoleError(RuntimeError):
    """A communications console session could not be opened or closed."""


class PostgresOperatorConsoleSessions:
    _ROLES = {
        "call_taker", "dispatcher", "combined_operator", "radio_operator", "supervisor"
    }

    def __init__(
        self, authorization: Any, principal_id: UUID, session_port: Any, *,
        operator_capacity: Any,
    ):
        if not callable(getattr(authorization, "decide", None)):
            raise TypeError("authorization must provide decide")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if not all(callable(getattr(session_port, name, None)) for name in (
            "open_session", "close_session", "resume_session"
        )):
            raise TypeError("session_port must implement open_session, resume_session and close_session")
        require_operator_capacity(operator_capacity)
        require_console_readiness(operator_capacity)
        require_operator_signoff_readiness(operator_capacity)
        self._authorization = authorization
        self._principal_id = principal_id
        self._port = session_port
        self._operator_capacity = operator_capacity

    @staticmethod
    def _text(value: str, name: str, maximum: int = 500) -> str:
        if not isinstance(value, str) or not value.strip() or len(value.strip()) > maximum:
            raise ValueError(f"{name} is required")
        return value.strip()

    @staticmethod
    def _tick(value: int) -> int:
        if type(value) is not int or value < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        return value

    @staticmethod
    def _key(value: str) -> str:
        value = PostgresOperatorConsoleSessions._text(value, "idempotency_key", 128)
        if not value.isascii() or not value[0].isalnum() or any(
            not (ch.isalnum() or ch in ":._/-") for ch in value
        ):
            raise ValueError("invalid idempotency_key")
        return value

    @staticmethod
    def _session_id(value: UUID) -> UUID:
        if not isinstance(value, UUID):
            raise ValueError("session_id must be a UUID")
        return value

    def _require(self, credential: str, action: str, resource: str):
        if not isinstance(credential, str) or not credential.strip():
            raise PermissionError("Access denied")
        decision = self._authorization.decide(
            credential, action=action, resource=resource,
            purpose="police_workflow",
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.SERVICE,
        )
        if not decision.allowed:
            raise PermissionError("Access denied")
        return decision

    @staticmethod
    def _operator_ref(operator_person_id: int) -> str:
        if type(operator_person_id) is not int or operator_person_id < 1:
            raise ValueError("operator_person_id must identify an assigned NPC officer")
        return f"officer-person:{operator_person_id}"

    def open_console(
        self, credential: str, *, console_ref: str, role_code: str,
        reason: str, effective_tick: int, idempotency_key: str,
        operator_person_id: int,
    ) -> dict:
        console_ref = self._text(console_ref, "console_ref", 200)
        role_code = self._text(role_code, "role_code", 40)
        if role_code not in self._ROLES:
            raise ValueError("unsupported communications operator role")
        reason = self._text(reason, "reason")
        tick = self._tick(effective_tick)
        key = self._key(idempotency_key)
        decision = self._require(
            credential, "bp11.console.open", f"console:{console_ref}"
        )
        actor_ref = self._operator_ref(operator_person_id)
        assert_operator_console_available(
            self._operator_capacity, console_ref=console_ref,
            actor_ref=actor_ref, effective_tick=tick,
        )
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code=f"console.open:{role_code}", effective_tick=tick,
        )
        result = self._port.open_session(
            console_ref=console_ref, actor_ref=actor_ref, role_code=role_code,
            effective_tick=tick, reason=reason, idempotency_key=key,
        )
        if not isinstance(result, dict) or result.get("state") != "open":
            raise OperatorConsoleError("The requested console session is no longer open.")
        return result

    def resume_console(
        self, credential: str, *, console_ref: str, role_code: str,
        reason: str, effective_tick: int, idempotency_key: str,
        operator_person_id: int,
    ) -> dict:
        console_ref = self._text(console_ref, "console_ref", 200)
        role_code = self._text(role_code, "role_code", 40)
        if role_code not in self._ROLES:
            raise ValueError("unsupported communications operator role")
        reason = self._text(reason, "reason")
        tick = self._tick(effective_tick)
        key = self._key(idempotency_key)
        decision = self._require(
            credential, "bp11.console.resume", f"console:{console_ref}"
        )
        actor_ref = self._operator_ref(operator_person_id)
        assert_operator_console_available(
            self._operator_capacity, console_ref=console_ref,
            actor_ref=actor_ref, effective_tick=tick,
        )
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code=f"console.resume:{role_code}", effective_tick=tick,
        )
        result = self._port.resume_session(
            actor_ref=actor_ref, console_ref=console_ref, role_code=role_code,
            effective_tick=tick, reason=reason, idempotency_key=key,
        )
        if not isinstance(result, dict) or result.get("state") != "open":
            raise OperatorConsoleError("The existing console session is no longer open.")
        return result

    def close_console(
        self, credential: str, session_id: UUID, *, reason: str,
        effective_tick: int, idempotency_key: str,
        operator_person_id: int,
    ) -> dict:
        session_id = self._session_id(session_id)
        reason = self._text(reason, "reason")
        tick = self._tick(effective_tick)
        key = self._key(idempotency_key)
        decision = self._require(
            credential, "bp11.console.close", f"console-session:{session_id}"
        )
        actor_ref = self._operator_ref(operator_person_id)
        assert_operator_action_available(
            self._operator_capacity, actor_ref=actor_ref,
            action_code="console.sign_off", effective_tick=tick,
        )
        assert_operator_can_sign_off(
            self._operator_capacity, actor_ref=actor_ref,
            session_id=session_id, effective_tick=tick,
        )
        return self._port.close_session(
            session_id, actor_ref=actor_ref, effective_tick=tick,
            reason=reason, idempotency_key=key,
        )
