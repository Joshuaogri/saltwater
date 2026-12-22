"""BP32 expanded Academy curriculum and practical exercise catalogue.

Data-driven fictional game content. One shared training engine; no external
platform, production database, or real-world operational instruction.
"""
from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class CourseSpec:
    course_ref: str
    school_ref: str
    category: str
    title: str
    level: int
    cadre: str
    mandatory: bool
    duration_weeks: int
    credits: int
    delivery: str
    assessment: str
    capacity: int = 24
    competency_refs: tuple[str, ...] = ()
    assessment_rubric_ref: str = "RUBRIC-BASELINE"
    pass_mark: int = 70
    instructor_ref: str = "NPC-CHIEF-INSTRUCTOR"
    facility_ref: str = "ACADEMY-CLASSROOM"
    equipment_refs: tuple[str, ...] = ("CLASSROOM",)


@dataclass(frozen=True, slots=True)
class PracticalSpec:
    exercise_ref: str
    family: str
    title: str
    level: int
    duration_minutes: int
    assessed: bool = True


# Course titles are deliberately varied and grouped by institutional school.
_SCHOOL_COURSES = {
    "RECRUIT": ("Police role and public service", "Ethics and professional conduct",
        "Law, powers and rights", "Communication and de-escalation",
        "Report writing and notebooks", "Radio and dispatch procedure",
        "Patrol observation and awareness", "Traffic and road safety",
        "Incident response and scene preservation", "Evidence awareness",
        "Interviewing and safeguarding", "First-response awareness",
        "Teamwork and resilience", "Public contact scenarios",
        "Integrated recruit examination", "Supervised field placement"),
    "GENERAL": ("Patrol practice", "Community engagement", "Incident management",
        "Victim care and safeguarding", "Statement taking", "Court preparation",
        "Custody awareness", "Digital records practice", "Conflict resolution",
        "Operational briefing and debriefing", "Evidence continuity",
        "Professional communication"),
    "CPD": ("Annual law and policy update", "Professional standards refresher",
        "Communication refresher", "First-response refresher",
        "Evidence handling refresher", "Report quality workshop",
        "Information handling refresher", "Officer safety decision-making",
        "Equality and public service", "Safeguarding update",
        "Ethics and integrity review", "Command accountability refresher"),
    "SUPERVISORY": ("Transition to supervision", "Briefing and task allocation",
        "Workload and case review", "Coaching and mentoring",
        "Welfare conversations", "Performance development",
        "Incident supervision", "Complaint awareness",
        "Fair decision-making", "Shift handover leadership",
        "Conflict and team leadership", "Supervisor assessment centre"),
    "COMMAND": ("Command principles", "Strategic leadership",
        "Critical incident leadership", "Resource prioritisation",
        "Interagency coordination", "Public communication",
        "Organisational culture", "Command decision games",
        "Executive ethics", "Strategic planning",
        "Chief officer development", "Executive command exercise"),
    "INTELLIGENCE": ("Intelligence foundations", "Source evaluation",
        "Information grading", "Analytical reasoning",
        "Link and pattern analysis", "Threat assessment",
        "Intelligence report writing", "Briefing decision-makers",
        "Strategic intelligence", "Analytical leadership",
        "Intelligence product quality", "Intelligence college capstone"),
    "INVESTIGATIONS": ("Investigation foundations", "Investigation planning",
        "Interview planning", "Witness care", "Suspect interview assessment",
        "Evidence evaluation", "Case file preparation",
        "Disclosure and court readiness", "Complex case coordination",
        "Investigative supervision", "Cold case review",
        "Major investigation command"),
    "FORENSIC": ("Forensic awareness", "Scene preservation",
        "Exhibit continuity", "Forensic submission quality",
        "Scientific reasoning", "Laboratory report interpretation",
        "Digital evidence awareness", "Forensic liaison",
        "Complex exhibit review", "Expert evidence preparation",
        "Forensic quality assurance", "Scientific leadership"),
    "AVIATION": ("Aviation induction", "Aviation rules and safety",
        "Flight theory", "Weather and decision awareness",
        "Aircraft systems familiarisation", "Simulator handling",
        "Navigation theory", "Crew resource management",
        "Flight assessment preparation", "Advanced flight operations",
        "Recurrent flight check", "Flight instructor development"),
    "TRAFFIC": ("Traffic policing foundations", "Road safety engagement",
        "Collision scene awareness", "Collision investigation",
        "Vehicle examination awareness", "Traffic management",
        "Road network risk assessment", "Commercial vehicle awareness",
        "Traffic operations planning", "Advanced collision review",
        "Traffic supervision", "Road safety leadership"),
    "PUBLIC-ORDER": ("Public order foundations", "Crowd communication",
        "Event planning", "Public safety coordination",
        "Conflict reduction", "Major incident roles",
        "Command and control exercise", "Emergency coordination",
        "Post-incident review", "Event debrief",
        "Public order leadership", "Major incident command college"),
    "SPECIALIST-OPS": ("Specialist role induction", "Operational planning",
        "Team coordination", "Search awareness", "Negotiation foundations",
        "Marine and port policing awareness", "Critical infrastructure awareness",
        "Protective operations awareness", "Specialist decision games",
        "Specialist team leadership", "Interoperability exercise",
        "Specialist instructor development"),
    "EXCELLENCE": ("Advanced writing", "Research methods",
        "Teaching and instruction", "Assessment and moderation",
        "Mentoring practice", "Professional portfolio",
        "Innovation in policing", "Peer learning seminar",
        "Advanced electives studio", "Academic distinction project",
        "Instructor qualification", "Academy leadership seminar"),
    "HONOURS": ("Service recognition principles", "Evidence-based nominations",
        "Writing a citation", "Contribution assessment",
        "Honours panel practice", "Medal history and protocol"),
}


