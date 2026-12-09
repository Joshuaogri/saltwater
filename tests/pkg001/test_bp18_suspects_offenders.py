import unittest
from dataclasses import FrozenInstanceError
from runtime.bp18_suspects_offenders import (
    SuspectError, create_role, transition, add_source, add_alternative,
    correct_role, authorised_role_view,
)


class BP18SuspectRoleTests(unittest.TestCase):
    def make_role(self, **kwargs):
        values = dict(role_id="sr-1", person_ref="person-4", case_id="case-9",
                      role="SUSPECT", basis="source-led allegation", source_refs=("source-1",),
                      actor="npc-director:director-1", tick=1, event_id="event-1")
        values.update(kwargs)
        return create_role(**values)

    def test_01_canonical_or_controlled_unresolved_identity(self):
        self.assertEqual(self.make_role().identity_kind, "BP03_PERSON")
        unresolved = self.make_role(identity_kind="UNRESOLVED")
        self.assertEqual(unresolved.identity_kind, "UNRESOLVED")
        with self.assertRaises(SuspectError):
            self.make_role(identity_kind="NEW_PERSON")

    def test_02_roles_and_case_status_are_distinct(self):
        self.assertEqual(self.make_role(role="PERSON_OF_INTEREST").role, "PERSON_OF_INTEREST")
        self.assertEqual(self.make_role().state, "PROPOSED")
        with self.assertRaises(SuspectError):
            self.make_role(role="CONVICTED")

    def test_03_basis_source_confidence_and_limits_required(self):
        role = self.make_role(confidence="LOW", limitations=("single uncorroborated source",), scope="specified conduct")
        self.assertEqual((role.confidence, role.limitations, role.scope), ("LOW", ("single uncorroborated source",), "specified conduct"))
        with self.assertRaises(SuspectError):
            self.make_role(basis="family association")
        with self.assertRaises(SuspectError):
            self.make_role(source_refs=())

    def test_04_status_transition_is_audited_and_validated(self):
        role = transition(self.make_role(), state="ACTIVE", actor="player", tick=2, event_id="event-2")
        self.assertEqual((role.state, len(role.events)), ("ACTIVE", 2))
        with self.assertRaises(SuspectError):
            transition(self.make_role(), state="EXCLUDED", actor="player", tick=2, event_id="event-2")

    def test_05_alternative_explanations_are_append_only(self):
        old = self.make_role()
        new = add_alternative(old, explanation="Witness disputes identification", actor="player", tick=2, event_id="event-2", source_ref="statement-2")
        self.assertEqual(old.alternatives, ())
        self.assertEqual(new.alternatives, ("Witness disputes identification",))
        self.assertEqual(new.basis, old.basis)

    def test_06_identity_resolution_never_auto_merges(self):
        first = self.make_role(person_ref="person-A")
        second = self.make_role(role_id="sr-2", person_ref="person-B", case_id="case-9")
        self.assertNotEqual(first.person_ref, second.person_ref)
        self.assertEqual((first.person_ref, second.person_ref), ("person-A", "person-B"))

    def test_07_cross_case_roles_remain_independent(self):
        first = self.make_role(case_id="case-A")
        second = self.make_role(role_id="sr-2", case_id="case-B")
        self.assertEqual((first.case_id, second.case_id), ("case-A", "case-B"))
        with self.assertRaises(SuspectError):
            authorised_role_view(first, case_id="case-B", principal="player")

    def test_08_bp18_does_not_claim_owner_authority(self):
        role = self.make_role(role="ACCUSED_PERSON")
        self.assertEqual(role.role, "ACCUSED_PERSON")
        self.assertNotIn("charge_id", authorised_role_view(role, case_id="case-9", principal="player"))

    def test_09_restricted_identity_fails_closed(self):
        role = self.make_role(sensitivity="SEALED", restricted_to=("authorised-reviewer",))
        with self.assertRaises(SuspectError):
            authorised_role_view(role, case_id="case-9", principal="player", include_restricted=True)
        self.assertEqual(authorised_role_view(role, case_id="case-9", principal="authorised-reviewer", include_restricted=True)["role_id"], "sr-1")

    def test_10_no_generator_truth_or_rank_fields_in_view(self):
        view = authorised_role_view(self.make_role(), case_id="case-9", principal="player")
        self.assertFalse({"culprit", "generator_truth", "probability_rank", "hidden_relevance"} & set(view))

    def test_11_corrections_and_sources_preserve_history(self):
        old = self.make_role()
        sourced = add_source(old, source_ref="statement-7", actor="player", tick=2, event_id="event-2")
        corrected = correct_role(sourced, correction="Original identification is disputed", actor="player", tick=3, event_id="event-3", source_ref="correction-1")
        self.assertEqual(old.source_refs, ("source-1",))
        self.assertEqual(corrected.basis, old.basis)
        self.assertEqual([e.action for e in corrected.events], ["CREATED", "SOURCE_ADDED", "CORRECTION_RECORDED"])

    def test_12_records_are_immutable_and_history_is_monotonic(self):
        role = self.make_role()
        with self.assertRaises(FrozenInstanceError):
            role.state = "CONVICTED"
        with self.assertRaises(SuspectError):
            transition(role, state="ACTIVE", actor="player", tick=1, event_id="event-2")


if __name__ == "__main__":
    unittest.main()
