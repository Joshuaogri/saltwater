import unittest
from dataclasses import FrozenInstanceError
from runtime.bp18_suspects_offenders import (
    SuspectError, create_role, transition, add_source, add_alternative,
    correct_role, authorised_role_view, authorised_role_view_bp42,
    link_bp27_legal_process, persist_role_bp38, bind_bp03_identity,
)
from runtime.bp42_game_access import (GameAccessPolicy, GameActor, GameActorKind, GameGrant, InMemoryGameAccessAudit)
from runtime.bp27_legal_processes import create_referral, submit_referral, decide_referral
from runtime.bp38_record_store import InMemoryRecordStore


class BP18SuspectRoleTests(unittest.TestCase):
    def make_role(self, **kwargs):
        values = dict(role_id="sr-1", person_ref="person-4", case_id="case-9",
                      role="SUSPECT", basis="source-led allegation", source_refs=("source-1",),
                      actor="npc-director:director-1", tick=1, event_id="event-1")
        values.update(kwargs)
        return create_role(**values)

    def test_01_canonical_or_controlled_unresolved_identity(self):
        self.assertEqual(self.make_role().identity_kind, "UNRESOLVED")
        canonical = self.make_role(identity_kind="BP03_PERSON", bp03_person_id=42)
        self.assertEqual((canonical.identity_kind, canonical.bp03_person_id), ("BP03_PERSON", 42))
        unresolved = self.make_role(identity_kind="UNRESOLVED")
        self.assertEqual(unresolved.identity_kind, "UNRESOLVED")
        with self.assertRaises(SuspectError):
            self.make_role(identity_kind="NEW_PERSON")
        with self.assertRaises(SuspectError):
            self.make_role(identity_kind="BP03_PERSON")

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


    def test_13_bp42_controls_each_role_field_and_denies_by_default(self):
        role = self.make_role()
        player = GameActor("player:primary", GameActorKind.PLAYER)
        denied_policy = GameAccessPolicy((), InMemoryGameAccessAudit())
        with self.assertRaises(SuspectError):
            authorised_role_view_bp42(role, actor=player, policy=denied_policy)
        resource = f"case/{role.case_id}/suspect-role/{role.role_id}/field/*"
        policy = GameAccessPolicy((GameGrant(GameActorKind.PLAYER, "suspect.read", resource, "active_play"),), InMemoryGameAccessAudit())
        view = authorised_role_view_bp42(role, actor=player, policy=policy)
        self.assertEqual(view["role_id"], role.role_id)
        self.assertNotIn("generator_truth", view)

    def test_14_bp27_charge_must_match_person_case_and_be_authorised(self):
        role = self.make_role()
        referral = create_referral(referral_id="ref-1", case_ref=role.case_id, person_ref=role.person_ref,
            offence_ref="offence-1", source_refs=("source-1",), actor_ref="player",
            tick=2, event_id="legal-1", reason="refer for review")
        submitted = submit_referral(referral, actor_ref="player", tick=3, event_id="legal-2", reason="submit")
        authorised = decide_referral(submitted, decision="CHARGE", decision_ref="decision-1",
            actor_ref="npc-director:legal", tick=4, event_id="legal-3", reason="legal decision", charge_ref="charge-1")
        linked = link_bp27_legal_process(role, legal_process=authorised, actor="player", tick=2, event_id="event-2")
        self.assertEqual(linked.legal_process_refs, ("ref-1",))
        wrong = create_referral(referral_id="ref-2", case_ref=role.case_id, person_ref="person-other",
            offence_ref="offence-1", source_refs=("source-1",), actor_ref="player",
            tick=2, event_id="legal-4", reason="wrong person")
        wrong = submit_referral(wrong, actor_ref="player", tick=3, event_id="legal-5", reason="submit")
        wrong = decide_referral(wrong, decision="CHARGE", decision_ref="decision-2",
            actor_ref="npc-director:legal", tick=4, event_id="legal-6", reason="decision", charge_ref="charge-2")
        with self.assertRaises(SuspectError):
            link_bp27_legal_process(role, legal_process=wrong, actor="player", tick=2, event_id="event-3")

    def test_15_bp38_snapshot_is_typed_idempotent_and_preserves_case_identity(self):
        role = self.make_role()
        store = InMemoryRecordStore()
        record = persist_role_bp38(role, store=store, actor_ref="player", tick=2, idempotency_key="bp18-role:sr-1:v1")
        replay = persist_role_bp38(role, store=store, actor_ref="player", tick=2, idempotency_key="bp18-role:sr-1:v1")
        self.assertEqual(record.record_id, replay.record_id)
        self.assertEqual(record.owner_domain, "investigations")
        self.assertEqual(set(record.references), {"case:case-9", "person:person-4"})
        self.assertEqual(record.payload()["role_id"], "sr-1")

    def test_16_bp42_field_deny_overrides_partial_access(self):
        role = self.make_role()
        player = GameActor("player:primary", GameActorKind.PLAYER)
        resource = f"case/{role.case_id}/suspect-role/{role.role_id}/field/*"
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "suspect.read", resource, "active_play"),
            GameGrant(GameActorKind.PLAYER, "suspect.read", f"{resource[:-1]}basis", "active_play", False),
        ), InMemoryGameAccessAudit())
        with self.assertRaises(SuspectError):
            authorised_role_view_bp42(role, actor=player, policy=policy)

    def test_17_bp03_identity_binding_requires_exact_existing_canonical_row(self):
        role = self.make_role()
        bound = bind_bp03_identity(
            role, canonical_person={"person_id": 731, "source_ref": role.person_ref},
            actor="player", tick=2, event_id="event-2")
        self.assertEqual((bound.identity_kind, bound.bp03_person_id), ("BP03_PERSON", 731))
        self.assertEqual(role.identity_kind, "UNRESOLVED")
        self.assertEqual(bound.events[-1].action, "BP03_IDENTITY_BOUND")
        with self.assertRaises(SuspectError):
            bind_bp03_identity(role, canonical_person={"person_id": 732, "source_ref": "other-ref"},
                               actor="player", tick=2, event_id="event-2")
        with self.assertRaises(SuspectError):
            bind_bp03_identity(role, canonical_person={"person_id": 0, "source_ref": role.person_ref},
                               actor="player", tick=2, event_id="event-2")

    def test_18_bp18_never_materialises_or_merges_bp03_people(self):
        role = self.make_role()
        with self.assertRaises(SuspectError):
            bind_bp03_identity(role, canonical_person={"person_id": True, "source_ref": role.person_ref},
                               actor="player", tick=2, event_id="event-2")
        self.assertIsNone(role.bp03_person_id)
        self.assertEqual(role.identity_kind, "UNRESOLVED")

if __name__ == "__main__":
    unittest.main()
