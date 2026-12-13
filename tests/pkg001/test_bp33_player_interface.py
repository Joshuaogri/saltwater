import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP33HRPlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_leave_decision_activity_and_authorised_cancellation(self):
        approved = self.interface.execute(
            'hr leave LEAVE-33 EMP-33 annual APPROVED 1 20 HR-AUTH-33 POLICY-33 "NPC HR approves annual leave"'
        )
        self.assertTrue(approved.ok, approved.message)
        self.assertIn("active now: YES", self.interface.execute("hr leave-show LEAVE-33").message)

        cancelled = self.interface.execute(
            'hr cancel-leave LEAVE-33 CANCEL-AUTH-33 "NPC HR records approved cancellation"'
        )
        self.assertTrue(cancelled.ok, cancelled.message)
        shown = self.interface.execute("hr leave-show LEAVE-33")
        self.assertIn("cancelled:", shown.message)
        self.assertIn("active now: NO", shown.message)
        self.assertIn("LEAVE_CANCELLED", shown.message)

    def test_declined_leave_never_becomes_active(self):
        result = self.interface.execute(
            'hr leave LEAVE-DECLINED EMP-33 personal DECLINED 1 20 HR-AUTH POLICY-33 "NPC HR declines leave"'
        )
        self.assertTrue(result.ok, result.message)
        shown = self.interface.execute("hr leave-show LEAVE-DECLINED")
        self.assertIn("DECLINED", shown.message)
        self.assertIn("active now: NO", shown.message)

    def test_attendance_reported_is_not_payroll_verified(self):
        reported = self.interface.execute(
            'hr attendance ATT-REPORTED EMP-33 SHIFT-33 present reported 3 10 "Player reports actual shift attendance"'
        )
        self.assertTrue(reported.ok, reported.message)
        check = self.interface.execute("hr payroll-check ATT-REPORTED")
        self.assertIn("NOT AVAILABLE", check.message)
        shown = self.interface.execute("hr attendance-show ATT-REPORTED")
        self.assertIn("player", shown.message)
        self.assertIn("Available to BP34 payroll input: NO", shown.message)

        verified = self.interface.execute(
            'hr attendance ATT-VERIFIED EMP-33 SHIFT-34 late verified 12 20 "NPC HR verifies attendance"'
        )
        self.assertTrue(verified.ok, verified.message)
        check = self.interface.execute("hr payroll-check ATT-VERIFIED")
        self.assertIn("VERIFIED INPUT AVAILABLE", check.message)
        self.assertIn("does not calculate or post pay", check.message)

    def test_hr_leave_attendance_and_payroll_require_bp42_record_and_employment_grants(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp33.hr.leave.decide"
        )
        denied_leave = self.interface.execute(
            'hr leave LEAVE-DENIED EMP-SECURE annual APPROVED 1 10 AUTH-1 POLICY-1 "Denied leave"'
        )
        self.assertFalse(denied_leave.ok)
        self.assertIn("BP42 access denied", denied_leave.message)
        self.assertNotIn("LEAVE-DENIED", self.interface._hr_leave_records)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute(
            'hr leave LEAVE-SECURE EMP-SECURE annual APPROVED 1 10 AUTH-1 POLICY-1 "Protected leave"'
        )
        self.assertTrue(created.ok, created.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "leave:LEAVE-SECURE"
            )
        )
        denied_employment = self.interface.execute("hr leave-show LEAVE-SECURE")
        self.assertFalse(denied_employment.ok)
        self.assertIn("BP42 access denied", denied_employment.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        attendance = self.interface.execute(
            'hr attendance ATT-SECURE EMP-SECURE SHIFT-SECURE present reported 2 8 "Reported shift"'
        )
        self.assertTrue(attendance.ok, attendance.message)
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp33.hr.payroll-check"
                or (action == "read" and resource == "attendance:ATT-SECURE")
            )
        )
        denied_payroll = self.interface.execute("hr payroll-check ATT-SECURE")
        self.assertFalse(denied_payroll.ok)
        self.assertIn("BP42 access denied", denied_payroll.message)

    def test_civilian_occupation_catalogue_browse_and_details(self):
        listing = self.interface.execute("hr occupations")
        self.assertTrue(listing.ok, listing.message)
        self.assertIn("120 of 120", listing.message)
        self.assertIn("OCC-RET-001 | Retail assistant", listing.message)

        sector = self.interface.execute("hr occupations MAR")
        self.assertTrue(sector.ok, sector.message)
        self.assertIn("10 of 120", sector.message)
        self.assertIn("OCC-MAR-001 | Port operations officer", sector.message)
        self.assertNotIn("OCC-RET-001", sector.message)

        detail = self.interface.execute("hr occupation OCC-HEA-002")
        self.assertTrue(detail.ok, detail.message)
        self.assertIn("Registered nurse", detail.message)
        self.assertIn("Regulated occupation: YES", detail.message)
        self.assertIn("qualification references required", detail.message)

    def test_civilian_occupation_catalogue_requires_bp42_read(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: False
        )
        result = self.interface.execute("hr occupations")
        self.assertFalse(result.ok)
        self.assertIn("BP42 access denied", result.message)


    def test_read_only_civilian_roster_command_uses_authorised_store_and_simulation_tick(self):
        from runtime.bp33_civilian_roster import WeeklyShift

        class FakeRosterStore:
            def __init__(self):
                self.request = None

            def list_for_employment(self, employment_id, *, at_tick):
                self.request = (employment_id, at_tick)
                return (
                    WeeklyShift(
                        shift_id="SHIFT-ROSTER-1",
                        assignment_id=employment_id,
                        person_ref="42",
                        employer_ref="BIZ-1",
                        day_of_week=1,
                        start_minute=540,
                        end_minute=1020,
                        effective_from_tick=5,
                    ),
                )

        store = FakeRosterStore()
        self.interface.civilian_roster_store = store
        result = self.interface.execute("hr roster EMP-ROSTER-1 12")
        self.assertTrue(result.ok, result.message)
        self.assertEqual(store.request, ("EMP-ROSTER-1", 12))
        self.assertIn("Monday | 09:00–17:00 | SHIFT-ROSTER-1", result.message)
        self.assertIn("simulation tick 12", result.message)

    def test_civilian_roster_command_requires_bp42_and_connected_store(self):
        denied_store = type("Store", (), {
            "list_for_employment": lambda self, employment_id, *, at_tick: self.fail("must not read")
        })()
        self.interface.civilian_roster_store = denied_store
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: False)
        denied = self.interface.execute("hr roster EMP-PRIVATE 12")
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.interface.civilian_roster_store = None
        unavailable = self.interface.execute("hr roster EMP-PRIVATE 12")
        self.assertFalse(unavailable.ok)
        self.assertIn("reader is not connected", unavailable.message)

    def test_civilian_roster_command_parser_validates_tick(self):
        self.assertTrue(parse_player_command("hr roster EMP-1 0").ok)
        self.assertFalse(parse_player_command("hr roster EMP-1 -1").ok)
        self.assertFalse(parse_player_command("hr roster EMP-1 tomorrow").ok)

    def test_hr_command_grammar(self):
        commands = (
            "hr list",
            "hr occupations",
            "hr occupations RET",
            "hr occupation OCC-RET-001",
            "hr roster EMP-1 12",
            'hr leave LEAVE-1 EMP-1 annual APPROVED 1 10 AUTH-1 POLICY-1 "Approve leave"',
            "hr leave-show LEAVE-1",
            'hr cancel-leave LEAVE-1 AUTH-2 "Cancel leave"',
            'hr attendance ATT-1 EMP-1 SHIFT-1 present reported 2 8 "Report shift"',
            'hr attendance ATT-2 EMP-1 SHIFT-2 absent unverified - - "Record absence"',
            "hr attendance-show ATT-1",
            "hr payroll-check ATT-1",
        )
        for command in commands:
            self.assertTrue(parse_player_command(command).ok, command)
        self.assertFalse(parse_player_command(
            'hr leave LEAVE-1 EMP-1 annual APPROVED 10 10 AUTH-1 POLICY-1 "Invalid interval"'
        ).ok)
        self.assertFalse(parse_player_command(
            'hr attendance ATT-1 EMP-1 SHIFT-1 present reported 2 - "Missing end"'
        ).ok)
        self.assertFalse(parse_player_command("hr attendance-show").ok)


if __name__ == "__main__":
    unittest.main()
