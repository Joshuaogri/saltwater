"""Shared contracts for BP11 readiness checks delegated to owning blueprints."""
from __future__ import annotations

from typing import Any


def require_operator_capacity(provider: Any) -> None:
    if not callable(getattr(provider, "assert_action_available", None)):
        raise TypeError(
            "operator_capacity must delegate action availability to BP08/BP32/BP33"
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
