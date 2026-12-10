"""BP32 Recruit School: six months Academy plus six months field training."""
from __future__ import annotations
from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class RecruitModule:
    module_ref: str
    course_ref: str
    title: str


REQUIRED_RECRUIT_MODULES: tuple[RecruitModule, ...] = (
    RecruitModule("ROLE-ETHICS", "RECRUIT-01", "Police Role, Public Service and Ethics"),
    RecruitModule("LAW-POWERS", "RECRUIT-02", "Law, Powers, Rights and Responsibilities"),
    RecruitModule("COMMUNICATION", "RECRUIT-03", "Communication, De-escalation and Public Contact"),
    RecruitModule("REPORTS", "RECRUIT-04", "Notes, Reports and Record Keeping"),
    RecruitModule("RADIO-PATROL", "RECRUIT-05", "Radio, Dispatch and Patrol Foundations"),
    RecruitModule("INCIDENT-EVIDENCE", "RECRUIT-06", "Incident Response and Evidence Awareness"),
    RecruitModule("INVESTIGATION", "RECRUIT-07", "Interviewing, Safeguarding and Investigation Foundations"),
    RecruitModule("FIRST-RESPONSE", "RECRUIT-08", "First-Response and Emergency Awareness"),
    RecruitModule("TRAFFIC", "RECRUIT-09", "Traffic and Road Safety Foundations"),
    RecruitModule("COMMUNITY", "RECRUIT-10", "Community Engagement and Public Service"),
    RecruitModule("CUSTODY", "RECRUIT-11", "Custody, Welfare and Vulnerability Awareness"),
    RecruitModule("DIGITAL", "RECRUIT-12", "Digital Systems and Information Handling"),
    RecruitModule("EVIDENCE", "RECRUIT-13", "Evidence Continuity and Scene Preservation"),
    RecruitModule("INTERVIEW", "RECRUIT-14", "Interview Skills and Witness Care"),
    RecruitModule("TEAMWORK", "RECRUIT-15", "Teamwork, Resilience and Professional Discipline"),
    RecruitModule("COURT", "RECRUIT-16", "Courtroom and Case File Foundations"),
    RecruitModule("CONFLICT", "RECRUIT-17", "Conflict Management and Decision-Making"),
    RecruitModule("PATROL-SCENARIO", "RECRUIT-18", "Patrol and Dispatch Scenario Lab"),
    RecruitModule("REPORT-SCENARIO", "RECRUIT-19", "Incident Report and Evidence Scenario Lab"),
    RecruitModule("SAFEGUARD-SCENARIO", "RECRUIT-20", "Safeguarding and Victim-Care Scenario Lab"),
    RecruitModule("DRIVING", "RECRUIT-21", "Driving Awareness and Simulator Assessment"),
    RecruitModule("RANGE-AWARENESS", "RECRUIT-22", "Range Safety and Judgement Simulator"),
    RecruitModule("DRONE-AWARENESS", "RECRUIT-23", "Drone Awareness and Observation Simulator"),
    RecruitModule("FINAL", "RECRUIT-24", "Integrated Recruit Examination and Practical Board"),
)


@dataclass(frozen=True, slots=True)
class RecruitMonth:
    month: int
    phase: str
    focus: str
    practical: str


RECRUIT_MONTH_PLAN = (
    RecruitMonth(1, "ACADEMY", "Induction, public service, ethics, professional standards and teamwork", "Academy orientation and conduct board"),
    RecruitMonth(2, "ACADEMY", "Law, powers, rights, responsibilities, integrity and decision-making", "Written knowledge examination and scenario decisions"),
    RecruitMonth(3, "ACADEMY", "Communication, de-escalation, safeguarding, victim care and conflict management", "Public contact and communication scenarios"),
    RecruitMonth(4, "ACADEMY", "Radio, dispatch, patrol observation, situational awareness and traffic foundations", "Radio procedure and patrol simulator"),
    RecruitMonth(5, "ACADEMY", "Reports, notebooks, evidence awareness, scene preservation and investigation foundations", "Report-writing and evidence continuity exercise"),
    RecruitMonth(6, "ACADEMY", "First response, driving awareness, range judgement, drone observation and integrated learning", "Academy examinations and practical board"),
    RecruitMonth(7, "FIELD", "Field induction, mentor assignment, observation shifts and reflective learning", "Mentor observation review"),
    RecruitMonth(8, "FIELD", "Supervised public contact, community engagement and communication in live game scenarios", "Community contact assessment"),
    RecruitMonth(9, "FIELD", "Supervised patrol, dispatch interaction, radio discipline and road safety", "Patrol and dispatch field assessment"),
    RecruitMonth(10, "FIELD", "Supervised incident response, scene preservation, evidence and first-response awareness", "Incident and evidence field assessment"),
    RecruitMonth(11, "FIELD", "Witness care, interview foundations, safeguarding, case files and court readiness", "Case file and safeguarding review"),
    RecruitMonth(12, "FIELD", "Integrated supervised service, mentor recommendation and final professional review", "Final field board and graduation recommendation"),
)

REQUIRED_PRACTICALS = (
    "COMMUNICATION", "RADIO", "PATROL", "INCIDENT", "REPORTING",
    "DRIVING", "INTEGRATED",
)


@dataclass(frozen=True, slots=True)
class RecruitCohort:
    cohort_id: str
    person_ref: str
    module_record_ids: tuple[tuple[str, str], ...]
    status: str
    graduation_authority_ref: str | None = None
    graduation_reason: str | None = None
    academy_months: int = 0
    field_months: int = 0
    practical_results: tuple[tuple[str, int, str], ...] = ()\n    career_handoff_ref: str | None = None


