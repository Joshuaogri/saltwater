"""Read-only BP33 weekly-roster evidence for NPC actions.

Only scheduled-shift status is derived here. It does not infer attendance,
workplace location, break entitlement, pay, or any other personal circumstance.
"""
from __future__ import annotations

from typing import Any, Callable, Iterable

from runtime.npc_action_supervisor import NPCActionSubject
from runtime.npc_prerequisite_evaluator import NPCFact


class PostgresNPCActionEvidenceReadError(RuntimeError):
    pass


class PostgresNPCActionEvidenceReader:
    _SHIFT_SQL = """
        SELECT s.shift_id, s.day_of_week, s.start_minute, s.end_minute
        FROM sw_hr.employment_weekly_shift AS s
        JOIN sw_hr.employment AS e ON e.employment_id=s.employment_id
        WHERE e.person_id=%s
          AND e.employment_status='active'
          AND e.effective_from_tick<=%s
          AND (e.effective_to_tick IS NULL OR e.effective_to_tick>%s)
          AND s.effective_from_tick<=%s
          AND (s.effective_to_tick IS NULL OR s.effective_to_tick>%s)
        ORDER BY s.day_of_week,s.start_minute,s.shift_id
    """

    def __init__(
        self,
        connect: Callable[[], Any],
        temporal_configuration_provider: Any,
        activity_evidence_reader: Callable[[str, int], Any] | None = None,
    ) -> None:
        if not callable(connect):
            raise TypeError("connect must be a trusted read-only connection factory")
        if not callable(getattr(temporal_configuration_provider, "load_active", None)):
            raise TypeError("an active BP37 temporal configuration provider is required")
        if activity_evidence_reader is not None and not callable(activity_evidence_reader):
            raise TypeError("activity_evidence_reader must be a trusted BP03 reader")
        self._connect = connect
        self._temporal = temporal_configuration_provider
        self._activity_evidence = activity_evidence_reader

    @staticmethod
    def _person_id(subject: NPCActionSubject) -> int | None:
        prefix, separator, raw = subject.npc_ref.partition(":")
        if prefix != "person" or not separator or not raw.isdecimal():
            return None
        person_id = int(raw)
        return person_id if person_id > 0 else None

    def __call__(
        self, subject: NPCActionSubject, world_tick: int, requirement: str
    ) -> Iterable[NPCFact]:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        if requirement == "has_sleep_period":
            if self._activity_evidence is None:
                return ()
            try:
                active = self._temporal.load_active()
                configuration = active.configuration
                local = configuration.to_local(world_tick)
                if type(local.tick_of_day) is not int or configuration.ticks_per_day < 1:
                    return ()
                day_index = configuration.calendar.date_to_day_index(local.date)
                weekday_name = configuration.calendar.weekday_for_day_index(day_index)
                weekday_names = tuple(configuration.calendar.weekday_names)
                weekday_index = weekday_names.index(weekday_name)
                weekday_code = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")[weekday_index]
                minute_of_day = (local.tick_of_day * 1440) // configuration.ticks_per_day
                if not 0 <= local.tick_of_day < configuration.ticks_per_day:
                    return ()
                evidence = self._activity_evidence(subject.npc_ref, world_tick, day_index)
            except (AttributeError, IndexError, TypeError, ValueError, ZeroDivisionError):
                return ()
            if evidence is None or not getattr(evidence, "activity_store_available", False):
                return ()
            for routine in evidence.routines:
                if len(routine) < 6 or routine[1] not in {"sleep", "sleep_period"}:
                    continue
                routine_id, _kind, _location, schedule, effective_tick, end_tick = routine
                if (type(routine_id) is not int or type(effective_tick) is not int
                        or effective_tick > world_tick
                        or (end_tick is not None and (type(end_tick) is not int or end_tick <= world_tick))
                        or not isinstance(schedule, dict)):
                    continue
                days = schedule.get("days")
                start = schedule.get("start")
                end = schedule.get("end")
                if (not isinstance(days, (list, tuple)) or weekday_code not in days
                        or not isinstance(start, str) or len(start) != 5 or start[2] != ":"
                        or not isinstance(end, str) or len(end) != 5 or end[2] != ":"):
                    continue
                try:
                    start_hour, start_minute = (int(part) for part in start.split(":"))
                    end_hour, end_minute = (int(part) for part in end.split(":"))
                    start_of_sleep = start_hour * 60 + start_minute
                    end_of_sleep = end_hour * 60 + end_minute
                except ValueError:
                    continue
                if (not (0 <= start_hour <= 23 and 0 <= start_minute <= 59
                         and 0 <= end_hour <= 23 and 0 <= end_minute <= 59)
                        or start_of_sleep >= end_of_sleep or minute_of_day < end_of_sleep):
                    continue
                sleep_start = next((
                    activity for activity in getattr(evidence, "activities", ())
                    if isinstance(activity, (tuple, list)) and len(activity) >= 7
                    and activity[1] == "sleep_start"
                    and activity[2] == routine_id
                    and activity[4] == day_index
                ), None)
                if sleep_start is not None:
                    return (NPCFact(
                        "has_sleep_period", True, world_tick,
                        f"bp03:activity:sleep_start:{sleep_start[0]}:{subject.npc_ref}",
                    ),)
            return ()
        if requirement not in {"shift_active", "employment_active"}:
            return ()
        person_id = self._person_id(subject)
        if person_id is None:
            return ()

        if requirement == "employment_active":
            try:
                with self._connect() as conn:
                    with conn.cursor() as cur:
                        cur.execute(
                            """
                            SELECT employment_id
                            FROM sw_hr.employment
                            WHERE person_id=%s
                              AND employment_status='active'
                              AND effective_from_tick<=%s
                              AND (effective_to_tick IS NULL OR effective_to_tick>%s)
                            ORDER BY employment_id
                            """,
                            (person_id, world_tick, world_tick),
                        )
                        rows = cur.fetchall()
            except Exception as exc:
                raise PostgresNPCActionEvidenceReadError(
                    "BP33 active-employment evidence is unavailable"
                ) from exc
            if len(rows) > 1:
                return tuple(
                    NPCFact("employment_active", True, world_tick,
                            f"bp33:employment:{row[0]}")
                    for row in rows
                )
            if rows:
                employment_id = rows[0][0]
                if not isinstance(employment_id, str) or not employment_id.strip():
                    raise PostgresNPCActionEvidenceReadError(
                        "BP33 returned an invalid employment identifier"
                    )
                return (NPCFact("employment_active", True, world_tick,
                                f"bp33:employment:{employment_id}"),)
            return (NPCFact("employment_active", False, world_tick,
                            f"bp33:employment-status:person:{person_id}:tick:{world_tick}"),)

        try:
            active = self._temporal.load_active()
            configuration = active.configuration
            local = configuration.to_local(world_tick)
            day_index = configuration.calendar.date_to_day_index(local.date)
            weekday = configuration.calendar.weekday_for_day_index(day_index)
            weekday_names = configuration.calendar.weekday_names
            # BP33 stores ISO-style weekly slots (1=Monday ... 7=Sunday).
            # Use the configured calendar's weekday order, not English labels.
            if (
                not isinstance(weekday, str)
                or len(weekday_names) != 7
                or configuration.ticks_per_day < 1
            ):
                return ()
            try:
                day_number = tuple(weekday_names).index(weekday) + 1
            except ValueError:
                return ()
            minute_of_day = (local.tick_of_day * 1440) // configuration.ticks_per_day
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        self._SHIFT_SQL,
                        (person_id, world_tick, world_tick, world_tick, world_tick),
                    )
                    rows = cur.fetchall()
        except Exception as exc:
            raise PostgresNPCActionEvidenceReadError(
                "BP33 scheduled-shift evidence is unavailable"
            ) from exc

        matches = []
        for row in rows:
            if not isinstance(row, (tuple, list)) or len(row) != 4:
                raise PostgresNPCActionEvidenceReadError(
                    "BP33 returned a malformed scheduled-shift row"
                )
            shift_id, day, start, end = row
            if (
                not isinstance(shift_id, str) or not shift_id.strip()
                or any(type(value) is not int for value in (day, start, end))
                or not 1 <= day <= 7 or not 0 <= start < end <= 1440
            ):
                raise PostgresNPCActionEvidenceReadError(
                    "BP33 returned invalid scheduled-shift values"
                )
            if day == day_number and start <= minute_of_day < end:
                matches.append(shift_id)

        source = (
            f"bp33:weekly-roster:person:{person_id}:tick:{world_tick}"
            if not matches else
            f"bp33:weekly-shift:{matches[0]}"
        )
        if len(matches) > 1:
            # The evaluator deliberately treats multiple matching facts as ambiguous.
            return tuple(
                NPCFact("shift_active", True, world_tick, f"bp33:weekly-shift:{shift_id}")
                for shift_id in matches
            )
        return (NPCFact("shift_active", bool(matches), world_tick, source),)
