import unittest

from runtime.bp32_academy_expansion import (
    SKILL_FAMILIES, SKILL_SCENARIOS, SKILL_BY_REF, SCENARIOS_BY_SKILL,
    FITNESS_PROGRAMMES, WEEKLY_TIMETABLE, GOVERNANCE_OFFICES,
    describe_skill, list_skill_families, list_skill_scenarios,
    fitness_catalogue, university_timetable, academy_governance,
)
from runtime.player_commands import parse_player_command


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
        self.assertIn("Core curriculum", describe_skill("SK-FITNESS-04"))
        self.assertIn("Faculty Capstone", list_skill_scenarios("SK-INTEL_ANALYSIS-10"))

    def test_new_player_commands_parse(self):
        for command in (
            "academy skills",
            "academy skills INTEL_ANALYSIS",
            "academy skill SK-INTEL_ANALYSIS-10",
            "academy skill-scenarios SK-FITNESS-01",
            "academy fitness",
            "academy university-timetable",
            "academy governance",
        ):
            self.assertTrue(parse_player_command(command).ok, command)


if __name__ == "__main__":
    unittest.main()
