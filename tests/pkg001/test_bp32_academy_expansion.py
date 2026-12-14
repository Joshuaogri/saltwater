import unittest

from runtime.bp32_academy_expansion import (
    SKILL_FAMILIES, SKILL_SCENARIOS, SKILL_BY_REF, SCENARIOS_BY_SKILL,
    FITNESS_PROGRAMMES, WEEKLY_TIMETABLE, GOVERNANCE_OFFICES, SKILL_COURSES,
    describe_skill, list_skill_families, list_skill_scenarios,
    fitness_catalogue, university_timetable, academy_governance,
    describe_skill_course, SKILL_COURSE_GUIDES,
)
from runtime.player_commands import parse_player_command
from runtime.bp32_academy_programmes import COURSE_BY_REF, COURSES
from runtime.kernel import RuntimeKernel, Lifecycle
from runtime.kernel import InMemoryRuntimeStore
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP32AcademyExpansionTests(unittest.TestCase):
    def test_two_hundred_populated_skill_families_and_two_thousand_scenarios(self):
        self.assertEqual(len(SKILL_FAMILIES), 200)
        self.assertEqual(len({x.skill_ref for x in SKILL_FAMILIES}), 200)
        self.assertEqual(len(SKILL_SCENARIOS), 2000)
        for family in SKILL_FAMILIES:
            self.assertTrue(family.purpose)
            self.assertGreaterEqual(len(family.topics), 5)
            self.assertTrue(family.practical_focus)
            self.assertTrue(family.assessment)
            self.assertEqual(len(SCENARIOS_BY_SKILL[family.skill_ref]), 10)

    def test_intelligence_college_is_advanced_and_analytical(self):
        intelligence = [x for x in SKILL_FAMILIES if x.cadre == "INTELLIGENCE"]
        self.assertEqual(len(intelligence), 20)
        text = describe_skill("SK-INTEL_ANALYSIS-10")
        self.assertIn("Strategic Intelligence Assessment", text)
        self.assertIn("uncertainty", text.lower())
        self.assertIn("capstone", list_skill_scenarios("SK-INTEL_GOVERNANCE-10").lower())

    def test_physical_education_has_varied_gamified_programmes(self):
        text = fitness_catalogue().lower()
        for term in ("jogging", "swimming", "gym", "jump", "obstacle", "recovery", "badges", "npc"):
            self.assertIn(term, text)
        self.assertGreaterEqual(len(FITNESS_PROGRAMMES), 10)

    def test_fitness_sessions_award_xp_points_personal_bests_and_badges(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        interface = PlayerCommandInterface(kernel, PlayerProfile("fitness-player", "Player"))
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertTrue(interface.execute("start").ok)
        first = interface.execute("academy fitness-session RECRUIT-1 FIT-JOG 80")
        self.assertTrue(first.ok, first.message)
        self.assertIn("XP earned: 16", first.message)
        self.assertIn("Badge: FOUNDATION", first.message)
        interface.execute("academy fitness-session RECRUIT-1 FIT-JOG 75")
        third = interface.execute("academy fitness-session RECRUIT-1 FIT-JOG 90")
        self.assertIn("SESSION 3", third.message)
        self.assertIn("Badge: BRONZE", third.message)
        self.assertIn("Personal best: 90", third.message)

    def test_university_timetable_and_academic_bureaucracy_are_populated(self):
        timetable = university_timetable()
        for day in ("MON", "TUE", "WED", "THU", "FRI", "SAT"):
            self.assertIn(day, timetable)
        self.assertGreaterEqual(len(WEEKLY_TIMETABLE), 25)
        governance = academy_governance()
        for office in ("Commandant", "Registrar", "Dean of Intelligence", "Faculty Board", "Examination Board"):
            self.assertIn(office, governance)
        self.assertGreaterEqual(len(GOVERNANCE_OFFICES), 12)

    def test_browse_outputs_are_not_empty(self):
        self.assertIn("SK-RECRUIT-01", list_skill_families("RECRUIT"))
        self.assertIn("Curriculum:", describe_skill("SK-FITNESS-04"))
        self.assertIn("Faculty Capstone", list_skill_scenarios("SK-INTEL_ANALYSIS-10"))

    def test_all_skill_courses_have_four_module_level_syllabi(self):
        self.assertEqual(len(SKILL_COURSE_GUIDES), 1000)
        detail = describe_skill_course("SKILL-SK-INTEL_ANALYSIS-10-L5")
        self.assertIn("Leadership capstone", detail)
        self.assertIn("Final assessment:", detail)
        self.assertEqual(len(SKILL_COURSE_GUIDES["SKILL-SK-INTEL_ANALYSIS-10-L5"].modules), 4)

    def test_skill_courses_use_shared_bp32_enrolment_and_exact_prerequisites(self):
        self.assertEqual(len(SKILL_COURSES), 1000)
        self.assertGreaterEqual(len(COURSES), 1210)
        level_one = "SKILL-SK-INTEL_ANALYSIS-01-L1"
        level_two = "SKILL-SK-INTEL_ANALYSIS-01-L2"
        self.assertIn(level_one, COURSE_BY_REF)
        self.assertIn(level_two, COURSE_BY_REF)
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        interface = PlayerCommandInterface(kernel, PlayerProfile("academy-player", "Player"))
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertTrue(interface.execute("start").ok)
        self.assertIn("Module 1:", interface.execute(f"academy course {level_one}").message)
        self.assertIn("Skill courses: 1000", interface.execute("academy curriculum").message)
        self.assertTrue(interface.execute(
            "academy eligibility ANALYST-1 30 4 INTELLIGENCE NPC-ACADEMY-BOARD"
        ).ok)
        self.assertFalse(interface.execute(
            f"academy enrol INTEL-L2 ANALYST-1 {level_two}"
        ).ok)
        self.assertTrue(interface.execute(
            f"academy enrol INTEL-L1 ANALYST-1 {level_one}"
        ).ok)
        for command in (
            'training attendance INTEL-L1 SESSION-1 ATTENDED "Attended foundation class"',
            'training complete INTEL-L1 NPC-ACADEMY-COMPLETION "Completed foundation class"',
            'training assess INTEL-L1 EXAM-1 PASS EVIDENCE-1 NPC-INSTRUCTOR-01 "Passed foundation assessment"',
            'training award INTEL-L1 AWARD-1 NPC-ACADEMY-BOARD NPC-REGISTRAR - "Foundation qualification awarded"',
        ):
            result = interface.execute(command)
            self.assertTrue(result.ok, result.message)
        advanced = interface.execute(f"academy enrol INTEL-L2 ANALYST-1 {level_two}")
        self.assertTrue(advanced.ok, advanced.message)

    def test_context_aware_instructor_uses_student_profile_and_activity_knowledge(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        interface = PlayerCommandInterface(kernel, PlayerProfile("instructor-player", "Player"))
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertTrue(interface.execute("start").ok)
        patrol = interface.execute('academy instructor RECRUIT-1 "field patrol" "How should I approach this patrol exercise?"')
        self.assertTrue(patrol.ok, patrol.message)
        self.assertIn("Student: RECRUIT-1", patrol.message)
        self.assertIn("Your question was:", patrol.message)
        self.assertIn("patrol", patrol.message.lower())
        swimming = interface.execute('academy instructor RECRUIT-1 swimming "I need help with confidence in the pool."')
        self.assertTrue(swimming.ok, swimming.message)
        self.assertIn("Student: RECRUIT-1", swimming.message)
        self.assertIn("swimming", swimming.message.lower())

    def test_instructor_and_graduation_summary_commands_parse(self):
        for command in (
            'academy instructor RECRUIT-1 "field patrol" "What should I focus on?"',
            "academy graduation-summary COHORT-1",
        ):
            self.assertTrue(parse_player_command(command).ok, command)

    def test_new_player_commands_parse(self):
        for command in (
            "academy skills",
            "academy skills INTEL_ANALYSIS",
            "academy skill SK-INTEL_ANALYSIS-10",
            "academy skill-scenarios SK-FITNESS-01",
            "academy fitness",
            "academy fitness-session RECRUIT-1 FIT-JOG 90",
            "academy university-timetable",
            "academy governance",
        ):
            self.assertTrue(parse_player_command(command).ok, command)


if __name__ == "__main__":
    unittest.main()
