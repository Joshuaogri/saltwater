"""First batch of reusable NPC action definitions for Saltwater.

This is a catalogue only. The Simulation Director and owner-domain handlers
remain responsible for selecting, scheduling and committing real outcomes.
"""
from __future__ import annotations

from dataclasses import dataclass

@dataclass(frozen=True, slots=True)
class NPCActionDefinition:
    action_id: str
    category: str
    name: str
    eligible_roles: tuple[str, ...]
    prerequisites: tuple[str, ...]
    duration_ticks: int
    outcome_code: str
    follow_up_categories: tuple[str, ...] = ()

# Batch 01: everyday living, employment and business. Definitions are
# intentionally reusable across NPCs; individual circumstances select them.
_RAW = (
    ("daily","Wake up","resident","has_sleep_period",20,"NPC_DAILY_AWAKE",()),
    ("daily","Go to sleep","resident","sleep_need_high",240,"NPC_DAILY_SLEEP",()),
    ("daily","Take a nap","resident","fatigue_high",40,"NPC_DAILY_REST",()),
    ("daily","Prepare breakfast","resident","food_available",25,"NPC_MEAL_PREPARED",("daily",)),
    ("daily","Prepare lunch","resident","food_available",25,"NPC_MEAL_PREPARED",("daily",)),
    ("daily","Prepare dinner","resident","food_available",30,"NPC_MEAL_PREPARED",("daily",)),
    ("daily","Eat a meal","resident","meal_available",20,"NPC_ATE_MEAL",()),
    ("daily","Buy a takeaway meal","resident","near_food_vendor",20,"NPC_FOOD_PURCHASE",("shopping",)),
    ("daily","Wash dishes","resident","used_dishes_present",15,"NPC_HOUSEHOLD_TASK",()),
    ("daily","Clean living space","resident","home_needs_cleaning",45,"NPC_HOUSEHOLD_TASK",()),
    ("daily","Do laundry","resident","laundry_due",50,"NPC_HOUSEHOLD_TASK",()),
    ("daily","Take a shower","resident","hygiene_need_high",15,"NPC_HYGIENE_UPDATED",()),
    ("daily","Brush teeth","resident","morning_or_evening",5,"NPC_HYGIENE_UPDATED",()),
    ("daily","Get dressed","resident","awake",10,"NPC_DRESSED",()),
    ("daily","Rest at home","resident","free_time_and_fatigue",30,"NPC_RESTED",()),
    ("daily","Walk around neighbourhood","resident","safe_route_available",25,"NPC_LOCAL_WALK",()),
    ("daily","Take out household rubbish","resident","rubbish_due",10,"NPC_HOUSEHOLD_TASK",()),
    ("daily","Water household plants","resident","plants_need_water",10,"NPC_HOUSEHOLD_TASK",()),
    ("daily","Feed a household pet","resident","pet_in_household",5,"NPC_PET_CARED_FOR",()),
    ("daily","Care for a sick household member","resident","dependent_needs_care",40,"NPC_CARE_PROVIDED",("health",)),
    ("work","Commute to workplace","employed","shift_due",30,"NPC_COMMUTE_STARTED",("transport",)),
    ("work","Clock in for shift","employed","at_workplace_and_shift_due",2,"NPC_SHIFT_STARTED",()),
    ("work","Perform assigned duties","employed","shift_active",60,"NPC_WORK_PERFORMED",()),
    ("work","Take scheduled break","employed","break_due",15,"NPC_WORK_BREAK",()),
    ("work","Take meal break","employed","meal_break_due",30,"NPC_WORK_BREAK",()),
    ("work","Return from break","employed","break_complete",2,"NPC_WORK_RESUMED",()),
    ("work","Ask supervisor for assistance","employed","work_problem_present",10,"NPC_WORKPLACE_REQUEST",()),
    ("work","Attend staff meeting","employed","meeting_scheduled",30,"NPC_MEETING_ATTENDED",()),
    ("work","Complete assigned training","employed","training_due",45,"NPC_TRAINING_COMPLETED",("education",)),
    ("work","Submit work report","employed","report_due",15,"NPC_WORK_REPORT_SUBMITTED",()),
    ("work","Report a workplace hazard","employed","hazard_observed",5,"NPC_WORKPLACE_HAZARD_REPORTED",("emergency",)),
    ("work","Report sick and request leave","employed","unfit_for_work",5,"NPC_SICK_LEAVE_REQUESTED",("health",)),
    ("work","Request annual leave","employed","leave_entitlement_available",5,"NPC_LEAVE_REQUESTED",()),
    ("work","Work overtime","employed","overtime_authorised",60,"NPC_OVERTIME_WORKED",()),
    ("work","Finish shift and clock out","employed","shift_complete",2,"NPC_SHIFT_ENDED",()),
    ("work","Commute home","employed","shift_ended",30,"NPC_COMMUTE_COMPLETED",("transport",)),
    ("work","Apply for a vacancy","job_seeker","vacancy_open",20,"NPC_JOB_APPLICATION",("employment",)),
    ("work","Attend job interview","job_seeker","interview_invitation",30,"NPC_JOB_INTERVIEW",()),
    ("work","Attend vocational course","resident","course_scheduled",60,"NPC_VOCATIONAL_ATTENDANCE",("education",)),
    ("work","Resign from employment","employed","resignation_decided",10,"NPC_RESIGNATION_SUBMITTED",()),
    ("business","Open business premises","business_operator","opening_time_due",10,"NPC_BUSINESS_OPENED",()),
    ("business","Close business premises","business_operator","closing_time_due",10,"NPC_BUSINESS_CLOSED",()),
    ("business","Inspect opening stock","business_operator","business_open",20,"NPC_STOCK_CHECKED",()),
    ("business","Order replacement stock","business_operator","stock_below_reorder_level",20,"NPC_STOCK_ORDERED",()),
    ("business","Receive a supplier delivery","business_operator","delivery_due",30,"NPC_STOCK_RECEIVED",()),
    ("business","Display goods for sale","business_operator","stock_available",20,"NPC_GOODS_DISPLAYED",()),
    ("business","Serve a customer","business_operator","customer_present",10,"NPC_CUSTOMER_SERVED",("shopping",)),
    ("business","Process a customer payment","business_operator","sale_agreed",3,"NPC_SALE_RECORDED",()),
    ("business","Handle a customer complaint","business_operator","complaint_received",15,"NPC_COMPLAINT_HANDLED",()),
    ("business","Refund a customer","business_operator","refund_approved",5,"NPC_CUSTOMER_REFUNDED",()),
    ("business","Clean business premises","business_operator","business_open",20,"NPC_BUSINESS_CLEANED",()),
    ("business","Check equipment condition","business_operator","business_open",15,"NPC_EQUIPMENT_CHECKED",()),
    ("business","Arrange equipment repair","business_operator","equipment_fault_found",20,"NPC_REPAIR_REQUESTED",()),
    ("business","Prepare daily sales summary","business_operator","business_closing_due",20,"NPC_SALES_SUMMARY",()),
    ("business","Pay an employee","business_operator","payday_due",5,"NPC_WAGE_PAYMENT",()),
    ("business","Interview a job applicant","business_operator","applicant_appointment",25,"NPC_CANDIDATE_INTERVIEWED",("employment",)),
    ("business","Offer a job to a candidate","business_operator","candidate_selected",10,"NPC_JOB_OFFERED",("employment",)),
    ("business","Assign an employee to a shift","business_operator","employee_available_and_shift_open",5,"NPC_SHIFT_ASSIGNMENT",("employment",)),
    ("business","Review staff attendance","business_operator","attendance_review_due",15,"NPC_ATTENDANCE_REVIEWED",()),
    ("business","Submit business tax return","business_operator","tax_return_due",30,"NPC_BUSINESS_TAX_SUBMITTED",("civic",)),
    ("business","Renew a business licence","business_operator","licence_renewal_due",20,"NPC_LICENCE_RENEWAL",("civic",)),
    ("business","Arrange a supplier meeting","business_operator","supplier_meeting_due",30,"NPC_SUPPLIER_MEETING",()),
)

