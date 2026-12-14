from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


class BP03OwnerBoundaryContracts(unittest.TestCase):
    def test_roster_attendance_and_person_movement_remain_separate(self):
        bp03_routines = read("db/proposals/0037_bp03_person_routines_and_movement.sql")
        bp08_attendance = read("db/proposals/0130_bp08_bp33_roster_attendance_evidence.sql")
        bp08_completed = read("db/proposals/0131_bp08_completed_shift_attendance_reconciliation.sql")
        bp03_movement_test = read("tests/pkg001/bp03_person_routines_movement_acceptance.sql")

        for field in ("attendance_evidence_state", "attendance_status",
                      "attendance_verification_status", "attendance_ref"):
            self.assertIn(field, bp08_attendance)
        for field in ("actual_start_tick", "actual_end_tick", "verified_absent",
                      "reported_unverified", "disputed", "person_id"):
            self.assertIn(field, bp08_completed)
        self.assertIn("movement_kind", bp03_routines)
        self.assertIn("'observed'", bp03_routines)
        self.assertIn("observed", bp03_movement_test)
        self.assertNotIn("attendance_status", bp03_routines)
        self.assertNotIn("attendance_verification_status", bp03_routines)

    def test_cross_domain_references_resolve_to_one_canonical_person_id(self):
        residence = read("db/proposals/0034_bp03_person_residence.sql")
        household = read("db/proposals/0035_bp03_household_membership.sql")
        personnel = read("db/proposals/0024_bp06_personnel_service_records.sql")
        case_caller = read("db/proposals/0227_bp11_bp03_person_caller_reference.sql")
        attendance = read("db/proposals/0131_bp08_completed_shift_attendance_reconciliation.sql")

        self.assertIn("REFERENCES sw_people.person(person_id)", residence)
        self.assertIn("REFERENCES sw_people.person(person_id)", household)
        self.assertIn("SELECT p.person_id INTO v_person_id", personnel)
        self.assertIn("caller_person_id integer", case_caller)
        self.assertIn("REFERENCES sw_people.person(person_id)", case_caller)
        self.assertIn("attendance.person_id", attendance)

    def test_police_training_credential_remains_bp32_owned(self):
        bp03_claims = read("db/proposals/0039_bp03_person_attribute_claims.sql")
        bp03_test = read("tests/pkg001/bp03_person_attribute_claims_acceptance.sql")
        bp32_award = read("db/proposals/0146_bp32_controlled_qualification_definition_and_award.sql")
        bp32_binding = read("db/proposals/0147_bp32_exact_award_to_bp06_binding.sql")
        bp06_personnel = read("db/proposals/0024_bp06_personnel_service_records.sql")

        self.assertIn("bp32_credential_ref", bp03_test)
        self.assertIn("qualification_award", bp32_award)
        self.assertIn("personnel_id", bp32_award)
        self.assertIn("qualification_award", bp32_binding)
        self.assertIn("personnel_id", bp32_binding)
        self.assertIn("person_id", bp06_personnel)
        self.assertNotIn("CREATE TABLE sw_people.police_training_course", bp03_claims)
        self.assertNotIn("CREATE TABLE sw_people.police_qualification_award", bp03_claims)


if __name__ == "__main__":
    unittest.main()
