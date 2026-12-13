"""Small event planner for fictional Saltwater business growth and closures.

The planner consumes already-computed NPC economy signals. It does not invent
revenue, customers, employers or staff, and it never edits BP04 source records.
It returns at most one append-only BP04 operational event proposal.
"""
from __future__ import annotations

from typing import Any, Mapping


class BP04BusinessLifecycleError(ValueError):
    """Invalid fictional economy input."""


def plan_business_lifecycle_event(
    business: Mapping[str, Any],
    *,
    world_tick: int,
) -> dict[str, Any] | None:
    """Turn explicit multi-cycle economy signals into one BP04 event proposal.

    Signals are supplied by the game economy model:
      demand_index and cost_index: non-negative relative indices (1.0 = baseline)
      strong_cycles, weak_cycles, recovery_cycles: completed consecutive cycles
      active_staff_count: current BP33 NPC employment count
      employee_capacity: current BP04 event-recorded capacity, in positions

    No closure is inferred from missing staff, missing data or opening schedules.
    """
    if not isinstance(business, Mapping):
        raise BP04BusinessLifecycleError("business must be a record")
    tick = world_tick
    if type(tick) is not int or tick < 0:
        raise BP04BusinessLifecycleError("world_tick must be a non-negative integer")

    business_id = business.get("business_id")
    establishment_id = business.get("establishment_id")
    status = business.get("actual_status")
    if not isinstance(business_id, str) or not business_id.strip():
        raise BP04BusinessLifecycleError("existing BP04 business_id is required")
    if not isinstance(establishment_id, str) or not establishment_id.strip():
        raise BP04BusinessLifecycleError("existing BP04 establishment_id is required")
    if status not in {"open", "limited", "closed", "temporarily_closed", "unavailable", "unknown"}:
        raise BP04BusinessLifecycleError("actual_status must be a known BP04 operational state")

    def number(name: str, *, integer: bool = False) -> int | float:
        value = business.get(name)
        if integer:
            if type(value) is not int or value < 0:
                raise BP04BusinessLifecycleError(f"{name} must be a non-negative integer")
        elif type(value) not in (int, float) or value < 0:
            raise BP04BusinessLifecycleError(f"{name} must be a non-negative number")
        return value

    demand = number("demand_index")
    costs = number("cost_index")
    strong = number("strong_cycles", integer=True)
    weak = number("weak_cycles", integer=True)
    recovery = number("recovery_cycles", integer=True)
    staff = number("active_staff_count", integer=True)
    capacity = number("employee_capacity", integer=True)

    event_type = None
    payload: dict[str, Any]
    if status in {"open", "limited"} and demand >= 1.25 and strong >= 3 and capacity > 0:
        # Expansion is bounded and only follows sustained demand and a full
        # existing workforce; one event increases positions by 25% (minimum 1).
        if staff >= capacity:
            increase = max(1, (capacity + 3) // 4)
            event_type = "capacity_changed"
            payload = {
                "capacity_value": capacity + increase,
                "capacity_unit": "employee_positions",
                "reason": "sustained_high_demand_and_staffing",
                "demand_index": demand,
                "strong_cycles": strong,
            }
    elif status in {"open", "limited"} and demand < 0.5 and costs >= 1.25 and weak >= 3:
        event_type = "business_temporarily_closed"
        payload = {
            "actual_status": "temporarily_closed",
            "temporary_closure": True,
            "reason": "sustained_low_demand_high_cost",
            "demand_index": demand,
            "cost_index": costs,
            "weak_cycles": weak,
        }
    elif status == "temporarily_closed" and demand >= 0.8 and costs < 1.25 and recovery >= 2:
        event_type = "business_reopened"
        payload = {
            "actual_status": "open",
            "temporary_closure": False,
            "reason": "sustained_economic_recovery",
            "demand_index": demand,
            "cost_index": costs,
            "recovery_cycles": recovery,
        }

    if event_type is None:
        return None
    transition_key = f"sw-biz-cycle:{business_id}:{tick}:{event_type}"
    return {
        "event_id": f"SWBIZ-EVENT-{business_id}-{tick}-{event_type}",
        "business_id": business_id,
        "establishment_id": establishment_id,
        "event_type": event_type,
        "effective_tick": tick,
        "recorded_tick": tick,
        "actor_ref": "npc-director:main",
        "source_ref": f"bp04:npc-economy:{business_id}:{tick}",
        "idempotency_key": transition_key,
        "event_payload": payload,
        "evidence_class": "generated_fictional_canon",
    }
