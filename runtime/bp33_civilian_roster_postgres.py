"""Read-only PostgreSQL adapter for BP33 civilian roster planning.

Uses canonical BP03 people, BP04 business or organisation operating hours,
and BP33 employment/weekly-shift registers. It never writes or invents records.
Organisation hours are organisation-level constraints, not facility-specific
hours or approved staffing demand.
"""
from __future__ import annotations

from datetime import time
from decimal import Decimal
import math
from typing import Any, Callable

from runtime.bp33_civilian_employment import EmploymentAssignment
from runtime.bp33_civilian_roster import WeeklyShift


class BP33CivilianRosterReadError(RuntimeError):
    """Canonical BP03/BP04/BP33 roster inputs could not be read safely."""


class PostgresBP33CivilianRosterReadPort:
    _NEXT_EMPLOYMENT_SQL = """
        WITH eligible AS (
            SELECT e.employment_id, e.person_id,
                   COALESCE(e.employer_business_id, e.employer_organisation_id) AS employer_ref,
                   e.employment_status, e.effective_from_tick, e.occupation_id,
                   e.specialisation, e.career_level, e.skill_ids,
                   e.qualification_refs, e.schedule_template_id, e.weekly_hours,
                   o.status AS employer_status, e.establishment_id,
                   CASE WHEN e.employer_business_id IS NOT NULL THEN 'business' ELSE 'organisation' END AS employer_kind
            FROM sw_hr.employment e
            LEFT JOIN sw_property.organisation o
              ON o.organisation_id = e.employer_organisation_id
            JOIN sw_people.person p
              ON p.person_id = e.person_id
            WHERE e.employment_status = 'active'
              AND e.effective_from_tick <= %s
              AND (e.effective_to_tick IS NULL OR e.effective_to_tick > %s)
              AND e.occupation_id IS NOT NULL
              AND (
                (e.employer_business_id IS NOT NULL AND e.establishment_id IS NOT NULL)
                OR e.employer_organisation_id IS NOT NULL
              )
              AND (e.employer_business_id IS NOT NULL OR o.status IS NOT NULL)
              AND NOT EXISTS (
                SELECT 1
                FROM sw_hr.employment_weekly_shift existing
                WHERE existing.employment_id = e.employment_id
                  AND (existing.effective_to_tick IS NULL OR existing.effective_to_tick > %s)
              )
        )
        SELECT * FROM eligible
        ORDER BY effective_from_tick, employment_id
        OFFSET MOD(%s, GREATEST((SELECT COUNT(*) FROM eligible), 1))
        LIMIT 1
    """
    _ORGANISATION_OPERATING_HOURS_SQL = """
        SELECT day_number, is_open, open_time, close_time
        FROM sw_property.organisation_daily_schedule
        WHERE organisation_id = %s
          AND valid_from_tick <= %s
          AND (valid_to_tick IS NULL OR valid_to_tick >= %s)
        ORDER BY day_number
    """
    _EXISTING_SHIFTS_SQL = """
        SELECT s.shift_id, s.employment_id, e.person_id,
               COALESCE(e.employer_business_id, e.employer_organisation_id) AS employer_ref,
               s.day_of_week, s.start_minute, s.end_minute,
               s.effective_from_tick, s.effective_to_tick
        FROM sw_hr.employment_weekly_shift s
        JOIN sw_hr.employment e ON e.employment_id = s.employment_id
        WHERE e.person_id = %s
          AND (s.effective_to_tick IS NULL OR s.effective_to_tick > %s)
          AND (e.effective_to_tick IS NULL OR e.effective_to_tick > %s)
        ORDER BY s.effective_from_tick, s.day_of_week, s.start_minute, s.shift_id
    """

    def __init__(self, connect: Callable[[], Any], *, bp04_lookup=None, bp04_lookup_provider=None):
        if not callable(connect):
            raise TypeError("connect must be a trusted read-only PostgreSQL connection factory")
        if bp04_lookup is not None and not callable(getattr(bp04_lookup, "get", None)):
            raise TypeError("bp04_lookup must expose archive-backed BP04 identity lookup")
        if bp04_lookup_provider is not None and not callable(bp04_lookup_provider):
            raise TypeError("bp04_lookup_provider must be callable")
        self._connect = connect
        self._bp04_lookup = bp04_lookup
        self._bp04_lookup_provider = bp04_lookup_provider

    def _lookup(self):
        lookup = self._bp04_lookup
        if lookup is None and self._bp04_lookup_provider is not None:
            lookup = self._bp04_lookup_provider()
        if (lookup is None
            or not callable(getattr(lookup, "business_operating_hours", None))
            or not callable(getattr(lookup, "business_staff_shift_patterns", None))):
            raise BP33CivilianRosterReadError("BP04 archive-backed business lookup is required for business rosters")
        return lookup

    def __call__(self, *, world_tick: int) -> dict[str, Any] | None:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33CivilianRosterReadError("world_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._NEXT_EMPLOYMENT_SQL, (world_tick, world_tick, world_tick, world_tick))
                    row = cur.fetchone()
                    if row is None:
                        return None
                    assignment, employer_status, employer_ref, establishment_ref, employer_kind = self._assignment(row)
                    if employer_kind == "business":
                        lookup = self._lookup()
                        business = lookup.get("business", employer_ref)
                        establishment = lookup.get("establishment", establishment_ref)
                        if (business is None or business.get("business_id") != employer_ref
                            or establishment is None or establishment.get("establishment_id") != establishment_ref
                            or establishment.get("business_id") != employer_ref):
                            raise BP33CivilianRosterReadError("BP04 archive employer/establishment identity is unresolved")
                        employer_status = business.get("status")
                        if not isinstance(employer_status, str) or not employer_status.strip():
                            raise BP33CivilianRosterReadError("BP04 archive business status is missing")
                        if employer_status == "active":
                            shift_patterns = lookup.business_staff_shift_patterns(employer_ref, establishment_ref, world_tick)
                            if not shift_patterns or not set(shift_patterns).issubset({"single_or_split_day", "weekday"}):
                                raise BP33CivilianRosterReadError("BP04 business staff shift pattern is not supported by the current BP33 roster planner")
                            schedule_rows = lookup.business_operating_hours(employer_ref, establishment_ref, world_tick)
                        else:
                            schedule_rows = []
                    else:
                        cur.execute(
                            self._ORGANISATION_OPERATING_HOURS_SQL,
                            (employer_ref, world_tick, world_tick),
                        )
                        schedule_rows = cur.fetchall()
                    cur.execute(
                        self._EXISTING_SHIFTS_SQL,
                        (int(assignment.person_ref), world_tick, world_tick),
                    )
                    shift_rows = cur.fetchall()
            return {
                "assignment": assignment,
                "employer_status": employer_status,
                "employer_operating_hours": self._hours(schedule_rows),
                "existing_shifts": self._shifts(shift_rows),
            }
        except BP33CivilianRosterReadError:
            raise
        except Exception as exc:
            raise BP33CivilianRosterReadError(
                "canonical BP03/BP04/BP33 roster data is unavailable or invalid"
            ) from exc

    @staticmethod
    def _assignment(row: Any) -> tuple[EmploymentAssignment, str | None, str, str | None, str]:
        if not isinstance(row, (tuple, list)) or len(row) != 15:
            raise BP33CivilianRosterReadError("canonical employment row has an invalid shape")
        (
            employment_id, person_id, employer_ref, status, start_tick, occupation_id,
            specialisation, career_level, skill_ids, qualification_refs,
            template_id, weekly_hours, employer_status, establishment_id, employer_kind,
        ) = row
        if (
            not isinstance(employment_id, str) or not employment_id.strip()
            or type(person_id) is not int or person_id <= 0
            or not isinstance(employer_ref, str) or not employer_ref.strip()
            or status != "active"
            or type(start_tick) is not int or start_tick < 0
            or not isinstance(occupation_id, str) or not occupation_id.strip()
            or not isinstance(specialisation, str) or not specialisation.strip()
            or not isinstance(career_level, str) or not career_level.strip()
            or not isinstance(template_id, str) or not template_id.strip()
            or (employer_kind == "organisation" and (not isinstance(employer_status, str) or not employer_status.strip()))
            or (employer_kind == "business" and employer_status is not None and not isinstance(employer_status, str))
            or employer_kind not in ("business", "organisation")
            or (employer_kind == "business" and (
                not isinstance(establishment_id, str) or not establishment_id.strip()
            ))
            or (employer_kind == "organisation" and establishment_id is not None)
            or not isinstance(skill_ids, (tuple, list))
            or not isinstance(qualification_refs, (tuple, list))
            or any(not isinstance(x, str) or not x.strip() for x in (*skill_ids, *qualification_refs))
            or isinstance(weekly_hours, bool)
            or not isinstance(weekly_hours, (int, float, Decimal))
            or not math.isfinite(float(weekly_hours))
            or not 0 < float(weekly_hours) <= 80
        ):
            raise BP33CivilianRosterReadError("canonical employment row failed validation")
        assignment = EmploymentAssignment(
            assignment_id=employment_id,
            person_ref=str(person_id),
            employer_ref=employer_ref,
            occupation_id=occupation_id,
            specialisation=specialisation,
            career_level=career_level,
            skill_ids=tuple(skill_ids),
            qualification_refs=tuple(qualification_refs),
            schedule_template_id=template_id,
            weekly_hours=float(weekly_hours),
            start_tick=start_tick,
            status="active",
        )
        return assignment, employer_status, employer_ref, establishment_id, employer_kind

    @classmethod
    def _hours(cls, rows: Any) -> dict[int, tuple[int, int]]:
        if not isinstance(rows, (tuple, list)):
            raise BP33CivilianRosterReadError("BP04 operating schedule result is invalid")
        result: dict[int, tuple[int, int]] = {}
        seen_days: set[int] = set()
        for row in rows:
            if not isinstance(row, (tuple, list)) or len(row) != 4:
                raise BP33CivilianRosterReadError("BP04 operating schedule row is invalid")
            day_number, is_open, opens, closes = row
            if type(day_number) is not int or not 0 <= day_number <= 6 or type(is_open) is not bool:
                raise BP33CivilianRosterReadError("BP04 operating schedule day is invalid")
            if day_number in seen_days:
                raise BP33CivilianRosterReadError(
                    "BP04 operating schedule contains overlapping effective rows for one day"
                )
            seen_days.add(day_number)
            if not is_open:
                if opens is not None or closes is not None:
                    raise BP33CivilianRosterReadError("closed BP04 schedule day must not have opening hours")
                continue
            start, end = cls._minute(opens), cls._minute(closes)
            if start is None or end is None or not 0 <= start < end <= 1440:
                raise BP33CivilianRosterReadError("open BP04 schedule needs explicit same-day opening hours")
            result[day_number + 1] = (start, end)
        return result

    @staticmethod
    def _minute(value: Any) -> int | None:
        if value is None:
            return None
        if isinstance(value, time):
            if value.second or value.microsecond:
                raise BP33CivilianRosterReadError("BP04 schedule precision must be whole minutes")
            return value.hour * 60 + value.minute
        if isinstance(value, str):
            parts = value.split(":")
            if len(parts) not in (2, 3):
                raise BP33CivilianRosterReadError("BP04 schedule time is invalid")
            try:
                hour, minute = int(parts[0]), int(parts[1])
                second = int(parts[2]) if len(parts) == 3 else 0
            except ValueError as exc:
                raise BP33CivilianRosterReadError("BP04 schedule time is invalid") from exc
            if second != 0 or minute not in range(60) or hour not in range(25):
                raise BP33CivilianRosterReadError("BP04 schedule time is invalid")
            if hour == 24 and minute != 0:
                raise BP33CivilianRosterReadError("24:00 is the only valid hour-24 time")
            return hour * 60 + minute
        raise BP33CivilianRosterReadError("BP04 schedule time has an unsupported type")

    @staticmethod
    def _shifts(rows: Any) -> tuple[WeeklyShift, ...]:
        if not isinstance(rows, (tuple, list)):
            raise BP33CivilianRosterReadError("BP33 existing shift result is invalid")
        result = []
        for row in rows:
            if not isinstance(row, (tuple, list)) or len(row) != 9:
                raise BP33CivilianRosterReadError("BP33 existing shift row is invalid")
            shift_id, employment_id, person_id, employer_ref, day, start, end, from_tick, to_tick = row
            if (
                not isinstance(shift_id, str) or not shift_id.strip()
                or not isinstance(employment_id, str) or not employment_id.strip()
                or type(person_id) is not int or person_id <= 0
                or not isinstance(employer_ref, str) or not employer_ref.strip()
                or any(type(x) is not int for x in (day, start, end, from_tick))
                or (to_tick is not None and type(to_tick) is not int)
            ):
                raise BP33CivilianRosterReadError("BP33 existing shift row failed validation")
            result.append(WeeklyShift(
                shift_id=shift_id,
                assignment_id=employment_id,
                person_ref=str(person_id),
                employer_ref=employer_ref,
                day_of_week=day,
                start_minute=start,
                end_minute=end,
                effective_from_tick=from_tick,
                effective_to_tick=to_tick,
            ))
        return tuple(result)


def create_postgres_bp33_civilian_roster_plan_provider(
    connect: Callable[[], Any],
    *,
    bp04_lookup=None,
    bp04_lookup_provider=None,
) -> Any:
    """Compose the canonical SQL reader with the existing deterministic planner.

    Pass the returned callable as the application's optional
    civilian_roster_plan_provider. The connection must use the restricted
    read-only role; this factory grants no write capability.
    """
    from runtime.bp33_civilian_roster_plan_provider import BP33CivilianRosterPlanProvider

    return BP33CivilianRosterPlanProvider(
        next_employment=PostgresBP33CivilianRosterReadPort(connect, bp04_lookup=bp04_lookup, bp04_lookup_provider=bp04_lookup_provider)
    )
