"""Fourteen scenario checks mapped to the ten official BP32-AT criteria; no extra criteria."""

import unittest

from runtime.bp32_academy_programmes import (
    COURSES, CADRES, MANDATORY_REQUIREMENTS, RANGE_EXERCISES, DRONE_EXERCISES,
    COURSE_BY_REF, obligations_for_person, create_honours_referral,
    assess_honours_referral, issue_honours,
)
from runtime.bp32_recruit_school import REQUIRED_RECRUIT_MODULES, create_recruit_cohort, graduate_recruit
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel


class BP32FormalAcceptanceTests(unittest.TestCase):
    def setUp(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.ui = PlayerCommandInterface(kernel, PlayerProfile("player-1", "Saltwater Player"))
        self.ui.set_bp42_authorizer(lambda action, resource, purpose: True)
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertTrue(self.ui.execute("start").ok)

    def test_scenario01_academy_institution_and_fourteen_schools(self):
        self.assertIn("SALTWATER POLICE ACADEMY", self.ui.execute("academy").message)
        self.assertEqual(len(__import__("runtime.bp32_academy", fromlist=["SCHOOLS"]).SCHOOLS), 14)

    def test_scenario02_recruit_intake_creates_mandatory_plan(self):
        self.assertTrue(self.ui.execute("academy eligibility PERSON-A 25 0 RECRUIT BP30-ACADEMY-BOARD").ok)
        result = self.ui.execute("academy recruit-start C-A PERSON-A")
        self.assertTrue(result.ok, result.message)
        self.assertEqual(len(REQUIRED_RECRUIT_MODULES), 24)
        self.assertIn("0/24", result.message)

    def test_scenario03_recruit_graduation_requires_year_and_practicals(self):
        cohort = create_recruit_cohort("C-B", "PERSON-B")
        with self.assertRaisesRegex(ValueError, "graduation blocked"):
            graduate_recruit(cohort, {}, "ACADEMY-AUTH", "Premature attempt")
        self.assertEqual(cohort.academy_months, 0)
        self.assertEqual(cohort.field_months, 0)

    def test_scenario04_shared_course_engine_enrols_catalogue_course(self):
        self.assertTrue(self.ui.execute("academy eligibility PERSON-1 30 5 CONSTABLE BP30-ACADEMY-BOARD").ok)
        result = self.ui.execute("academy enrol AC-1 PERSON-1 GENERAL-001")
        self.assertTrue(result.ok, result.message)
        self.assertIn("AC-1", self.ui.execute("training list").message)

    def test_scenario05_mandatory_learning_includes_chief(self):
        records = obligations_for_person("CHIEF-1", "CHIEF")
        self.assertIn("M-CHIEF", {x.requirement_ref for x in records})
        self.assertTrue(any(x.audience == "ALL_RANKS" for x in MANDATORY_REQUIREMENTS))

    def test_scenario06_supervisory_and_command_programmes(self):
        self.assertTrue(self.ui.execute("academy courses SUPERVISORY").ok)
        self.assertTrue(self.ui.execute("academy courses COMMAND").ok)
        self.assertIn("Leadership", self.ui.execute("academy course SUPERVISORY-015").message)

    def test_scenario07_intelligence_college_has_five_levels(self):
        course = COURSE_BY_REF["INTELLIGENCE-015"]
        self.assertEqual(course.level, 5)
        self.assertIn("Intelligence College", self.ui.execute("academy school INTELLIGENCE").message)

    def test_scenario08_specialist_schools_are_catalogued(self):
        for school in ("INVESTIGATIONS", "FORENSIC", "TRAFFIC", "PUBLIC-ORDER", "SPECIALIST-OPS"):
            self.assertTrue(self.ui.execute(f"academy courses {school}").ok)

    def test_scenario09_aviation_pathway_and_flight_school(self):
        self.assertEqual(COURSE_BY_REF["AVIATION-015"].level, 5)
        self.assertIn("AVIATION-015", self.ui.execute("academy course AVIATION-015").message)

    def test_scenario10_advanced_elective_credits_are_catalogued(self):
        self.assertTrue(any(not x.mandatory for x in COURSES))
        self.assertTrue(any(x.credits > 0 for x in COURSES))

    def test_scenario11_operation_linked_honours_referral(self):
        result = self.ui.execute(
            'academy honours-refer H-11 OP-11 PERSON-11 MERIT "Recorded individual contribution"'
        )
        self.assertTrue(result.ok, result.message)
        self.assertIn("REFERRED", self.ui.execute("academy honours-show H-11").message)

    def test_scenario12_individual_contribution_assessment_can_reject(self):
        referral = create_honours_referral("H-12", "OP-12", "PERSON-12", "BRAVERY", "Nomination")
        assessed = assess_honours_referral(referral, 60, 95, "ASSESSOR-12", "Insufficient contribution")
        self.assertEqual(assessed.status, "NOT_RECOMMENDED")
        with self.assertRaisesRegex(ValueError, "individually recommended"):
            issue_honours(assessed, "BOARD", "Citation", "Issue")

    def test_scenario13_authorised_award_records_individual_notification(self):
        self.assertTrue(self.ui.execute(
            'academy honours-refer H-13 OP-13 PERSON-13 COMMENDATION "Individual action"'
        ).ok)
        self.assertTrue(self.ui.execute(
            'academy honours-assess H-13 90 90 NPC-ASSESSOR "Verified contribution"'
        ).ok)
        issued = self.ui.execute(
            'academy honours-issue H-13 HONOURS-BOARD "For individual service during OP-13" "Board approval"'
        )
        self.assertTrue(issued.ok, issued.message)
        self.assertIn("DECORATION ISSUED", self.ui.execute("academy notifications PERSON-13").message)

    def test_scenario14_npc_director_operates_staff_timetable_and_cycles(self):
        self.assertIn("NPC-ACADEMY-COMMANDANT", self.ui.execute("academy staff").message)
        self.assertIn("NPC-INSTRUCTOR", self.ui.execute("academy timetable GENERAL").message)
        cycle = self.ui.execute("academy npc-cycle 9")
        self.assertTrue(cycle.ok, cycle.message)
        self.assertIn("NPC learners active: 13", cycle.message)
        self.assertIn("NPC learner records advanced: 13", cycle.message)
        self.assertIn("NPC-ACADEMY-RECRUIT-001", self.ui.execute("training list").message)
        self.assertEqual(cycle.message, self.ui.execute("academy npc-cycle 9").message)

    def test_practical_catalogues_have_two_hundred_simulator_scenarios(self):
        self.assertEqual(len(RANGE_EXERCISES), 100)
        self.assertEqual(len(DRONE_EXERCISES), 100)
        self.assertGreaterEqual(len(CADRES), 15)


if __name__ == "__main__":
    unittest.main()
