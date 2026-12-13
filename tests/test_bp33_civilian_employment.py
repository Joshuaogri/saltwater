import unittest

from runtime.bp33_civilian_employment import (
    AssignmentError, OCCUPATIONS, OCCUPATION_BY_ID, SKILLS,
    create_assignment, close_assignment,
)


def test_catalogue_has_120_unique_occupations_across_12_sectors():
    assert len(OCCUPATIONS) == 120
    assert len(OCCUPATION_BY_ID) == 120
    assert len({item.sector_id for item in OCCUPATIONS}) == 12
    assert all(item.specialisations and item.minimum_skills for item in OCCUPATIONS)


def test_assignment_reuses_person_employer_and_work_pattern_template():
    occupation = OCCUPATION_BY_ID["OCC-RET-001"]
    assignment = create_assignment(
        assignment_id="JOB-001", person_ref="PERSON-001",
        employer_ref="BUSINESS-001", occupation_id=occupation.occupation_id,
        specialisation=occupation.specialisations[0], career_level="entry",
        skill_ids=occupation.minimum_skills, qualification_refs=(),
        schedule_template_id="standard_day", weekly_hours=40, start_tick=10,
    )
    assert assignment.person_ref == "PERSON-001"
    assert assignment.employer_ref == "BUSINESS-001"
    assert assignment.weekly_hours == 40


def test_regulated_occupation_requires_qualification_reference():
    occupation = OCCUPATION_BY_ID["OCC-HEA-001"]
    try:
        create_assignment(
            assignment_id="JOB-002", person_ref="PERSON-002",
            employer_ref="HOSPITAL-001", occupation_id=occupation.occupation_id,
            specialisation=occupation.specialisations[0], career_level="experienced",
            skill_ids=occupation.minimum_skills, qualification_refs=(),
            schedule_template_id="standard_day", weekly_hours=40, start_tick=1,
        )
    except AssignmentError as exc:
        assert "qualification" in str(exc)
    else:
        raise AssertionError("regulated occupation accepted without qualifications")


def test_missing_skill_is_rejected():
    occupation = OCCUPATION_BY_ID["OCC-TRA-001"]
    try:
        create_assignment(
            assignment_id="JOB-003", person_ref="PERSON-003",
            employer_ref="BUSINESS-003", occupation_id=occupation.occupation_id,
            specialisation=occupation.specialisations[0], career_level="entry",
            skill_ids=(), qualification_refs=(), schedule_template_id="standard_day",
            weekly_hours=20, start_tick=1,
        )
    except AssignmentError as exc:
        assert "missing required skills" in str(exc)
    else:
        raise AssertionError("assignment accepted without required skills")


def test_work_pattern_template_can_be_reused_without_claiming_roster_conflict():
    occupation = OCCUPATION_BY_ID["OCC-RET-001"]
    existing = create_assignment(
        assignment_id="JOB-004", person_ref="PERSON-004",
        employer_ref="BUSINESS-004", occupation_id=occupation.occupation_id,
        specialisation=occupation.specialisations[0], career_level="entry",
        skill_ids=occupation.minimum_skills, qualification_refs=(),
        schedule_template_id="standard_day", weekly_hours=20, start_tick=1,
    )
    second = create_assignment(
        assignment_id="JOB-005", person_ref="PERSON-004",
        employer_ref="BUSINESS-005", occupation_id=occupation.occupation_id,
        specialisation=occupation.specialisations[0], career_level="entry",
        skill_ids=occupation.minimum_skills, qualification_refs=(),
        schedule_template_id="standard_day", weekly_hours=10, start_tick=2,
        existing_assignments=(existing,),
    )
    assert second.schedule_template_id == "standard_day"


def test_unknown_work_pattern_template_is_rejected():
    occupation = OCCUPATION_BY_ID["OCC-RET-001"]
    try:
        create_assignment(
            assignment_id="JOB-005A", person_ref="PERSON-005",
            employer_ref="BUSINESS-005", occupation_id=occupation.occupation_id,
            specialisation=occupation.specialisations[0], career_level="entry",
            skill_ids=occupation.minimum_skills, qualification_refs=(),
            schedule_template_id="SCHEDULE-005", weekly_hours=10, start_tick=2,
        )
    except AssignmentError as exc:
        assert "work-pattern template" in str(exc)
    else:
        raise AssertionError("unknown work-pattern template accepted")

def test_assignment_can_be_closed_without_rewriting_history():
    occupation = OCCUPATION_BY_ID["OCC-RET-001"]
    assignment = create_assignment(
        assignment_id="JOB-006", person_ref="PERSON-006",
        employer_ref="BUSINESS-006", occupation_id=occupation.occupation_id,
        specialisation=occupation.specialisations[0], career_level="entry",
        skill_ids=occupation.minimum_skills, qualification_refs=(),
        schedule_template_id="standard_day", weekly_hours=10, start_tick=5,
    )
    ended = close_assignment(assignment, end_tick=25)
    assert assignment.status == "active"
    assert ended.status == "ended"
    assert ended.end_tick == 25


class CivilianEmploymentTests(unittest.TestCase):
    def test_catalogue_has_120_unique_occupations_across_12_sectors(self):
        test_catalogue_has_120_unique_occupations_across_12_sectors()

    def test_assignment_reuses_person_employer_and_work_pattern_template(self):
        test_assignment_reuses_person_employer_and_work_pattern_template()

    def test_regulated_occupation_requires_qualification_reference(self):
        test_regulated_occupation_requires_qualification_reference()

    def test_missing_skill_is_rejected(self):
        test_missing_skill_is_rejected()

    def test_work_pattern_template_can_be_reused_without_claiming_roster_conflict(self):
        test_work_pattern_template_can_be_reused_without_claiming_roster_conflict()

    def test_unknown_work_pattern_template_is_rejected(self):
        test_unknown_work_pattern_template_is_rejected()

    def test_assignment_can_be_closed_without_rewriting_history(self):
        test_assignment_can_be_closed_without_rewriting_history()
