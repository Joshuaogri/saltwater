"""Compact deterministic NPC Director staffing planner for fictional Saltwater employers.

Reads canonical BP04 business employee bands and BP04 operating patterns.
Only a band minimum and an explicit fixed BP33 work template can create demand.
It never creates people or employers.
"""
from __future__ import annotations

import re
from typing import Any, Callable, Mapping

from runtime.bp33_civilian_employment import OCCUPATION_BY_ID

# One suitable baseline role per BP04 business sector. Specific roles can be
# added later from primary_activity without changing the staffing engine.
SECTOR_ROLE = {
    "retail_trade": "OCC-RET-001",
    "food_hospitality": "OCC-RET-004",
    "professional_services": "OCC-PRO-009",
    "transport_logistics": "OCC-TRA-006",
    "manufacturing": "OCC-MFG-009",
    "construction_property": "OCC-CON-008",
    "finance_insurance": "OCC-PRO-002",
    "health_wellness": "OCC-HEA-010",
    "education_training": "OCC-EDU-008",
    "creative_entertainment": "OCC-TEC-008",
    "personal_services": "OCC-RET-009",
    "maritime_trade": "OCC-MAR-006",
    "technology_communications": "OCC-TEC-001",
    "food_production": "OCC-FOD-001",
    "wholesale_trade": "OCC-TRA-009",
}

# BP04 operating generator values are translated to BP33 reusable work patterns.
SHIFT_TEMPLATE = {
    "single_or_split_day": "standard_day",
    "weekday": "standard_day",
    "rotating_24_hour": "rotating_shift",
    "on_call": "flexible",
    "scheduled": "flexible",
    "none": None,
}

ROLE_SKILLS = {
    "retail_trade": ("customer_service", "communication"),
    "food_hospitality": ("food_safety", "teamwork"),
    "professional_services": ("communication", "recordkeeping"),
    "transport_logistics": ("logistics", "recordkeeping"),
    "manufacturing": ("technical_maintenance", "safety_awareness"),
    "construction_property": ("construction_safety", "problem_solving"),
    "finance_insurance": ("numeracy", "financial_controls"),
    "health_wellness": ("clinical_care", "communication"),
    "education_training": ("teaching", "communication"),
    "creative_entertainment": ("digital_literacy", "communication"),
    "personal_services": ("customer_service", "teamwork"),
    "maritime_trade": ("maritime_safety", "logistics"),
    "technology_communications": ("digital_literacy", "problem_solving"),
    "food_production": ("environmental_practice", "safety_awareness"),
    "wholesale_trade": ("logistics", "recordkeeping"),
}


class BP33VacancyPlanningError(RuntimeError):
    pass


def staffing_demand_from_employee_band(
    *, employee_band: str, staff_shift_patterns: tuple[str, ...],
    business_id: str | None = None, world_tick: int | None = None,
) -> Mapping[str, Any] | None:
    """Use the canonical business employee-band floor, never guessed headcounts.

    Only the fixed standard-day template has an explicit 40-hour week. Rotating
    and flexible patterns remain idle until an employer-specific hours plan exists.
    """
    match = re.fullmatch(r"(\d+)-(\d+)", employee_band) if isinstance(employee_band, str) else None
    if match is None:
        return None
    floor, ceiling = (int(value) for value in match.groups())
    if floor < 1 or ceiling < floor:
        return None
    if not staff_shift_patterns or any(
        value not in {"single_or_split_day", "weekday"} for value in staff_shift_patterns
    ):
        return None
    return {"staffing_floor": floor, "approved_weekly_hours": 40}


