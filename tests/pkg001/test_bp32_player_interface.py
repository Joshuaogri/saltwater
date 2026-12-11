import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.bp38_record_store import InMemoryRecordStore


class BP32AcademyStaffDirectoryPlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-academy", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_academy_staff_command_displays_complete_reporting_hierarchy(self):
        result = self.interface.execute("academy staff")
        self.assertTrue(result.ok, result.message)
        for expected in (
            "Dr. Evelyn Hart", "Rachel Morgan", "Marcus Reed",
            "Jordan Blake", "Captain Rebecca Shaw", "Felix Dawson",
            "final_academy_admissions_decision",
        ):
            self.assertIn(expected, result.message)

    def test_academy_staff_command_opens_exact_npc_profile(self):
        result = self.interface.execute("academy staff npc:academy:academy-registrar")
        self.assertTrue(result.ok, result.message)
        for expected in (
            "Rachel Morgan", "Academy Registrar", "Academic Registry",
            "hr_recommendation", "cannot make the final admissions decision",
            "Player controlled: no",
        ):
            self.assertIn(expected, result.message)

    def test_academy_staff_command_rejects_unknown_reference(self):
        result = self.interface.execute("academy staff npc:academy:unknown")
        self.assertFalse(result.ok)
        self.assertIn("not found", result.message.lower())


