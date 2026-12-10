import unittest
from runtime.bp19_interviews import (
    InterviewError, create_interview, change_state, add_turn, append_correction, record_notice, assign_participant_role
)


class BP19InterviewTests(unittest.TestCase):
    def planned(self):
        return create_interview(interview_id="int-1", case_id="case-1",
            participants=("person-1", "officer-2"), purpose="Establish timeline",
            actor="npc-director:director-1", tick=1, event_id="evt-1")

    def active(self):
        return change_state(self.planned(), state="ACTIVE", actor="player",
                            tick=2, event_id="evt-2")

    def test_interview_references_case_and_participants(self):
        r = self.planned()
        self.assertEqual((r.case_id, r.participants), ("case-1", ("person-1", "officer-2")))

    def test_planned_interview_starts_without_assuming_outcome(self):
        self.assertEqual(self.planned().state, "PLANNED")

    def test_unique_participants_and_purpose_required(self):
        with self.assertRaises(InterviewError):
            create_interview(interview_id="i", case_id="c", participants=("p", "p"),
                purpose="x", actor="player", tick=0, event_id="e")

    def test_turn_sequence_preserves_exact_words_and_speaker(self):
        r = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="I arrived shortly after noon.",
                     tick=3, source_ref="note-1")
        self.assertEqual((r.turns[0].content, r.turns[0].speaker_ref),
                         ("I arrived shortly after noon.", "person-1"))

    def test_non_answer_is_explicit_not_inferred(self):
        r = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                     kind="NON_ANSWER", content="No response recorded.", tick=3)
        self.assertEqual(r.turns[0].kind, "NON_ANSWER")

    def test_unregistered_speaker_rejected(self):
        with self.assertRaises(InterviewError):
            add_turn(self.active(), turn_id="t1", speaker_ref="unknown",
                     kind="ANSWER", content="words", tick=3)

    def test_correction_appends_and_preserves_original(self):
        r = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="At ten.", tick=3)
        corrected = append_correction(r, turn_id="t1", speaker_ref="person-1",
                                      content="Correction: closer to eleven.", tick=4)
        self.assertEqual(r.turns[0].content, "At ten.")
        self.assertEqual(corrected.turns[1].content, "Correction: closer to eleven.")

    def test_lifecycle_event_cannot_precede_or_equal_latest_turn(self):
        r = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="Recorded answer.", tick=3)
        with self.assertRaises(InterviewError):
            change_state(r, state="COMPLETED", actor="player",
                         tick=3, event_id="evt-same-tick")
        with self.assertRaises(InterviewError):
            change_state(r, state="COMPLETED", actor="player",
                         tick=2, event_id="evt-earlier")
        completed = change_state(r, state="COMPLETED", actor="player",
                                  tick=4, event_id="evt-after-turn")
        self.assertEqual(completed.state, "COMPLETED")

    def test_turn_cannot_precede_a_later_resume_event(self):
        r = self.active()
        r = change_state(r, state="PAUSED", actor="player", tick=3, event_id="evt-pause")
        r = change_state(r, state="ACTIVE", actor="player", tick=4, event_id="evt-resume")
        with self.assertRaises(InterviewError):
            add_turn(r, turn_id="t-old", speaker_ref="person-1",
                     kind="ANSWER", content="Out-of-order answer.", tick=3)
        valid = add_turn(r, turn_id="t-valid", speaker_ref="person-1",
                         kind="ANSWER", content="After resumption.", tick=5)
        self.assertEqual(valid.turns[0].tick, 5)

    def test_notice_delivery_records_recipient_authority_and_actor(self):
        r = record_notice(self.planned(), notice="Fictional interview notice v1",
                          recipient_ref="person-1", authority_ref="authority-1",
                          actor="player", tick=2, event_id="notice-1")
        event = r.events[-1]
        self.assertEqual(event.action, "NOTICE_DELIVERED")
        self.assertIn("recipient=person-1", event.detail)
        self.assertIn("authority=authority-1", event.detail)

    def test_notice_requires_registered_recipient_and_newer_tick(self):
        with self.assertRaises(InterviewError):
            record_notice(self.planned(), notice="Notice", recipient_ref="unknown",
                          authority_ref="authority-1", actor="player", tick=2, event_id="n1")
        with self.assertRaises(InterviewError):
            record_notice(self.planned(), notice="Notice", recipient_ref="person-1",
                          authority_ref="authority-1", actor="player", tick=1, event_id="n1")

    def test_participant_role_is_recorded_for_registered_person(self):
        r = assign_participant_role(self.planned(), person_ref="person-1",
                                    role="INTERVIEWEE", actor="player",
                                    tick=2, event_id="role-1")
        self.assertEqual(dict(r.participant_roles)["person-1"], "INTERVIEWEE")
        self.assertEqual(r.events[-1].action, "PARTICIPANT_ROLE_ASSIGNED")

    def test_participant_role_rejects_unknown_person_and_role(self):
        with self.assertRaises(InterviewError):
            assign_participant_role(self.planned(), person_ref="unknown",
                                    role="INTERVIEWEE", actor="player",
                                    tick=2, event_id="role-1")
        with self.assertRaises(InterviewError):
            assign_participant_role(self.planned(), person_ref="person-1",
                                    role="GUILTY", actor="player",
                                    tick=2, event_id="role-1")
    def test_closed_interview_cannot_receive_turns(self):
        r = change_state(self.active(), state="COMPLETED", actor="player",
                         tick=3, event_id="evt-3")
        with self.assertRaises(InterviewError):
            add_turn(r, turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="words", tick=4)


if __name__ == "__main__":
    unittest.main()