def plan_civilian_vacancy(employer: Mapping[str, Any], *, world_tick: int) -> dict[str, Any] | None:
    if type(world_tick) is not int or world_tick < 0:
        raise BP33VacancyPlanningError("world_tick must be a non-negative integer")
    if not isinstance(employer, Mapping):
        raise BP33VacancyPlanningError("employer profile must be a record")
    business_id = employer.get("business_id")
    sector = employer.get("sector")
    if not isinstance(business_id, str) or not business_id.strip():
        raise BP33VacancyPlanningError("existing BP04 business_id is required")
    if employer.get("business_status") != "active":
        return None
    occupation_id = SECTOR_ROLE.get(sector)
    if occupation_id is None:
        return None
    occupation = OCCUPATION_BY_ID[occupation_id]
    patterns = employer.get("staff_shift_patterns")
    if isinstance(patterns, (str, bytes)) or not isinstance(patterns, (tuple, list)) or not patterns:
        return None
    mapped = {SHIFT_TEMPLATE.get(value) for value in patterns if isinstance(value, str)}
    mapped.discard(None)
    if len(mapped) != 1:
        # Inconsistent or unknown weekly shift patterns are not guessed.
        return None
    schedule_template_id = next(iter(mapped))
    staffing_target = employer.get("staffing_floor")
    weekly_hours = employer.get("approved_weekly_hours")
    if type(staffing_target) is not int or staffing_target < 1:
        return None
    if type(weekly_hours) not in (int, float) or not 0 < weekly_hours <= 80:
        return None
    active_staff = employer.get("active_staff_count")
    open_vacancies = employer.get("open_vacancy_count")
    if type(active_staff) is not int or active_staff < 0:
        raise BP33VacancyPlanningError("active_staff_count must be a non-negative integer")
    if type(open_vacancies) is not int or open_vacancies < 0:
        raise BP33VacancyPlanningError("open_vacancy_count must be a non-negative integer")
    if active_staff + open_vacancies >= staffing_target:
        return None
    establishment_id = employer.get("establishment_id")
    if not isinstance(establishment_id, str) or not establishment_id.strip():
        return None
    return {
        "requisition_id": f"CIVREQ-{business_id}-{world_tick}",
        "employer_business_id": business_id,
        "employer_organisation_id": None,
        "establishment_id": establishment_id,
        "role_title": occupation.title,
        "occupation_id": occupation_id,
        "specialisation": occupation.specialisations[0],
        "career_level": "entry",
        "skill_ids": ROLE_SKILLS[sector],
        "qualification_refs": (),
        "schedule_template_id": schedule_template_id,
        "weekly_hours": weekly_hours,
        "opened_tick": world_tick,
        "recorded_tick": world_tick,
        "source_ref": f"bp33:staffing-plan:{business_id}:{world_tick}",
        "evidence_class": "generated_fictional_canon",
        "idempotency_key": f"bp33:staffing:{business_id}:{world_tick}",
    }


