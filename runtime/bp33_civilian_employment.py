"""Compact civilian occupation catalogue and assignment rules for Saltwater.

Pure domain logic only: references BP03 people, BP04 employers and BP37 schedules.
No database I/O, population seeding, payroll calculation or duplicate identity model.
"""
from dataclasses import dataclass
from typing import Iterable

CAREER_LEVELS = ("entry", "junior", "experienced", "senior", "lead")

# Reusable patterns only; BP37 creates and owns the actual tick-based schedule.
SCHEDULE_TEMPLATES = {
    "standard_day": {"days": (1, 2, 3, 4, 5), "start_hour": 9, "end_hour": 17},
    "early_shift": {"days": (1, 2, 3, 4, 5), "start_hour": 6, "end_hour": 14},
    "late_shift": {"days": (1, 2, 3, 4, 5), "start_hour": 14, "end_hour": 22},
    "rotating_shift": {"days": (1, 2, 3, 4, 5, 6, 7), "start_hour": None, "end_hour": None},
    "part_time": {"days": (1, 2, 3), "start_hour": 9, "end_hour": 15},
    "flexible": {"days": (1, 2, 3, 4, 5), "start_hour": None, "end_hour": None},
}
LEVEL_MIN_YEARS = {"entry": 0, "junior": 1, "experienced": 3, "senior": 6, "lead": 9}

# Reusable skills are deliberately broad; occupations reference these IDs rather
# than creating a new skill definition for every job.
SKILLS = {
    "communication", "customer_service", "digital_literacy", "numeracy",
    "recordkeeping", "teamwork", "problem_solving", "leadership",
    "safety_awareness", "driving", "technical_maintenance", "data_analysis",
    "clinical_care", "teaching", "legal_compliance", "financial_controls",
    "logistics", "food_safety", "construction_safety", "environmental_practice",
    "maritime_safety", "engineering", "cybersecurity", "research",
}
SECTORS = (
    ("GOV", "Government and public administration",
     ("Public administrator", "Policy officer", "Civil registry officer", "Town planner",
      "Procurement officer", "Revenue officer", "Public communications officer",
      "Regulatory inspector", "Diplomatic services officer", "Emergency management officer"),
     ("communication", "recordkeeping", "legal_compliance", "digital_literacy"),
     ("policy", "regulatory services", "public service")),
    ("HEA", "Healthcare and social care",
     ("General practitioner", "Registered nurse", "Midwife", "Pharmacist", "Dentist",
      "Medical laboratory scientist", "Radiographer", "Physiotherapist", "Social worker",
      "Care assistant"),
     ("communication", "clinical_care", "recordkeeping", "safety_awareness"),
     ("primary care", "acute care", "community care")),
    ("EDU", "Education and research",
     ("Primary school teacher", "Secondary school teacher", "Lecturer", "Research scientist",
      "Laboratory technician", "School administrator", "Librarian", "Vocational instructor",
      "Education counsellor", "Research assistant"),
     ("communication", "teaching", "research", "digital_literacy"),
     ("classroom practice", "curriculum and assessment", "student support")),
    ("MAR", "Maritime, port and shipping",
     ("Port operations officer", "Ship captain", "Deck officer", "Marine engineer",
      "Cargo surveyor", "Ship agent", "Stevedore", "Customs broker", "Vessel traffic operator",
      "Marine safety inspector"),
     ("maritime_safety", "logistics", "safety_awareness", "recordkeeping"),
     ("vessel operations", "cargo operations", "port compliance")),
    ("TRA", "Transport and logistics",
     ("Bus driver", "Taxi driver", "Truck driver", "Train operator", "Fleet manager",
      "Logistics coordinator", "Warehouse operative", "Dispatch controller",
      "Freight forwarder", "Vehicle mechanic"),
     ("driving", "logistics", "safety_awareness", "recordkeeping"),
     ("passenger transport", "freight movement", "fleet operations")),
    ("CON", "Construction and property",
     ("Architect", "Civil engineer", "Quantity surveyor", "Electrician", "Plumber",
      "Carpenter", "Mason", "Construction manager", "Building inspector", "Property manager"),
     ("construction_safety", "technical_maintenance", "problem_solving", "recordkeeping"),
     ("design and planning", "building services", "site delivery")),
    ("MFG", "Manufacturing and engineering",
     ("Mechanical engineer", "Electrical engineer", "Production supervisor", "Welder",
      "Machinist", "Quality assurance technician", "Industrial designer",
      "Maintenance technician", "Production operator", "Supply planner"),
     ("engineering", "technical_maintenance", "safety_awareness", "problem_solving"),
     ("production", "quality and testing", "maintenance")),
    ("UTL", "Energy, water and utilities",
     ("Power systems engineer", "Power plant operator", "Water treatment operator",
      "Water engineer", "Utility technician", "Renewable energy technician",
      "Grid control operator", "Wastewater technician", "Metering officer",
      "Utility safety inspector"),
     ("technical_maintenance", "safety_awareness", "engineering", "recordkeeping"),
     ("generation and treatment", "network operations", "inspection and compliance")),
    ("RET", "Retail, hospitality and personal services",
     ("Retail assistant", "Shop manager", "Cashier", "Chef", "Waiter",
      "Hotel receptionist", "Hotel manager", "Housekeeper", "Hairdresser",
      "Customer service adviser"),
     ("customer_service", "communication", "teamwork", "food_safety"),
     ("customer service", "store and venue operations", "hospitality")),
    ("PRO", "Finance, law and professional services",
     ("Accountant", "Banking officer", "Financial analyst", "Lawyer", "Paralegal",
      "Auditor", "Insurance officer", "Human resources officer", "Management consultant",
      "Company secretary"),
     ("financial_controls", "numeracy", "recordkeeping", "legal_compliance"),
     ("client advisory", "assurance and compliance", "operations")),
    ("TEC", "Technology, media and communications",
     ("Software developer", "Systems administrator", "Cybersecurity analyst",
      "Data analyst", "Telecommunications engineer", "Network technician",
      "Journalist", "Graphic designer", "Broadcast technician", "IT support specialist"),
     ("digital_literacy", "problem_solving", "data_analysis", "communication"),
     ("development and analysis", "infrastructure and security", "content and support")),
    ("FOD", "Food, agriculture and environmental services",
     ("Agricultural officer", "Farm manager", "Fisheries officer", "Food technologist",
      "Food safety inspector", "Environmental scientist", "Waste management officer",
      "Urban horticulturist", "Veterinary surgeon", "Environmental technician"),
     ("environmental_practice", "safety_awareness", "research", "recordkeeping"),
     ("production and husbandry", "inspection and assurance", "environmental management")),
)

