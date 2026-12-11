import unittest
from runtime.bp38_record_store import InMemoryRecordStore
from runtime.bp19_interviews import (
    InterviewError, PostgresInterviewStore, create_interview, change_state, add_turn, append_correction, record_notice, assign_participant_role, record_derivative, record_dispute, add_npc_turn,
    prepare_interview_output, BP19AccessError
)


class BP19InterviewTests(unittest.TestCase):
    def planned(self):
        return create_interview(interview_id="int-1", case_id="case-1",
            participants=("person-1", "officer-2"), purpose="Establish timeline",
            actor="npc-director:director-1", tick=1, event_id="evt-1")

    def active(self):
        return change_state(self.planned(), state="ACTIVE", actor="player",
                            tick=2, event_id="evt-2")

    def test_interview_view_requires_bp42_record_participant_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        interview = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
            kind="ANSWER", content="I arrived shortly after noon.",
            tick=3, source_ref="note-1")
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        grants = [
            GameGrant(GameActorKind.PLAYER, "read", "interview:int-1", "interview_review"),
            GameGrant(GameActorKind.PLAYER, "interview.read_field",
                      "interview:int-1/field/turns", "interview_review"),
        ]
        for source in ("case-1", "person-1", "officer-2", "note-1"):
            grants.append(GameGrant(
                GameActorKind.PLAYER, "read", f"source:{source}",
                "interview_review:source",
            ))
        policy = GameAccessPolicy(tuple(grants), InMemoryGameAccessAudit(),
                                  "bp19-output-test")
        visible = prepare_interview_output(
            policy, actor=actor, interview=interview, action="read",
            purpose="interview_review", fields=("turns",),
        )
        self.assertEqual(visible["turns"][0]["content"],
                         "I arrived shortly after noon.")
        with self.assertRaises(BP19AccessError):
            prepare_interview_output(
                policy, actor=actor, interview=interview, action="export",
                purpose="interview_review", fields=("turns",),
            )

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

    def test_non_answer_never_creates_guilt_or_credibility_score(self):
        before = self.active()
        after = add_turn(before, turn_id="t-silent", speaker_ref="person-1",
                         kind="NON_ANSWER", content="Participant declined to answer.",
                         tick=3)
        self.assertEqual(after.turns[0].kind, "NON_ANSWER")
        self.assertEqual(after.turns[0].content, "Participant declined to answer.")
        self.assertFalse(hasattr(after, "guilt_score"))
        self.assertFalse(hasattr(after, "credibility_score"))
        self.assertEqual(after.events, before.events)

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

    def test_pause_blocks_turns_until_player_resumes(self):
        paused = change_state(self.active(), state="PAUSED", actor="player",
                              tick=3, event_id="evt-pause")
        with self.assertRaises(InterviewError):
            add_turn(paused, turn_id="t-paused", speaker_ref="person-1",
                     kind="ANSWER", content="No turn while paused.", tick=4)
        resumed = change_state(paused, state="ACTIVE", actor="player",
                               tick=4, event_id="evt-resume")
        recorded = add_turn(resumed, turn_id="t-resumed", speaker_ref="person-1",
                            kind="ANSWER", content="Player resumed the interview.", tick=5)
        self.assertEqual(recorded.turns[0].content, "Player resumed the interview.")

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

    def test_notice_preparation_delivery_and_acknowledgement_are_separate_events(self):
        prepared = record_notice(
            self.planned(), notice="Fictional interview notice v1",
            recipient_ref="person-1", authority_ref="authority-1",
            actor="player", tick=2, event_id="notice-prepared", status="PREPARED")
        self.assertEqual(prepared.events[-1].action, "NOTICE_PREPARED")
        self.assertEqual(len(prepared.events), 2)

        delivered = record_notice(
            prepared, notice="Fictional interview notice v1",
            recipient_ref="person-1", authority_ref="authority-1",
            actor="player", tick=3, event_id="notice-delivered", status="DELIVERED")
        acknowledged = record_notice(
            delivered, notice="Fictional interview notice v1",
            recipient_ref="person-1", authority_ref="authority-1",
            actor="player", tick=4, event_id="notice-acknowledged", status="ACKNOWLEDGED")

        self.assertEqual(
            [event.action for event in acknowledged.events[-3:]],
            ["NOTICE_PREPARED", "NOTICE_DELIVERED", "NOTICE_ACKNOWLEDGED"])
        self.assertEqual(len(acknowledged.events), 4)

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

    def test_derivative_is_labelled_and_links_original_turns(self):
        r = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="I arrived at noon.", tick=3)
        r = record_derivative(r, derivative_id="summary-1", kind="SUMMARY",
                              content="Participant reports arriving at noon.",
                              source_turn_ids=("t1",), actor="player", tick=4)
        self.assertEqual(r.derivatives[0].kind, "SUMMARY")
        self.assertEqual(r.derivatives[0].source_turn_ids, ("t1",))
        self.assertEqual(r.turns[0].content, "I arrived at noon.")
        self.assertEqual(r.events[-1].action, "DERIVATIVE_ADDED")

    def test_translation_requires_languages_and_real_source(self):
        r = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="Bonjour.", tick=3)
        with self.assertRaises(InterviewError):
            record_derivative(r, derivative_id="tr-1", kind="TRANSLATION",
                              content="Hello.", source_turn_ids=("t1",),
                              actor="player", tick=4)
        translated = record_derivative(r, derivative_id="tr-1", kind="TRANSLATION",
                                       content="Hello.", source_turn_ids=("t1",),
                                       actor="player", tick=4,
                                       source_language="French", target_language="English")
        self.assertEqual(translated.derivatives[0].target_language, "English")
        with self.assertRaises(InterviewError):
            record_derivative(r, derivative_id="bad-1", kind="SUMMARY",
                              content="Unsupported source.", source_turn_ids=("missing",),
                              actor="player", tick=4)



    def test_all_interview_events_follow_latest_derivative_tick(self):
        recorded = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                            kind="ANSWER", content="Original account.", tick=3)
        with_derivative = record_derivative(
            recorded, derivative_id="summary-latest", kind="SUMMARY",
            content="Short summary.", source_turn_ids=("t1",),
            actor="player", tick=4)
        with self.assertRaises(InterviewError):
            add_turn(with_derivative, turn_id="t2", speaker_ref="person-1",
                     kind="ANSWER", content="Out of order.", tick=4)
        with self.assertRaises(InterviewError):
            change_state(with_derivative, state="PAUSED", actor="player",
                         tick=4, event_id="evt-too-early")
        with self.assertRaises(InterviewError):
            record_notice(with_derivative, notice="Notice",
                          recipient_ref="person-1", authority_ref="authority-1",
                          actor="player", tick=4, event_id="notice-too-early")
        with self.assertRaises(InterviewError):
            assign_participant_role(with_derivative, person_ref="person-1",
                                    role="INTERVIEWEE", actor="player",
                                    tick=4, event_id="role-too-early")

    def test_derivative_event_id_cannot_collide_with_existing_event(self):
        planned = create_interview(interview_id="collision-int", case_id="case-1",
            participants=("person-1",), purpose="Record account", actor="player",
            tick=1, event_id="derivative:summary-1")
        active = change_state(planned, state="ACTIVE", actor="player",
                              tick=2, event_id="evt-active")
        recorded = add_turn(active, turn_id="t1", speaker_ref="person-1",
                            kind="ANSWER", content="Original account.", tick=3)
        with self.assertRaises(InterviewError):
            record_derivative(recorded, derivative_id="summary-1", kind="SUMMARY",
                              content="Summary.", source_turn_ids=("t1",),
                              actor="player", tick=4)

    def test_generic_turn_path_cannot_bypass_npc_known_source_check(self):
        planned = create_interview(interview_id="npc-guard-int", case_id="case-1",
            participants=("npc:witness-1",), purpose="Witness account",
            actor="npc-director:director-1", tick=1, event_id="npc-guard-created")
        active = change_state(planned, state="ACTIVE", actor="player",
                              tick=2, event_id="npc-guard-active")
        with self.assertRaises(InterviewError):
            add_turn(active, turn_id="npc-bypass", speaker_ref="npc:witness-1",
                     kind="ANSWER", content="I saw a blue car.", tick=3,
                     source_ref="hidden-truth-1")

    def test_npc_turn_requires_explicitly_known_source(self):
        planned = create_interview(interview_id="npc-int", case_id="case-1",
            participants=("npc:witness-1", "officer-2"), purpose="Witness account",
            actor="npc-director:director-1", tick=1, event_id="npc-created")
        active = change_state(planned, state="ACTIVE", actor="player",
                              tick=2, event_id="npc-active")
        with self.assertRaises(InterviewError):
            add_npc_turn(active, turn_id="npc-t1", speaker_ref="npc:witness-1",
                         kind="ANSWER", content="I saw a blue car.",
                         tick=3, source_ref="hidden-truth-1",
                         known_source_refs=("public-observation-1",))
        recorded = add_npc_turn(active, turn_id="npc-t1", speaker_ref="npc:witness-1",
                                kind="ANSWER", content="I saw a blue car.",
                                tick=3, source_ref="public-observation-1",
                                known_source_refs=("public-observation-1",))
        self.assertEqual(recorded.turns[0].source_ref, "public-observation-1")

    def test_npc_known_sources_must_be_explicit_valid_collection(self):
        planned = create_interview(interview_id="npc-source-int", case_id="case-1",
            participants=("npc:witness-1",), purpose="Witness account",
            actor="npc-director:director-1", tick=1, event_id="npc-source-created")
        active = change_state(planned, state="ACTIVE", actor="player",
                              tick=2, event_id="npc-source-active")
        for invalid_sources in (None, "public-observation-1", ("", 7)):
            with self.subTest(invalid_sources=invalid_sources):
                with self.assertRaises(InterviewError):
                    add_npc_turn(active, turn_id="npc-invalid", speaker_ref="npc:witness-1",
                                 kind="ANSWER", content="I saw something.",
                                 tick=3, source_ref="public-observation-1",
                                 known_source_refs=invalid_sources)

    def test_npc_turn_cannot_use_bp14_hidden_truth_even_if_listed_as_known(self):
        with self.assertRaisesRegex(InterviewError, "hidden occurrence truth"):
            record = create_interview(
                interview_id="int-npc-hidden", case_id="case-1",
                participants=("npc:person-1",), purpose="Test NPC knowledge",
                actor="player", tick=1, event_id="evt-npc-hidden",
            )
            record = change_state(
                record, state="ACTIVE", actor="player", tick=2,
                event_id="evt-npc-hidden-start",
            )
            add_npc_turn(
                record, turn_id="t-hidden", speaker_ref="npc:person-1",
                kind="ANSWER", content="The hidden culprit is X.", tick=3,
                source_ref="BP14:HIDDEN-TRUTH",
                known_source_refs=("BP14:HIDDEN-TRUTH",),
            )

    def test_dispute_appends_without_changing_original(self):
        r = add_turn(self.active(), turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="I arrived at noon.", tick=3)
        r = record_dispute(r, dispute_id="dispute-1", target_ref="t1",
                           reason="Participant disputes the recorded wording.",
                           status="OPEN", actor="player", tick=4)
        self.assertEqual(r.turns[0].content, "I arrived at noon.")
        self.assertEqual(r.events[-1].action, "RECORD_DISPUTE")
        self.assertIn("status=OPEN", r.events[-1].detail)

    def test_dispute_requires_existing_target_and_valid_status(self):
        r = self.active()
        with self.assertRaises(InterviewError):
            record_dispute(r, dispute_id="dispute-1", target_ref="missing",
                           reason="Dispute", status="OPEN", actor="player", tick=3)
        with self.assertRaises(InterviewError):
            record_dispute(r, dispute_id="dispute-1", target_ref="missing",
                           reason="Dispute", status="GUILTY", actor="player", tick=3)

    def test_closed_interview_cannot_receive_derivatives(self):
        r = change_state(self.active(), state="COMPLETED", actor="player",
                         tick=3, event_id="evt-3")
        with self.assertRaises(InterviewError):
            record_derivative(r, derivative_id="summary-1", kind="SUMMARY",
                              content="Summary.", source_turn_ids=("missing",),
                              actor="player", tick=4)

    def test_closed_interview_cannot_receive_turns(self):
        r = change_state(self.active(), state="COMPLETED", actor="player",
                         tick=3, event_id="evt-3")
        with self.assertRaises(InterviewError):
            add_turn(r, turn_id="t1", speaker_ref="person-1",
                     kind="ANSWER", content="words", tick=4)


    def test_bp38_store_round_trips_interview_across_store_instances(self):
        records = InMemoryRecordStore()
        first_session = PostgresInterviewStore(records, actor_ref="player:integration")
        interview = create_interview(
            interview_id="persist-1", case_id="case-7",
            participants=("person-1",), purpose="Record witness account",
            actor="player", tick=1, event_id="persist-created",
        )
        first_session.save(interview)

        second_session = PostgresInterviewStore(records, actor_ref="player:integration")
        restored = second_session.get("persist-1")
        self.assertEqual(restored, interview)
        self.assertEqual(second_session.list(), (interview,))

    def test_bp38_store_appends_interview_updates_without_losing_history(self):
        records = InMemoryRecordStore()
        store = PostgresInterviewStore(records, actor_ref="player:integration")
        interview = create_interview(
            interview_id="persist-2", case_id="case-8",
            participants=("person-2",), purpose="Record account",
            actor="player", tick=1, event_id="persist-2-created",
        )
        store.save(interview)
        reference = PostgresInterviewStore._reference("persist-2")
        root_id = records.find_by_reference(reference)[0].record_id
        active = change_state(interview, state="ACTIVE", actor="player",
                              tick=2, event_id="persist-2-active")
        store.save(active)
        active = add_turn(active, turn_id="turn-1", speaker_ref="person-2",
                          kind="ANSWER", content="Exact original wording.",
                          tick=3)
        store.save(active)

        restored = PostgresInterviewStore(records, actor_ref="player:integration").get("persist-2")
        self.assertEqual(restored, active)
        canonical = records.find_by_reference(reference)[0]
        self.assertEqual(canonical.version, 3)
        self.assertEqual([item.version for item in records.get_history(root_id)],
                         [1, 2, 3])
        self.assertEqual(restored.turns[0].content, "Exact original wording.")



if __name__ == "__main__":
    unittest.main()
