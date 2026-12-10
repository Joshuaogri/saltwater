import unittest

from runtime.bp32_academy_programmes import (
    COURSES, CADRES, MANDATORY_REQUIREMENTS, RANGE_EXERCISES, DRONE_EXERCISES,
    courses_for, describe_course, academy_catalogue_summary,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP32AcademyProgrammeCatalogueTests(unittest.TestCase):
    def test_extensive_course_catalogue_and_cadres_exist(self):
        self.assertGreaterEqual(len(COURSES), 150)
        self.assertGreaterEqual(len(CADRES), 14)
        self.assertTrue(any(x.mandatory for x in COURSES))
        self.assertTrue(any(not x.mandatory for x in COURSES))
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

    def test_new_academy_command_grammar(self):
        valid = (
            "academy curriculum", "academy courses", "academy courses AVIATION",
            "academy course AVIATION-003", "academy cadres", "academy mandatory",
            "academy practicals", "academy practicals DRONE_SIMULATOR",
            'academy exercise RANGE RANGE-001 80 "Simulator attempt"',
        )
        for command in valid:
            self.assertTrue(parse_player_command(command).ok, command)
        for command in ("academy course", "academy exercise DRONE DRONE-001 101 notes",
                        "academy recruit-month COHORT-1 7"):
            self.assertFalse(parse_player_command(command).ok, command)


if __name__ == "__main__":
    unittest.main()