@dataclass(frozen=True, slots=True)
class Occupation:
    occupation_id: str
    sector_id: str
    sector_name: str
    title: str
    specialisations: tuple[str, ...]
    minimum_skills: tuple[str, ...]
    career_levels: tuple[str, ...] = CAREER_LEVELS
    employer_types: tuple[str, ...] = ("business", "public_institution", "nonprofit")
    regulated: bool = False

    @property
    def required_qualification_refs(self) -> tuple[str, ...]:
        if not self.regulated:
            return ()
        return (f"SW-CANON-QUAL:{self.occupation_id}:CORE",)

def build_catalogue() -> tuple[Occupation, ...]:
    records = []
    for sector_id, sector_name, titles, skills, specialisations in SECTORS:
        for index, title in enumerate(titles, 1):
            records.append(Occupation(
                occupation_id=f"OCC-{sector_id}-{index:03d}",
                sector_id=sector_id, sector_name=sector_name, title=title,
                specialisations=specialisations, minimum_skills=skills,
                regulated=title in {
                    "General practitioner", "Registered nurse", "Midwife", "Pharmacist",
                    "Dentist", "Medical laboratory scientist", "Radiographer",
                    "Ship captain", "Deck officer", "Architect", "Civil engineer",
                    "Electrician", "Plumber", "Lawyer", "Veterinary surgeon",
                },
            ))
    return tuple(records)

OCCUPATIONS = build_catalogue()
OCCUPATION_BY_ID = {item.occupation_id: item for item in OCCUPATIONS}
if len(OCCUPATIONS) != 120 or len(OCCUPATION_BY_ID) != 120:
    raise RuntimeError("civilian occupation catalogue must contain 120 unique records")

