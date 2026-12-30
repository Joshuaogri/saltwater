"""BP03-owned persistent NPC sleep-cycle outcomes dispatched through BP35."""
from __future__ import annotations

from typing import Any, Callable

from runtime.event_engine import HandlerReceipt
from runtime.npc_action_catalogue import NPC_ACTIONS


class PostgresBP03SleepCycleActivityHandler:
    """Persist scheduled sleep-start and wake-up outcomes under BP03 ownership.

    BP35 EventEngine dispatches the NPC action. BP37 supplies the local clock;
    BP03 validates the routine and writes the append-only activity outcome.
    """

    OUTCOME_HANDLER = "saltwater_bp03_sleep_cycle_activity_outcome"
    WAKE_UP_ACTION_ID = next(action.action_id for action in NPC_ACTIONS if action.name == "Wake up")
    SLEEP_START_ACTION_ID = next(action.action_id for action in NPC_ACTIONS if action.name == "Go to sleep")

    def __init__(
        self,
        connect: Callable[[], Any],
        temporal_configuration_provider: Any,
        activity_evidence_reader: Callable[[str, int, int], Any],
    ) -> None:
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if not callable(getattr(temporal_configuration_provider, "load_active", None)):
            raise TypeError("an active BP37 temporal configuration provider is required")
        if not callable(activity_evidence_reader):
            raise TypeError("a read-only BP03 activity evidence reader is required")
        self._connect = connect
        self._temporal = temporal_configuration_provider
        self._activity_evidence = activity_evidence_reader

    @staticmethod
    def _person_id(npc_ref: str) -> int | None:
        if not isinstance(npc_ref, str):
            return None
        prefix, separator, raw = npc_ref.partition(":")
        if prefix != "person" or not separator or not raw.isdecimal():
            return None
        value = int(raw)
        return value if value > 0 else None

    def _eligible_sleep_routine(
        self, npc_ref: str, world_tick: int, activity_kind: str
    ) -> tuple[int, int, str, int, int | None] | None:
        if type(world_tick) is not int or world_tick < 0:
            return None
        active = self._temporal.load_active()
        configuration = active.configuration
        names = tuple(configuration.calendar.weekday_names)
        if len(names) != 7 or configuration.ticks_per_day < 1:
            return None
        local = configuration.to_local(world_tick)
        day_index = configuration.calendar.date_to_day_index(local.date)
        evidence = self._activity_evidence(npc_ref, world_tick, day_index)
        if evidence is None or not getattr(evidence, "activity_store_available", False):
            return None
        weekday = configuration.calendar.weekday_for_day_index(day_index)
        try:
            weekday_index = names.index(weekday)
        except ValueError:
            return None
        weekday_code = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")[weekday_index]
        if type(local.tick_of_day) is not int or not 0 <= local.tick_of_day < configuration.ticks_per_day:
            return None
        local_minute = (local.tick_of_day * 1440) // configuration.ticks_per_day

        for routine in evidence.routines:
            if not isinstance(routine, (tuple, list)) or len(routine) < 6:
                continue
            routine_id, routine_kind, _location_ref, schedule, effective_tick, end_tick = routine
            if (type(routine_id) is not int or routine_id <= 0
                    or routine_kind not in {"sleep", "sleep_period"}
                    or type(effective_tick) is not int or effective_tick > world_tick
                    or (end_tick is not None and (type(end_tick) is not int or end_tick <= world_tick))
                    or not isinstance(schedule, dict)
                    or schedule.get("timezone") != "simulation"):
                continue
            days = schedule.get("days")
            start = schedule.get("start")
            end = schedule.get("end")
            if not isinstance(days, (tuple, list)) or weekday_code not in days:
                continue
            if not isinstance(start, str) or len(start) != 5 or start[2] != ":":
                continue
            if not isinstance(end, str) or len(end) != 5 or end[2] != ":":
                continue
            try:
                start_hour, start_minute = (int(part) for part in start.split(":"))
                end_hour, end_minute = (int(part) for part in end.split(":"))
            except ValueError:
                continue
            start_of_sleep = start_hour * 60 + start_minute
            end_of_sleep = end_hour * 60 + end_minute
            if not (0 <= start_hour <= 23 and 0 <= start_minute <= 59
                    and 0 <= end_hour <= 23 and 0 <= end_minute <= 59
                    and start_of_sleep < end_of_sleep):
                continue

            day_activities = tuple(
                activity for activity in getattr(evidence, "activities", ())
                if isinstance(activity, (tuple, list)) and len(activity) >= 7
                and activity[2] == routine_id and activity[4] == day_index
                and type(activity[0]) is int
            )
            if activity_kind == "sleep_start":
                if not start_of_sleep <= local_minute < end_of_sleep:
                    continue
                existing = next((a[0] for a in day_activities if a[1] == "sleep_start"), None)
                if any(a[1] == "wake_up" for a in day_activities):
                    continue
                return routine_id, day_index, weekday_code, local_minute, existing

            if activity_kind == "wake_up":
                if local_minute < end_of_sleep:
                    continue
                sleep_start = next((a[0] for a in day_activities if a[1] == "sleep_start"), None)
                if sleep_start is None:
                    continue
                existing = next((a[0] for a in day_activities if a[1] == "wake_up"), None)
                return routine_id, day_index, weekday_code, local_minute, existing
        return None

    def check(self, subject: Any, world_tick: int, requirement: str) -> bool:
        requirement_to_activity = {
            "sleep_schedule_start_due": "sleep_start",
            "has_sleep_period": "wake_up",
        }
        activity_kind = requirement_to_activity.get(requirement)
        if activity_kind is None:
            return False
        npc_ref = getattr(subject, "npc_ref", None)
        if self._person_id(npc_ref) is None:
            return False
        try:
            eligible = self._eligible_sleep_routine(npc_ref, world_tick, activity_kind)
            return eligible is not None and eligible[4] is None
        except Exception:
            return False

    def execute(self, npc_ref: str, action: Any, world_tick: int) -> HandlerReceipt:
        person_id = self._person_id(npc_ref)
        action_id = getattr(action, "action_id", None)
        action_kinds = {
            self.SLEEP_START_ACTION_ID: ("sleep_start", "BP35 dispatched sleep start; BP03 validated scheduled sleep window"),
            self.WAKE_UP_ACTION_ID: ("wake_up", "BP35 dispatched wake-up; BP03 validated recorded sleep start and active routine"),
        }
        selected = action_kinds.get(action_id)
        if person_id is None or selected is None:
            return HandlerReceipt(False, error_code="bp03_sleep_cycle_action_invalid", retryable=False)
        activity_kind, reason = selected
        try:
            eligible = self._eligible_sleep_routine(npc_ref, world_tick, activity_kind)
            if eligible is None:
                return HandlerReceipt(False, error_code="bp03_sleep_cycle_schedule_not_eligible", retryable=False)
            routine_id, local_day_index, weekday_code, local_minute, existing_activity_id = eligible
            if existing_activity_id is not None:
                return HandlerReceipt(
                    True, outcome_ref=f"bp03:person-activity:{existing_activity_id}"
                )
            source_ref = (
                f"bp03:npc-{activity_kind}:{person_id}:{routine_id}:"
                f"{local_day_index}:{world_tick}"
            )
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_people.record_person_activity(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                        (
                            person_id, activity_kind, routine_id, world_tick, local_day_index,
                            weekday_code, local_minute, source_ref, "npc-director", reason,
                        ),
                    )
                    row = cur.fetchone()
            if not isinstance(row, (tuple, list)) or len(row) != 1 or type(row[0]) is not int:
                return HandlerReceipt(False, error_code="bp03_activity_outcome_invalid", retryable=False)
            return HandlerReceipt(True, outcome_ref=f"bp03:person-activity:{row[0]}")
        except Exception:
            return HandlerReceipt(False, error_code="bp03_sleep_cycle_activity_record_failed", retryable=False)


# Backwards-compatible import name; this handler now owns the complete sleep cycle.
PostgresBP03WakeUpActivityHandler = PostgresBP03SleepCycleActivityHandler
