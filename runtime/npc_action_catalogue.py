"""Reusable NPC action definitions for Saltwater.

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

# Base batch: everyday living, employment and business. Definitions are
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
    ("employment","Commute to workplace","employed","shift_due",30,"NPC_COMMUTE_STARTED",("transport",)),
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
    ("business","Arrange a supplier meeting","business_operator","supplier_meeting_due",30,"NPC_SUPPLIER_MEETING",()),
    ("shopping", "Visit grocery shop", "resident", "shop_open_and_needs_supplies", 30, "NPC_SHOP_VISIT", ["daily"]),
    ("shopping", "Compare grocery prices", "resident", "shopping_list_available", 15, "NPC_PRICE_COMPARISON", []),
    ("shopping", "Purchase groceries", "resident", "goods_available_and_funds", 20, "NPC_PURCHASE_RECORDED", []),
    ("shopping", "Purchase clothing", "resident", "clothing_needed_and_funds", 25, "NPC_PURCHASE_RECORDED", []),
    ("shopping", "Purchase household supplies", "resident", "supplies_needed_and_funds", 20, "NPC_PURCHASE_RECORDED", []),
    ("shopping", "Visit pharmacy", "resident", "pharmacy_need_present", 20, "NPC_PHARMACY_VISIT", ["health"]),
    ("shopping", "Collect prescription", "resident", "prescription_ready", 10, "NPC_PRESCRIPTION_COLLECTED", ["health"]),
    ("shopping", "Visit bank branch", "resident", "bank_service_needed", 30, "NPC_BANK_VISIT", []),
    ("shopping", "Withdraw cash", "resident", "bank_access_and_account", 10, "NPC_CASH_WITHDRAWAL", []),
    ("shopping", "Deposit cash", "resident", "bank_access_and_account", 10, "NPC_CASH_DEPOSIT", []),
    ("shopping", "Pay household bill", "resident", "bill_due_and_funds", 10, "NPC_BILL_PAID", []),
    ("shopping", "Return faulty purchase", "resident", "faulty_item_and_receipt", 25, "NPC_GOODS_RETURNED", []),
    ("shopping", "Collect parcel", "resident", "parcel_notification_received", 15, "NPC_PARCEL_COLLECTED", []),
    ("shopping", "Visit market stall", "resident", "market_open", 20, "NPC_MARKET_VISIT", []),
    ("shopping", "Use personal service", "resident", "service_booking_due", 30, "NPC_SERVICE_USED", []),
    ("transport", "Walk to destination", "resident", "walkable_route_available", 20, "NPC_WALK_TRAVEL", []),
    ("transport", "Drive personal vehicle", "resident", "vehicle_available_and_road_access", 30, "NPC_DRIVE_TRAVEL", []),
    ("transport", "Take public bus", "resident", "bus_service_available", 30, "NPC_BUS_TRAVEL", []),
    ("transport", "Hire a taxi", "resident", "taxi_available_and_funds", 20, "NPC_TAXI_TRAVEL", []),
    ("transport", "Cycle to destination", "resident", "bicycle_and_safe_route", 25, "NPC_CYCLE_TRAVEL", []),
    ("transport", "Wait at transport stop", "resident", "service_not_yet_arrived", 10, "NPC_WAITING_FOR_TRANSPORT", []),
    ("transport", "Transfer between bus routes", "resident", "connecting_route_available", 15, "NPC_ROUTE_TRANSFER", []),
    ("transport", "Refuel vehicle", "resident", "fuel_level_low_and_station_open", 15, "NPC_VEHICLE_REFUELLED", []),
    ("transport", "Charge electric vehicle", "resident", "battery_low_and_charger_available", 30, "NPC_VEHICLE_CHARGED", []),
    ("transport", "Park vehicle", "resident", "destination_reached_and_parking_available", 5, "NPC_VEHICLE_PARKED", []),
    ("transport", "Collect vehicle from repair shop", "resident", "vehicle_repair_completed", 15, "NPC_VEHICLE_COLLECTED", []),
    ("transport", "Deliver commercial goods", "employed", "delivery_assignment_active", 45, "NPC_GOODS_DELIVERED", ["work"]),
    ("transport", "Attend driving lesson", "resident", "lesson_booked", 45, "NPC_DRIVING_LESSON", ["education"]),
    ("transport", "Report a road obstruction", "resident", "road_obstruction_observed", 5, "NPC_ROAD_OBSTRUCTION_REPORTED", ["civic"]),
    ("transport", "Change travel route", "resident", "route_blocked_or_delayed", 5, "NPC_ROUTE_CHANGED", []),
    ("education", "Attend school lesson", "student", "school_day_and_lesson_due", 45, "NPC_LESSON_ATTENDED", []),
    ("education", "Complete homework", "student", "homework_due", 40, "NPC_HOMEWORK_COMPLETED", []),
    ("education", "Study for examination", "student", "exam_approaching", 60, "NPC_EXAM_STUDY", []),
    ("education", "Sit an examination", "student", "exam_scheduled", 90, "NPC_EXAM_ATTEMPT", []),
    ("education", "Borrow library book", "resident", "library_open_and_membership", 15, "NPC_LIBRARY_LOAN", []),
    ("education", "Return library book", "resident", "library_item_due", 10, "NPC_LIBRARY_RETURN", []),
    ("education", "Attend university lecture", "student", "lecture_scheduled", 60, "NPC_LECTURE_ATTENDED", []),
    ("education", "Meet academic tutor", "student", "tutor_appointment", 30, "NPC_TUTOR_MEETING", []),
    ("education", "Join study group", "student", "study_group_meeting", 45, "NPC_GROUP_STUDY", ["social"]),
    ("education", "Practise a practical skill", "resident", "training_facility_available", 60, "NPC_SKILL_PRACTICE", []),
    ("education", "Register for a course", "resident", "course_enrolment_open", 20, "NPC_COURSE_REGISTRATION", []),
    ("education", "Attend career guidance", "job_seeker", "guidance_appointment", 30, "NPC_CAREER_GUIDANCE", ["work"]),
    ("education", "Teach a scheduled class", "teacher", "class_scheduled", 50, "NPC_CLASS_TAUGHT", []),
    ("education", "Mark student assignments", "teacher", "assignments_due_for_marking", 60, "NPC_ASSIGNMENTS_MARKED", []),
    ("education", "Attend parent-teacher meeting", "resident", "school_meeting_invitation", 30, "NPC_PARENT_TEACHER_MEETING", ["family"]),
    ("social", "Call a friend", "resident", "friend_contact_available", 10, "NPC_FRIEND_CALL", []),
    ("social", "Send a message to relative", "resident", "relative_contact_available", 5, "NPC_RELATIVE_MESSAGE", []),
    ("social", "Visit a friend", "resident", "friend_available_and_invitation", 45, "NPC_FRIEND_VISIT", []),
    ("social", "Invite neighbour for a visit", "resident", "neighbour_relationship_positive", 10, "NPC_NEIGHBOUR_INVITATION", []),
    ("social", "Attend community gathering", "resident", "community_event_scheduled", 60, "NPC_COMMUNITY_GATHERING", ["civic"]),
    ("social", "Attend birthday celebration", "resident", "birthday_invitation", 90, "NPC_BIRTHDAY_ATTENDANCE", []),
    ("social", "Go on a date", "resident", "date_agreed_and_time_available", 90, "NPC_DATE", []),
    ("social", "Begin a relationship", "resident", "mutual_relationship_interest", 30, "NPC_RELATIONSHIP_STARTED", []),
    ("social", "Resolve a personal disagreement", "resident", "disagreement_exists_and_contact", 30, "NPC_DISAGREEMENT_RESOLVED", []),
    ("social", "Have an argument", "resident", "conflict_trigger_present", 15, "NPC_ARGUMENT", ["emergency"]),
    ("social", "Attend religious or cultural gathering", "resident", "gathering_scheduled", 60, "NPC_CULTURAL_GATHERING", []),
    ("social", "Join a local club", "resident", "club_accepting_members", 20, "NPC_CLUB_JOINED", []),
    ("social", "Play a team sport", "resident", "team_activity_scheduled", 60, "NPC_TEAM_SPORT", ["health"]),
    ("social", "Volunteer at community event", "resident", "volunteer_request_and_availability", 60, "NPC_VOLUNTEER_ACTIVITY", ["civic"]),
    ("social", "Offer help to a neighbour", "resident", "neighbour_needs_help", 20, "NPC_NEIGHBOUR_ASSISTANCE", []),
)


# Deterministic expansion: the original 120 IDs remain unchanged. These
# curated task/context combinations supply the remaining 1,880 distinct types.
_EXPANSION_SPECS = [["daily",130,"resident",["Prepare a meal","Maintain personal hygiene","Organise household supplies","Complete a domestic chore","Care for a household pet","Maintain personal belongings","Manage a daily routine","Rest and recover","Maintain the home","Prepare for the next day","Attend to personal errands","Manage household waste","Maintain home safety"],["before the morning commute","during a weekday morning","during a weekday evening","at the weekend","while another household member is away","while caring for dependants","after returning home","before visitors arrive","during a quiet afternoon","when supplies are running low"]],["employment",160,"employed",["Start a work assignment","Complete a work task","Coordinate with a colleague","Consult a supervisor","Maintain work equipment","Record work progress","Handle a work request","Attend workplace training","Manage a work schedule","Complete a handover","Resolve a workplace problem","Support a new colleague","Review work quality","Prepare a work area","Respond to a customer request","Close a work assignment"],["at the start of a shift","during a normal shift","during a busy period","during a quiet period","before a scheduled break","after a supervisor instruction","when a deadline approaches","during a staff shortage","at the end of a shift","during an approved overtime period"]],["business",140,"business_operator",["Check business inventory","Manage a supplier order","Prepare a customer sale","Maintain business premises","Review business accounts","Manage employee attendance","Resolve a customer issue","Maintain business equipment","Prepare a business report","Manage a business delivery","Review daily trading","Arrange business maintenance","Update business records","Plan business staffing"],["before opening","during morning trading","during peak trading","during afternoon trading","before closing","after a supplier delay","when stock is low","when customer demand rises","during a scheduled inspection","at the end of the trading day"]],["shopping",105,"resident",["Buy fresh food","Purchase household goods","Purchase clothing","Obtain personal care products","Use a financial service","Collect a purchased item","Arrange a household service","Compare available products","Return an unsuitable item","Pay for a local service","Collect a prescription","Purchase work supplies","Purchase school supplies","Use a repair service","Arrange a delivery collection"],["at a neighbourhood shop","at a town market","at a shopping centre","from a local specialist","during a weekday","at the weekend","before a household event"]],["social",165,"resident",["Contact a friend","Visit a relative","Meet a neighbour","Attend a social event","Maintain a friendship","Build a new friendship","Resolve a disagreement","Offer emotional support","Arrange a group activity","Celebrate a personal occasion","Join a social group","Host a visitor","Attend a community gathering","Reconnect with an old contact","Spend time with a companion"],["after work","during a free afternoon","at the weekend","during a public holiday","after receiving an invitation","when a friend requests support","during a family celebration","after a period without contact","when a neighbour needs help","during a local event","on an agreed evening"]],["family",130,"resident",["Care for a child","Support an older relative","Prepare a family meal","Help with school preparation","Coordinate family schedules","Attend a family appointment","Support a dependent relative","Resolve a household disagreement","Arrange family transport","Maintain a family home","Share household responsibilities","Visit an extended relative","Organise a family celebration"],["before the school day","after school","during the evening","at the weekend","when a family member is unwell","during a school holiday","before a family appointment","when another caregiver is unavailable","during a family celebration","when household duties are shared"]],["education",85,"student",["Attend a lesson","Complete an assignment","Revise course material","Practise a learned skill","Consult a teacher","Attend a tutorial","Complete a practical exercise","Prepare for an examination","Participate in a group project","Use a learning resource","Submit coursework","Attend a careers session","Review academic progress","Register for learning","Support a fellow student","Conduct supervised research","Attend an academic meeting"],["during the morning timetable","during the afternoon timetable","after scheduled classes","during examination preparation","during a supervised study period"]],["transport",125,"resident",["Travel by foot","Travel by private vehicle","Use public transport","Arrange a taxi journey","Cycle to a destination","Transfer between services","Plan a journey","Respond to a travel delay","Maintain a personal vehicle","Collect a vehicle","Transport household goods","Complete a delivery journey","Use a transport terminal","Report a travel obstruction","Arrange accessible transport","Travel to an appointment","Travel to work","Travel to education","Travel to a public service","Travel to a leisure venue","Travel to a business meeting","Travel between city districts","Use a parking facility","Refuel a vehicle","Charge an electric vehicle"],["on a normal weekday","during the morning peak","during the evening peak","during a weekend journey","when the preferred route is unavailable"]],["recreation",140,"resident",["Play a recreational sport","Exercise for leisure","Visit a public park","Attend a cultural performance","Visit a museum or gallery","Read for pleasure","Play a board game","Pursue a creative hobby","Attend a community class","Watch a sporting event","Participate in a local club","Visit a leisure facility","Take a recreational walk","Spend time outdoors"],["during a free morning","during a free afternoon","after work","at the weekend","during a public holiday","with friends","with household members","at a scheduled event","during school holidays","when a preferred venue is open"]],["health",120,"resident",["Attend a medical appointment","Consult a healthcare professional","Collect prescribed medicine","Attend a health screening","Follow a treatment plan","Complete a rehabilitation exercise","Attend a dental appointment","Seek urgent medical assistance","Arrange a follow-up visit","Monitor a health concern","Attend a wellbeing session","Rest while unwell","Support another person's care","Attend a vaccination appointment","Request health advice"],["when an appointment is due","after receiving a referral","during a routine check-up","when symptoms worsen","during a recovery period","when a prescription is ready","after a treatment review","when a care provider requests follow-up"]],["crime",180,"resident",["Steal unattended property","Attempt a shop theft","Commit a burglary","Damage public property","Damage private property","Commit a vehicle-related offence","Trespass on restricted premises","Commit a fraud offence","Attempt an online deception","Threaten another person","Assault another person","Harass a neighbour","Breach a public order","Possess prohibited stolen goods","Handle suspected stolen property","Conceal evidence of wrongdoing","Flee after an offence","Report or disclose an offence"],["at a residential location","at a retail premises","at a transport location","in a public place","near a commercial property","during a busy period","during a quiet period","after a dispute","as part of an opportunistic incident","after planning the act"]],["police",180,"police_officer",["Conduct a foot patrol","Conduct a vehicle patrol","Attend a dispatched incident","Speak with a reporting person","Interview a witness","Conduct a lawful stop","Search under lawful authority","Make an arrest when grounds exist","Secure an incident scene","Preserve potential evidence","Complete an incident report","Conduct a safeguarding check","Assist a vulnerable person","Manage a public gathering","Enforce a traffic regulation","Conduct a welfare visit","Brief a supervisor","Hand over an outstanding task"],["during a day shift","during an evening shift","during a night shift","during a weekend shift","in a residential area","in a commercial area","near a transport hub","during a planned operation","after a dispatch instruction","during a supervisor-directed task"]],["justice",80,"justice_official",["Register a case file","Review a charging referral","Prepare a court bundle","Schedule a hearing","Serve a court notice","Review bail conditions","Record a court decision","Prepare a prosecution brief","Prepare a defence submission","Conduct a case conference","Review custody documentation","Record a judicial direction","Arrange witness attendance","Process a court order","Update a case outcome","Refer a case for further review"],["when a new referral arrives","before a scheduled hearing","after a court direction","during routine case administration","when a deadline is approaching"]],["civic",60,"resident",["Attend a community meeting","Submit a civic complaint","Report damaged public infrastructure","Participate in a local consultation","Volunteer for a public project","Register for a civic service","Attend a public information session","Submit a local service request","Participate in a neighbourhood clean-up","Report a public safety concern","Attend a residents association meeting","Provide feedback on a public service"],["in the local neighbourhood","during a scheduled public meeting","when a public notice is issued","during a community project","after observing a local problem"]],["emergency",80,"resident",["Call emergency services","Report a fire","Report a medical emergency","Report a road collision","Evacuate a building","Follow an official safety instruction","Assist an injured person","Provide information to responders","Seek shelter during a hazard","Report a missing person","Respond to a utility failure","Support an emergency evacuation","Warn nearby people","Attend an emergency reception point","Request emergency welfare support","Report a dangerous obstruction"],["after observing immediate danger","when an official alert is received","during a local incident","when a household member is affected","when emergency responders request help"]]]

def _slug(value: str) -> str:
    return "".join(character if character.isalnum() else "_" for character in value.upper()).strip("_")

def _build_expansion():
    rows = []
    for category, target, role, tasks, contexts in _EXPANSION_SPECS:
        needed = target - sum(1 for item in _RAW if item[0] == category or (category == "employment" and item[0] == "work"))
        if needed < 0:
            raise RuntimeError(f"base catalogue exceeds target for {category}")
        made = 0
        for task in tasks:
            for context in contexts:
                if made >= needed:
                    break
                name = f"{task} — {context}"
                prereq = f"{_slug(category)}_{_slug(task)}_{_slug(context)}_eligible"
                outcome = f"NPC_{_slug(category)}_{_slug(task)}_{_slug(context)}"
                rows.append((category, name, role, prereq, 10 + (made % 55), outcome, ()))
                made += 1
            if made >= needed:
                break
        if made != needed:
            raise RuntimeError(f"insufficient task/context combinations for {category}: {made}/{needed}")
    return tuple(rows)

_EXPANSION_ROWS = _build_expansion()
_ALL_ROWS = _RAW + _EXPANSION_ROWS

NPC_ACTIONS = tuple(
    NPCActionDefinition(
        action_id=f"NPC-ACT-{index:04d}",
        category=("employment" if row[0] == "work" else row[0]),
        name=row[1],
        eligible_roles=tuple(row[2].split("|")),
        prerequisites=(row[3],),
        duration_ticks=row[4],
        outcome_code=row[5],
        follow_up_categories=tuple(row[6]),
    )
    for index, row in enumerate(_ALL_ROWS, 1)
)
NPC_ACTION_BY_ID = {action.action_id: action for action in NPC_ACTIONS}

if len(NPC_ACTIONS) != 2000 or len(NPC_ACTION_BY_ID) != 2000:
    raise RuntimeError("NPC action catalogue must contain 2,000 unique actions")
if any(action.duration_ticks <= 0 for action in NPC_ACTIONS):
    raise RuntimeError("NPC action durations must be positive")
if len({action.name.casefold() for action in NPC_ACTIONS}) != len(NPC_ACTIONS):
    raise RuntimeError("NPC action names must be unique within the catalogue")

def actions_for_role(role: str) -> tuple[NPCActionDefinition, ...]:
    """Return actions eligible for a broad NPC role."""
    if not isinstance(role, str) or not role.strip():
        raise ValueError("role is required")
    return tuple(action for action in NPC_ACTIONS if role in action.eligible_roles)
