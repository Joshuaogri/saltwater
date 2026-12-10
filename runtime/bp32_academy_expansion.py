"""BP32 200-family Academy expansion; shared BP32 engine, fictional game curriculum."""
from __future__ import annotations
from dataclasses import dataclass

@dataclass(frozen=True, slots=True)
class SkillFamily:
    skill_ref: str
    department: str
    title: str
    cadre: str
    purpose: str
    topics: tuple[str, ...]
    practical_focus: str
    assessment: str

@dataclass(frozen=True, slots=True)
class SkillScenario:
    scenario_ref: str
    skill_ref: str
    title: str
    brief: str
    level: int

# Each school has ten distinct skill families, with a tailored purpose, syllabus,
# practical focus and assessment. No empty category placeholders.
_DEPARTMENTS = (
("RECRUIT", "Recruit Foundations", "RECRUIT", "professional identity, lawful service, communication, learning discipline and public trust", "recruit portfolio and observed role-play", [
"Public Service and Police Role","Ethics and Integrity","Law and Rights Foundations","Professional Communication","Written Records and Reports","Radio and Dispatch Literacy","Observation and Recall","Teamwork and Peer Learning","Personal Resilience","Recruit Professional Portfolio"]),
("PATROL", "Patrol and Community School", "GENERAL", "neighbourhood knowledge, public contact, community partnership, conflict reduction and service evaluation", "community case study and observed scenario", [
"Neighbourhood Familiarity","Community Problem-Solving","Public Contact and Service","Patrol Observation","Vulnerable-Person Awareness","Neighbourhood Partnership","Conflict Reduction","Public Reassurance","Local Event Liaison","Community Impact Review"]),
("COMMS", "Communications and Dispatch College", "GENERAL", "call intake, priority judgement, radio clarity, resource coordination, control-room teamwork and quality assurance", "call and radio simulator with event-log audit", [
"Call Intake","Priority Assessment","Radio Message Discipline","Resource Coordination","Control-Room Teamwork","Major Incident Communications","Public Information Handling","Accessible Communications","Dispatch Quality Assurance","Communications Leadership"]),
("DRIVING", "Driving and Transport School", "TRAFFIC", "vehicle care, hazard awareness, safe simulator judgement, fleet scheduling and transport welfare", "driving simulator, fleet record and safety review", [
"Vehicle Familiarisation","Road Awareness","Defensive Driving Judgement","Fleet Care","Passenger Transport Welfare","Specialist Vehicle Coordination","Poor-Condition Driving Judgement","Fleet Scheduling","Collision Prevention Review","Transport Supervision"]),
("FITNESS", "Physical Education and Human Performance School", "ALL", "aerobic capacity, strength, swimming confidence, coordination, mobility, recovery and sustainable progress", "graded fitness game, technique score and personal progress log", [
"Aerobic Jogging","Interval Running","Sprint Mechanics","Swimming Confidence","Swimming Endurance","Gym Strength Foundations","Bodyweight Conditioning","Jump Rope Coordination","Vertical Jump and Landing","Mobility and Recovery"]),
("RESCUE", "Emergency Response and Rescue School", "SPECIALIST", "first-response awareness, casualty assessment, rescue safety, evacuation, search coordination and relief support", "fictional tabletop, manikin simulator and team debrief", [
"First Aid Foundations","Casualty Assessment","CPR Manikin Simulator","Water Rescue Awareness","Fire and Evacuation Awareness","Search and Rescue Coordination","Disaster Relief Support","Mass-Casualty Coordination","Rescue Communications","Rescue Team Leadership"]),
("INVESTIGATIONS", "Detective and Investigations School", "INVESTIGATOR", "impartial enquiry, planning, witness care, interviewing, chronology, case quality and court readiness", "fictional case file, analytical report and oral board", [
"Investigation Foundations","Investigation Planning","Witness Care","Interview Planning","Interview Evaluation","Case Chronology","Investigative Decision Logs","Case File Quality","Disclosure Awareness","Complex Case Coordination"]),
("FORENSICS", "Forensic and Scientific College", "FORENSIC", "evidence recognition, continuity, documentation, scientific reasoning, laboratory interpretation and quality assurance", "fictional exhibit audit, lab report review and expert brief", [
"Evidence Recognition","Exhibit Continuity","Scene Documentation","Forensic Submission","Scientific Reasoning","Laboratory Report Interpretation","Digital Evidence Awareness","Expert Evidence Preparation","Forensic Quality Assurance","Scientific Leadership"]),
("INTEL_ANALYSIS", "Intelligence College", "INTELLIGENCE", "source evaluation, structured analysis, entity resolution, pattern analysis, uncertainty, strategic assessment and decision support", "fictional datasets, analytical products, challenge panels and executive briefing", [
"Intelligence Foundations","Source Reliability Assessment","Structured Analytic Reasoning","Link and Relationship Analysis","Pattern and Trend Analysis","Timeline and Event Analysis","Geospatial Analysis Foundations","Financial Intelligence Analysis","Threat and Harm Assessment","Strategic Intelligence Assessment"]),
("INTEL_GOVERNANCE", "Intelligence Research and Governance College", "INTELLIGENCE", "requirements design, information quality, analytical challenge, confidence language, product design, governance and oversight", "fictional intelligence product, quality audit and leadership board", [
"Intelligence Requirements Design","Information Gap Analysis","Information Quality Assurance","Analytical Bias and Challenge","Confidence and Uncertainty Writing","Intelligence Product Design","Intelligence Briefing","Information Governance","Interagency Analytical Liaison","Intelligence Leadership and Oversight"]),
("DIGITAL", "Digital Investigations School", "INVESTIGATOR", "digital incident understanding, provenance, online harm, fraud analysis, public-source literacy and case reporting", "fictional data pack, provenance audit and case summary", [
"Cybercrime Foundations","Digital Evidence Provenance","Online Harm Assessment","Digital Fraud Analysis","Open-Source Information Literacy","Digital Case Chronology","Technology-Facilitated Abuse Awareness","Cyber Case File Preparation","Digital Expert Liaison","Digital Investigations Leadership"]),
("TRAFFIC", "Traffic and Road Safety College", "TRAFFIC", "road safety, collision documentation, causation analysis, vehicle safety, network data and traffic leadership", "fictional collision file, road-safety dataset and campaign", [
"Road Safety Education","Collision Documentation","Collision Causation Analysis","Vehicle Safety Awareness","Commercial Transport Awareness","Traffic Event Planning","Road Network Data Analysis","Road User Vulnerability","Traffic Investigation Casework","Traffic Command and Review"]),
("PUBLIC_SAFETY", "Public Safety and Events College", "PUBLIC_ORDER", "event planning, crowd welfare, dialogue, public information, multi-agency coordination and post-event learning", "fictional event tabletop and command debrief", [
"Public Event Fundamentals","Crowd Dynamics Awareness","Dialogue and De-escalation","Event Safety Coordination","Public Safety Communications","Major Incident Coordination","Post-Event Review","Public Order Law and Rights","Event Command Leadership","Public Safety Research"]),
("AVIATION", "Aviation and Remote Systems College", "AVIATION", "aviation foundations, weather judgement, simulator proficiency, crew coordination, drone privacy and flight safety", "non-live flight and drone simulators with written safety reviews", [
"Aviation Foundations","Aviation Weather Awareness","Flight Simulator Orientation","Crew Resource Management","Aviation Safety Management","Drone Simulator Foundations","Drone Mapping and Observation","Aerial Search Coordination","Flight Data Interpretation","Aviation and Drone Leadership"]),
("MARINE", "Marine and Port Policing College", "SPECIALIST", "port systems, marine safety, harbour communication, logistics literacy, incident coordination and environmental awareness", "fictional port data, stakeholder map and incident tabletop", [
"Port Community Familiarisation","Marine Safety Awareness","Harbour Communications","Port Logistics Literacy","Marine Incident Coordination","Vessel Documentation Awareness","Coastal Community Engagement","Marine Environmental Awareness","Port Intelligence Analysis","Marine Unit Leadership"]),
("SAFEGUARDING", "Safeguarding and Victim Care College", "SPECIALIST", "victim-centred service, child safeguarding, domestic abuse awareness, missing-person welfare and inclusive support", "fictional safeguarding case conference and referral review", [
"Victim-Centred Practice","Child Safeguarding Foundations","Domestic Abuse Awareness","Sexual Violence Victim Care","Missing-Person Welfare","Mental Health Crisis Awareness","Older-Person Safeguarding","Disability-Inclusive Service","Human Trafficking Awareness","Safeguarding Leadership"]),
("LEADERSHIP", "Leadership and Management College", "SUPERVISOR", "supervision, coaching, performance, staff welfare, rosters, change, budgets and executive leadership", "NPC team exercises, management papers and decision boards", [
"First-Line Supervision","Coaching and Mentoring","Performance Management","Staff Welfare Leadership","Roster and Shift Planning","Conflict and Mediation","Change Management","Budget and Resource Literacy","Middle Command Management","Executive Leadership"]),
("LAW_STANDARDS", "Law, Ethics and Professional Standards College", "ALL", "legal interpretation, rights, integrity, evidence-based decisions, complaints, equality, privacy and standards leadership", "fictional case studies, written decisions and standards boards", [
"Legal Update and Interpretation","Human Rights and Public Service","Professional Standards","Anti-Corruption and Integrity","Evidence-Based Decision Writing","Complaint Handling","Equality and Inclusion","Information Rights and Privacy","Professional Remediation","Standards Leadership"]),
("SPECIALIST", "Specialist Support and Technical Services College", "SPECIALIST", "specialist coordination, negotiation, infrastructure awareness, accessibility, equipment stewardship and technical writing", "planning exercises, inventory audits and instructor assessments", [
"Search Coordination Awareness","Negotiation and Dialogue","Critical Infrastructure Awareness","Protective Safety Awareness","Interpreter Liaison","Accessibility and Service Design","Operational Planning Literacy","Specialist Equipment Stewardship","Technical Report Writing","Specialist Instructor Development"]),
("UNIVERSITY", "University Studies and Research College", "INSTRUCTOR", "academic writing, research methods, statistics, policy evaluation, teaching, assessment design and curriculum leadership", "essays, research proposals, teaching observations and capstones", [
"Academic Writing","Research Methods","Statistics for Decision-Makers","Policy Evaluation","Teaching Practice","Assessment Design","Curriculum Design","Professional Portfolio","Simulation Design","Master Instructor Leadership","Admissions and Eligibility","Enrolment Administration","Attendance Administration","Examination Administration","Academic Appeals","Qualification and Transcript Control","Faculty Timetabling","Student Welfare Administration","Academic Quality Assurance","Dean and Registrar Governance"]),
)