class PostgresBP33CivilianVacancyGenerator:
    """Open one deterministic staffing vacancy per simulation cycle at most."""

    _EMPLOYER_SQL = """
        WITH eligible AS (
            SELECT b.business_id, b.sector, b.status, b.primary_establishment_id,
                   b.source_record->>'employee_band' AS employee_band,
                   ARRAY(
                       SELECT DISTINCT s.staff_shift_pattern
                       FROM sw_property.business_daily_schedule s
                       WHERE s.business_id=b.business_id
                         AND s.valid_to_tick IS NULL
                         AND s.staff_shift_pattern <> 'none'
                       ORDER BY s.staff_shift_pattern
                   ) AS shift_patterns,
                   (SELECT count(*)::int FROM sw_hr.employment e
                    WHERE e.employer_business_id=b.business_id
                      AND e.employment_status='active') AS active_staff_count,
                   (SELECT count(*)::int FROM sw_hr.civilian_requisition r
                    WHERE r.employer_business_id=b.business_id
                      AND r.requisition_status='open') AS open_vacancy_count
            FROM sw_property.business b
            WHERE b.status='active'
              AND b.primary_establishment_id IS NOT NULL
              AND EXISTS (
                  SELECT 1 FROM sw_property.business_daily_schedule s
                  WHERE s.business_id=b.business_id
                    AND s.valid_to_tick IS NULL
                    AND s.staff_shift_pattern <> 'none'
              )
        )
        SELECT * FROM eligible
        ORDER BY business_id
        OFFSET (
            MOD(%s, GREATEST(CEIL((SELECT COUNT(*) FROM eligible)::numeric / 100)::bigint, 1))
            * 100
        )
        LIMIT 100
    """
    _OPEN_SQL = """
        SELECT requisition_id, requisition_status, replayed
        FROM sw_hr.open_civilian_requisition(
            %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s
        )
    """

    def __init__(self, *, read_connect: Callable[[], Any], command_connect: Callable[[], Any],
                 authorize: Callable[[str, str, str], bool],
                 staffing_demand_for: Callable[..., Mapping[str, Any] | None] | None = None,
                 actor_ref: str = "npc-director:main"):
        if not all(callable(x) for x in (read_connect, command_connect, authorize)):
            raise TypeError("trusted read, command and BP42 authorization dependencies are required")
        if not isinstance(actor_ref, str) or not actor_ref.startswith("npc-director:"):
            raise TypeError("actor_ref must identify the fictional NPC Director")
        self._read = read_connect
        self._command = command_connect
        if staffing_demand_for is not None and not callable(staffing_demand_for):
            raise TypeError("staffing_demand_for must be a trusted NPC staffing-demand provider")
        self._authorize = authorize
        self._staffing_demand_for = staffing_demand_for
        self._actor = actor_ref

    def run_cycle(self, *, world_tick: int) -> Mapping[str, Any]:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33VacancyPlanningError("world_tick must be a non-negative integer")
        try:
            with self._read() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._EMPLOYER_SQL, (world_tick,))
                    rows = cur.fetchall()
        except Exception as exc:
            raise BP33VacancyPlanningError("BP04/BP33 staffing profile lookup unavailable") from exc
        if not rows:
            return {"status": "idle", "opened": 0, "world_tick": world_tick}
        proposal = None
        for row in rows:
            if len(row) != 8:
                raise BP33VacancyPlanningError("staffing profile returned an invalid record")
            employer = {
                "business_id": row[0], "sector": row[1], "business_status": row[2],
                "establishment_id": row[3], "employee_band": row[4],
                "staff_shift_patterns": tuple(row[5] or ()),
                "active_staff_count": row[6], "open_vacancy_count": row[7],
            }
            # BP04 opening hours and shift patterns do not authorise a staffing
            # level. Without an explicit NPC demand source, create no vacancy.
            if self._staffing_demand_for is None:
                continue
            try:
                demand = self._staffing_demand_for(
                    business_id=employer["business_id"], world_tick=world_tick,
                    employee_band=employer["employee_band"],
                    staff_shift_patterns=employer["staff_shift_patterns"],
                )
            except Exception as exc:
                raise BP33VacancyPlanningError("NPC employer staffing demand is unavailable") from exc
            if demand is None:
                continue
            if not isinstance(demand, Mapping):
                raise BP33VacancyPlanningError("NPC employer staffing demand must be a record")
            employer.update(demand)
            proposal = plan_civilian_vacancy(employer, world_tick=world_tick)
            if proposal is not None:
                break
        if proposal is None:
            return {"status": "no_vacancy_needed", "opened": 0, "world_tick": world_tick}
        if self._authorize("npc.employment.requisition.open",
                           f"employer:{proposal['employer_business_id']}",
                           "bp33_staffing_generation") is not True:
            raise PermissionError("BP42 denied fictional NPC staffing generation")
        params = (
            proposal["requisition_id"], proposal["employer_business_id"], None,
            proposal["establishment_id"], proposal["role_title"], proposal["occupation_id"],
            proposal["specialisation"], proposal["career_level"], list(proposal["skill_ids"]),
            list(proposal["qualification_refs"]), proposal["schedule_template_id"],
            proposal["weekly_hours"], proposal["opened_tick"], proposal["recorded_tick"],
            self._actor, proposal["source_ref"], proposal["evidence_class"],
            proposal["idempotency_key"],
        )
        try:
            with self._command() as conn:
                with conn.cursor() as cur:
                    cur.execute(self._OPEN_SQL, params)
                    result = cur.fetchone()
        except Exception as exc:
            raise BP33VacancyPlanningError("controlled BP33 vacancy opening failed") from exc
        if not result or len(result) != 3 or result[0] != proposal["requisition_id"] or result[1] != "open" or type(result[2]) is not bool:
            raise BP33VacancyPlanningError("BP33 vacancy writer returned an invalid result")
        return {"status": "vacancy_opened", "opened": 0 if result[2] else 1,
                "replayed": result[2], "requisition_id": result[0], "world_tick": world_tick}
