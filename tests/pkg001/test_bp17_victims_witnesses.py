import unittest
from dataclasses import FrozenInstanceError
from runtime.bp17_victims_witnesses import (
    ParticipantError, create_participant, add_role, change_role_status,
    set_contact_preferences, record_contact_outcome, set_needs_state, link_source,
)


class BP17ParticipantTests(unittest.TestCase):
    def setUp(self):
        self.p = create_participant(participant_id="P-1", person_ref="PERSON-1",
            case_id="CASE-1", role="ALLEGED_VICTIM", source_ref="REPORT-1",
            actor_ref="player", tick=1)

    def test_person_and_case_are_references_not_duplicate_records(self):
        self.assertEqual(self.p.roles[0].person_ref, "PERSON-1")
        self.assertEqual(self.p.roles[0].case_id, "CASE-1")
        self.assertFalse(hasattr(self.p, "person"))

    def test_victim_and_witness_roles_can_coexist(self):
        p = add_role(self.p, participant_id="P-2", person_ref="PERSON-1",
            case_id="CASE-1", role="WITNESS", source_ref="CALL-2",
            actor_ref="player", tick=2, reason="Separate reported role", event_id="E-2")
        self.assertEqual({r.role for r in p.roles}, {"ALLEGED_VICTIM", "WITNESS"})

    def test_role_status_preserves_history(self):
        p = change_role_status(self.p, participant_id="P-1", new_status="ACTIVE",
            actor_ref="player", tick=2, reason="Basis reviewed", event_id="E-2")
        self.assertEqual(p.roles[0].status, "ACTIVE")
        self.assertEqual(self.p.roles[0].status, "PROPOSED")

    def test_no_duplicate_equivalent_role(self):
        with self.assertRaises(ParticipantError):
            add_role(self.p, participant_id="P-2", person_ref="PERSON-1",
                case_id="CASE-1", role="ALLEGED_VICTIM", source_ref="REPORT-2",
                actor_ref="player", tick=2, reason="Duplicate", event_id="E-2")

    def test_contact_uses_restricted_reference_not_raw_value(self):
        p = set_contact_preferences(self.p, safe_contact_ref="CONTACT-REF-1",
            allowed_methods=("SMS",), actor_ref="player", tick=2,
            reason="Participant preference", event_id="E-2")
        self.assertEqual(p.safe_contact_ref, "CONTACT-REF-1")
        self.assertEqual(p.allowed_contact_methods, ("SMS",))

    def test_contact_refusal_is_recorded_without_inference(self):
        p = record_contact_outcome(self.p, outcome="REFUSED", actor_ref="player",
            tick=2, reason="Participant declined contact", event_id="E-2")
        self.assertEqual(p.events[-1].kind, "CONTACT_REFUSED")

    def test_needs_unknown_and_declined_are_distinct(self):
        p = set_needs_state(self.p, state="DECLINED", actor_ref="player",
            tick=2, reason="Assessment declined", event_id="E-2")
        self.assertEqual(self.p.needs_state, "NOT_ASSESSED")
        self.assertEqual(p.needs_state, "DECLINED")

    def test_source_links_are_unique_and_history_is_immutable(self):
        p = link_source(self.p, source_ref="INTERVIEW-1", actor_ref="player",
            tick=2, reason="Link source", event_id="E-2")
        with self.assertRaises(ParticipantError):
            link_source(p, source_ref="INTERVIEW-1", actor_ref="player",
                tick=3, reason="Duplicate", event_id="E-3")
        with self.assertRaises(FrozenInstanceError):
            p.roles[0].status = "ENDED"


if __name__ == "__main__":
    unittest.main()
