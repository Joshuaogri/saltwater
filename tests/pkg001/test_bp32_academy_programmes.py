import unittest

from runtime.bp32_academy_programmes import (
    COURSES, CADRES, MANDATORY_REQUIREMENTS, RANGE_EXERCISES, DRONE_EXERCISES,
    courses_for, describe_course, academy_catalogue_summary, obligations_for_person,
    obligation_status, book_obligation, assess_obligation, create_honours_referral,
    assess_honours_referral, issue_honours,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP32AcademyProgrammeCatalogueTests(unittest.TestCase):
    def test_extensive_course_catalogue_and_cadres_exist(self):
        self.assertEqual(len(COURSES), 210)
        self.assertEqual(len(CADRES), 15)
        self.assertTrue(any(x.mandatory for x in COURSES))
        self.assertTrue(any(not x.mandatory for x in COURSES))
        self.assertEqual({x.level for x in COURSES}, {1, 2, 3, 4, 5})
        self.assertGreaterEqual(len({x.category for x in COURSES}), 5)
        self.assertEqual(len({x.course_ref for x in COURSES}), len(COURSES))

    def test_course_metadata_has_levels_delivery_and_assessment(self):
        course = COURSES[0]
        self.assertIn(course.level, {1, 2, 3, 4, 5})
        self.assertTrue(course.delivery)
        self.assertTrue(course.assessment)
        self.assertIn(course.course_ref, describe_course(course.course_ref))

    def test_mandatory_requirements_cover_every_rank_and_executive(self):
        self.assertGreaterEqual(len(MANDATORY_REQUIREMENTS), 8)
        self.assertTrue(any(x.audience == "ALL_RANKS" for x in MANDATORY_REQUIREMENTS))
        self.assertTrue(any(x.audience == "CHIEF_AND_EXECUTIVE" for x in MANDATORY_REQUIREMENTS))

    def test_range_and_drone_have_one_hundred_simulator_scenarios_each(self):
        self.assertEqual(len(RANGE_EXERCISES), 100)
        self.assertEqual(len(DRONE_EXERCISES), 100)
        self.assertEqual(len({x.exercise_ref for x in RANGE_EXERCISES + DRONE_EXERCISES}), 200)

    def test_mandatory_obligations_due_overdue_remedial_and_renewal(self):
        chief = obligations_for_person("CHIEF-1", "CHIEF", 1)
        refs = {x.requirement_ref for x in chief}
        self.assertIn("M-LEGAL", refs)
        self.assertIn("M-CHIEF", refs)
        legal = next(x for x in chief if x.requirement_ref == "M-LEGAL")
        self.assertEqual(obligation_status(legal, 12), "DUE")
        self.assertEqual(obligation_status(legal, 13), "OVERDUE")
        booked = book_obligation(legal, 13)
        self.assertEqual(obligation_status(booked, 13), "BOOKED")
        failed = assess_obligation(booked, "FAIL", 13)
        self.assertEqual(failed.status, "REMEDIAL_REQUIRED")
        passed = assess_obligation(failed, "PASS", 14)
        self.assertEqual(passed.status, "RENEWED")
        self.assertEqual(passed.due_month, 26)

    def test_honours_requires_individual_assessment_and_authorised_issue(self):
        referral = create_honours_referral("HON-1", "OP-1", "PERSON-1", "BRAVERY", "Individual contribution")
        rejected = assess_honours_referral(referral, 65, 95, "ASSESSOR-1", "Contribution did not meet standard")
        self.assertEqual(rejected.status, "NOT_RECOMMENDED")
        with self.assertRaisesRegex(ValueError, "individually recommended"):
            issue_honours(rejected, "AUTH-1", "Citation", "Issue award")
        recommended = assess_honours_referral(referral, 90, 88, "ASSESSOR-1", "Exceptional individual contribution")
        issued = issue_honours(recommended, "HONOURS-BOARD", "For exceptional service during OP-1", "Approved by panel")
        self.assertEqual(issued.status, "ISSUED")
        self.assertEqual(issued.person_ref, "PERSON-1")

    def test_filters_and_summary_are_useful(self):
        self.assertTrue(courses_for(school_ref="AVIATION"))
        self.assertTrue(courses_for(category="MANDATORY_RECURRENT"))
        summary = academy_catalogue_summary()
        self.assertIn("100", summary)
        self.assertIn("Drone simulator", summary)


class BP32AcademyProgrammePlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_player_can_browse_curriculum_cadres_and_practicals(self):
        self.assertIn("Courses:", self.interface.execute("academy curriculum").message)
        self.assertIn("AVIATION-001", self.interface.execute("academy courses AVIATION").message)
        self.assertIn("Aviation Cadre", self.interface.execute("academy cadres").message)
        self.assertIn("NPC-ACADEMY-COMMANDANT", self.interface.execute("academy staff").message)
        self.assertIn("AVIATION-001", self.interface.execute("academy timetable AVIATION").message)
        first_cycle = self.interface.execute("academy npc-cycle 1")
        self.assertTrue(first_cycle.ok, first_cycle.message)
        self.assertIn("Remedial / rebook: 1", first_cycle.message)
        first_records = self.interface.execute("training list").message
        self.assertIn("NPC-ACADEMY-INVESTIGATOR-001-INVESTIGATIONS-001-C1-A1", first_records)
        self.assertIn("FAILED", first_records)
        second_cycle = self.interface.execute("academy npc-cycle 2")
        self.assertTrue(second_cycle.ok, second_cycle.message)
        second_records = self.interface.execute("training list").message
        self.assertIn("NPC-ACADEMY-INVESTIGATOR-001-INVESTIGATIONS-001-C1-A2", second_records)
        self.assertIn("QUALIFIED", second_records)
        npc_cycle = self.interface.execute("academy npc-cycle 3")
        self.assertTrue(npc_cycle.ok, npc_cycle.message)
        self.assertIn("NPC learners active: 13", npc_cycle.message)
        self.assertIn("NPC learner records advanced: 13", npc_cycle.message)
        self.assertIn("NPC-ACADEMY-RECRUIT-001", self.interface.execute("training list").message)
        self.assertEqual(npc_cycle.message, self.interface.execute("academy npc-cycle 3").message)
        self.assertIn("M-CHIEF", self.interface.execute("academy mandatory").message)
        self.assertIn("DRONE-100", self.interface.execute("academy practicals DRONE_SIMULATOR").message)
        self.assertIn("RANGE-100", self.interface.execute("academy practicals RANGE_SIMULATOR").message)
        self.assertIn("Level", self.interface.execute("academy course AVIATION-003").message)

    def test_simulator_exercise_records_assessment_and_feedback(self):
        result = self.interface.execute(
            'academy exercise DRONE DRONE-001 86 "Good observation and safe simulator decisions"'
        )
        self.assertTrue(result.ok, result.message)
        self.assertIn("PASS", result.message)
        repeated = self.interface.execute(
            'academy exercise DRONE DRONE-001 90 "Duplicate attempt"'
        )
        self.assertFalse(repeated.ok)

    def test_catalogue_course_uses_shared_training_engine_and_earns_credits(self):
        self.assertTrue(self.interface.execute("academy eligibility PERSON-1 28 4 AVIATION NPC-AVIATION-BOARD").ok)\n        blocked = self.interface.execute("academy enrol AVI-ADV-1 PERSON-1 AVIATION-004")
        self.assertFalse(blocked.ok)
        self.assertIn("Pathway prerequisite", blocked.message)
        enrolled = self.interface.execute("academy enrol AVI-REC-1 PERSON-1 AVIATION-003")
        self.assertTrue(enrolled.ok, enrolled.message)
        self.assertTrue(self.interface.execute(
            'training attendance AVI-REC-1 SESSION-1 ATTENDED "Attended flight theory class"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training complete AVI-REC-1 ACADEMY-COMPLETION "Instructor confirms completion"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training assess AVI-REC-1 EXAM-1 PASS EVIDENCE-1 NPC-FLIGHT-EXAMINER "Passed examination"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training award AVI-REC-1 QUAL-AWARD-1 ACADEMY-BOARD NPC-REGISTRAR - "Qualification approved"'
        ).ok)
        credit = self.interface.execute("academy credit AVI-REC-1")
        self.assertTrue(credit.ok, credit.message)
        self.assertIn("credits", credit.message)
        transcript = self.interface.execute("academy transcript PERSON-1")
        self.assertIn("AVIATION-003", transcript.message)
        pathway = self.interface.execute("academy pathway PERSON-1 AVIATION")
        self.assertIn("Level 2 (Practitioner) | UNLOCKED", pathway.message)
        advanced = self.interface.execute("academy enrol AVI-ADV-1 PERSON-1 AVIATION-004")
        self.assertTrue(advanced.ok, advanced.message)
        duplicate = self.interface.execute("academy credit AVI-REC-1")
        self.assertFalse(duplicate.ok)

    def test_player_can_run_mandatory_training_and_honours_workflows(self):
        created = self.interface.execute("academy obligations CHIEF-1 CHIEF")
        self.assertTrue(created.ok, created.message)
        self.assertIn("M-CHIEF", created.message)
        self.assertTrue(self.interface.execute("academy calendar 14").ok)
        overdue = self.interface.execute("academy obligation-show CHIEF-1")
        self.assertIn("OVERDUE", overdue.message)
        self.assertTrue(self.interface.execute("academy obligation-book CHIEF-1 M-LEGAL").ok)
        self.assertIn("RENEWED", self.interface.execute(
            "academy obligation-result CHIEF-1 M-LEGAL PASS"
        ).message)
        self.assertTrue(self.interface.execute(
            'academy honours-refer HON-1 OP-1 PERSON-1 BRAVERY "Documented individual contribution"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'academy honours-assess HON-1 90 92 NPC-HONOURS-ASSESSOR "Exceptional contribution"'
        ).ok)
        issued = self.interface.execute(
            'academy honours-issue HON-1 HONOURS-BOARD "For exceptional individual contribution during OP-1" "Approved medal issue"'
        )
        self.assertTrue(issued.ok, issued.message)
        self.assertIn("ISSUED", issued.message)
        notification = self.interface.execute("academy notifications PERSON-1")
        self.assertIn("DECORATION ISSUED", notification.message)

    def test_new_academy_command_grammar(self):
        valid = (
            "academy curriculum", "academy courses", "academy courses AVIATION",
            "academy course AVIATION-003", "academy enrol REC-1 PERSON-1 AVIATION-003", "academy cadres",
            "academy staff", "academy timetable AVIATION", "academy pathway PERSON-1 AVIATION", "academy npc-cycle 3", "academy mandatory",
            "academy practicals", "academy practicals DRONE_SIMULATOR",
            'academy exercise RANGE RANGE-001 80 "Simulator attempt"',
            "academy calendar 12", "academy obligations PERSON-1 CHIEF",\n            "academy eligibility PERSON-1 28 4 AVIATION NPC-AVIATION-BOARD",
            "academy obligation-show PERSON-1", "academy obligation-book PERSON-1 M-LEGAL",
            "academy obligation-result PERSON-1 M-LEGAL PASS", "academy credit RECORD-1",
            "academy transcript PERSON-1", "academy notifications PERSON-1",
            'academy honours-refer HON-1 OP-1 PERSON-1 MERIT "Reason"',
            "academy honours-show HON-1",
            'academy honours-assess HON-1 80 85 NPC-ASSESSOR "Notes"',
            'academy honours-issue HON-1 AUTH "Citation" "Reason"',
        )
        for command in valid:
            self.assertTrue(parse_player_command(command).ok, command)
        for command in ("academy course", "academy exercise DRONE DRONE-001 101 notes",
                        "academy recruit-month COHORT-1 7"):
            self.assertFalse(parse_player_command(command).ok, command)


if __name__ == "__main__":
    unittest.main()
