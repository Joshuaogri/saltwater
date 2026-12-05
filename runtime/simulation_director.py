"""One shared coordinator for all routine Saltwater NPC activity.

BP-35 event work and BP-37 recurring/tick schedules remain distinct durable
queues with different purposes. The Simulation Director is their single
runtime coordinator; blueprint handlers retain domain ownership and truth.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING

from runtime.kernel import Lifecycle, RuntimeKernel

if TYPE_CHECKING:
    from runtime.event_engine import DispatchResult, EventEngine
    from runtime.scheduling import TickScheduler


class SimulationDirectorError(RuntimeError):
    """A Director configuration or execution request is invalid."""


@dataclass(frozen=True, slots=True)
class DirectorCycleResult:
    world_tick: int
    event_results: tuple[object, ...]
    schedules_dispatched: int
    schedule_results: tuple[bool, ...]
    runtime_running: bool

    @property
    def activities_dispatched(self) -> int:
        return len(self.event_results) + self.schedules_dispatched


class SimulationDirector:
    """Coordinate bounded NPC work across all registered blueprint handlers.

    The Director never advances time, invents NPCs, or writes domain outcomes.
    The kernel owns time/lifecycle; BP-35/BP-37 own durable work eligibility;
    each blueprint handler owns its domain validation and atomic outcome.
    """

    def __init__(
        self,
        kernel: RuntimeKernel,
        scheduler: TickScheduler,
        event_engine: EventEngine | None = None,
        *,
        max_schedules_per_cycle: int = 1,
        max_events_per_cycle: int = 1,
    ) -> None:
        if not callable(getattr(kernel, "status", None)):
            raise TypeError("kernel must expose the canonical runtime status interface")
        if scheduler is None or scheduler.kernel is not kernel:
            raise SimulationDirectorError("scheduler must use the canonical runtime kernel")
        if event_engine is not None and event_engine.kernel is not kernel:
            raise SimulationDirectorError("event engine must use the canonical runtime kernel")
        for name, value in (
            ("max_schedules_per_cycle", max_schedules_per_cycle),
            ("max_events_per_cycle", max_events_per_cycle),
        ):
            if type(value) is not int or not 0 <= value <= 100:
                raise SimulationDirectorError(f"{name} must be an integer from 0 to 100")
        if max_schedules_per_cycle + max_events_per_cycle == 0:
            raise SimulationDirectorError("at least one activity budget must be positive")
        self.kernel = kernel
        self.scheduler = scheduler
        self.event_engine = event_engine
        self.max_schedules_per_cycle = max_schedules_per_cycle
        self.max_events_per_cycle = max_events_per_cycle

    def run_cycle(self) -> DirectorCycleResult:
        """Run a bounded batch at the current committed tick; never advance time."""
        state = self.kernel.status()
        if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
            return DirectorCycleResult(
                world_tick=state.world_tick,
                event_results=(),
                schedules_dispatched=0,
                schedule_results=(),
                runtime_running=False,
            )

        event_results = []
        schedules_dispatched = 0
        schedule_results = []

        # Both work types receive an independent bounded budget each cycle.
        # This prevents a busy event queue from starving recurring NPC duties,
        # and prevents recurring schedules from starving one-off event work.
        if self.event_engine is not None:
            for _ in range(self.max_events_per_cycle):
                state = self.kernel.status()
                if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
                    break
                result = self.event_engine.dispatch_one()
                if result is None:
                    break
                event_results.append(result)

        for _ in range(self.max_schedules_per_cycle):
            state = self.kernel.status()
            if state.lifecycle != Lifecycle.RUNNING or not state.player_present:
                break
            if not self.scheduler.dispatch_one():
                break
            schedules_dispatched += 1
            schedule_results.append(self.scheduler.last_dispatch_succeeded is True)

        final_state = self.kernel.status()
        return DirectorCycleResult(
            world_tick=final_state.world_tick,
            event_results=tuple(event_results),
            schedules_dispatched=schedules_dispatched,
            schedule_results=tuple(schedule_results),
            runtime_running=(
                final_state.lifecycle == Lifecycle.RUNNING and final_state.player_present
            ),
        )
