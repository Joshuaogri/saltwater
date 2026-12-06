import unittest
from dataclasses import FrozenInstanceError
from runtime.bp18_suspects_offenders import SuspectError, create_role, transition, add_source


class BP18SuspectRoleTests(unittest.TestCase):
    def make_role(self):
        return create_role(role_id="sr-1", person_ref="person-4", case_id="case-9",
                           role="SUSPECT", basis="source-led allegation", source_refs=("source-1",),
                           actor="npc-director:director-1", tick=1, event_id="event-1")

    def test_role_references_existing_person_and_case(self):
        role = self.make_role()
        self.assertEqual((role.person_ref, role.case_id), ("person-4", "case-9"))

    def test_suspicion_starts_proposed_not_guilt(self):
        role = self.make_role()
        self.assertEqual((role.state, role.role), ("PROPOSED", "SUSPECT"))

    def test_role_requires_basis_and_source(self):
        with self.assertRaises(SuspectError):
            create_role(role_id="x", person_ref="p", case_id="c", role="SUSPECT",
                        basis="", source_refs=(), actor="player", tick=0, event_id="e")

    def test_status_transition_is_audited(self):
        role = transition(self.make_role(), state="ACTIVE", actor="player", tick=2, event_id="event-2")
        self.assertEqual((role.state, len(role.events)), ("ACTIVE", 2))

    def test_invalid_transition_rejected(self):
        with self.assertRaises(SuspectError):
            transition(self.make_role(), state="EXCLUDED", actor="player", tick=2, event_id="event-2")

    def test_duplicate_event_and_non_monotonic_tick_rejected(self):
        role = self.make_role()
        with self.assertRaises(SuspectError):
            transition(role, state="ACTIVE", actor="player", tick=1, event_id="event-1")
        with self.assertRaises(SuspectError):
            transition(role, state="ACTIVE", actor="player", tick=2, event_id="event-1")

    def test_sources_are_linked_and_history_append_only(self):
        old = self.make_role()
        new = add_source(old, source_ref="statement-7", actor="player", tick=2, event_id="event-2")
        self.assertEqual(old.source_refs, ("source-1",))
        self.assertEqual(new.source_refs, ("source-1", "statement-7"))

    def test_records_are_immutable(self):
        with self.assertRaises(FrozenInstanceError):
            self.make_role().state = "CONVICTED"


if __name__ == "__main__":
    unittest.main()
