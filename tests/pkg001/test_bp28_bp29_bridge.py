import unittest
from runtime.bp28_courts_outcomes import receive_filing, list_hearing, record_hearing, record_verdict, issue_order
from runtime.bp28_bp29_bridge import (
    CourtExecutionBridgeError, CourtExecutionRegistry,
    receive_bp28_sentence, progress_bp29_execution,
)
from runtime.bp16_investigation import create_investigation
from runtime.bp42_game_access import GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit


class BP28BP29BridgeTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(investigation_id="INV-COURT-EXEC",
            case_id="CASE-COURT-EXEC", title="Court execution bridge",
            actor_ref="player", tick=1)
        self.policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "dispatch_specialist",
                "investigation:INV-COURT-EXEC", "specialist_request", True),
            GameGrant(GameActorKind.NPC_DIRECTOR, "dispatch_specialist",
                "investigation:INV-COURT-EXEC", "specialist_request", True),
        ), InMemoryGameAccessAudit(), policy_version="bp28-bp29-test")

    def _sentenced(self):
        p = receive_filing(proceeding_id="CP-EXEC", court_ref="COURT-1",
            legal_filing_ref="FILE-1", legal_status="FILED", charge_ref="CHARGE-1",
            case_ref="CASE-1", person_ref="PERSON-1", actor_ref="npc-director:clerk",
            tick=1, event_id="COURT-1", reason="Filed")
        p = list_hearing(p, hearing_ref="HEARING-1", actor_ref="npc-director:clerk",
            tick=2, event_id="COURT-2", reason="Listed")
        p = record_hearing(p, outcome="HELD", actor_ref="npc-director:judge",
            tick=3, event_id="COURT-3", reason="Heard")
        p = record_verdict(p, verdict="GUILTY", judicial_decision_ref="JUDGMENT-1",
            actor_ref="npc-director:judge", tick=4, event_id="COURT-4", reason="Verdict")
        return issue_order(p, order_ref="SENTENCE-ORDER", order_type="SENTENCE",
            sentence_ref="SENTENCE-1", actor_ref="npc-director:judge",
            tick=5, event_id="COURT-5", reason="Sentence")

    def test_sentence_handoff_requires_guilty_bp28_sentence(self):
        p = receive_filing(proceeding_id="CP-1", court_ref="C1",
            legal_filing_ref="F1", legal_status="FILED", charge_ref="CH1",
            case_ref="CASE1", person_ref="P1", actor_ref="player",
            tick=1, event_id="E1", reason="Filed")
        with self.assertRaises(CourtExecutionBridgeError):
            receive_bp28_sentence(self.inv, CourtExecutionRegistry(),
                request_id="EX-1", proceeding=p, sentence_type="CUSTODIAL",
                institution_ref="FACILITY-1", actor_ref="player", tick=2,
                event_id="E2", reason="Attempt", access_policy=self.policy)

    def test_custodial_execution_and_release_require_bp28_order(self):
        p = self._sentenced()
        registry, execution = receive_bp28_sentence(self.inv, CourtExecutionRegistry(),
            request_id="EX-1", proceeding=p, sentence_type="CUSTODIAL",
            institution_ref="FACILITY-1", actor_ref="npc-director:clerk",
            tick=6, event_id="EXEC-1", reason="Receive sentence", access_policy=self.policy)
        with self.assertRaises(CourtExecutionBridgeError):
            progress_bp29_execution(self.inv, registry, request_id="EX-1",
                operation="RELEASE", actor_ref="npc-director:officer", tick=7,
                event_id="EXEC-2", reason="No court order", access_policy=self.policy,
                release_ref="REL-1", court_release_order_ref="RELEASE-ORDER", court_proceeding=p)
        registry, active = progress_bp29_execution(self.inv, registry,
            request_id="EX-1", operation="ADMIT", actor_ref="npc-director:officer",
            tick=7, event_id="EXEC-2", reason="Facility acknowledges",
            access_policy=self.policy, admission_ref="ADMISSION-1",
            receiving_acknowledged=True)
        p = issue_order(p, order_ref="RELEASE-ORDER", order_type="RELEASE",
            actor_ref="npc-director:judge", tick=8, event_id="COURT-6",
            reason="Court orders release")
        registry, released = progress_bp29_execution(self.inv, registry,
            request_id="EX-1", operation="RELEASE", actor_ref="npc-director:officer",
            tick=9, event_id="EXEC-3", reason="Execute court release",
            access_policy=self.policy, release_ref="RELEASE-1",
            court_release_order_ref="RELEASE-ORDER", court_proceeding=p)
        self.assertEqual(active.status, "ACTIVE")
        self.assertEqual(released.status, "RELEASED")

    def test_community_sentence_uses_supervision_not_custody(self):
        p = self._sentenced()
        registry, _ = receive_bp28_sentence(self.inv, CourtExecutionRegistry(),
            request_id="EX-COMMUNITY", proceeding=p, sentence_type="COMMUNITY",
            institution_ref=None, actor_ref="player", tick=6, event_id="EX-1",
            reason="Receive community sentence", access_policy=self.policy)
        registry, active = progress_bp29_execution(self.inv, registry,
            request_id="EX-COMMUNITY", operation="SUPERVISION",
            actor_ref="npc-director:supervisor", tick=7, event_id="EX-2",
            reason="Start supervision", access_policy=self.policy,
            supervision_ref="SUPERVISION-1")
        self.assertEqual(active.status, "ACTIVE")
        with self.assertRaises(CourtExecutionBridgeError):
            progress_bp29_execution(self.inv, registry,
                request_id="EX-COMMUNITY", operation="ADMIT",
                actor_ref="npc-director:officer", tick=8, event_id="EX-3",
                reason="Invalid custody admission", access_policy=self.policy,
                admission_ref="ADMISSION-2", receiving_acknowledged=True)


if __name__ == "__main__":
    unittest.main()
