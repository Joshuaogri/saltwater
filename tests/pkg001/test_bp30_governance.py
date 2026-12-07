import unittest
from runtime.bp30_governance import (
    GovernanceError, record_decision, change_decision_status, decision_is_active,
)


def decision(status="APPROVED"):
    return record_decision(decision_id="D1", decision_type="POLICY",
        scope_ref="POLICE_SERVICE", status=status, authority_ref="AUTH1",
        effective_tick=2, actor_ref="npc-director:governor",
        event_id="E1", reason="Fictional policy approved")


class BP30GovernanceTests(unittest.TestCase):
    def test_records_approved_governance_decision(self):
        d = decision()
        self.assertEqual(d.status, "APPROVED")
        self.assertEqual(d.scope_ref, "POLICE_SERVICE")

    def test_refused_decision_is_not_active(self):
        self.assertFalse(decision("REFUSED") and decision_is_active(decision("REFUSED"), tick=3))

    def test_future_decision_is_not_active(self):
        self.assertFalse(decision_is_active(decision(), tick=1))

    def test_approved_decision_becomes_active(self):
        self.assertTrue(decision_is_active(decision(), tick=2))

    def test_suspend_and_reactivate(self):
        d = change_decision_status(decision(), status="SUSPENDED",
            authority_ref="AUTH2", actor_ref="npc-director:governor",
            tick=3, event_id="E2", reason="Review pending")
        self.assertFalse(decision_is_active(d, tick=3))
        d = change_decision_status(d, status="APPROVED",
            authority_ref="AUTH3", actor_ref="npc-director:governor",
            tick=4, event_id="E3", reason="Review complete")
        self.assertTrue(decision_is_active(d, tick=4))

    def test_revoked_decision_cannot_be_reactivated(self):
        d = change_decision_status(decision(), status="REVOKED",
            authority_ref="AUTH2", actor_ref="player",
            tick=3, event_id="E2", reason="Revoked")
        with self.assertRaises(GovernanceError):
            change_decision_status(d, status="APPROVED",
                authority_ref="AUTH3", actor_ref="player",
                tick=4, event_id="E3", reason="Attempt")

    def test_invalid_transition_rejected(self):
        with self.assertRaises(GovernanceError):
            change_decision_status(decision("REFUSED"), status="APPROVED",
                authority_ref="AUTH2", actor_ref="player",
                tick=3, event_id="E2", reason="Invalid")

    def test_duplicate_events_and_bad_actor_rejected(self):
        d = decision()
        with self.assertRaises(GovernanceError):
            change_decision_status(d, status="SUSPENDED",
                authority_ref="AUTH2", actor_ref="player",
                tick=3, event_id="E1", reason="Duplicate")
        with self.assertRaises(PermissionError):
            record_decision(decision_id="D2", decision_type="ORDER",
                scope_ref="UNIT1", status="APPROVED", authority_ref="AUTH",
                effective_tick=2, actor_ref="unknown",
                event_id="E2", reason="Bad actor")


if __name__ == "__main__":
    unittest.main()
