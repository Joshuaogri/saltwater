"""BP32 Academy institutional catalogue for fictional Saltwater.

This is intentionally a small static catalogue: school identity and descriptions
are data, while the existing BP32 training engine remains the shared course engine.
"""
from __future__ import annotations
from dataclasses import dataclass


@dataclass(frozen=True, slots=True)
class AcademySchool:
    school_ref: str
    name: str
    purpose: str
    pathway: str


SCHOOLS: tuple[AcademySchool, ...] = (
    AcademySchool("RECRUIT", "Recruit School", "Universal entry school for recruit formation, foundational policing, examinations, practical exercises and graduation.", "Recruit intake → core modules → examinations and practicals → authorised graduation."),
    AcademySchool("GENERAL", "General Police School", "Foundational and cross-department learning for serving officers and officers changing roles.", "Foundation courses → role development → refresher learning."),
    AcademySchool("CPD", "Continuing Professional Development School", "Recurring mandatory learning for every serving rank, including the Chief, with rebooking and remedial routes.", "Due → booked → attended → assessed → renewed; missed sessions become overdue."),
    AcademySchool("SUPERVISORY", "Supervisory Development School", "Preparation for first-line supervision and continuing development of supervisors.", "New supervisor foundation → team leadership → advanced supervision."),
    AcademySchool("COMMAND", "Command College", "Senior command, strategic leadership, crisis coordination and executive development.", "Command foundation → strategic leadership → executive development."),
    AcademySchool("INTELLIGENCE", "Intelligence College", "Flagship five-level intelligence education from foundations through specialist analysis and intelligence leadership.", "Level I Foundations → II Practitioner → III Senior Analyst → IV Specialist → Level V Leadership."),
    AcademySchool("INVESTIGATIONS", "Detective and Investigations School", "Investigation planning, interviewing, evidence evaluation, case preparation and investigative leadership.", "Investigator foundation → advanced investigation → case leadership."),
    AcademySchool("FORENSIC", "Forensic and Scientific School", "Forensic awareness, evidence preservation, scientific reasoning, examination interpretation and specialist liaison.", "Forensic foundation → specialist practice → scientific leadership."),
    AcademySchool("AVIATION", "Aviation and Flight School", "Aviation induction, ground school, flight examinations, pilot progression, recurrent checks and instructor development.", "Candidate → Flight Student → Qualified Pilot → Advanced Pilot → Instructor/Examiner."),
    AcademySchool("TRAFFIC", "Traffic and Road Policing School", "Road safety, traffic policing, collision investigation foundations and specialist traffic supervision.", "Traffic foundation → specialist practice → traffic leadership."),
    AcademySchool("PUBLIC-ORDER", "Public Order and Major Incident School", "Public safety, event management, communication, incident coordination and post-incident learning.", "Foundation → major incident coordination → command development."),
    AcademySchool("SPECIALIST-OPS", "Specialist Operations School", "Role-specific specialist education that complements, but does not replace, operational unit training.", "Specialist foundation → approved pathway → recurrent development."),
    AcademySchool("EXCELLENCE", "Leadership, Excellence and Professional Development College", "Advanced electives, instructor development, research, professional credits and academic distinctions.", "Electives → credits → diploma/distinction pathway."),
    AcademySchool("HONOURS", "Honours and Decorations Office", "Individual award referrals, contribution assessment, citations, medal issue and presentation.", "Operation referral → individual assessment → decision → citation and award issue."),
)

SCHOOL_BY_REF = {school.school_ref: school for school in SCHOOLS}


def school_by_ref(school_ref: str) -> AcademySchool | None:
    if not isinstance(school_ref, str):
        return None
    return SCHOOL_BY_REF.get(school_ref.strip().upper())


def academy_overview() -> str:
    return (
        "SALTWATER POLICE ACADEMY\n"
        "A career-long institution for recruit formation, mandatory learning, "
        "specialist education, command development and honours.\n"
        f"Schools and offices: {len(SCHOOLS)}\n"
        "Recruit School is the entry pathway. Mandatory continuing training applies "
        "to every serving rank, including the Chief. The Intelligence College and "
        "Aviation and Flight School are specialist pathways. Major-operation "
        "achievements may be referred individually to the Honours and Decorations Office.\n"
        "Use academy schools or academy school <school-ref>."
    )


def list_schools() -> str:
    return "\n".join(
        f"{school.school_ref} | {school.name} — {school.purpose}"
        for school in SCHOOLS
    )


def describe_school(school_ref: str) -> str | None:
    school = school_by_ref(school_ref)
    if school is None:
        return None
    return (
        f"{school.name} [{school.school_ref}]\n"
        f"{school.purpose}\n"
        f"Pathway: {school.pathway}"
    )
