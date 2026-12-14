import unittest
from runtime.bp28_courts_outcomes import (
    CourtError, receive_filing, list_hearing, record_hearing,
    receive_material, record_verdict, issue_order,
    prepare_court_output, BP28AccessError,
)


def proceeding():
    return receive_filing(proceeding_id="CP1", court_ref="COURT1",
        legal_filing_ref="FILING1", legal_status="FILED", charge_ref="CHG1",
        case_ref="CASE1", person_ref="PERSON1", actor_ref="npc-director:clerk",
        tick=1, event_id="E1", reason="BP27 filing received")


class BP28CourtOutcomeTests(unittest.TestCase):
    def test_court_view_requires_bp42_proceeding_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "court-proceeding:CP1", "court_review"),
            GameGrant(GameActorKind.PLAYER, "court.read_field",
                      "court-proceeding:CP1/field/status", "court_review"),
        ]
        for source in ("COURT1", "FILING1", "CHG1", "CASE1", "PERSON1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "court_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp28-output-test")
        visible = prepare_court_output(
            policy, actor=actor, proceeding=proceeding(), action="read",
            purpose="court_review", fields=("status", "verdict"),
        )
        self.assertEqual(visible, {"status": "REGISTERED"})
        with self.assertRaises(BP28AccessError):
            prepare_court_output(
                policy, actor=actor, proceeding=proceeding(), action="export",
                purpose="court_review", fields=("status",),
            )

    def test_only_bp27_filed_charge_is_received(self):
        with self.assertRaises(CourtError):
            receive_filing(proceeding_id="CP1", court_ref="C",
                legal_filing_ref="F1", legal_status="CHARGE_AUTHORISED",
                charge_ref="CHG1", case_ref="CASE1", person_ref="P1",
                actor_ref="player", tick=1, event_id="E1", reason="Not filed")

    def test_hearing_listing_and_adjournment(self):
        p = list_hearing(proceeding(), hearing_ref="H1",
            actor_ref="npc-director:clerk", tick=2, event_id="E2",
            reason="List hearing")
        p = record_hearing(p, outcome="ADJOURNED",
            actor_ref="npc-director:judge", tick=3, event_id="E3",
            reason="Hearing adjourned")
        self.assertEqual(p.status, "ADJOURNED")

    def test_material_treatment_is_source_link_only(self):
        p = list_hearing(proceeding(), hearing_ref="H1",
            actor_ref="player", tick=2, event_id="E2", reason="List")
        p = record_hearing(p, outcome="HELD", actor_ref="npc-director:judge",
            tick=3, event_id="E3", reason="Held")
        p = receive_material(p, source_ref="EXHIBIT-V2", treatment="LIMITED",
            actor_ref="npc-director:judge", tick=4, event_id="E4",
            reason="Limited purpose")
        self.assertEqual(p.material_refs, ("EXHIBIT-V2",))

    def test_verdict_requires_hearing(self):
        with self.assertRaises(CourtError):
            record_verdict(proceeding(), verdict="GUILTY",
                judicial_decision_ref="J1", actor_ref="npc-director:judge",
                tick=2, event_id="E2", reason="Premature")

    def test_verdict_is_separate_from_charge_and_sentence(self):
        p = list_hearing(proceeding(), hearing_ref="H1",
            actor_ref="player", tick=2, event_id="E2", reason="List")
        p = record_hearing(p, outcome="HELD", actor_ref="npc-director:judge",
            tick=3, event_id="E3", reason="Hearing held")
        p = record_verdict(p, verdict="GUILTY", judicial_decision_ref="J1",
            actor_ref="npc-director:judge", tick=4, event_id="E4",
            reason="Finding based on court record")
        self.assertEqual(p.verdict, "GUILTY")
        self.assertIsNone(p.sentence_ref)

    def test_sentence_requires_guilty_verdict(self):
        p = list_hearing(proceeding(), hearing_ref="H1",
            actor_ref="player", tick=2, event_id="E2", reason="List")
        p = record_hearing(p, outcome="HELD", actor_ref="npc-director:judge",
            tick=3, event_id="E3", reason="Hearing held")
        with self.assertRaises(CourtError):
            issue_order(p, order_ref="O1", order_type="SENTENCE",
                sentence_ref="S1", actor_ref="npc-director:judge", tick=4,
                event_id="E4", reason="No verdict")

    def test_sentence_and_orders_have_separate_refs(self):
        p = list_hearing(proceeding(), hearing_ref="H1",
            actor_ref="player", tick=2, event_id="E2", reason="List")
        p = record_hearing(p, outcome="HELD", actor_ref="npc-director:judge",
            tick=3, event_id="E3", reason="Hearing held")
        p = record_verdict(p, verdict="GUILTY", judicial_decision_ref="J1",
            actor_ref="npc-director:judge", tick=4, event_id="E4",
            reason="Guilty finding")
        p = issue_order(p, order_ref="O1", order_type="SENTENCE",
            sentence_ref="SENT1", actor_ref="npc-director:judge", tick=5,
            event_id="E5", reason="Sentence issued")
        self.assertEqual(p.status, "SENTENCED")
        self.assertEqual(p.sentence_ref, "SENT1")

    def test_duplicate_event_and_non_monotonic_tick_rejected(self):
        p = list_hearing(proceeding(), hearing_ref="H1",
            actor_ref="player", tick=2, event_id="E2", reason="List")
        with self.assertRaises(CourtError):
            record_hearing(p, outcome="HELD", actor_ref="player",
                tick=1, event_id="E3", reason="Bad tick")
        with self.assertRaises(CourtError):
            record_hearing(p, outcome="HELD", actor_ref="player",
                tick=3, event_id="E2", reason="Duplicate")


if __name__ == "__main__":
    unittest.main()
