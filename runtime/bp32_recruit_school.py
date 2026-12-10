"""BP32 Recruit School progression over the shared training engine."""
from __future__ import annotations
from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class RecruitModule:
    module_ref: str
    course_ref: str
    title: str


REQUIRED_RECRUIT_MODULES: tuple[RecruitModule, ...] = (
    RecruitModule("ROLE-ETHICS", "RECRUIT-01", "Police Role, Ethics and Professional Standards"),
    RecruitModule("LAW-POWERS", "RECRUIT-02", "Law, Powers, Rights and Responsibilities"),
    RecruitModule("COMMUNICATION", "RECRUIT-03", "Communication, De-escalation and Public Contact"),
    RecruitModule("REPORTS", "RECRUIT-04", "Notes, Reports and Record Keeping"),
    RecruitModule("RADIO-PATROL", "RECRUIT-05", "Radio, Dispatch and Patrol Foundations"),
    RecruitModule("INCIDENT-EVIDENCE", "RECRUIT-06", "Incident Response and Evidence Awareness"),
    RecruitModule("INVESTIGATION", "RECRUIT-07", "Interviewing, Safeguarding and Investigation Foundations"),
    RecruitModule("PRACTICAL", "RECRUIT-08", "Integrated Practical Scenario and Final Examination"),
)


@dataclass(frozen=True, slots=True)
class RecruitCohort:
    cohort_id: str
    person_ref: str
    module_record_ids: tuple[tuple[str, str], ...]
    status: str
    graduation_authority_ref: str | None = None
    graduation_reason: str | None = None


def create_recruit_cohort(cohort_id: str, person_ref: str) -> RecruitCohort:
    cohort_id = _required(cohort_id, "cohort_id")
    person_ref = _required(person_ref, "person_ref")
    records = tuple((module.module_ref, f"{cohort_id}-{module.module_ref}")
                    for module in REQUIRED_RECRUIT_MODULES)
    return RecruitCohort(cohort_id, person_ref, records, "IN_TRAINING")


def _required(value: str, field: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{field} is required")
    return value.strip()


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
    return RecruitCohort(cohort.cohort_id, cohort.person_ref,
                         cohort.module_record_ids, "GRADUATED", authority, why)


def show_recruit_cohort(cohort: RecruitCohort, training_records: dict) -> str:
    lines = [f"Recruit cohort: {cohort.cohort_id} | {cohort.person_ref} | {cohort.status}"]
    for module_ref, record_id in cohort.module_record_ids:
        record = training_records.get(record_id)
        status = record.status if record is not None else "NOT ENROLLED"
        lines.append(f"{module_ref} | {record_id} | {status}")
    if cohort.status == "GRADUATED":
        lines.append(f"Graduation authority: {cohort.graduation_authority_ref}")
        lines.append(f"Graduation reason: {cohort.graduation_reason}")
    else:
        outstanding = sum(1 for _, rid in cohort.module_record_ids
                          if (training_records.get(rid) is None or training_records[rid].status != "PASSED"))
        lines.append(f"Passed modules: {len(cohort.module_record_ids) - outstanding}/{len(cohort.module_record_ids)}")
    return "\n".join(lines)
