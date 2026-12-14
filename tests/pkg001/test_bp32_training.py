import unittest
from runtime.bp32_training import (
    TrainingError, register_course, enrol, record_attendance, complete_course,
    assess, award_qualification, qualification_is_valid,
    prepare_learner_output, BP32AccessError,
)


def course():
    return register_course(course_ref="COURSE1", version="1",
        title="Foundations", approval_ref="BP30-APPROVAL1",
        qualification_ref="SWPS-QUAL-FOUNDATION",
        qualification_version="1", actor_ref="npc-director:training",
        tick=1, event_id="E1", reason="Approved course version")


def learner():
    r = enrol(record_id="TR1", person_ref="PERSON1", course=course(),
        actor_ref="npc-director:registrar", tick=2, event_id="E2",
        reason="Enrolled")
    r = record_attendance(r, session_ref="SESSION1", attended=True,
        actor_ref="npc-director:instructor", tick=3, event_id="E3",
        reason="Attended")
    return complete_course(r, completion_authority_ref="COMPLETION-AUTH",
        actor_ref="npc-director:instructor", tick=4, event_id="E4",
        reason="Course completed")


def passed():
    return assess(learner(), assessment_ref="ASSESS1", outcome="PASS",
        evidence_ref="EVIDENCE1", assessor_ref="ASSESSOR1",
        actor_ref="npc-director:assessor", tick=5, event_id="E5",
        reason="Assessment passed")


class BP32TrainingTests(unittest.TestCase):
    def test_learner_view_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        record = passed()
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        resource = "training:TR1"
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", resource, "training_record_access"),
            GameGrant(GameActorKind.PLAYER, "training.read_field",
                      resource + "/field/assessment_outcome", "training_record_access"),
        ]
        for source in ("PERSON1", "COURSE1", "ASSESS1", "EVIDENCE1", "ASSESSOR1", "COMPLETION-AUTH"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "training_record_access:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp32-output-test")
        visible = prepare_learner_output(
            policy, actor=actor, record=record, action="read",
            purpose="training_record_access", fields=("assessment_outcome",),
        )
        self.assertEqual(visible, {"assessment_outcome": "PASS"})
        with self.assertRaises(BP32AccessError):
            prepare_learner_output(
                policy, actor=actor, record=record, action="export",
                purpose="training_record_access", fields=("assessment_outcome",),
            )

    def test_registers_versioned_course(self):
        c = course()
        self.assertEqual((c.course_ref, c.version), ("COURSE1", "1"))
        self.assertEqual(c.qualification_ref, "SWPS-QUAL-FOUNDATION")

    def test_qualification_pair_must_be_complete(self):
        with self.assertRaises(TrainingError):
            register_course(course_ref="C", version="1", title="Course",
                approval_ref="AUTH", qualification_ref="QUAL",
                qualification_version=None, actor_ref="player",
                tick=1, event_id="E1", reason="Incomplete qualification")

    def test_attendance_is_not_course_completion(self):
        r = enrol(record_id="TR1", person_ref="P1", course=course(),
            actor_ref="player", tick=2, event_id="E2", reason="Enrol")
        r = record_attendance(r, session_ref="S1", attended=True,
            actor_ref="npc-director:trainer", tick=3, event_id="E3",
            reason="Present")
        self.assertEqual(r.status, "IN_PROGRESS")
        with self.assertRaises(TrainingError):
            assess(r, assessment_ref="A", outcome="PASS", evidence_ref="EV",
                assessor_ref="AS", actor_ref="player", tick=4,
                event_id="E4", reason="Premature assessment")

    def test_missed_session_does_not_infer_failure(self):
        r = enrol(record_id="TR1", person_ref="P1", course=course(),
            actor_ref="player", tick=2, event_id="E2", reason="Enrol")
        r = record_attendance(r, session_ref="S1", attended=False,
            actor_ref="npc-director:trainer", tick=3, event_id="E3",
            reason="Absent")
        self.assertEqual(r.status, "ENROLLED")

    def test_assessment_requires_completed_course(self):
        with self.assertRaises(TrainingError):
            assess(learner().__class__("X","P","C","1","IN_PROGRESS",(),None,None,None,None,()),
                assessment_ref="A", outcome="PASS", evidence_ref="EV",
                assessor_ref="AS", actor_ref="player", tick=5,
                event_id="E5", reason="Not completed")

    def test_failed_assessment_does_not_award_qualification(self):
        r = assess(learner(), assessment_ref="A1", outcome="FAIL",
            evidence_ref="EV1", assessor_ref="AS1", actor_ref="player",
            tick=5, event_id="E5", reason="Not yet competent")
        with self.assertRaises(TrainingError):
            award_qualification(r, course=course(), award_ref="AW1",
                authority_ref="AUTH", issuer_ref="ISSUER",
                valid_to_tick=None, actor_ref="npc-director:awarder",
                tick=6, event_id="E6", reason="No pass")

    def test_pass_requires_separate_authorised_award(self):
        r = passed()
        self.assertEqual(r.status, "PASSED")
        with self.assertRaises(TrainingError):
            award_qualification(r, course=course(), award_ref="AW1",
                authority_ref="", issuer_ref="ISSUER", valid_to_tick=None,
                actor_ref="npc-director:awarder", tick=6, event_id="E6",
                reason="Missing authority")

    def test_award_validity_and_expiry(self):
        r = award_qualification(passed(), course=course(), award_ref="AW1",
            authority_ref="BP30-AWARD-AUTH", issuer_ref="SW-POLICE",
            valid_to_tick=20, actor_ref="npc-director:awarder",
            tick=6, event_id="E6", reason="Award issued")
        self.assertTrue(qualification_is_valid(r, tick=19))
        self.assertFalse(qualification_is_valid(r, tick=20))

    def test_duplicate_attendance_and_event_ids_rejected(self):
        r = enrol(record_id="TR1", person_ref="P1", course=course(),
            actor_ref="player", tick=2, event_id="E2", reason="Enrol")
        r = record_attendance(r, session_ref="S1", attended=True,
            actor_ref="player", tick=3, event_id="E3", reason="Present")
        with self.assertRaises(TrainingError):
            record_attendance(r, session_ref="S1", attended=True,
                actor_ref="player", tick=4, event_id="E4", reason="Duplicate session")
        with self.assertRaises(TrainingError):
            record_attendance(r, session_ref="S2", attended=True,
                actor_ref="player", tick=4, event_id="E3", reason="Duplicate event")


if __name__ == "__main__":
    unittest.main()
