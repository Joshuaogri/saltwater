"""BP32 instructor knowledge and context-aware Academy conversations.

Compact, data-driven NPC instructor dialogue for the fictional Saltwater game.
No external LLM connection or separate student database is required.
"""
from __future__ import annotations

from dataclasses import dataclass
from hashlib import sha256


@dataclass(frozen=True, slots=True)
class Instructor:
    ref: str
    name: str
    subject: str
    style: str


INSTRUCTORS = (
    Instructor("INSTRUCTOR-PATROL", "Sergeant Mara Venn", "field patrol and community contact", "calm, observant and practical"),
    Instructor("INSTRUCTOR-ACADEMIC", "Dr Elias Rowan", "law, ethics and professional judgement", "precise, patient and analytical"),
    Instructor("INSTRUCTOR-FITNESS", "Coach Nia Okafor", "fitness, swimming and physical preparation", "energetic, encouraging and direct"),
    Instructor("INSTRUCTOR-INTEL", "Professor Imani Cole", "intelligence analysis and research", "curious, evidence-led and challenging"),
    Instructor("INSTRUCTOR-RESCUE", "Instructor Tomas Reed", "first response, rescue and emergency coordination", "measured, reassuring and methodical"),
    Instructor("INSTRUCTOR-INVESTIGATION", "Detective Instructor Lena Shaw", "investigation, interviewing and evidence", "thoughtful, probing and supportive"),
)

_ACTIVITY_KNOWLEDGE = {
    "PATROL": ("patrol observation", "radio clarity", "situational awareness", "community contact", "route familiarity", "safe decision-making"),
    "FIELD": ("field observation", "professional communication", "team coordination", "reflective practice", "scenario judgement"),
    "CLASSROOM": ("core concepts", "guided discussion", "case examples", "written exercises", "knowledge checks"),
    "DRIVING": ("vehicle awareness", "hazard anticipation", "smooth control", "space management", "simulator feedback"),
    "SWIMMING": ("water confidence", "breathing rhythm", "technique", "stamina", "recovery"),
    "FITNESS": ("warm-up", "technique", "strength", "endurance", "mobility", "recovery"),
    "GYM": ("movement quality", "strength progression", "safe technique", "rest", "consistency"),
    "RESCUE": ("scene awareness", "casualty welfare", "team roles", "evacuation planning", "clear communication"),
    "INTELLIGENCE": ("source evaluation", "information gaps", "alternative explanations", "confidence levels", "clear briefing"),
    "INVESTIGATION": ("open questions", "timeline building", "evidence continuity", "corroboration", "case review"),
    "RANGE": ("safety rules", "judgement", "instructor feedback", "scenario discipline"),
    "DRONE": ("observation", "airspace awareness", "privacy", "record quality", "clear reporting"),
}
_ACTIVITY_ALIASES = {
    "PATROL": "PATROL", "FIELD PATROL": "PATROL", "ON PATROL": "PATROL",
    "FIELD": "FIELD", "CLASS": "CLASSROOM", "CLASSROOM": "CLASSROOM",
    "DRIVING": "DRIVING", "SWIMMING": "SWIMMING", "POOL": "SWIMMING",
    "FITNESS": "FITNESS", "GYM": "GYM", "RESCUE": "RESCUE",
    "INTELLIGENCE": "INTELLIGENCE", "INTEL": "INTELLIGENCE",
    "INVESTIGATION": "INVESTIGATION", "RANGE": "RANGE", "DRONE": "DRONE",
}


def normalise_activity(activity: str) -> str:
    key = " ".join(activity.upper().replace("_", " ").split())
    return _ACTIVITY_ALIASES.get(key, "FIELD")


def build_student_profile(person_ref: str, training_records: dict,
                          cohorts: dict, fitness_records: dict) -> str:
    records = [r for r in training_records.values() if r.person_ref == person_ref]
    qualified = sum(r.status == "QUALIFIED" for r in records)
    passed = sum(r.status == "PASSED" for r in records)
    active = sum(r.status in {"ENROLLED", "IN_PROGRESS", "COMPLETED"} for r in records)
    cohort = next((c for c in cohorts.values() if c.person_ref == person_ref), None)
    fitness = [v for (person, _), v in fitness_records.items() if person == person_ref]
    fitness_sessions = sum(x["sessions"] for x in fitness)
    fitness_points = sum(x["points"] for x in fitness)
    practicals = len(cohort.practical_results) if cohort else 0
    phase = cohort.status if cohort else "No recruit cohort"
    return (
        f"Student: {person_ref}. Recruit phase: {phase}. "
        f"Training records: {len(records)}; passed: {passed}; qualifications: {qualified}; active: {active}. "
        f"Recruit practicals recorded: {practicals}. Fitness sessions: {fitness_sessions}; fitness points: {fitness_points}."
    )


def instructor_reply(person_ref: str, activity: str, student_message: str,
                     profile: str, turn_number: int = 1) -> tuple[str, str]:
    area = normalise_activity(activity)
    topics = _ACTIVITY_KNOWLEDGE[area]
    seed = sha256(f"{person_ref}|{area}|{student_message}|{turn_number}".encode()).digest()
    instructor = INSTRUCTORS[seed[0] % len(INSTRUCTORS)]
    focus = topics[seed[1] % len(topics)]
    prompts = (
        f"{instructor.name}: Good, let's connect this to {focus}. Tell me what you noticed first, what you know for certain, and what still needs checking.",
        f"{instructor.name}: In this {area.lower()} session, I want you to work through {focus}. Explain your next decision and the reason behind it.",
        f"{instructor.name}: Let's make this practical. Start with {focus}; take it one step at a time and tell me where you would ask for help.",
        f"{instructor.name}: Remember, progress comes from sound habits. Focus on {focus}, explain your reasoning, and learn from the feedback.",
    )
    reply = prompts[seed[2] % len(prompts)]
    if "passed:" in profile:
        reply += f" I have your Academy progress in view: {profile.split('Recruit practicals:')[0].strip()}"
    reply += f" Your question was: {student_message.strip()}"
    return instructor.ref, reply


def graduation_conversation_summary(person_ref: str, conversation: list[dict]) -> str:
    if not conversation:
        return f"{person_ref} graduated without a recorded instructor conversation."
    last = conversation[-1]
    activity = last.get("activity", "Academy")
    instructor = last.get("instructor", "Academy instructor")
    student = last.get("student_message", "").strip()
    reply = last.get("reply", "").strip()
    # Retain a short learning summary, not the conversation transcript.
    return (
        f"{person_ref} discussed {activity.lower()} with {instructor}. "
        f"The student raised: {student[:110] or 'general training questions'}. "
        f"The instructor reinforced practical judgement, clear reasoning and the relevant training focus. "
        f"Next step: apply the feedback during supervised practice and seek clarification when needed."
    )
