"""Shared contracts for BP11 readiness checks delegated to owning blueprints."""
from __future__ import annotations

from typing import Any


def require_operator_capacity(provider: Any) -> None:
    if not callable(getattr(provider, "assert_action_available", None)):
        raise TypeError(
            "operator_capacity must delegate action availability to BP08/BP32/BP33"
        )


def require_console_readiness(provider: Any) -> None:
    if not callable(getattr(provider, "assert_console_available", None)):
        raise TypeError(
            "console_readiness must validate real BP09 console device readiness"
        )


def assert_operator_action_available(
    provider: Any, *, actor_ref: str, action_code: str, effective_tick: int
) -> None:
    result = provider.assert_action_available(
        actor_ref, action_code=action_code, effective_tick=effective_tick
    )
    if result is False:
        raise PermissionError(
            f"operator capacity, duty state or fatigue policy blocks {action_code}"
        )

def assert_operator_console_available(
    provider: Any, *, console_ref: str, actor_ref: str, effective_tick: int
) -> None:
    result = provider.assert_console_available(
        console_ref, actor_ref=actor_ref, effective_tick=effective_tick
    )
    if result is False:
        raise PermissionError("BP09 console device is not configured or operationally ready")

def require_operator_signoff_readiness(provider: Any) -> None:
    if not callable(getattr(provider, "assert_operator_can_sign_off", None)):
        raise TypeError(
            "operator_capacity must verify BP11/BP10/BP12 active-task handover before sign-off"
        )


def assert_operator_can_sign_off(
    provider: Any, *, actor_ref: str, session_id: Any, effective_tick: int
) -> None:
    result = provider.assert_operator_can_sign_off(
        actor_ref, session_id=session_id, effective_tick=effective_tick
    )
    if result is False:
        raise PermissionError(
            "operator has active calls or dispatch tasks; complete an acknowledged handover before sign-off"
        )


class UnavailableChannelReadiness:
    """Fail-closed BP09 channel provider used until approved channels are configured."""

    def assert_channel_ready(self, channel_ref: str, **kwargs: Any) -> bool:
        return False

    def assert_recipient_configured(self, recipient_ref: str, **kwargs: Any) -> bool:
        return False


class UnavailableServiceRegistry:
    """Fail-closed interagency registry used until BP04/BP35 records are connected."""

    def assert_service_available(self, service_ref: str, **kwargs: Any) -> bool:
        return False


class UnavailableOperatorCapacity:
    """No invented posts, console inventory, qualifications, shifts or workload limits."""

    def assert_action_available(self, actor_ref: str, **kwargs: Any) -> bool:
        return False

    def assert_console_available(self, console_ref: str, **kwargs: Any) -> bool:
        return False

    def assert_operator_can_sign_off(self, actor_ref: str, **kwargs: Any) -> bool:
        return False
