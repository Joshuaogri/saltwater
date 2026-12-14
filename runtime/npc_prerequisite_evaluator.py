"""Evidence-backed prerequisite evaluation for the Saltwater NPC Director.

The evaluator does not guess needs, locations, money, schedules or permissions.
A trusted adapter reads the current authoritative owner-domain records and
returns timestamped facts. Missing, stale, contradictory or malformed facts
always block the action.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Callable, Iterable

from runtime.npc_action_supervisor import NPCActionSubject
from runtime.npc_action_catalogue import NPC_ACTIONS


class NPCPrerequisiteError(RuntimeError):
    """Authoritative NPC prerequisite evidence is unavailable or invalid."""


@dataclass(frozen=True, slots=True)
class NPCFact:
    name: str
    value: bool
    observed_tick: int
    source_ref: str


@dataclass(frozen=True, slots=True)
class NPCPrerequisiteDecision:
    allowed: bool
    requirement: str
    reason: str
    source_ref: str | None = None


# Facts are deliberately supplied by domain adapters, not inferred here.
# The allow-list prevents a misspelled/unknown catalogue requirement from
# silently becoming true.
KNOWN_REQUIREMENTS = frozenset({
    "has_sleep_period", "sleep_need_high", "fatigue_high", "food_available",
    "meal_available", "near_food_vendor", "used_dishes_present",
    "home_needs_cleaning", "laundry_due", "hygiene_need_high",
    "morning_or_evening", "awake", "free_time_and_fatigue",
    "safe_route_available", "rubbish_due", "plants_need_water",
    "pet_in_household", "dependent_needs_care", "employment_active", "shift_due",
    "at_workplace_and_shift_due", "shift_active", "break_due",
    "meal_break_due", "break_complete", "work_problem_present",
    "meeting_scheduled", "training_due", "report_due", "hazard_observed",
    "unfit_for_work", "leave_entitlement_available", "overtime_authorised",
    "shift_complete", "shift_ended", "vacancy_open", "interview_invitation",
    "course_scheduled", "resignation_decided", "opening_time_due",
    "closing_time_due", "business_open", "stock_below_reorder_level",
    "delivery_due", "stock_available", "customer_present", "sale_agreed",
    "complaint_received", "refund_approved", "equipment_fault_found",
    "business_closing_due", "payday_due", "applicant_appointment",
    "candidate_selected", "employee_available_and_shift_open",
    "attendance_review_due", "supplier_meeting_due",
    "shop_open_and_needs_supplies", "shopping_list_available",
    "goods_available_and_funds", "clothing_needed_and_funds",
    "supplies_needed_and_funds", "pharmacy_need_present",
    "prescription_ready", "bank_service_needed", "bank_access_and_account",
    "bill_due_and_funds", "faulty_item_and_receipt",
    "parcel_notification_received", "market_open", "service_booking_due",
    "walkable_route_available", "vehicle_available_and_road_access",
    "bus_service_available", "taxi_available_and_funds",
    "bicycle_and_safe_route", "service_not_yet_arrived",
    "connecting_route_available", "fuel_level_low_and_station_open",
    "battery_low_and_charger_available",
    "destination_reached_and_parking_available",
    "vehicle_repair_completed", "delivery_assignment_active",
    "lesson_booked", "road_obstruction_observed",
    "route_blocked_or_delayed", "school_day_and_lesson_due",
    "homework_due", "exam_approaching", "exam_scheduled",
    "library_open_and_membership", "library_item_due",
    "lecture_scheduled", "tutor_appointment", "study_group_meeting",
    "training_facility_available", "course_enrolment_open",
    "guidance_appointment", "class_scheduled",
    "assignments_due_for_marking", "school_meeting_invitation",
    "friend_contact_available", "relative_contact_available",
    "friend_available_and_invitation", "neighbour_relationship_positive",
    "community_event_scheduled", "birthday_invitation",
    "date_agreed_and_time_available", "mutual_relationship_interest",
    "disagreement_exists_and_contact", "conflict_trigger_present",
    "gathering_scheduled", "club_accepting_members",
    "team_activity_scheduled", "volunteer_request_and_availability",
    "neighbour_needs_help",
}) | frozenset(requirement for action in NPC_ACTIONS for requirement in action.prerequisites)


class EvidenceBackedNPCPrerequisiteEvaluator:
    """Evaluate one requirement using fresh facts from existing domain systems.

    evidence_reader must query authoritative BP03/BP04/BP08/BP09/BP10/BP16/
    BP33/BP36/BP37 records as appropriate. It must return facts for this exact
    NPC and tick. It must not synthesize defaults or use catalogue labels as
    evidence. This class owns freshness, source and fail-closed validation.
    """

    def __init__(
        self,
        evidence_reader: Callable[[NPCActionSubject, int, str], Iterable[NPCFact]],
        *,
        max_evidence_age_ticks: int = 1,
    ) -> None:
        if not callable(evidence_reader):
            raise TypeError("an authoritative NPC evidence reader is required")
        if type(max_evidence_age_ticks) is not int or max_evidence_age_ticks < 0:
            raise ValueError("max_evidence_age_ticks must be non-negative")
        self._read = evidence_reader
        self.max_age = max_evidence_age_ticks
        self.last_decisions: list[NPCPrerequisiteDecision] = []

    def check(self, subject: NPCActionSubject, world_tick: int, requirement: str) -> bool:
        decision = self.evaluate(subject, world_tick, requirement)
        self.last_decisions.append(decision)
        return decision.allowed

    def evaluate(
        self, subject: NPCActionSubject, world_tick: int, requirement: str
    ) -> NPCPrerequisiteDecision:
        if not isinstance(subject, NPCActionSubject) or not subject.npc_ref:
            raise NPCPrerequisiteError("a canonical NPC subject is required")
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        if requirement not in KNOWN_REQUIREMENTS:
            return NPCPrerequisiteDecision(False, str(requirement), "unknown_requirement")
        try:
            facts = tuple(self._read(subject, world_tick, requirement))
        except Exception as exc:
            return NPCPrerequisiteDecision(False, requirement, "evidence_unavailable")
        matching = [f for f in facts if isinstance(f, NPCFact) and f.name == requirement]
        if not matching:
            return NPCPrerequisiteDecision(False, requirement, "evidence_missing")
        if len(matching) != 1:
            return NPCPrerequisiteDecision(False, requirement, "evidence_ambiguous")
        fact = matching[0]
        if (type(fact.value) is not bool or type(fact.observed_tick) is not int
                or fact.observed_tick > world_tick
                or world_tick - fact.observed_tick > self.max_age
                or not isinstance(fact.source_ref, str) or not fact.source_ref.strip()):
            return NPCPrerequisiteDecision(False, requirement, "evidence_invalid_or_stale")
        if fact.value is not True:
            return NPCPrerequisiteDecision(False, requirement, "condition_not_met", fact.source_ref)
        return NPCPrerequisiteDecision(True, requirement, "verified", fact.source_ref)
