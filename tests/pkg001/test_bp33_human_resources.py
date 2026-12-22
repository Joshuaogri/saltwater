import unittest
from runtime.bp33_human_resources import (
    HRError, decide_leave, cancel_leave, leave_is_active,
    record_attendance, attendance_available_for_payroll,
    prepare_hr_output, BP33AccessError,
)


def leave(decision="APPROVED"):
    return decide_leave(leave_ref="L1", employment_ref="EMP1",
        category="annual", decision=decision, start_tick=10, end_tick=20,
        authority_ref="AUTH1", policy_ref="POLICY1",
        actor_ref="npc-director:hr", tick=2, event_id="E1",
        reason="Recorded HR leave decision")


class BP33HumanResourcesTests(unittest.TestCase):
    def test_hr_leave_view_requires_bp42_record_sources_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "hr:leave:L1", "hr_review"),
            GameGrant(GameActorKind.PLAYER, "read", "source:EMP1", "hr_review:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:AUTH1", "hr_review:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:POLICY1", "hr_review:source"),
            GameGrant(GameActorKind.PLAYER, "hr.read_field",
                      "hr:leave:L1/field/category", "hr_review"),
        ), InMemoryGameAccessAudit(), "bp33-output-test")
        visible = prepare_hr_output(
            policy, actor=actor, record=leave(), action="read",
            purpose="hr_review", fields=("category", "employment_ref"),
        )
        self.assertEqual(visible, {"category": "annual"})
        with self.assertRaises(BP33AccessError):
            prepare_hr_output(
                policy, actor=actor, record=leave(), action="export",
                purpose="hr_review", fields=("category",),
            )

    def test_approved_leave_is_active_only_inside_interval(self):
        r = leave()
        self.assertFalse(leave_is_active(r, tick=9))
        self.assertTrue(leave_is_active(r, tick=10))
        self.assertTrue(leave_is_active(r, tick=19))
        self.assertFalse(leave_is_active(r, tick=20))

    def test_declined_leave_never_makes_person_unavailable(self):
        self.assertFalse(leave_is_active(leave("DECLINED"), tick=12))

    def test_leave_requires_valid_interval(self):
        with self.assertRaises(HRError):
            decide_leave(leave_ref="L", employment_ref="EMP", category="annual",
                decision="APPROVED", start_tick=10, end_tick=10,
                authority_ref="A", policy_ref="P", actor_ref="player",
                tick=1, event_id="E", reason="Invalid interval")

    def test_only_approved_leave_can_be_cancelled(self):
        with self.assertRaises(HRError):
            cancel_leave(leave("DECLINED"), authority_ref="AUTH",
                actor_ref="player", tick=4, event_id="E2", reason="Cancel")

    def test_cancellation_preserves_history_and_ends_availability(self):
        r = cancel_leave(leave(), authority_ref="AUTH2",
            actor_ref="npc-director:hr", tick=12, event_id="E2",
            reason="Approved cancellation")
        self.assertEqual(len(r.events), 2)
        self.assertFalse(leave_is_active(r, tick=13))

    def test_attendance_requires_actual_times_for_worked_shift(self):
        with self.assertRaises(HRError):
            record_attendance(attendance_ref="A1", employment_ref="EMP1",
                shift_ref="SHIFT1", status="present", verification="reported",
                actor_ref="player", tick=3, event_id="E1", reason="No times")

    def test_attendance_verification_controls_payroll_input(self):
        r = record_attendance(attendance_ref="A1", employment_ref="EMP1",
            shift_ref="SHIFT1", status="present", verification="reported",
            actual_start_tick=5, actual_end_tick=10, actor_ref="npc-director:hr",
            tick=11, event_id="E1", reason="Attendance reported")
        self.assertFalse(attendance_available_for_payroll(r))
        verified = record_attendance(attendance_ref="A2", employment_ref="EMP1",
            shift_ref="SHIFT2", status="late", verification="verified",
            actual_start_tick=15, actual_end_tick=20, actor_ref="player",
            tick=21, event_id="E2", reason="Verified actual attendance")
        self.assertTrue(attendance_available_for_payroll(verified))

    def test_actor_and_event_validation(self):
        with self.assertRaises(PermissionError):
            decide_leave(leave_ref="L", employment_ref="EMP", category="annual",
                decision="APPROVED", start_tick=1, end_tick=2,
                authority_ref="A", policy_ref="P", actor_ref="unknown",
                tick=1, event_id="E", reason="Invalid actor")


if __name__ == "__main__":
    unittest.main()
