"""Compact deterministic NPC Director staffing planner for fictional Saltwater employers.

Reads canonical BP04 business employee bands and BP04 operating patterns.
Only a band minimum and an explicit fixed BP33 work template can create demand.
It never creates people or employers.
"""
from __future__ import annotations

import re
from typing import Any, Callable, Mapping

from runtime.bp33_civilian_employment import OCCUPATION_BY_ID

# Safe sector defaults preserve existing employers with missing activity data.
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

# Specific BP04 primary_activity text takes precedence over the broad sector.
# Ordered rules keep matching transparent; unfamiliar activity uses SECTOR_ROLE.
ACTIVITY_ROLE_RULES = (
    (("supermarket", "grocery", "convenience store", "retail shop", "department store"), "OCC-RET-001"),
    (("shop management", "retail management", "store management"), "OCC-RET-002"),
    (("cashier", "checkout", "point of sale"), "OCC-RET-003"),
    (("restaurant", "catering", "food service", "commercial kitchen", "cafe"), "OCC-RET-004"),
    (("waiter", "waiting staff", "table service", "bar service"), "OCC-RET-005"),
    (("hotel reception", "guest reception", "front desk"), "OCC-RET-006"),
    (("hotel management", "hotel operation", "lodging"), "OCC-RET-007"),
    (("housekeeping", "hotel cleaning", "accommodation cleaning"), "OCC-RET-008"),
    (("hairdresser", "hair salon", "barber", "beauty salon"), "OCC-RET-009"),
    (("customer contact centre", "call centre", "customer support"), "OCC-RET-010"),
    (("general practice", "medical clinic", "hospital", "primary healthcare"), "OCC-HEA-001"),
    (("nursing", "nurse", "ward care"), "OCC-HEA-002"),
    (("midwifery", "maternity care"), "OCC-HEA-003"),
    (("pharmacy", "pharmaceutical dispensing"), "OCC-HEA-004"),
    (("dental", "dentist"), "OCC-HEA-005"),
    (("medical laboratory", "clinical laboratory", "diagnostic laboratory"), "OCC-HEA-006"),
    (("radiology", "medical imaging", "radiography"), "OCC-HEA-007"),
    (("physiotherapy", "physical rehabilitation"), "OCC-HEA-008"),
    (("social work", "community support services"), "OCC-HEA-009"),
    (("residential care", "care home", "home care", "care assistant"), "OCC-HEA-010"),
    (("primary school", "elementary school"), "OCC-EDU-001"),
    (("secondary school", "high school"), "OCC-EDU-002"),
    (("university", "higher education", "tertiary education", "lecturing"), "OCC-EDU-003"),
    (("scientific research", "research institute", "research laboratory"), "OCC-EDU-004"),
    (("laboratory testing", "laboratory technician"), "OCC-EDU-005"),
    (("school administration", "education administration"), "OCC-EDU-006"),
    (("library", "librarian", "information services"), "OCC-EDU-007"),
    (("vocational training", "skills training", "technical training"), "OCC-EDU-008"),
    (("student counselling", "education counselling"), "OCC-EDU-009"),
    (("research assistance", "research support"), "OCC-EDU-010"),
    (("port operations", "port terminal", "harbour operations"), "OCC-MAR-001"),
    (("ship operation", "shipping vessel", "vessel command"), "OCC-MAR-002"),
    (("deck operations", "marine navigation"), "OCC-MAR-003"),
    (("marine engineering", "ship engine"), "OCC-MAR-004"),
    (("cargo surveying", "cargo inspection"), "OCC-MAR-005"),
    (("ship agency", "vessel agency"), "OCC-MAR-006"),
    (("stevedoring", "cargo loading", "dock labour"), "OCC-MAR-007"),
    (("customs brokerage", "customs clearance"), "OCC-MAR-008"),
    (("vessel traffic", "port traffic control"), "OCC-MAR-009"),
    (("marine safety inspection", "port safety inspection"), "OCC-MAR-010"),
    (("bus passenger transport", "bus operator", "public bus"), "OCC-TRA-001"),
    (("taxi", "private hire", "ride service"), "OCC-TRA-002"),
    (("road freight", "truck transport", "haulage"), "OCC-TRA-003"),
    (("rail transport", "train operation"), "OCC-TRA-004"),
    (("fleet management", "vehicle fleet"), "OCC-TRA-005"),
    (("logistics coordination", "supply chain coordination"), "OCC-TRA-006"),
    (("warehouse", "storage and distribution"), "OCC-TRA-007"),
    (("dispatch centre", "transport dispatch"), "OCC-TRA-008"),
    (("freight forwarding", "freight brokerage"), "OCC-TRA-009"),
    (("vehicle repair", "motor mechanic", "automotive maintenance"), "OCC-TRA-010"),
    (("architecture", "architectural design"), "OCC-CON-001"),
    (("civil engineering", "infrastructure engineering"), "OCC-CON-002"),
    (("quantity surveying", "construction cost consultancy"), "OCC-CON-003"),
    (("electrical installation", "electrician", "electrical contracting"), "OCC-CON-004"),
    (("plumbing", "plumber"), "OCC-CON-005"),
    (("carpentry", "joinery"), "OCC-CON-006"),
    (("masonry", "bricklaying", "stonework"), "OCC-CON-007"),
    (("construction management", "building contractor"), "OCC-CON-008"),
    (("building inspection", "building control"), "OCC-CON-009"),
    (("property management", "real estate management"), "OCC-CON-010"),
    (("mechanical engineering", "industrial machinery engineering"), "OCC-MFG-001"),
    (("electrical equipment engineering", "industrial electrical engineering"), "OCC-MFG-002"),
    (("factory supervision", "production management"), "OCC-MFG-003"),
    (("welding", "metal fabrication"), "OCC-MFG-004"),
    (("machining", "precision machining"), "OCC-MFG-005"),
    (("quality assurance", "product testing", "quality control"), "OCC-MFG-006"),
    (("industrial design", "product design"), "OCC-MFG-007"),
    (("factory maintenance", "industrial maintenance"), "OCC-MFG-008"),
    (("manufacturing", "factory production", "assembly line"), "OCC-MFG-009"),
    (("production planning", "manufacturing supply planning"), "OCC-MFG-010"),
    (("accounting", "bookkeeping", "accountancy"), "OCC-PRO-001"),
    (("banking", "bank branch", "deposit services"), "OCC-PRO-002"),
    (("financial analysis", "investment analysis"), "OCC-PRO-003"),
    (("legal practice", "law firm", "solicitor", "barrister"), "OCC-PRO-004"),
    (("paralegal", "legal support"), "OCC-PRO-005"),
    (("audit", "external assurance", "internal audit"), "OCC-PRO-006"),
    (("insurance", "underwriting", "insurance claims"), "OCC-PRO-007"),
    (("human resources", "personnel services", "recruitment agency"), "OCC-PRO-008"),
    (("management consultancy", "business consulting"), "OCC-PRO-009"),
    (("company secretarial", "corporate governance services"), "OCC-PRO-010"),
    (("software development", "software engineering", "application development"), "OCC-TEC-001"),
    (("systems administration", "server administration"), "OCC-TEC-002"),
    (("cybersecurity", "information security"), "OCC-TEC-003"),
    (("data analytics", "data analysis services"), "OCC-TEC-004"),
    (("telecommunications", "telecom network"), "OCC-TEC-005"),
    (("network installation", "computer networking"), "OCC-TEC-006"),
    (("journalism", "news publishing", "news agency"), "OCC-TEC-007"),
    (("graphic design", "visual communication design"), "OCC-TEC-008"),
    (("broadcasting", "radio production", "television production"), "OCC-TEC-009"),
    (("it support", "computer repair", "technical support"), "OCC-TEC-010"),
    (("agricultural production", "crop farming", "farm operations"), "OCC-FOD-001"),
    (("farm management", "agricultural estate"), "OCC-FOD-002"),
    (("fisheries", "fish farming", "aquaculture"), "OCC-FOD-003"),
    (("food processing", "food technology", "food manufacturing"), "OCC-FOD-004"),
    (("food safety inspection", "food standards inspection"), "OCC-FOD-005"),
    (("environmental science", "environmental consultancy"), "OCC-FOD-006"),
    (("waste collection", "waste management", "recycling"), "OCC-FOD-007"),
    (("landscaping", "urban horticulture", "parks horticulture"), "OCC-FOD-008"),
    (("veterinary", "animal health"), "OCC-FOD-009"),
    (("environmental monitoring", "environmental field services"), "OCC-FOD-010"),
    (("public administration", "government administration"), "OCC-GOV-001"),
    (("public policy", "policy research"), "OCC-GOV-002"),
    (("civil registry", "births deaths and marriages registration"), "OCC-GOV-003"),
    (("town planning", "urban planning", "land use planning"), "OCC-GOV-004"),
    (("public procurement", "government purchasing"), "OCC-GOV-005"),
    (("tax collection", "revenue administration"), "OCC-GOV-006"),
    (("government communications", "public information office"), "OCC-GOV-007"),
    (("regulatory inspection", "government compliance inspection"), "OCC-GOV-008"),
    (("diplomatic services", "embassy", "consular services"), "OCC-GOV-009"),
    (("emergency management", "disaster management office"), "OCC-GOV-010"),
    (("power systems", "electrical power engineering"), "OCC-UTL-001"),
    (("power plant", "electricity generation"), "OCC-UTL-002"),
    (("water treatment", "drinking water treatment"), "OCC-UTL-003"),
    (("water engineering", "water supply engineering"), "OCC-UTL-004"),
    (("utility maintenance", "utility technician"), "OCC-UTL-005"),
    (("renewable energy", "solar energy", "wind energy"), "OCC-UTL-006"),
    (("grid control", "electricity grid operations"), "OCC-UTL-007"),
    (("wastewater treatment", "sewerage treatment"), "OCC-UTL-008"),
    (("metering services", "utility meter reading"), "OCC-UTL-009"),
    (("utility safety inspection", "energy safety inspection"), "OCC-UTL-010"),
)