_EXTRA_COURSES = {
    "RECRUIT": ("Wellbeing and professional resilience", "Recruit field portfolio review"),
    "GENERAL": ("Advanced community problem-solving", "Operational learning review", "Experienced officer assessment"),
    "CPD": ("Annual integrated refresher scenario", "Digital practice update", "Annual professional learning review"),
    "SUPERVISORY": ("Advanced people leadership", "Supervisor mentoring practicum", "Supervisory command board"),
    "COMMAND": ("National resilience strategy", "Executive crisis simulation", "Chief command assessment board"),
    "INTELLIGENCE": ("Advanced analytical methods", "Intelligence fusion exercise", "Intelligence leadership board"),
    "INVESTIGATIONS": ("Complex investigation strategy", "Major case simulation", "Investigative leadership board"),
    "FORENSIC": ("Advanced forensic interpretation", "Scientific case conference", "Forensic leadership board"),
    "AVIATION": ("Advanced simulator proficiency", "Flight examiner preparation", "Aviation leadership and safety board"),
    "TRAFFIC": ("Advanced collision reconstruction awareness", "Network-wide traffic scenario", "Traffic leadership board"),
    "PUBLIC-ORDER": ("Large-scale event simulation", "Multi-agency command exercise", "Public safety leadership board"),
    "SPECIALIST-OPS": ("Advanced specialist judgement", "Integrated specialist simulation", "Specialist leadership board"),
    "EXCELLENCE": ("Master instructor practice", "Academy research capstone", "Professional excellence board"),
    "HONOURS": ("Citation moderation", "Decoration panel leadership", "Honours case review", "Service record verification", "Award protocol practicum", "Honours annual board"),
}

_SCHOOL_CADRES = {
    "RECRUIT": "RECRUIT", "GENERAL": "ALL", "CPD": "ALL_RANKS",
    "SUPERVISORY": "SUPERVISOR", "COMMAND": "SENIOR_COMMAND",
    "INTELLIGENCE": "INTELLIGENCE", "INVESTIGATIONS": "INVESTIGATOR",
    "FORENSIC": "FORENSIC", "AVIATION": "AVIATION", "TRAFFIC": "TRAFFIC",
    "PUBLIC-ORDER": "PUBLIC_ORDER", "SPECIALIST-OPS": "SPECIALIST",
    "EXCELLENCE": "ALL", "HONOURS": "HONOURS_STAFF",
}

_LEVEL_NAMES = {
    1: "Foundation", 2: "Practitioner", 3: "Advanced",
    4: "Specialist", 5: "Leadership",
}
_DELIVERY = ("CLASSROOM", "SEMINAR", "WORKSHOP", "SCENARIO", "FIELD_PRACTICAL", "SIMULATOR")
_ASSESSMENT = ("KNOWLEDGE_TEST", "PRACTICAL", "SCENARIO_REVIEW", "PORTFOLIO", "ORAL_BOARD")


