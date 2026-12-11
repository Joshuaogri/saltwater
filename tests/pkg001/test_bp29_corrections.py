import unittest
from runtime.bp29_corrections import (
    CorrectionsError, receive_sentence, admit_custodial_sentence,
    start_community_supervision, complete_execution, record_release,
    prepare_corrections_output, BP29AccessError,
)


def custodial():
    return receive_sentence(execution_id="EX1", person_ref="P1",
        proceeding_ref="CP1", court_sentence_ref="SENT1",
        court_verdict="GUILTY", sentence_type="CUSTODIAL",
        institution_ref="FACILITY1", actor_ref="npc-director:clerk",
        tick=1, event_id="E1", reason="BP28 sentence received")


def community():
    return receive_sentence(execution_id="EX2", person_ref="P2",
        proceeding_ref="CP2", court_sentence_ref="SENT2",
        court_verdict="GUILTY", sentence_type="COMMUNITY",
        institution_ref=None, actor_ref="npc-director:clerk",
        tick=1, event_id="E1", reason="BP28 community sentence received")


class BP29CorrectionsTests(unittest.TestCase):
    def test_corrections_view_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "sentence-execution:EX1",
                      "corrections_review"),
            GameGrant(GameActorKind.PLAYER, "corrections.read_field",
                      "sentence-execution:EX1/field/status", "corrections_review"),
        ]
        for source in ("P1", "CP1", "SENT1", "FACILITY1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "corrections_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp29-output-test")
        visible = prepare_corrections_output(
            policy, actor=actor, execution=custodial(), action="read",
            purpose="corrections_review", fields=("status", "person_ref"),
        )
        self.assertEqual(visible, {"status": "SENTENCED"})
        with self.assertRaises(BP29AccessError):
            prepare_corrections_output(
                policy, actor=actor, execution=custodial(), action="export",
                purpose="corrections_review", fields=("status",),
            )

    def test_rejects_sentence_without_guilty_verdict(self):
        with self.assertRaises(CorrectionsError):
            receive_sentence(execution_id="X", person_ref="P",
                proceeding_ref="CP", court_sentence_ref="S", court_verdict="NOT_GUILTY",
                sentence_type="CUSTODIAL", institution_ref="F",
                actor_ref="player", tick=1, event_id="E1", reason="Invalid")

    def test_custodial_sentence_requires_institution(self):
        with self.assertRaises(CorrectionsError):
            receive_sentence(execution_id="X", person_ref="P",
                proceeding_ref="CP", court_sentence_ref="S", court_verdict="GUILTY",
                sentence_type="CUSTODIAL", institution_ref=None,
                actor_ref="player", tick=1, event_id="E1", reason="Missing facility")

    def test_admission_requires_receiving_acknowledgement(self):
        with self.assertRaises(CorrectionsError):
            admit_custodial_sentence(custodial(), admission_ref="A1",
                receiving_acknowledged=False, actor_ref="npc-director:officer",
                tick=2, event_id="E2", reason="No acknowledgement")

    def test_custodial_admission_starts_execution(self):
        s = admit_custodial_sentence(custodial(), admission_ref="A1",
            receiving_acknowledged=True, actor_ref="npc-director:officer",
            tick=2, event_id="E2", reason="Facility accepted")
        self.assertEqual(s.status, "ACTIVE")
        self.assertEqual(s.admission_ref, "A1")

    def test_community_supervision_is_separate(self):
        s = start_community_supervision(community(), supervision_ref="SUP1",
            actor_ref="npc-director:supervisor", tick=2, event_id="E2",
            reason="Supervision begins")
        self.assertEqual(s.status, "ACTIVE")
        self.assertEqual(s.supervision_ref, "SUP1")
        self.assertIsNone(s.institution_ref)

    def test_completion_requires_authority(self):
        s = admit_custodial_sentence(custodial(), admission_ref="A1",
            receiving_acknowledged=True, actor_ref="npc-director:officer",
            tick=2, event_id="E2", reason="Accepted")
        with self.assertRaises(CorrectionsError):
            complete_execution(s, completion_authority_ref="",
                actor_ref="player", tick=3, event_id="E3", reason="No authority")

    def test_release_requires_court_order(self):
        s = admit_custodial_sentence(custodial(), admission_ref="A1",
            receiving_acknowledged=True, actor_ref="npc-director:officer",
            tick=2, event_id="E2", reason="Accepted")
        s = record_release(s, release_ref="REL1", court_release_order_ref="ORDER1",
            actor_ref="npc-director:officer", tick=3, event_id="E3",
            reason="Release executed")
        self.assertEqual(s.status, "RELEASED")
        self.assertEqual(s.release_ref, "REL1")

    def test_event_ids_and_ticks_are_enforced(self):
        s = admit_custodial_sentence(custodial(), admission_ref="A1",
            receiving_acknowledged=True, actor_ref="npc-director:officer",
            tick=2, event_id="E2", reason="Accepted")
        with self.assertRaises(CorrectionsError):
            complete_execution(s, completion_authority_ref="AUTH",
                actor_ref="player", tick=1, event_id="E3", reason="Old tick")
        with self.assertRaises(CorrectionsError):
            complete_execution(s, completion_authority_ref="AUTH",
                actor_ref="player", tick=3, event_id="E2", reason="Duplicate")


if __name__ == "__main__":
    unittest.main()