def occupation_for_business_activity(primary_activity: Any, sector: str) -> str | None:
    """Resolve an employer activity to an existing BP33 catalogue occupation."""
    if isinstance(primary_activity, str):
        activity = re.sub(r"[^a-z0-9]+", " ", primary_activity.casefold()).strip()
        for phrases, occupation_id in ACTIVITY_ROLE_RULES:
            for phrase in phrases:
                normalized = re.sub(r"[^a-z0-9]+", " ", phrase.casefold()).strip()
                if normalized in activity:
                    return occupation_id
    return SECTOR_ROLE.get(sector)

# BP04 operating generator values are translated to BP33 reusable work patterns.
SHIFT_TEMPLATE = {
    "single_or_split_day": "standard_day",
    "weekday": "standard_day",
    "rotating_24_hour": "rotating_shift",
    "on_call": "flexible",
    "scheduled": "flexible",
    "none": None,
}


class BP33VacancyPlanningError(RuntimeError):
    pass


def calculate_staffing_position(
    *, employee_band: str, active_staff_count: int, open_vacancy_count: int,
) -> Mapping[str, int] | None:
    """Calculate a conservative staffing position from canonical BP04/BP33 counts.

    The lower employee-band bound is the target. Active BP33 employments count
    as assigned; open requisitions count as already being recruited for.
    No midpoint, guessed headcount or duplicate vacancy is introduced.
    """
    match = re.fullmatch(r"(\d+)-(\d+)", employee_band) if isinstance(employee_band, str) else None
    if match is None:
        return None
    target, ceiling = (int(value) for value in match.groups())
    if target < 1 or ceiling < target:
        return None
    if type(active_staff_count) is not int or active_staff_count < 0:
        raise BP33VacancyPlanningError("active_staff_count must be a non-negative integer")
    if type(open_vacancy_count) is not int or open_vacancy_count < 0:
        raise BP33VacancyPlanningError("open_vacancy_count must be a non-negative integer")
    remaining = max(0, target - active_staff_count - open_vacancy_count)
    return {
        "staffing_target": target,
        "assigned_staff": active_staff_count,
        "open_vacancies": open_vacancy_count,
        "remaining_need": remaining,
    }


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
    primary_activity = employer.get("primary_activity")
    if not isinstance(business_id, str) or not business_id.strip():
        raise BP33VacancyPlanningError("existing BP04 business_id is required")
    if employer.get("business_status") != "active":
        return None
    occupation_id = occupation_for_business_activity(primary_activity, sector)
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
    position = calculate_staffing_position(
        employee_band=str(employer.get("employee_band") or f"{staffing_target}-{staffing_target}"),
        active_staff_count=active_staff,
        open_vacancy_count=open_vacancies,
    )
    if position is None:
        # Legacy direct callers may provide an explicit floor without a BP04 band.
        position = {
            "staffing_target": staffing_target,
            "assigned_staff": active_staff,
            "open_vacancies": open_vacancies,
            "remaining_need": max(0, staffing_target - active_staff - open_vacancies),
        }
    if position["remaining_need"] <= 0:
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
        "skill_ids": occupation.minimum_skills,
        "qualification_refs": (),
        "schedule_template_id": schedule_template_id,
        "weekly_hours": weekly_hours,
        **position,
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
            SELECT b.business_id, b.sector, b.primary_activity, b.status, b.primary_establishment_id,
                   b.employee_band,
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
    _STAFFING_COUNTS_SQL = """
        SELECT candidate.business_id,
               (SELECT count(*)::int FROM sw_hr.employment e
                WHERE e.employer_business_id=candidate.business_id
                  AND e.employment_status='active') AS active_staff_count,
               (SELECT count(*)::int FROM sw_hr.civilian_requisition r
                WHERE r.employer_business_id=candidate.business_id
                  AND r.requisition_status='open') AS open_vacancy_count
        FROM unnest(%s::text[]) AS candidate(business_id)
        ORDER BY candidate.business_id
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
                 employer_profile_provider: Callable[[int], Any] | None = None,
                 candidate_available_for_plan: Callable[[Mapping[str, Any], int], bool] | None = None,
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
        if employer_profile_provider is not None and not callable(employer_profile_provider):
            raise TypeError("employer_profile_provider must be a trusted BP04 archive lookup")
        self._employer_profile_provider = employer_profile_provider
        if candidate_available_for_plan is not None and not callable(candidate_available_for_plan):
            raise TypeError("candidate_available_for_plan must be a trusted BP03/BP33 eligibility check")
        self._candidate_available_for_plan = candidate_available_for_plan
        self._actor = actor_ref

    def run_cycle(self, *, world_tick: int) -> Mapping[str, Any]:
        if type(world_tick) is not int or world_tick < 0:
            raise BP33VacancyPlanningError("world_tick must be a non-negative integer")
        try:
            if self._employer_profile_provider is None:
                with self._read() as conn:
                    with conn.cursor() as cur:
                        cur.execute(self._EMPLOYER_SQL, (world_tick,))
                        rows = cur.fetchall()
            else:
                profiles = list(self._employer_profile_provider(world_tick))
                if len(profiles) > 100:
                    raise BP33VacancyPlanningError("BP04 archive provider exceeded the bounded employer page")
                business_ids = []
                seen = set()
                for profile in profiles:
                    if not isinstance(profile, Mapping):
                        raise BP33VacancyPlanningError("BP04 archive provider returned a non-record employer")
                    business_id = profile.get("business_id")
                    if not isinstance(business_id, str) or not business_id or business_id in seen:
                        raise BP33VacancyPlanningError("BP04 archive provider returned a missing or duplicate business identity")
                    seen.add(business_id)
                    business_ids.append(business_id)
                if not business_ids:
                    rows = []
                else:
                    with self._read() as conn:
                        with conn.cursor() as cur:
                            cur.execute(self._STAFFING_COUNTS_SQL, (business_ids,))
                            counts = {row[0]: (row[1], row[2]) for row in cur.fetchall()}
                    rows = []
                    for profile in profiles:
                        active_count, vacancy_count = counts.get(profile["business_id"], (0, 0))
                        rows.append((
                            profile["business_id"], profile.get("sector"),
                            profile.get("primary_activity"), profile.get("business_status"),
                            profile.get("establishment_id"), profile.get("employee_band"),
                            list(profile.get("staff_shift_patterns") or ()),
                            active_count, vacancy_count,
                        ))
        except BP33VacancyPlanningError:
            raise
        except Exception as exc:
            raise BP33VacancyPlanningError("BP04/BP33 staffing profile lookup unavailable") from exc
        if not rows:
            return {"status": "idle", "opened": 0, "world_tick": world_tick}
        proposal = None
        candidate_blocked = False
        staffing_positions = []
        staffing_totals = {
            "employers_counted": 0, "staffing_target": 0,
            "assigned_staff": 0, "open_vacancies": 0, "remaining_need": 0,
        }
        for row in rows:
            if len(row) != 9:
                raise BP33VacancyPlanningError("staffing profile returned an invalid record")
            employer = {
                "business_id": row[0], "sector": row[1], "primary_activity": row[2],
                "business_status": row[3], "establishment_id": row[4], "employee_band": row[5],
                "staff_shift_patterns": tuple(row[6] or ()),
                "active_staff_count": row[7], "open_vacancy_count": row[8],
            }
            position = calculate_staffing_position(
                employee_band=str(employer["employee_band"] or ""),
                active_staff_count=employer["active_staff_count"],
                open_vacancy_count=employer["open_vacancy_count"],
            )
            if position is not None:
                staffing_positions.append({"business_id": employer["business_id"], **position})
                staffing_totals["employers_counted"] += 1
                for key in ("staffing_target", "assigned_staff", "open_vacancies", "remaining_need"):
                    staffing_totals[key] += position[key]
            # The canonical employee-band minimum is the default target.
            # A host may inject a stricter NPC Director policy, but no guessed
            # midpoint or sector-wide headcount is used.
            demand_provider = self._staffing_demand_for or staffing_demand_from_employee_band
            try:
                demand = demand_provider(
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
            if proposal is not None and self._candidate_available_for_plan is not None:
                try:
                    available = self._candidate_available_for_plan(proposal, world_tick)
                except Exception as exc:
                    raise BP33VacancyPlanningError("BP03/BP33 candidate availability check failed") from exc
                if available is not True:
                    if available is not False:
                        raise BP33VacancyPlanningError("candidate availability check must return a boolean")
                    candidate_blocked = True
                    proposal = None
            if proposal is not None:
                break
        if proposal is None:
            return {"status": "no_eligible_candidates" if candidate_blocked else "no_vacancy_needed",
                    "opened": 0, "world_tick": world_tick,
                    "staffing_positions": staffing_positions, "staffing_totals": staffing_totals}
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
                "replayed": result[2], "requisition_id": result[0], "world_tick": world_tick,
                "staffing_position": {key: proposal[key] for key in (
                    "staffing_target", "assigned_staff", "open_vacancies", "remaining_need"
                )}, "staffing_positions": staffing_positions, "staffing_totals": staffing_totals}