class BP32TrainingPlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def _course(self, ref="COURSE-32", version="1", qualification="QUAL-32"):
        command = (
            f'training course {ref} {version} "Foundations of Policing" APPROVAL-32 '
            f'{qualification} {"1" if qualification != "-" else "-"} "NPC training authority registers course"'
        )
        result = self.interface.execute(command)
        self.assertTrue(result.ok, result.message)

    def test_course_to_assessment_and_authorised_qualification_award(self):
        self._course()
        enrolled = self.interface.execute(
            'training enrol TR-32 PERSON-32 COURSE-32 1 "Player enrols own officer"'
        )
        self.assertTrue(enrolled.ok, enrolled.message)

        missed = self.interface.execute(
            'training attendance TR-32 SESSION-MISSED MISSED "Player was absent"'
        )
        self.assertTrue(missed.ok, missed.message)
        self.assertIn("ENROLLED", self.interface.execute("training show TR-32").message)

        attended = self.interface.execute(
            'training attendance TR-32 SESSION-ATTENDED ATTENDED "Player attends session"'
        )
        self.assertTrue(attended.ok, attended.message)
        completed = self.interface.execute(
            'training complete TR-32 COMPLETION-AUTH-32 "NPC instructor confirms completion"'
        )
        self.assertTrue(completed.ok, completed.message)
        assessed = self.interface.execute(
            'training assess TR-32 ASSESSMENT-32 PASS EVIDENCE-32 NPC-ASSESSOR-32 "NPC assessor records pass"'
        )
        self.assertTrue(assessed.ok, assessed.message)
        awarded = self.interface.execute(
            'training award TR-32 AWARD-32 AWARD-AUTH-32 SW-POLICE 20 "NPC authority issues qualification"'
        )
        self.assertTrue(awarded.ok, awarded.message)

        shown = self.interface.execute("training show TR-32")
        for expected in (
            "QUALIFIED", "SESSION-MISSED:MISSED", "SESSION-ATTENDED:ATTENDED",
            "COMPLETION-AUTH-32", "ASSESSMENT-32", "NPC-ASSESSOR-32",
            "EVIDENCE-32", "AWARD-32", "AWARD-AUTH-32", "SW-POLICE", "valid now: YES",
        ):
            self.assertIn(expected, shown.message)
        listing = self.interface.execute("training list")
        self.assertIn("COURSE-32@1", listing.message)
        self.assertIn("TR-32", listing.message)

    def test_failed_or_deferred_assessment_cannot_award(self):
        self._course()
        self.assertTrue(self.interface.execute(
            'training enrol TR-FAIL PERSON-FAIL COURSE-32 1 "Enrol learner"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training attendance TR-FAIL SESSION-1 ATTENDED "Attended session"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training complete TR-FAIL COMPLETION-AUTH "Course complete"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training assess TR-FAIL ASSESS-FAIL FAIL EVIDENCE-FAIL ASSESSOR-FAIL "Assessment not passed"'
        ).ok)
        blocked = self.interface.execute(
            'training award TR-FAIL AWARD-FAIL AUTH-FAIL ISSUER-FAIL - "Attempt award"'
        )
        self.assertFalse(blocked.ok)
        self.assertIn("passing assessment", blocked.message)

    def test_enrolment_requires_exact_course_version_and_award_requires_linked_qualification(self):
        self._course(version="2")
        missing = self.interface.execute(
            'training enrol TR-MISSING PERSON-1 COURSE-32 1 "Wrong course version"'
        )
        self.assertFalse(missing.ok)
        self._course(ref="COURSE-NO-QUAL", version="1", qualification="-")
        self.assertTrue(self.interface.execute(
            'training enrol TR-NO-QUAL PERSON-2 COURSE-NO-QUAL 1 "Enrol on non-qualification course"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training attendance TR-NO-QUAL SESSION-1 ATTENDED "Attend"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training complete TR-NO-QUAL AUTH-COMP "Complete"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'training assess TR-NO-QUAL ASSESS-NQ PASS EVID-NQ ASSESSOR-NQ "Pass"'
        ).ok)
        blocked = self.interface.execute(
            'training award TR-NO-QUAL AWARD-NQ AUTH-NQ ISSUER-NQ - "No qualification attached"'
        )
        self.assertFalse(blocked.ok)
        self.assertIn("no linked qualification", blocked.message)

    def test_training_command_grammar(self):
        commands = (
            "training list",
            'training course COURSE-1 1 "Course title" APPROVAL-1 QUAL-1 1 "Register"',
            'training course COURSE-2 1 "Course title" APPROVAL-1 - - "Register without qualification"',
            'training enrol TR-1 PERSON-1 COURSE-1 1 "Enrol"',
            "training show TR-1",
            'training attendance TR-1 SESSION-1 ATTENDED "Present"',
            'training attendance TR-1 SESSION-2 MISSED "Absent"',
            'training complete TR-1 AUTH-1 "Complete"',
            'training assess TR-1 ASSESS-1 PASS EVID-1 ASSESSOR-1 "Pass"',
            'training award TR-1 AWARD-1 AUTH-1 ISSUER-1 - "Award"',
        )
        for command in commands:
            self.assertTrue(parse_player_command(command).ok, command)
        self.assertFalse(parse_player_command(
            'training course COURSE-1 1 "Course title" APPROVAL-1 QUAL-1 - "Incomplete qualification"'
        ).ok)
        self.assertFalse(parse_player_command(
            'training attendance TR-1 SESSION-1 ABSENT "Bad attendance state"'
        ).ok)
        self.assertFalse(parse_player_command(
            'training assess TR-1 ASSESS-1 DISTINCTION EVID-1 ASSESSOR-1 "Bad outcome"'
        ).ok)
        self.assertFalse(parse_player_command("training show").ok)


    def test_player_recruit_enrolment_and_progress_survive_new_command_interfaces(self):
        store = InMemoryRecordStore()
        profile = PlayerProfile(
            "player-1", "Saltwater Player", officer_person_id=3,
            career_stage="recruit",
        )

        first_kernel = RuntimeKernel(InMemoryRuntimeStore())
        first = PlayerCommandInterface(
            first_kernel, profile, training_record_store=store,
        )
        first_kernel.transition(Lifecycle.READY)
        first_kernel.close_bootstrap()
        first.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(first.execute("start").ok)

        enrolled = first.execute("academy my-training")
        self.assertTrue(enrolled.ok, enrolled.message)
        self.assertIn("RECRUIT-PLAYER-3", enrolled.message)
        self.assertIn("Passed modules: 0/24", enrolled.message)
        record_id = "RECRUIT-PLAYER-3-ROLE-ETHICS"

        second_kernel = RuntimeKernel(InMemoryRuntimeStore())
        second = PlayerCommandInterface(
            second_kernel, profile, training_record_store=store,
        )
        second_kernel.transition(Lifecycle.READY)
        second_kernel.close_bootstrap()
        second.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(second.execute("start").ok)

        progress = second.execute("academy my-training")
        self.assertTrue(progress.ok, progress.message)
        self.assertIn("Passed modules: 0/24", progress.message)
        attendance = second.execute(
            f'training attendance {record_id} SESSION-1 ATTENDED "Attended recruit class"'
        )
        self.assertTrue(attendance.ok, attendance.message)

        third_kernel = RuntimeKernel(InMemoryRuntimeStore())
        third = PlayerCommandInterface(
            third_kernel, profile, training_record_store=store,
        )
        third_kernel.transition(Lifecycle.READY)
        third_kernel.close_bootstrap()
        third.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(third.execute("start").ok)
        shown = third.execute(f"training show {record_id}")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("IN_PROGRESS", shown.message)
        self.assertIn("SESSION-1:ATTENDED", shown.message)

    def test_academy_fitness_write_requires_action_and_person_read_grants(self):
        profile = PlayerProfile("player-1", "Saltwater Player", officer_person_id=3)
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        interface = PlayerCommandInterface(kernel, profile)
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertTrue(interface.execute("start").ok)

        interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp32.academy.fitness-session"
        )
        denied = interface.execute("academy fitness-session 3 FIT-JOG 80")
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertEqual(interface._academy_fitness_records, {})

        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        allowed = interface.execute("academy fitness-session 3 FIT-JOG 80")
        self.assertTrue(allowed.ok, allowed.message)
        self.assertIn("SESSION 1", allowed.message)

    def test_academy_record_id_operation_resolves_and_authorizes_learner(self):
        self._course()
        enrolled = self.interface.execute(
            'training enrol TR-SEC PERSON-SEC COURSE-32 1 "Enrol protected learner"'
        )
        self.assertTrue(enrolled.ok, enrolled.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp32.academy.handoff-show"
        )
        denied = self.interface.execute("academy handoff-show TR-SEC")
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        visible = self.interface.execute("academy handoff-show TR-SEC")
        self.assertFalse(visible.ok)
        self.assertIn("No BP06/BP08 qualification handoff", visible.message)

    def test_academy_sensitive_actions_fail_closed_without_bp42_authorizer(self):
        profile = PlayerProfile("player-1", "Saltwater Player", officer_person_id=3)
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        interface = PlayerCommandInterface(kernel, profile)
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertTrue(interface.execute("start").ok)

        denied = interface.execute("academy instructor 3 foundation \"I need help\"")
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertEqual(interface._academy_instructor_conversations, {})

    def test_training_list_filters_learner_records_by_record_and_person_grants(self):
        self._course()
        self.assertTrue(self.interface.execute(
            'training enrol TR-LIST PERSON-LIST COURSE-32 1 "Enrol learner"'
        ).ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "list" and resource == "training:register"
            )
        )
        hidden = self.interface.execute("training list")
        self.assertTrue(hidden.ok, hidden.message)
        self.assertNotIn("TR-LIST", hidden.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                (action == "list" and resource == "training:register")
                or (action == "read" and resource in {
                    "training-record:TR-LIST", "person:PERSON-LIST"
                })
            )
        )
        visible = self.interface.execute("training list")
        self.assertIn("TR-LIST", visible.message)

    def test_training_show_and_mutations_require_record_and_person_scope(self):
        self._course()
        self.assertTrue(self.interface.execute(
            'training enrol TR-SCOPE PERSON-SCOPE COURSE-32 1 "Enrol learner"'
        ).ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "training-record:TR-SCOPE"
            )
        )
        hidden = self.interface.execute("training show TR-SCOPE")
        self.assertFalse(hidden.ok)
        self.assertIn("BP42 access denied", hidden.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "person:PERSON-SCOPE"
            )
        )
        denied = self.interface.execute(
            'training attendance TR-SCOPE SESSION-1 ATTENDED "Attended class"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertEqual(self.interface._training_records["TR-SCOPE"].attendance, ())

    def test_training_course_registration_and_enrolment_fail_closed_without_action_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: False)
        course = self.interface.execute(
            'training course COURSE-DENIED 1 "Denied course" AUTH-1 - - "Test denial"'
        )
        self.assertFalse(course.ok)
        self.assertNotIn(("COURSE-DENIED", "1"), self.interface._training_courses)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self._course()
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp32.training.enrol"
        )
        denied = self.interface.execute(
            'training enrol TR-ENROL-DENIED PERSON-ENROL-DENIED COURSE-32 1 "No person read grant"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertNotIn("TR-ENROL-DENIED", self.interface._training_records)

    def test_academy_my_training_command_grammar(self):
        self.assertTrue(parse_player_command("academy my-training").ok)


if __name__ == "__main__":
    unittest.main()
