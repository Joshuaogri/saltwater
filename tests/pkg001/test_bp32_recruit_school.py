import unittest

from runtime.bp32_recruit_school import (REQUIRED_RECRUIT_MODULES, REQUIRED_PRACTICALS, create_recruit_cohort, graduate_recruit, advance_recruit_month, record_recruit_practical)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP32RecruitSchoolTests(unittest.TestCase):
    def test_cohort_has_twenty_four_mandatory_modules(self):
        cohort = create_recruit_cohort("COHORT-1", "PERSON-1")
        self.assertEqual(len(cohort.module_record_ids), 24)
        self.assertEqual(len(REQUIRED_RECRUIT_MODULES), 24)
        self.assertEqual(cohort.status, "ACADEMY_TRAINING")

    def test_graduation_is_blocked_until_every_module_is_passed(self):
        cohort = create_recruit_cohort("COHORT-1", "PERSON-1")
        with self.assertRaisesRegex(ValueError, "graduation blocked"):
            graduate_recruit(cohort, {}, "ACADEMY-AUTH", "Attempt early graduation")
        self.assertEqual(advance_recruit_month(cohort, 6).academy_months, 6)
        self.assertEqual(advance_recruit_month(advance_recruit_month(cohort, 6), 6).field_months, 6)


class BP32RecruitSchoolPlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_recruit_plan_requires_all_eight_passes_before_graduation(self):
        self.assertTrue(self.interface.execute("academy eligibility PERSON-1 25 0 RECRUIT BP30-ACADEMY-BOARD").ok)
        started = self.interface.execute("academy recruit-start COHORT-1 PERSON-1")
        self.assertTrue(started.ok, started.message)
        self.assertIn("0/24", started.message)
        self.assertIn("Month 01 | ACADEMY", started.message)
        self.assertIn("Month 12 | FIELD", started.message)

        blocked = self.interface.execute(
            'academy recruit-graduate COHORT-1 ACADEMY-AUTH "Graduate recruit"'
        )
        self.assertFalse(blocked.ok)
        self.assertIn("graduation blocked", blocked.message)

        for module in REQUIRED_RECRUIT_MODULES:
            record_id = f"COHORT-1-{module.module_ref}"
            self.assertTrue(self.interface.execute(
                f'training attendance {record_id} SESSION-{module.module_ref} ATTENDED "Recruit attends required module"'
            ).ok)
            self.assertTrue(self.interface.execute(
                f'training complete {record_id} COMPLETION-AUTH "Instructor confirms module completion"'
            ).ok)
            assessed = self.interface.execute(
                f'training assess {record_id} ASSESS-{module.module_ref} PASS EVIDENCE-{module.module_ref} NPC-ASSESSOR "Recruit passes module assessment"'
            )
            self.assertTrue(assessed.ok, assessed.message)

        progress = self.interface.execute("academy recruit-show COHORT-1")
        self.assertTrue(progress.ok, progress.message)
        self.assertIn("24/24", progress.message)
        blocked_for_time = self.interface.execute(
            'academy recruit-graduate COHORT-1 ACADEMY-AUTH "Try before field training"'
        )
        self.assertFalse(blocked_for_time.ok)
        self.assertIn("6 Academy months and 6 field months", blocked_for_time.message)
        self.assertTrue(self.interface.execute("academy recruit-month COHORT-1 6").ok)
        self.assertTrue(self.interface.execute("academy recruit-month COHORT-1 6").ok)
        for category in REQUIRED_PRACTICALS:
            result = self.interface.execute(
                f'academy recruit-practical COHORT-1 {category} 82 NPC-INSTRUCTOR "Passed supervised recruit practical"'
            )
            self.assertTrue(result.ok, result.message)
        graduated = self.interface.execute(
            'academy recruit-graduate COHORT-1 ACADEMY-AUTH "All twelve months and assessments passed"'
        )
        self.assertTrue(graduated.ok, graduated.message)
        self.assertIn("GRADUATED", graduated.message)
        self.assertIn("ACADEMY-AUTH", graduated.message)
        self.assertIn("BP07-HANDOFF-COHORT-1", graduated.message)
        self.assertIn("READY FOR BP07", graduated.message)

    def test_recruit_command_grammar(self):
        valid = (
            "academy recruit-start COHORT-1 PERSON-1",
            "academy recruit-show COHORT-1",
            'academy recruit-graduate COHORT-1 AUTH "Reason"',
            "academy recruit-month COHORT-1 1",
            'academy recruit-practical COHORT-1 PATROL 75 NPC-INSTRUCTOR "Pass"',
        )
        for command in valid:
            self.assertTrue(parse_player_command(command).ok, command)
        for command in ("academy recruit-start COHORT-1",
                        "academy recruit-show",
                        "academy recruit-graduate COHORT-1 AUTH"):
            self.assertFalse(parse_player_command(command).ok, command)


if __name__ == "__main__":
    unittest.main()