def _build_courses() -> tuple[CourseSpec, ...]:
    courses = []
    for school_ref, titles in _SCHOOL_COURSES.items():
        cadre = _SCHOOL_CADRES[school_ref]
        for index, title in enumerate(titles + _EXTRA_COURSES.get(school_ref, ()), start=1):
            level = min(5, 1 + (index - 1) // 3)
            mandatory = school_ref in {"RECRUIT", "CPD"} or (
                school_ref == "SUPERVISORY" and index <= 3
            )
            category = (
                "MANDATORY_CORE" if mandatory and school_ref != "CPD" else
                "MANDATORY_RECURRENT" if school_ref == "CPD" else
                "LEADERSHIP" if school_ref in {"SUPERVISORY", "COMMAND"} else
                "SPECIALIST" if school_ref in {"INTELLIGENCE", "INVESTIGATIONS", "FORENSIC", "AVIATION", "TRAFFIC", "PUBLIC-ORDER", "SPECIALIST-OPS"} else
                "ELECTIVE"
            )
            courses.append(CourseSpec(
                course_ref=f"{school_ref}-{index:03d}", school_ref=school_ref,
                category=category, title=title, level=level, cadre=cadre,
                mandatory=mandatory, duration_weeks=2 + (index % 5),
                credits=1 + (level // 2), delivery=_DELIVERY[(index - 1) % len(_DELIVERY)],
                assessment=_ASSESSMENT[(index - 1) % len(_ASSESSMENT)],
                competency_refs=(f"COMP-{school_ref}-{index:03d}",),
                assessment_rubric_ref=f"RUBRIC-{school_ref}-{level:02d}", pass_mark=70,
                instructor_ref=(f"NPC-INSTRUCTOR-{((index - 1) % 4) + 1:02d}" if school_ref == "RECRUIT" else f"NPC-FLIGHT-INSTRUCTOR-{((index - 1) % 4) + 1:02d}" if school_ref == "AVIATION" else f"NPC-DRONE-INSTRUCTOR-{((index - 1) % 2) + 1:02d}" if "drone" in title.lower() else "NPC-HONOURS-DIRECTOR" if school_ref == "HONOURS" else f"NPC-INSTRUCTOR-{((index - 1) % 12) + 1:02d}"),
                facility_ref=("RECRUIT-SIMULATOR" if school_ref == "RECRUIT" else "FLIGHT-SIMULATOR" if school_ref == "AVIATION" else "INTELLIGENCE-LAB" if school_ref == "INTELLIGENCE" else "FORENSIC-LAB" if school_ref == "FORENSIC" else "ACADEMY-CLASSROOM"),
                equipment_refs=(("FLIGHT-SIMULATOR", "NAVIGATION-SIMULATOR") if school_ref == "AVIATION" else ("DRONE-SIMULATOR", "MAPPING-SIMULATOR") if "drone" in title.lower() else ("RANGE-SIMULATOR", "SAFETY-SIMULATOR") if "range" in title.lower() else ("FORENSIC-LAB", "EXHIBIT-SIMULATOR") if school_ref == "FORENSIC" else ("RADIO-SIMULATOR", "SCENARIO-ROOM") if school_ref == "RECRUIT" else ("CLASSROOM", "SCENARIO-ROOM")),
            ))
    return tuple(courses)


COURSES = _build_courses()
COURSE_BY_REF = {course.course_ref: course for course in COURSES}


@dataclass(frozen=True, slots=True)
class Cadre:
    cadre_ref: str
    name: str
    description: str


CADRES = (
    Cadre("RECRUIT", "Recruit Cadre", "New entrants completing the twelve-month initial programme."),
    Cadre("CONSTABLE", "Constable Cadre", "Uniformed and general service officers."),
    Cadre("INVESTIGATOR", "Investigative Cadre", "Detectives and investigation staff."),
    Cadre("INTELLIGENCE", "Intelligence Cadre", "Intelligence officers, analysts and leaders."),
    Cadre("FORENSIC", "Forensic Cadre", "Forensic liaison and scientific specialists."),
    Cadre("TRAFFIC", "Traffic Cadre", "Traffic and road policing officers."),
    Cadre("AVIATION", "Aviation Cadre", "Flight students, pilots, instructors and examiners."),
    Cadre("PUBLIC_ORDER", "Public Order Cadre", "Public safety and major incident personnel."),
    Cadre("SPECIALIST", "Specialist Operations Cadre", "Officers in approved specialist pathways."),
    Cadre("SUPERVISOR", "Supervisory Cadre", "Sergeants and equivalent first-line supervisors."),
    Cadre("MIDDLE_COMMAND", "Middle Command Cadre", "Inspectors and equivalent managers."),
    Cadre("SENIOR_COMMAND", "Senior Command Cadre", "Senior officers and executive leaders, including Chief."),
    Cadre("INSTRUCTOR", "Instructor Cadre", "Academy teachers, mentors and practical instructors."),
    Cadre("ASSESSOR", "Assessor Cadre", "Examiners and moderated assessment staff."),
    Cadre("HONOURS_STAFF", "Honours Cadre", "Honours registrars and panel members."),
)


@dataclass(frozen=True, slots=True)
class MandatoryRequirement:
    requirement_ref: str
    title: str
    audience: str
    interval_months: int
    assessment: str
    renewal: str


MANDATORY_REQUIREMENTS = (
    MandatoryRequirement("M-LEGAL", "Law and policy update", "ALL_RANKS", 12, "KNOWLEDGE_TEST", "RENEW"),
    MandatoryRequirement("M-ETHICS", "Ethics and professional standards", "ALL_RANKS", 12, "SCENARIO_REVIEW", "RENEW"),
    MandatoryRequirement("M-COMMS", "Communication and de-escalation", "ALL_RANKS", 12, "PRACTICAL", "RENEW"),
    MandatoryRequirement("M-FIRST", "First-response and emergency awareness", "ALL_RANKS", 12, "PRACTICAL", "RENEW"),
    MandatoryRequirement("M-RECORDS", "Records and evidence integrity", "ALL_RANKS", 12, "KNOWLEDGE_TEST", "RENEW"),
    MandatoryRequirement("M-SAFEGUARD", "Safeguarding and vulnerability", "ALL_RANKS", 12, "SCENARIO_REVIEW", "RENEW"),
    MandatoryRequirement("M-INFO", "Information handling", "ALL_RANKS", 12, "KNOWLEDGE_TEST", "RENEW"),
    MandatoryRequirement("M-LEAD", "Leadership accountability", "SUPERVISOR_AND_ABOVE", 18, "SCENARIO_REVIEW", "RENEW"),
    MandatoryRequirement("M-CHIEF", "Executive command and governance", "CHIEF_AND_EXECUTIVE", 12, "ORAL_BOARD", "RENEW"),
    MandatoryRequirement("M-FIT", "Role-specific practical recertification", "SPECIALIST_ROLES", 12, "PRACTICAL", "RENEW"),
)


def courses_for(*, school_ref: str | None = None, category: str | None = None,
                cadre: str | None = None, mandatory: bool | None = None) -> tuple[CourseSpec, ...]:
    rows = COURSES
    if school_ref:
        rows = tuple(x for x in rows if x.school_ref == school_ref.upper())
    if category:
        rows = tuple(x for x in rows if x.category == category.upper())
    if cadre:
        rows = tuple(x for x in rows if x.cadre == cadre.upper() or x.cadre == "ALL")
    if mandatory is not None:
        rows = tuple(x for x in rows if x.mandatory is mandatory)
    return rows


def describe_course(course_ref: str) -> str | None:
    c = COURSE_BY_REF.get(course_ref.upper())
    if c is None:
        return None
    return (f"{c.course_ref} | {c.title}\nSchool: {c.school_ref} | Category: {c.category}\n"
            f"Level {c.level} — {_LEVEL_NAMES[c.level]} | Cadre: {c.cadre}\n"
            f"{'MANDATORY' if c.mandatory else 'ELECTIVE'} | {c.duration_weeks} weeks | "
            f"{c.credits} credits | Capacity: {c.capacity} | Competencies: {c.competency_refs} | Rubric: {c.assessment_rubric_ref} (pass {c.pass_mark}) | Instructor: {c.instructor_ref} | Facility: {c.facility_ref} | Equipment: {c.equipment_refs} | Delivery: {c.delivery} | Assessment: {c.assessment}")


# 100 range-training scenarios and 100 drone/sUAS simulation scenarios. Scores
# represent fictional game performance; these are not real-world instructions.
_RANGE_THEMES = (
    "baseline accuracy", "consistency", "judgement under time pressure",
    "target identification in a safe simulation", "decision discipline",
    "low-light simulator", "moving-target simulator", "team communication",
    "stress management", "qualification assessment",
)
_DRONE_THEMES = (
    "pre-flight simulator checks", "navigation and orientation",
    "weather judgement", "battery and endurance planning",
    "camera observation and note quality", "mapping exercise",
    "search-area coverage simulation", "lost-link response simulation",
    "privacy and data handling", "post-flight review",
)


def _build_practicals(family: str, themes: tuple[str, ...], prefix: str) -> tuple[PracticalSpec, ...]:
    return tuple(
        PracticalSpec(f"{prefix}-{i:03d}", family,
            f"{themes[(i - 1) % len(themes)].title()} — scenario {i:03d}",
            min(5, 1 + (i - 1) // 20), 15 + (i % 6) * 5)
        for i in range(1, 101)
    )


RANGE_EXERCISES = _build_practicals("RANGE_SIMULATOR", _RANGE_THEMES, "RANGE")
DRONE_EXERCISES = _build_practicals("DRONE_SIMULATOR", _DRONE_THEMES, "DRONE")
PRACTICALS = RANGE_EXERCISES + DRONE_EXERCISES


def list_courses(school_ref: str | None = None, category: str | None = None) -> str:
    rows = courses_for(school_ref=school_ref, category=category)
    if not rows:
        return "No courses match those filters."
    return "\n".join(
        f"{c.course_ref} | L{c.level} | {c.category} | {c.title} | "
        f"{'MANDATORY' if c.mandatory else 'ELECTIVE'} | {c.cadre}"
        for c in rows
    )


def list_practicals(family: str | None = None) -> str:
    rows = PRACTICALS if not family else tuple(
        x for x in PRACTICALS if x.family == family.upper()
    )
    if not rows:
        return "No practical exercises match that family."
    return "\n".join(f"{x.exercise_ref} | L{x.level} | {x.title}" for x in rows)


def academy_catalogue_summary() -> str:
    mandatory = sum(1 for c in COURSES if c.mandatory)
    elective = len(COURSES) - mandatory
    return (
        f"Courses: {len(COURSES)} ({mandatory} mandatory/core/recurrent; {elective} elective/specialist). "
        f"Cadres: {len(CADRES)}. Mandatory recurrent requirements: {len(MANDATORY_REQUIREMENTS)}. "
        f"Range simulator exercises: {len(RANGE_EXERCISES)}. "
        f"Drone simulator exercises: {len(DRONE_EXERCISES)}. "
        f"Total practical scenarios: {len(PRACTICALS)}."
    )


@dataclass(frozen=True, slots=True)
class ObligationRecord:
    person_ref: str
    cadre: str
    requirement_ref: str
    due_month: int
    status: str = "DUE"
    booked_month: int | None = None
    last_outcome: str | None = None
    attempts: int = 0


def obligations_for_person(person_ref: str, cadre: str, start_month: int = 1) -> tuple[ObligationRecord, ...]:
    person = person_ref.strip()
    cadre = cadre.strip().upper()
    if not person or cadre not in {
        "CONSTABLE", "INVESTIGATOR", "INTELLIGENCE", "FORENSIC", "TRAFFIC",
        "AVIATION", "PUBLIC_ORDER", "SPECIALIST", "SUPERVISOR",
        "MIDDLE_COMMAND", "SENIOR_COMMAND", "CHIEF", "ALL_RANKS",
    }:
        raise ValueError("person reference and a recognised cadre are required")
    if type(start_month) is not int or start_month < 1:
        raise ValueError("start month must be a positive whole month")
    rows = []
    for requirement in MANDATORY_REQUIREMENTS:
        audience = requirement.audience
        applies = audience == "ALL_RANKS" or (
            audience == "SUPERVISOR_AND_ABOVE" and cadre in {
                "SUPERVISOR", "MIDDLE_COMMAND", "SENIOR_COMMAND", "CHIEF"
            }
        ) or (audience == "CHIEF_AND_EXECUTIVE" and cadre in {
            "SENIOR_COMMAND", "CHIEF"
        }) or (audience == "SPECIALIST_ROLES" and cadre in {
            "INVESTIGATOR", "INTELLIGENCE", "FORENSIC", "TRAFFIC",
            "AVIATION", "PUBLIC_ORDER", "SPECIALIST"
        })
        if applies:
            rows.append(ObligationRecord(
                person, cadre, requirement.requirement_ref,
                start_month + requirement.interval_months - 1,
            ))
    return tuple(rows)


def obligation_status(record: ObligationRecord, current_month: int) -> str:
    if record.status == "RENEWED":
        return "OVERDUE" if current_month > record.due_month else "RENEWED"
    if record.status in {"REMEDIAL_REQUIRED", "DEFERRED"}:
        return record.status
    if record.status == "BOOKED":
        if record.booked_month is not None and current_month > record.booked_month:
            return "OVERDUE"
        return "BOOKED"
    return "OVERDUE" if current_month > record.due_month else "DUE"


def book_obligation(record: ObligationRecord, current_month: int) -> ObligationRecord:
    if type(current_month) is not int or current_month < 1:
        raise ValueError("current month must be a positive whole month")
    return ObligationRecord(
        record.person_ref, record.cadre, record.requirement_ref,
        record.due_month, "BOOKED", current_month, record.last_outcome, record.attempts,
    )


def assess_obligation(record: ObligationRecord, outcome: str, current_month: int) -> ObligationRecord:
    if record.status not in {"BOOKED", "REMEDIAL_REQUIRED", "DEFERRED"}:
        raise ValueError("mandatory training must be booked before assessment")
    outcome = outcome.upper()
    if outcome not in {"PASS", "FAIL", "DEFERRED"}:
        raise ValueError("outcome must be PASS, FAIL or DEFERRED")
    if type(current_month) is not int or current_month < 1:
        raise ValueError("current month must be a positive whole month")
    if outcome == "PASS":
        requirement = next(x for x in MANDATORY_REQUIREMENTS if x.requirement_ref == record.requirement_ref)
        return ObligationRecord(
            record.person_ref, record.cadre, record.requirement_ref,
            current_month + requirement.interval_months, "RENEWED",
            None, outcome, record.attempts + 1,
        )
    return ObligationRecord(
        record.person_ref, record.cadre, record.requirement_ref,
        record.due_month, "REMEDIAL_REQUIRED" if outcome == "FAIL" else "DEFERRED",
        None, outcome, record.attempts + 1,
    )


@dataclass(frozen=True, slots=True)
class HonoursReferral:
    referral_ref: str
    operation_ref: str
    person_ref: str
    award_class: str
    reason: str
    status: str = "REFERRED"
    contribution_score: int | None = None
    criteria_score: int | None = None
    assessor_ref: str | None = None
    assessment_notes: str | None = None
    citation: str | None = None
    authority_ref: str | None = None


def create_honours_referral(referral_ref: str, operation_ref: str, person_ref: str,
                            award_class: str, reason: str) -> HonoursReferral:
    values = [x.strip() for x in (referral_ref, operation_ref, person_ref, award_class, reason)]
    if not all(values):
        raise ValueError("referral, operation, nominee, award class and reason are required")
    if values[3].upper() not in {
        "MERIT", "DISTINGUISHED_SERVICE", "BRAVERY", "LIFESAVING",
        "COMMENDATION", "TEAMWORK",
    }:
        raise ValueError("unsupported honours class")
    return HonoursReferral(values[0], values[1], values[2], values[3].upper(), values[4])


def assess_honours_referral(referral: HonoursReferral, contribution_score: int,
                            criteria_score: int, assessor_ref: str,
                            notes: str) -> HonoursReferral:
    if referral.status != "REFERRED":
        raise ValueError("only a referred nomination can be assessed")
    if any(type(x) is not int or not 0 <= x <= 100 for x in (contribution_score, criteria_score)):
        raise ValueError("honours scores must be whole numbers from 0 to 100")
    if not assessor_ref.strip() or not notes.strip():
        raise ValueError("assessor and assessment notes are required")
    status = "RECOMMENDED" if contribution_score >= 70 and criteria_score >= 70 else "NOT_RECOMMENDED"
    return HonoursReferral(
        referral.referral_ref, referral.operation_ref, referral.person_ref,
        referral.award_class, referral.reason, status, contribution_score,
        criteria_score, assessor_ref.strip(), notes.strip(),
    )


def issue_honours(referral: HonoursReferral, authority_ref: str,
                  citation: str, reason: str) -> HonoursReferral:
    if referral.status != "RECOMMENDED":
        raise ValueError("only an individually recommended nomination can receive an award")
    if not authority_ref.strip() or not citation.strip() or not reason.strip():
        raise ValueError("award authority, individual citation and issue reason are required")
    return HonoursReferral(
        referral.referral_ref, referral.operation_ref, referral.person_ref,
        referral.award_class, referral.reason, "ISSUED",
        referral.contribution_score, referral.criteria_score,
        referral.assessor_ref, referral.assessment_notes, citation.strip(),
        authority_ref.strip(),
    )


ACADEMY_STAFF = (
    ("NPC-ACADEMY-COMMANDANT", "Academy Commandant"),
    ("NPC-ACADEMY-DEPUTY", "Deputy Commandant"),
    ("NPC-RECRUIT-DIRECTOR", "Director of Recruit Education"),
    ("NPC-CPD-DIRECTOR", "Director of Continuing Professional Development"),
    ("NPC-SPECIALIST-DIRECTOR", "Director of Specialist Education"),
    ("NPC-COMMAND-DIRECTOR", "Director of Leadership and Command Education"),
    ("NPC-ASSESSMENT-DIRECTOR", "Director of Assessment and Standards"),
    ("NPC-ACADEMY-REGISTRAR", "Academy Registrar"),
    ("NPC-CHIEF-INSTRUCTOR", "Chief Instructor"),
    ("NPC-HONOURS-DIRECTOR", "Director of Honours and Decorations"),
    *((f"NPC-INSTRUCTOR-{i:02d}", "School Instructor") for i in range(1, 13)),
    *((f"NPC-ASSESSOR-{i:02d}", "Practical and Examination Assessor") for i in range(1, 9)),
    *((f"NPC-FLIGHT-INSTRUCTOR-{i:02d}", "Flight Instructor") for i in range(1, 5)),
    *((f"NPC-DRONE-INSTRUCTOR-{i:02d}", "Drone Simulator Instructor") for i in range(1, 3)),
)

@dataclass(frozen=True, slots=True)
class AcademyStaffNPC:
    """One named, non-player Academy employee operated by the NPC Director."""
    npc_ref: str
    staff_ref: str
    display_name: str
    title: str
    department: str
    remit: str
    reports_to: str | None = None
    responsibility_tags: tuple[str, ...] = ()
    decision_scope: tuple[str, ...] = ()
    authority_limits: tuple[str, ...] = ()
    player_controlled: bool = False
    active: bool = True


# The Academy's complete opening NPC staff complement. These are Academy-only
# game characters; they are not serving police appointments or operational
# command posts. Every existing BP32 staff reference is assigned exactly once.
_ACADEMY_STAFF_DETAILS = (
    ("NPC-ACADEMY-COMMANDANT", "Dr. Evelyn Hart", "Academy Command", "Institutional leadership, academic governance and final Academy decisions."),
    ("NPC-ACADEMY-DEPUTY", "Marcus Reed", "Academy Command", "Daily administration, staff coordination and continuity of command."),
    ("NPC-RECRUIT-DIRECTOR", "Olivia Bennett", "Recruit School", "Recruit curriculum, cohort delivery, progress reviews and graduation recommendations."),
    ("NPC-CPD-DIRECTOR", "Daniel Brooks", "Continuing Professional Development", "Mandatory refresher learning, annual plans and remedial learning coordination."),
    ("NPC-SPECIALIST-DIRECTOR", "Maya Patel", "Specialist Education", "Specialist schools, advanced pathways and cross-school programme coordination."),
    ("NPC-COMMAND-DIRECTOR", "James Carter", "Leadership and Command College", "Supervisory and command education, leadership programmes and command-course standards."),
    ("NPC-ASSESSMENT-DIRECTOR", "Naomi Ellis", "Assessment and Standards", "Assessment policy, examination moderation, assessor quality and academic standards."),
    ("NPC-ACADEMY-REGISTRAR", "Rachel Morgan", "Academic Registry", "Admissions administration, course records, enrolments, attendance, credits and transcripts; HR review of recruit applications."),
    ("NPC-CHIEF-INSTRUCTOR", "Caleb Foster", "Instruction", "Instructor allocation, teaching quality, instructor development and delivery standards."),
    ("NPC-HONOURS-DIRECTOR", "Victoria Hayes", "Honours and Decorations", "Academy honours referrals, evidence collation, citation preparation and presentation administration."),
    ("NPC-INSTRUCTOR-01", "Jordan Blake", "Recruit School", "Foundational recruit instruction, public service, ethics and professional conduct."),
    ("NPC-INSTRUCTOR-02", "Avery Collins", "General Policing School", "General policing, community engagement, patrol foundations and incident management learning."),
    ("NPC-INSTRUCTOR-03", "Priya Shah", "Continuing Professional Development", "Mandatory recurrent learning, policy updates and professional refreshers."),
    ("NPC-INSTRUCTOR-04", "Ethan Walker", "Leadership and Supervision School", "Supervisory practice, coaching, welfare conversations and team leadership."),
    ("NPC-INSTRUCTOR-05", "Sofia Ramirez", "Command College", "Senior leadership, strategic decision-making and command simulation teaching."),
    ("NPC-INSTRUCTOR-06", "Noah Bennett", "Intelligence School", "Intelligence evaluation, analytical reasoning and decision-support education."),
    ("NPC-INSTRUCTOR-07", "Amara Okafor", "Investigations School", "Investigative planning, interview preparation, case chronology and disclosure learning."),
    ("NPC-INSTRUCTOR-08", "Lucas Chen", "Forensic Science School", "Forensic awareness, exhibit continuity and scientific report interpretation."),
    ("NPC-INSTRUCTOR-09", "Mia Thompson", "Traffic School", "Road safety, collision awareness and traffic-management education."),
    ("NPC-INSTRUCTOR-10", "Gabriel Torres", "Public Order School", "Crowd communication, event planning and public-safety coordination education."),
    ("NPC-INSTRUCTOR-11", "Zoe Campbell", "Specialist Operations School", "Specialist role induction, planning, interoperability and specialist decision games."),
    ("NPC-INSTRUCTOR-12", "Isaac Morgan", "Academic Excellence and Honours", "Academic writing, research, teaching practice and honours-study instruction."),
    ("NPC-ASSESSOR-01", "Hannah Price", "Assessment and Standards", "Recruit knowledge examinations and written-work assessment."),
    ("NPC-ASSESSOR-02", "Elijah Brooks", "Assessment and Standards", "Recruit practical exercises and scenario assessment."),
    ("NPC-ASSESSOR-03", "Freya Wilson", "Assessment and Standards", "General policing and community-engagement assessments."),
    ("NPC-ASSESSOR-04", "Darius Cole", "Assessment and Standards", "Investigations, intelligence and evidence-quality assessments."),
    ("NPC-ASSESSOR-05", "Leah Foster", "Assessment and Standards", "Supervisory and leadership programme assessments."),
    ("NPC-ASSESSOR-06", "Rafael James", "Assessment and Standards", "Traffic, public-order and specialist-school practical assessments."),
    ("NPC-ASSESSOR-07", "Imogen Ward", "Assessment and Standards", "Portfolio review, written submissions and academic moderation."),
    ("NPC-ASSESSOR-08", "Samuel Hayes", "Assessment and Standards", "Independent second marking, reassessment and quality assurance."),
    ("NPC-FLIGHT-INSTRUCTOR-01", "Captain Rebecca Shaw", "Aviation School", "Flight theory, simulator instruction and initial aviation training."),
    ("NPC-FLIGHT-INSTRUCTOR-02", "Captain Tobias Grant", "Aviation School", "Navigation, weather awareness and crew resource management instruction."),
    ("NPC-FLIGHT-INSTRUCTOR-03", "Captain Jasmine Lewis", "Aviation School", "Advanced simulator practice and recurrent flight training."),
    ("NPC-FLIGHT-INSTRUCTOR-04", "Captain Kieran Ellis", "Aviation School", "Flight assessment preparation, instructor mentoring and safety learning."),
    ("NPC-DRONE-INSTRUCTOR-01", "Nia Roberts", "Drone Simulation School", "Drone simulator induction, safe virtual flight and mapping exercises."),
    ("NPC-DRONE-INSTRUCTOR-02", "Felix Dawson", "Drone Simulation School", "Advanced drone simulator scenarios, assessment and recurrent practice."),
)


# Academy-only reporting lines; these are institutional posts, not police ranks.
_ACADEMY_REPORTING_LINES = {
    "NPC-ACADEMY-COMMANDANT": None,
    "NPC-ACADEMY-DEPUTY": "NPC-ACADEMY-COMMANDANT",
    "NPC-RECRUIT-DIRECTOR": "NPC-ACADEMY-DEPUTY",
    "NPC-CPD-DIRECTOR": "NPC-ACADEMY-DEPUTY",
    "NPC-SPECIALIST-DIRECTOR": "NPC-ACADEMY-DEPUTY",
    "NPC-COMMAND-DIRECTOR": "NPC-ACADEMY-DEPUTY",
    "NPC-ASSESSMENT-DIRECTOR": "NPC-ACADEMY-DEPUTY",
    "NPC-ACADEMY-REGISTRAR": "NPC-ACADEMY-DEPUTY",
    "NPC-CHIEF-INSTRUCTOR": "NPC-ACADEMY-DEPUTY",
    "NPC-HONOURS-DIRECTOR": "NPC-ACADEMY-COMMANDANT",
}
for _staff_ref, _title in ACADEMY_STAFF:
    if _staff_ref.startswith(("NPC-INSTRUCTOR-", "NPC-FLIGHT-INSTRUCTOR-", "NPC-DRONE-INSTRUCTOR-")):
        _ACADEMY_REPORTING_LINES[_staff_ref] = "NPC-CHIEF-INSTRUCTOR"
    elif _staff_ref.startswith("NPC-ASSESSOR-"):
        _ACADEMY_REPORTING_LINES[_staff_ref] = "NPC-ASSESSMENT-DIRECTOR"


def _academy_authority(staff_ref: str) -> tuple[tuple[str, ...], tuple[str, ...]]:
    if staff_ref == "NPC-ACADEMY-COMMANDANT":
        return (("academy_governance", "final_academy_admissions_decision", "academy_staff_direction", "academic_board_chair"),
                ("No police appointment, promotion, operational command or legal decision authority.",))
    if staff_ref == "NPC-ACADEMY-DEPUTY":
        return (("academy_daily_management", "staff_coordination", "continuity_of_academy_command"),
                ("Cannot replace the Commandant's reserved final admissions decision.",))
    if staff_ref == "NPC-ACADEMY-REGISTRAR":
        return (("application_completeness_review", "eligibility_evidence_check", "hr_recommendation", "enrolment_records", "attendance_records", "transcripts"),
                ("May recommend or refer; cannot make the final admissions decision or appoint a police recruit.",))
    if staff_ref == "NPC-RECRUIT-DIRECTOR":
        return (("recruit_curriculum_delivery", "cohort_management", "progress_review", "graduation_recommendation"),
                ("Cannot appoint, promote or independently confer operational authority.",))
    if staff_ref == "NPC-ASSESSMENT-DIRECTOR":
        return (("assessment_policy", "examiner_allocation", "moderation", "quality_assurance"),
                ("Cannot make admissions decisions or confer police appointment or rank.",))
    if staff_ref.startswith("NPC-ASSESSOR-"):
        return (("assessment_delivery", "evidence_scoring", "learner_feedback"),
                ("Cannot independently moderate own disputed result or confer police appointment or rank.",))
    if staff_ref == "NPC-CHIEF-INSTRUCTOR":
        return (("instructor_allocation", "teaching_quality", "instructor_development", "delivery_standards"),
                ("Cannot change moderated assessment outcomes or make admissions and appointment decisions.",))
    if staff_ref == "NPC-HONOURS-DIRECTOR":
        return (("honours_referral_administration", "citation_preparation", "honours_panel_support"),
                ("Cannot grant decorations or replace the independent honours decision process.",))
    if staff_ref.startswith(("NPC-INSTRUCTOR-", "NPC-FLIGHT-INSTRUCTOR-", "NPC-DRONE-INSTRUCTOR-")):
        return (("assigned_course_teaching", "learner_feedback", "attendance_reporting", "learning_support"),
                ("Cannot independently award qualifications or change moderated assessment results.",))
    return (("school_programme_management", "course_delivery_planning", "learner_progress_review"),
            ("Cannot appoint, promote or grant operational police authority.",))


def _build_academy_personnel() -> tuple[AcademyStaffNPC, ...]:
    role_titles = dict(ACADEMY_STAFF)
    people = []
    for staff_ref, name, department, remit in _ACADEMY_STAFF_DETAILS:
        if staff_ref not in role_titles:
            raise ValueError(f"Academy NPC references an unknown staff post: {staff_ref}")
        slug = staff_ref.removeprefix("NPC-").lower().replace("_", "-")
        people.append(AcademyStaffNPC(
            npc_ref=f"npc:academy:{slug}",
            staff_ref=staff_ref,
            display_name=name,
            title=role_titles[staff_ref],
            department=department,
            remit=remit,
            reports_to=_ACADEMY_REPORTING_LINES.get(staff_ref),
            responsibility_tags=(staff_ref.removeprefix("NPC-").lower().replace("-", "_"),),
            decision_scope=_academy_authority(staff_ref)[0],
            authority_limits=_academy_authority(staff_ref)[1],
        ))
    if len(people) != len(role_titles) or {p.staff_ref for p in people} != set(role_titles):
        raise ValueError("Every Academy staff post must have exactly one named NPC.")
    if len({p.npc_ref for p in people}) != len(people) or len({p.display_name for p in people}) != len(people):
        raise ValueError("Academy NPC references and names must be unique.")
    return tuple(people)


ACADEMY_PERSONNEL = _build_academy_personnel()
ACADEMY_PERSONNEL_BY_POST = {person.staff_ref: person for person in ACADEMY_PERSONNEL}


def academy_staff_directory() -> tuple[AcademyStaffNPC, ...]:
    """Return the complete Academy-only named NPC staff directory."""
    return ACADEMY_PERSONNEL


def academy_staff_member(staff_ref: str) -> AcademyStaffNPC | None:
    """Resolve a named Academy NPC by the existing BP32 post reference."""
    return ACADEMY_PERSONNEL_BY_POST.get(staff_ref)


def academy_staff_organization_chart() -> str:
    """Return the Academy-only reporting hierarchy and delegated responsibilities."""
    lines = ["SALTWATER POLICE ACADEMY | NPC STAFF ORGANISATION"]
    children: dict[str, list[AcademyStaffNPC]] = {}
    for person in ACADEMY_PERSONNEL:
        if person.reports_to:
            children.setdefault(person.reports_to, []).append(person)

    def render(staff_ref: str, depth: int = 0) -> None:
        person = ACADEMY_PERSONNEL_BY_POST[staff_ref]
        indent = "  " * depth
        lines.append(f"{indent}{person.display_name} — {person.title} [{person.staff_ref} | {person.npc_ref}]")
        lines.append(f"{indent}  Remit: {person.remit}")
        lines.append(f"{indent}  Scope: {', '.join(person.decision_scope)}")
        for child in sorted(children.get(staff_ref, ()), key=lambda row: row.staff_ref):
            render(child.staff_ref, depth + 1)

    render("NPC-ACADEMY-COMMANDANT")
    lines.append("Boundary: Academy NPCs administer and decide Academy matters only; no police powers, appointment or promotion authority.")
    return "\n".join(lines)


def academy_timetable(school_ref: str) -> str:
    school = school_ref.upper()
    rows = courses_for(school_ref=school)
    if not rows:
        return "Unknown school or no scheduled courses. Use academy schools."
    days = ("MON", "TUE", "WED", "THU", "FRI", "SAT")
    instructors = tuple(x[0] for x in ACADEMY_STAFF if "INSTRUCTOR" in x[0])
    lines = [f"WEEKLY ACADEMY TIMETABLE | {school}"]
    for index, course in enumerate(rows[:12]):
        day = days[index % len(days)]
        slot = ("09:00", "13:00", "15:30")[index % 3]
        instructor = course.instructor_ref or instructors[index % len(instructors)]
        lines.append(
            f"{day} {slot} | {course.course_ref} | {course.title} | "
            f"L{course.level} | {course.delivery} | {instructor} | {course.facility_ref} | {course.equipment_refs} | capacity {course.capacity}"
        )
    lines.append("Timetable is a repeatable game schedule; assessment outcomes are recorded separately.")
    return "\n".join(lines)


@dataclass(frozen=True, slots=True)
class AcademyNpcCycle:
    month: int
    classes_run: int
    npc_learners_active: int
    assessments_passed: int
    remedial_required: int
    instructor_count: int
    narrative: str


def run_npc_academy_cycle(month: int) -> AcademyNpcCycle:
    if type(month) is not int or month < 1:
        raise ValueError("NPC Academy cycle month must be a positive whole month")
    # Deterministic game simulation: the same month always returns the same
    # report, so a player can inspect it repeatedly without duplicating events.
    classes = 18 + (month % 7)
    learners = 72 + (month % 11) * 4
    passed = learners - (5 + month % 6)
    remedial = learners - passed
    instructors = 12 + (month % 5)
    narrative = (
        f"NPC Director completed month {month}: recruit cohorts attended core classes; "
        "CPD sessions ran for serving ranks; specialist schools held practicals; "
        "examiners moderated results; remedial learners were rebooked; "
        "the Honours Office reviewed pending referrals."
    )
    return AcademyNpcCycle(month, classes, learners, passed, remedial, instructors, narrative)


def pathway_progress(person_ref: str, school_ref: str, learner_records: dict) -> str:
    school = school_ref.upper()
    if school not in _SCHOOL_COURSES:
        return "Unknown Academy pathway. Use academy schools."
    completed = []
    for record in learner_records.values():
        if record.person_ref == person_ref and record.status == "QUALIFIED":
            spec = COURSE_BY_REF.get(record.course_ref)
            if spec is not None and spec.school_ref == school:
                completed.append(spec)
    highest = max((x.level for x in completed), default=0)
    credits = sum(x.credits for x in completed)
    lines = [
        f"PATHWAY | {person_ref} | {school}",
        f"Highest completed level: {highest if highest else 'Not started'}",
        f"Credits earned in pathway: {credits}",
        f"Qualified courses: {len(completed)}",
    ]
    for level in range(1, 6):
        status = "COMPLETE" if any(x.level == level for x in completed) else (
            "AVAILABLE" if level == 1 and not completed else
            "UNLOCKED" if level <= highest + 1 else "LOCKED"
        )
        lines.append(f"Level {level} ({_LEVEL_NAMES[level]}) | {status}")
    lines.extend(f"{x.course_ref} | {x.title} | L{x.level} | {x.credits} credits"
                 for x in sorted(completed, key=lambda item: (item.level, item.course_ref)))
    return "\n".join(lines)


# Representative NPC learners make the NPC Director's monthly activity concrete.
# Each learner advances through their school's course sequence using the same
# BP32 enrolment, attendance, completion, assessment and award engine as the player.
ACADEMY_NPC_LEARNERS = (
    ("NPC-ACADEMY-RECRUIT-001", "RECRUIT", "RECRUIT"),
    ("NPC-ACADEMY-GENERAL-001", "GENERAL", "CONSTABLE"),
    ("NPC-ACADEMY-CPD-001", "CPD", "CONSTABLE"),
    ("NPC-ACADEMY-SUPERVISOR-001", "SUPERVISORY", "SUPERVISOR"),
    ("NPC-ACADEMY-COMMAND-001", "COMMAND", "SENIOR_COMMAND"),
    ("NPC-ACADEMY-INTEL-001", "INTELLIGENCE", "INTELLIGENCE"),
    ("NPC-ACADEMY-INVESTIGATOR-001", "INVESTIGATIONS", "INVESTIGATOR"),
    ("NPC-ACADEMY-FORENSIC-001", "FORENSIC", "FORENSIC"),
    ("NPC-ACADEMY-PILOT-001", "AVIATION", "AVIATION"),
    ("NPC-ACADEMY-TRAFFIC-001", "TRAFFIC", "TRAFFIC"),
    ("NPC-ACADEMY-ORDER-001", "PUBLIC-ORDER", "PUBLIC_ORDER"),
    ("NPC-ACADEMY-SPECIALIST-001", "SPECIALIST-OPS", "SPECIALIST"),
    ("NPC-ACADEMY-INSTRUCTOR-001", "EXCELLENCE", "INSTRUCTOR"),
)


@dataclass(frozen=True, slots=True)
class AcademyEligibility:
    person_ref: str
    age: int
    service_years: int
    cadre: str
    authority_ref: str
    status: str = "ELIGIBLE"


def register_academy_eligibility(person_ref: str, age: int, service_years: int,
                                 cadre: str, authority_ref: str) -> AcademyEligibility:
    person = person_ref.strip()
    cadre = cadre.strip().upper()
    authority = authority_ref.strip()
    valid_cadres = {x.cadre_ref for x in CADRES}
    if not person or not authority or cadre not in valid_cadres:
        raise ValueError("person, recognised Academy cadre and eligibility authority are required")
    if type(age) is not int or type(service_years) is not int or age < 18 or age > 70 or service_years < 0:
        raise ValueError("age must be 18–70 and service years must be a non-negative whole number")
    if cadre == "RECRUIT" and (age > 35 or service_years != 0):
        raise ValueError("Recruit School entry requires age 18–35 and no prior Saltwater police service")
    if cadre != "RECRUIT" and service_years < 1:
        raise ValueError("serving-officer cadres require at least one year of service")
    return AcademyEligibility(person, age, service_years, cadre, authority)


def eligibility_allows(eligibility: AcademyEligibility, required_cadre: str) -> bool:
    required = required_cadre.upper()
    if eligibility.status != "ELIGIBLE":
        return False
    if required in {"ALL", "ALL_RANKS"}:
        return True
    allowed = {
        "SUPERVISOR": {"SUPERVISOR", "MIDDLE_COMMAND", "SENIOR_COMMAND"},
        "SENIOR_COMMAND": {"SENIOR_COMMAND"},
    }
    return eligibility.cadre in allowed.get(required, {required})