def _build_families():
    rows = []
    for dept, school, cadre, purpose, assessment, names in _DEPARTMENTS:
        for i, name in enumerate(names, 1):
            rows.append(SkillFamily(
                f"SK-{dept}-{i:02d}", dept, name, cadre,
                f"{school}: develops {purpose}.",
                (f"{name.lower()} principles", "fictional case interpretation",
                 "decision rationale and record quality", "peer feedback and reflection",
                 "advanced application and limits"),
                f"apply {name.lower()} in a staged fictional exercise, explain choices, record uncertainty and complete a debrief",
                assessment,
            ))
    return tuple(rows)

SKILL_FAMILIES = _build_families()
SKILL_BY_REF = {x.skill_ref: x for x in SKILL_FAMILIES}
DEPARTMENTS = tuple((x[0], x[1]) for x in _DEPARTMENTS)

# Turn every skill family into five actual versioned BP32 courses. These are
# CourseSpec records consumed by the existing shared enrolment/assessment engine.
from runtime import bp32_academy_programmes as _programmes

_SKILL_SCHOOL = {
    "RECRUIT":"RECRUIT", "PATROL":"GENERAL", "COMMS":"GENERAL",
    "DRIVING":"TRAFFIC", "FITNESS":"GENERAL", "RESCUE":"SPECIALIST-OPS",
    "INVESTIGATIONS":"INVESTIGATIONS", "FORENSICS":"FORENSIC",
    "INTEL_ANALYSIS":"INTELLIGENCE", "INTEL_GOVERNANCE":"INTELLIGENCE",
    "DIGITAL":"INVESTIGATIONS", "TRAFFIC":"TRAFFIC",
    "PUBLIC_SAFETY":"PUBLIC-ORDER", "AVIATION":"AVIATION",
    "MARINE":"SPECIALIST-OPS", "SAFEGUARDING":"SPECIALIST-OPS",
    "LEADERSHIP":"SUPERVISORY", "LAW_STANDARDS":"GENERAL",
    "SPECIALIST":"SPECIALIST-OPS", "UNIVERSITY":"EXCELLENCE",
}
_SKILL_CADRE = {"GENERAL":"ALL", "SPECIALIST":"SPECIALIST"}
_LEVELS = ("Foundation", "Practitioner", "Advanced", "Specialist", "Leadership")
SKILL_COURSES = tuple(
    _programmes.CourseSpec(
        course_ref=f"SKILL-{family.skill_ref}-L{level}",
        school_ref=_SKILL_SCHOOL[family.department],
        category="SPECIALIST",
        title=f"{family.title} — {_LEVELS[level - 1]}",
        level=level,
        cadre=_SKILL_CADRE.get(family.cadre, family.cadre),
        mandatory=False,
        duration_weeks=3 + level,
        credits=1 + level // 2,
        delivery="SCENARIO",
        assessment="SCENARIO_REVIEW",
        capacity=24,
        competency_refs=tuple(f"COMP-{family.skill_ref}-{i:02d}" for i in range(1, 6)),
        assessment_rubric_ref=f"RUBRIC-{family.skill_ref}-L{level}",
        pass_mark=70,
        instructor_ref="NPC-INSTRUCTOR-01",
        facility_ref="ACADEMY-CLASSROOM",
        equipment_refs=("SCENARIO-ROOM", "LEARNING-PORTFOLIO"),
    )
    for family in SKILL_FAMILIES
    for level in range(1, 6)
)
_programmes.COURSES = _programmes.COURSES + SKILL_COURSES
_programmes.COURSE_BY_REF.update({course.course_ref: course for course in SKILL_COURSES})