NPC_ACTIONS = tuple(
    NPCActionDefinition(
        action_id=f"NPC-ACT-{index:04d}",
        category=row[0],
        name=row[1],
        eligible_roles=tuple(row[2].split("|")),
        prerequisites=(row[3],),
        duration_ticks=row[4],
        outcome_code=row[5],
        follow_up_categories=row[6],
    )
    for index, row in enumerate(_RAW, 1)
)
NPC_ACTION_BY_ID = {action.action_id: action for action in NPC_ACTIONS}

if len(NPC_ACTIONS) != 60 or len(NPC_ACTION_BY_ID) != 60:
    raise RuntimeError("NPC action batch 01 must contain 60 unique actions")
if any(action.duration_ticks <= 0 for action in NPC_ACTIONS):
    raise RuntimeError("NPC action durations must be positive")
if len({action.name.casefold() for action in NPC_ACTIONS}) != len(NPC_ACTIONS):
    raise RuntimeError("NPC action names must be unique within the catalogue")

def actions_for_role(role: str) -> tuple[NPCActionDefinition, ...]:
    """Return actions eligible for a broad NPC role."""
    if not isinstance(role, str) or not role.strip():
        raise ValueError("role is required")
    return tuple(action for action in NPC_ACTIONS if role in action.eligible_roles)