@dataclass(frozen=True, slots=True)
class EmploymentAssignment:
    assignment_id: str
    person_ref: str                 # existing BP03 person ID
    employer_ref: str               # existing BP04 employer/business ID
    occupation_id: str
    specialisation: str
    career_level: str
    skill_ids: tuple[str, ...]
    qualification_refs: tuple[str, ...]
    schedule_template_id: str      # reusable BP33 pattern; not a BP37 event ID
    weekly_hours: float
    start_tick: int
    end_tick: int | None = None
    status: str = "active"

class AssignmentError(ValueError):
    pass

def create_assignment(*, assignment_id: str, person_ref: str, employer_ref: str,
                      occupation_id: str, specialisation: str, career_level: str,
                      skill_ids: Iterable[str], qualification_refs: Iterable[str],
                      schedule_template_id: str, weekly_hours: float, start_tick: int,
                      existing_assignments: Iterable[EmploymentAssignment] = (),
                      employer_type: str = "business",
                      employer_exists: bool = True,
                      required_qualification_refs: Iterable[str] = ()) -> EmploymentAssignment:
    """Validate a new civilian job without persisting or creating referenced entities."""
    required = {
        "assignment_id": assignment_id, "person_ref": person_ref,
        "employer_ref": employer_ref, "schedule_template_id": schedule_template_id,
    }
    if any(not isinstance(value, str) or not value.strip() for value in required.values()):
        raise AssignmentError("assignment, person, employer and schedule references are required")
    occupation = OCCUPATION_BY_ID.get(occupation_id)
    if occupation is None:
        raise AssignmentError("unknown occupation_id")
    if not employer_exists:
        raise AssignmentError("employer_ref must resolve to an existing BP04 employer")
    if employer_type not in occupation.employer_types:
        raise AssignmentError("employer type is not supported by this occupation")
    if specialisation not in occupation.specialisations:
        raise AssignmentError("specialisation is not valid for this occupation")
    if career_level not in occupation.career_levels:
        raise AssignmentError("invalid career level")
    if schedule_template_id not in SCHEDULE_TEMPLATES:
        raise AssignmentError("unknown work-pattern template")
    if type(start_tick) is not int or start_tick < 0:
        raise AssignmentError("start_tick must be a non-negative simulation tick")
    if not isinstance(weekly_hours, (int, float)) or not 0 < weekly_hours <= 80:
        raise AssignmentError("weekly_hours must be greater than 0 and no more than 80")
    skills = tuple(sorted(set(skill_ids)))
    if not set(skills).issubset(SKILLS):
        raise AssignmentError("unknown skill ID")
    missing_skills = set(occupation.minimum_skills) - set(skills)
    if missing_skills:
        raise AssignmentError("missing required skills: " + ", ".join(sorted(missing_skills)))
    qualifications = tuple(sorted(set(qualification_refs)))
    required_quals = set(required_qualification_refs)
    if occupation.regulated and not required_quals:
        raise AssignmentError("regulated occupation requires explicit qualification references")
    if not required_quals.issubset(qualifications):
        raise AssignmentError("required qualification reference is missing")
    candidate = EmploymentAssignment(
        assignment_id=assignment_id.strip(), person_ref=person_ref.strip(),
        employer_ref=employer_ref.strip(), occupation_id=occupation_id,
        specialisation=specialisation, career_level=career_level,
        skill_ids=skills, qualification_refs=qualifications,
        schedule_template_id=schedule_template_id, weekly_hours=float(weekly_hours),
        start_tick=start_tick,
    )
    for current in existing_assignments:
        if current.assignment_id == candidate.assignment_id:
            raise AssignmentError("assignment ID already exists")
    # A reusable work-pattern template is not a roster. Do not infer shift
    # conflicts from template equality; those require a future BP37 roster owner.
    return candidate

def close_assignment(assignment: EmploymentAssignment, *, end_tick: int) -> EmploymentAssignment:
    if assignment.status != "active":
        raise AssignmentError("only active assignments can be closed")
    if type(end_tick) is not int or end_tick <= assignment.start_tick:
        raise AssignmentError("end_tick must be after start_tick")
    from dataclasses import replace
    return replace(assignment, end_tick=end_tick, status="ended")