def _build_scenarios(family):
    stages = (
        ("Foundation Diagnostic", "NPC instructor introduces the subject; learner identifies core concepts and completes a short knowledge check."),
        ("Guided Workshop", "Learner works through a fictional case pack and explains the relevant principles."),
        ("Instructor Demonstration", "NPC instructor models the assessment rubric; learner annotates decisions and asks questions."),
        ("Individual Practical", "Learner completes an individual task, records the outcome and submits a reflection."),
        ("NPC Team Exercise", "Learner works with NPC classmates, shares tasks and produces a joint result."),
        ("Complication Round", "The case adds conflicting or incomplete information; learner states what is known, unknown and uncertain."),
        ("Peer Quality Review", "Learner reviews an NPC classmate's work against the published rubric and gives constructive feedback."),
        ("Applied Case Study", "Learner resolves a longer fictional case and explains alternatives and limitations."),
        ("Advanced Assessment", "Independent assessment by an NPC examiner with a scored rubric and written feedback."),
        ("Faculty Capstone", "Learner defends the work to an NPC faculty board and receives a progression recommendation."),
    )
    return tuple(SkillScenario(
        f"{family.skill_ref}-SC-{i:02d}", family.skill_ref,
        f"{family.title}: {title}",
        f"{brief} Subject focus: {family.practical_focus}.",
        min(5, 1 + (i - 1) // 2),
    ) for i, (title, brief) in enumerate(stages, 1))

SKILL_SCENARIOS = tuple(s for f in SKILL_FAMILIES for s in _build_scenarios(f))
SCENARIOS_BY_SKILL = {f.skill_ref: tuple(s for s in SKILL_SCENARIOS if s.skill_ref == f.skill_ref) for f in SKILL_FAMILIES}


@dataclass(frozen=True, slots=True)
class SkillCourseModule:
    title: str
    lesson: str
    learning_outcome: str
    assignment: str

@dataclass(frozen=True, slots=True)
class SkillCourseGuide:
    course_ref: str
    skill_ref: str
    level: int
    level_name: str
    modules: tuple[SkillCourseModule, ...]
    final_assessment: str

def _course_guide(family, level):
    names = {
        1: ("Orientation and vocabulary", "Core principles and standards", "Guided case interpretation", "Foundation portfolio"),
        2: ("Applied methods workshop", "Structured practical laboratory", "NPC team assignment", "Practitioner report"),
        3: ("Advanced case analysis", "Complexity and uncertainty", "Quality assurance clinic", "Advanced assessment"),
        4: ("Specialist elective seminar", "Extended specialist project", "Peer challenge and moderation", "Specialist oral board"),
        5: ("Leadership and programme design", "Governance, ethics and assurance", "Faculty improvement project", "Leadership capstone"),
    }[level]
    outcomes = {
        1: ("explain purpose, scope and limits", "identify and explain core concepts", "apply principles to a short fictional case", "record learning and improvement needs"),
        2: ("select a suitable method for a defined task", "complete a supervised practical to rubric", "contribute to a team deliverable and review peer work", "write a clear report with evidence and limitations"),
        3: ("analyse a complex fictional case", "recognise gaps and alternative explanations", "audit work against standards and correct weaknesses", "defend an independent decision with rationale"),
        4: ("demonstrate specialist depth", "complete a sustained project with documented sources", "respond to expert challenge and peer review", "explain specialist judgement and referral boundaries"),
        5: ("design and lead a high-quality programme", "apply governance, fairness, welfare and quality standards", "evaluate outcomes and recommend improvements", "defend a strategic proposal to an NPC faculty board"),
    }[level]
    modules = tuple(SkillCourseModule(
        names[i],
        f"{family.topics[i]}: {family.purpose} Teaching includes lecture, guided reading, NPC seminar and applied exercise.",
        f"{outcomes[i]}; demonstrate understanding of {family.topics[i]}.",
        f"Submit a {'reflection' if level == 1 else 'worksheet' if level == 2 else 'case analysis' if level == 3 else 'specialist project extract' if level == 4 else 'leadership paper'} on {family.topics[i]}.",
    ) for i in range(4))
    assessments = {
        1:"foundation knowledge check, guided practical and reflective portfolio",
        2:"knowledge test, practical observation and written report",
        3:"complex scenario, analytical paper and independent examiner board",
        4:"specialist project, moderated practical and oral board",
        5:"leadership portfolio, programme review and capstone defence",
    }
    return SkillCourseGuide(f"SKILL-{family.skill_ref}-L{level}", family.skill_ref, level,
        ("Foundation","Practitioner","Advanced","Specialist","Leadership")[level-1], modules, assessments[level])

SKILL_COURSE_GUIDES = {
    guide.course_ref: guide
    for family in SKILL_FAMILIES
    for guide in (_course_guide(family, level) for level in range(1, 6))
}

def describe_skill_course(course_ref):
    guide = SKILL_COURSE_GUIDES.get(course_ref.upper())
    if guide is None:
        return None
    family = SKILL_BY_REF[guide.skill_ref]
    lines = [
        f"{guide.course_ref} | {family.title} — {guide.level_name}",
        f"Department: {family.department} | Cadre: {family.cadre} | Level: {guide.level}/5",
        f"Purpose: {family.purpose}",
        "Prerequisite: " + ("approved eligibility" if guide.level == 1 else f"qualified completion of {family.title} Level {guide.level-1}"),
        "Core topics: " + "; ".join(family.topics),
    ]
    for i, module in enumerate(guide.modules, 1):
        lines.extend((f"Module {i}: {module.title}", f"  Lesson: {module.lesson}",
                      f"  Outcome: {module.learning_outcome}", f"  Assignment: {module.assignment}"))
    lines.extend((f"Final assessment: {guide.final_assessment}",
                  "Delivery: NPC instructor, scheduled class, learning journal, practical or case work, feedback and reassessment through BP32."))
    return "\\n".join(lines)

FITNESS_PROGRAMMES = (
("FIT-JOG","Saltwater Jogging League","1 km foundation → 3 km bronze → 5 km silver → 8 km gold → endurance capstone","distance points, pace stars, consistency streaks and NPC league standings"),
("FIT-INTERVAL","Interval and Sprint Track","walk/jog → short intervals → controlled sprints → mixed-pace challenge","personal-best tokens, technique badges and relay points"),
("FIT-SWIM","Academy Aquatics","water confidence → 25 m → 100 m → 400 m → endurance badge","lane badges, distance medals and NPC swim-meet standings"),
("FIT-GYM","Academy Strength Hall","movement foundations → bodyweight circuit → resistance basics → strength circuit","form stars, strength points, streaks and level unlocks"),
("FIT-JUMP","Jump and Coordination Studio","landing basics → rope rhythm → repeated low jumps → agility sequence","rhythm combos, coordination badges and clean-landing streaks"),
("FIT-OBSTACLE","Academy Obstacle Challenge","balance → agility → coordination → timed team course","course medals, teamwork bonus and NPC cohort leaderboard"),
("FIT-MOBILITY","Mobility and Recovery Studio","warm-up → mobility routine → cooldown → recovery planning","recovery points, wellbeing streaks and balanced-week badges"),
("FIT-CYCLE","Virtual Cycling Circuit","short ride → steady ride → hill profile → endurance route","distance points, cadence stars and route medals"),
("FIT-TEAM","Academy Team Sport League","skills clinic → friendly match → league fixture → finals","teamwork points, fair-play badges and league standings"),
("FIT-TRAIL","Trail and Hill Endurance","flat route → gentle incline → mixed terrain → endurance trail","route badges, pacing stars and completion medals"),
("FIT-CORE","Core Stability Circuit","foundation holds → controlled repetitions → balanced circuit → capstone","technique stars, circuit streaks and progression badges"),
("FIT-WELL","Whole-Person Wellbeing","sleep literacy → hydration → shift recovery → wellbeing plan","wellbeing points, completion streaks and balanced lifestyle badges"),
)

WEEKLY_TIMETABLE = (
("MON","08:00-09:00","Muster, wellbeing check and weekly objectives","ACADEMY_QUAD"),
("MON","09:15-11:00","Core lecture and guided reading","LECTURE_HALL_A"),
("MON","11:15-12:30","Seminar, case discussion and written exercise","SEMINAR_ROOM"),
("MON","13:30-15:00","Practical skills laboratory","SKILLS_LAB"),
("MON","15:15-16:15","Jogging, mobility or swimming rotation","SPORTS_CENTRE"),
("TUE","08:00-09:00","Physical training and fitness game","SPORTS_CENTRE"),
("TUE","09:15-11:00","Specialist subject lecture","LECTURE_HALL_B"),
("TUE","11:15-12:30","Tutorial and instructor feedback","TUTORIAL_ROOM"),
("TUE","13:30-15:30","Scenario studio and NPC team exercise","SIMULATION_SUITE"),
("TUE","15:45-16:30","Learning journal and remedial clinic","LEARNING_HUB"),
("WED","08:00-09:00","Swimming, gym or recovery rotation","AQUATICS_AND_GYM"),
("WED","09:15-11:00","Research methods, law or technical theory","LECTURE_HALL_A"),
("WED","11:15-12:30","Library, reading group and research clinic","ACADEMY_LIBRARY"),
("WED","13:30-15:30","Department practical or simulator block","SPECIALIST_FACILITY"),
("WED","15:45-16:30","Mentor meeting and progress review","MENTOR_ROOM"),
("THU","08:00-09:00","Jogging, intervals or team sport","TRACK_AND_FIELDS"),
("THU","09:15-11:00","Advanced lecture and case conference","LECTURE_HALL_B"),
("THU","11:15-12:30","Written assignment and peer review","ACADEMY_LIBRARY"),
("THU","13:30-15:30","Integrated scenario and assessed practical","SIMULATION_SUITE"),
("THU","15:45-16:30","Debrief, feedback and action plan","DEBRIEF_ROOM"),
("FRI","08:00-09:00","Fitness choice, recovery or remedial session","SPORTS_CENTRE"),
("FRI","09:15-11:00","Elective and cross-department teaching","LECTURE_HALL_A"),
("FRI","11:15-12:30","Faculty tutorial and academic support","TUTORIAL_ROOM"),
("FRI","13:30-15:00","Assessment, portfolio or examination","EXAMINATION_HALL"),
("FRI","15:15-16:00","Weekly review and NPC cohort awards","ASSEMBLY_HALL"),
("SAT","09:00-11:00","Optional clubs, sport, swimming and enrichment","SPORTS_CENTRE"),
("SAT","11:15-12:00","Catch-up, library and instructor office hours","LEARNING_HUB"),
)

GOVERNANCE_OFFICES = (
"Academy Commandant — institutional leadership and NPC Director liaison",
"Deputy Commandant — daily delivery, staffing and student welfare",
"Academic Registrar — admissions, enrolment, attendance, examinations and transcripts",
"Dean of Recruit Studies — recruit curriculum and twelve-month pathway",
"Dean of Professional Studies — general, law, ethics and continuing development",
"Dean of Intelligence Studies — analytical curriculum, research and quality",
"Dean of Specialist Studies — investigations, forensics, traffic, aviation and rescue",
"Dean of Physical Education — jogging, swimming, gym, sport and recovery",
"Heads of School — course delivery, instructors, facilities and annual reviews",
"Faculty Board — course approval, moderation, progression and academic standards",
"Examination Board — results, reassessment, moderation and award recommendations",
"Student Support Office — mentoring, accessibility, welfare and remedial referrals",
"Library and Research Office — reading lists, research projects and academic resources",
"Honours and Graduation Office — graduation lists, citations and ceremony administration",
)

def list_skill_families(department=None):
    rows = SKILL_FAMILIES if not department else tuple(x for x in SKILL_FAMILIES if x.department == department.upper())
    return "\n".join(f"{x.skill_ref} | {x.department} | {x.title} | {x.cadre} | 10 scenarios" for x in rows) or "No skill families match."

def describe_skill(skill_ref):
    x = SKILL_BY_REF.get(skill_ref.upper())
    if x is None:
        return None
    return "\n".join((f"{x.title} [{x.skill_ref}] — {x.department}", f"Cadre: {x.cadre}",
        f"Purpose: {x.purpose}", "Curriculum: " + "; ".join(x.topics),
        f"Practical: {x.practical_focus}", f"Assessment: {x.assessment}",
        "Five levels: Foundation → Practitioner → Advanced → Specialist → Leadership.",
        "Ten staged scenarios: diagnostic, workshop, demonstration, individual practical, NPC team, complication, peer review, case study, advanced assessment and capstone.",
        "Course progression uses existing BP32 prerequisites, enrolment, attendance, completion, assessment and qualification records."))

def list_skill_scenarios(skill_ref):
    rows = SCENARIOS_BY_SKILL.get(skill_ref.upper())
    return "\n".join(f"{x.scenario_ref} | L{x.level} | {x.title} — {x.brief}" for x in rows) if rows else "Skill family not found."

def fitness_catalogue():
    return "\n".join(f"{ref} | {name} | Progression: {progression} | Game rewards: {rewards} | Score technique, pacing and recovery; unsafe challenges are not rewarded." for ref,name,progression,rewards in FITNESS_PROGRAMMES)

def university_timetable():
    lines = ["SALTWATER POLICE ACADEMY — WEEKLY UNIVERSITY TIMETABLE"]
    day = None
    for d,t,subject,room in WEEKLY_TIMETABLE:
        if d != day:
            day = d
            lines.append("\n" + d)
        lines.append(f"  {t} | {subject} | {room}")
    lines.append("\nSaturday enrichment is optional; remedial clinics and recovery sessions are available.")
    return "\n".join(lines)

def academy_governance():
    return "\n".join(GOVERNANCE_OFFICES)

def academy_expansion_summary():
    return (f"Skill families: {len(SKILL_FAMILIES)} across {len(DEPARTMENTS)} departments. "
        f"Skill courses: {len(SKILL_COURSES)} across five levels. "
        f"Practical skill scenarios: {len(SKILL_SCENARIOS)} (10 per family). "
        f"Total Academy courses: {len(_programmes.COURSES)}. "
        f"Fitness programmes: {len(FITNESS_PROGRAMMES)}. Weekly timetable blocks: {len(WEEKLY_TIMETABLE)}. "
        f"Governance offices: {len(GOVERNANCE_OFFICES)}.")