def create_recruit_cohort(cohort_id: str, person_ref: str) -> RecruitCohort:
    cohort_id = _required(cohort_id, "cohort_id")
    person_ref = _required(person_ref, "person_ref")
    records = tuple((module.module_ref, f"{cohort_id}-{module.module_ref}")
                    for module in REQUIRED_RECRUIT_MODULES)
    return RecruitCohort(cohort_id, person_ref, records, "ACADEMY_TRAINING")


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{field} is required")
    return value.strip()


def advance_recruit_month(cohort: RecruitCohort, months: int = 1) -> RecruitCohort:
    if type(months) is not int or months < 1 or months > 6:
        raise ValueError("advance between 1 and 6 whole programme months")
    if cohort.status == "GRADUATED":
        raise ValueError("graduated recruit programme cannot advance")
    academy = cohort.academy_months
    field = cohort.field_months
    for _ in range(months):
        if academy < 6:
            academy += 1
        elif field < 6:
            field += 1
    status = "ACADEMY_TRAINING" if academy < 6 else (
        "FIELD_TRAINING" if field < 6 else "READY_FOR_GRADUATION"
    )
    return RecruitCohort(cohort.cohort_id, cohort.person_ref, cohort.module_record_ids,
        status, cohort.graduation_authority_ref, cohort.graduation_reason,
        academy, field, cohort.practical_results, cohort.career_handoff_ref)


def record_recruit_practical(cohort: RecruitCohort, category: str, score: int,
                             assessor_ref: str, notes: str) -> RecruitCohort:
    if cohort.status not in {"ACADEMY_TRAINING", "FIELD_TRAINING", "READY_FOR_GRADUATION"}:
        raise ValueError("recruit is not in an active training phase")
    category = _required(category, "practical category").upper()
    if category not in REQUIRED_PRACTICALS:
        raise ValueError("unknown recruit practical category")
    if type(score) is not int or not 0 <= score <= 100:
        raise ValueError("practical score must be between 0 and 100")
    assessor = _required(assessor_ref, "assessor_ref")
    _required(notes, "notes")
    results = tuple(x for x in cohort.practical_results if x[0] != category)
    results += ((category, score, assessor),)
    return RecruitCohort(cohort.cohort_id, cohort.person_ref, cohort.module_record_ids,
        cohort.status, cohort.graduation_authority_ref, cohort.graduation_reason,
        cohort.academy_months, cohort.field_months, results, cohort.career_handoff_ref)


def graduate_recruit(cohort: RecruitCohort, training_records: dict,
                     authority_ref: str, reason: str) -> RecruitCohort:
    if cohort.status == "GRADUATED":
        raise ValueError("recruit cohort is already graduated")
    authority = _required(authority_ref, "graduation_authority_ref")
    why = _required(reason, "reason")
    incomplete = []
    for module_ref, record_id in cohort.module_record_ids:
        record = training_records.get(record_id)
        if record is None or record.status != "PASSED" or record.assessment_outcome != "PASS":
            incomplete.append(module_ref)
    if incomplete:
        raise ValueError("graduation blocked; outstanding modules: " + ", ".join(incomplete))
    if cohort.academy_months < 6 or cohort.field_months < 6:
        raise ValueError(
            f"graduation blocked; programme requires 6 Academy months and 6 field months "
            f"(recorded {cohort.academy_months}/6 and {cohort.field_months}/6)"
        )
    missing = [x for x in REQUIRED_PRACTICALS
               if not any(row[0] == x and row[1] >= 70 for row in cohort.practical_results)]
    if missing:
        raise ValueError("graduation blocked; practical passes required: " + ", ".join(missing))
    return RecruitCohort(cohort.cohort_id, cohort.person_ref,
        cohort.module_record_ids, "GRADUATED", authority, why,
        cohort.academy_months, cohort.field_months, cohort.practical_results, f"BP07-HANDOFF-{cohort.cohort_id}")


def show_recruit_cohort(cohort: RecruitCohort, training_records: dict) -> str:
    lines = [
        f"Recruit cohort: {cohort.cohort_id} | {cohort.person_ref} | {cohort.status}",
        f"Programme: {cohort.academy_months}/6 Academy months + {cohort.field_months}/6 supervised field months",
        "TWELVE-MONTH CURRICULUM:",
    ]
    lines.extend(
        f"Month {x.month:02d} | {x.phase} | {x.focus} | Practical: {x.practical}"
        for x in RECRUIT_MONTH_PLAN
    )
    for module_ref, record_id in cohort.module_record_ids:
        record = training_records.get(record_id)
        status = record.status if record is not None else "NOT ENROLLED"
        lines.append(f"{module_ref} | {record_id} | {status}")
    for category in REQUIRED_PRACTICALS:
        result = next((x for x in cohort.practical_results if x[0] == category), None)
        lines.append(f"PRACTICAL {category} | {result[1]}/100 | {result[2]}" if result else f"PRACTICAL {category} | NOT RECORDED")
    passed = sum(1 for _, rid in cohort.module_record_ids
                 if training_records.get(rid) is not None and training_records[rid].status == "PASSED")
    lines.append(f"Passed modules: {passed}/{len(cohort.module_record_ids)}")
    if cohort.status == "GRADUATED":
        lines.append(f"Graduation authority: {cohort.graduation_authority_ref}")\n        lines.append(f"Personnel/career handoff: {cohort.career_handoff_ref} | READY FOR BP07")
        lines.append(f"Graduation reason: {cohort.graduation_reason}")
    return "\n".join(lines)
