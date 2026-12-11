import unittest
from runtime.bp31_professional_standards import (
    StandardsError, create_matter, add_allegation, add_source_reference,
    set_status, record_finding, record_outcome,
    prepare_standards_output, BP31AccessError,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


def matter():
    return create_matter(matter_id="PS1", matter_type="PUBLIC_COMPLAINT",
        subject_refs=("OFFICER1",), actor_ref="npc-director:intake",
        tick=1, event_id="E1", reason="Complaint received")


def progressed():
    m = add_allegation(matter(), allegation_ref="ALG1",
        actor_ref="npc-director:screening", tick=2, event_id="E2",
        reason="Allegation recorded")
    m = add_source_reference(m, source_ref="INCIDENT1",
        actor_ref="npc-director:screening", tick=3, event_id="E3",
        reason="Link original incident")
    m = set_status(m, status="SCREENING", actor_ref="npc-director:screening",
        tick=4, event_id="E4", reason="Screening")
    m = set_status(m, status="ACCEPTED", actor_ref="npc-director:reviewer",
        tick=5, event_id="E5", reason="Within remit")
    m = set_status(m, status="INVESTIGATING", actor_ref="npc-director:investigator",
        tick=6, event_id="E6", reason="Investigation opened")
    m = set_status(m, status="REVIEW", actor_ref="npc-director:investigator",
        tick=7, event_id="E7", reason="Investigation submitted")
    return m


class BP31ProfessionalStandardsTests(unittest.TestCase):
    def test_standards_view_requires_bp42_record_source_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "standards:PS1", "standards_review"),
            GameGrant(GameActorKind.PLAYER, "read", "source:OFFICER1",
                      "standards_review:source"),
            GameGrant(GameActorKind.PLAYER, "read", "source:INCIDENT1",
                      "standards_review:source"),
            GameGrant(GameActorKind.PLAYER, "standards.read_field",
                      "standards:PS1/field/status", "standards_review"),
        ), InMemoryGameAccessAudit(), "bp31-output-test")
        visible = prepare_standards_output(
            policy, actor=actor, matter=progressed(), action="read",
            purpose="standards_review", fields=("status", "outcome"),
        )
        self.assertEqual(visible, {"status": "REVIEW"})
        with self.assertRaises(BP31AccessError):
            prepare_standards_output(
                policy, actor=actor, matter=progressed(), action="export",
                purpose="standards_review", fields=("status",),
            )

    def test_receives_matter_and_links_subject(self):
        m = matter()
        self.assertEqual(m.status, "RECEIVED")
        self.assertEqual(m.subject_refs, ("OFFICER1",))

    def test_duplicate_allegation_rejected(self):
        m = add_allegation(matter(), allegation_ref="ALG1",
            actor_ref="player", tick=2, event_id="E2", reason="Allegation")
        with self.assertRaises(StandardsError):
            add_allegation(m, allegation_ref="ALG1", actor_ref="player",
                tick=3, event_id="E3", reason="Duplicate")

    def test_investigation_requires_allegation(self):
        m = set_status(matter(), status="SCREENING", actor_ref="player",
            tick=2, event_id="E2", reason="Screen")
        m = set_status(m, status="ACCEPTED", actor_ref="player",
            tick=3, event_id="E3", reason="Accept")
        with self.assertRaises(StandardsError):
            set_status(m, status="INVESTIGATING", actor_ref="player",
                tick=4, event_id="E4", reason="No allegation")

    def test_finding_requires_review_and_linked_source(self):
        m = progressed()
        with self.assertRaises(StandardsError):
            record_finding(m, allegation_ref="ALG1", finding="SUBSTANTIATED",
                rationale="Finding", source_refs=("UNKNOWN",), actor_ref="player",
                tick=8, event_id="E8", reason="Unsupported source")

    def test_records_finding_without_changing_source(self):
        m = record_finding(progressed(), allegation_ref="ALG1",
            finding="INCONCLUSIVE", rationale="Insufficient material",
            source_refs=("INCIDENT1",), actor_ref="npc-director:reviewer",
            tick=8, event_id="E8", reason="Review finding")
        self.assertEqual(m.findings[0].finding, "INCONCLUSIVE")
        self.assertEqual(m.source_refs, ("INCIDENT1",))

    def test_outcome_requires_decision_and_authority(self):
        m = record_finding(progressed(), allegation_ref="ALG1",
            finding="NOT_SUBSTANTIATED", rationale="Not established",
            source_refs=("INCIDENT1",), actor_ref="player",
            tick=8, event_id="E8", reason="Finding")
        m = set_status(m, status="DECIDED", actor_ref="npc-director:chair",
            tick=9, event_id="E9", reason="Decision reviewed")
        with self.assertRaises(StandardsError):
            record_outcome(m, outcome="NO_ACTION", authority_ref="",
                actor_ref="npc-director:chair", tick=10, event_id="E10",
                reason="Missing authority")

    def test_records_outcome_separately_from_finding(self):
        m = record_finding(progressed(), allegation_ref="ALG1",
            finding="SUBSTANTIATED", rationale="Supported by source",
            source_refs=("INCIDENT1",), actor_ref="player",
            tick=8, event_id="E8", reason="Finding")
        m = set_status(m, status="DECIDED", actor_ref="npc-director:chair",
            tick=9, event_id="E9", reason="Decision")
        m = record_outcome(m, outcome="REFERRAL_TO_DISCIPLINE",
            authority_ref="AUTH1", actor_ref="npc-director:chair",
            tick=10, event_id="E10", reason="Refer to BP07/BP33 owners")
        self.assertEqual(m.outcome, "REFERRAL_TO_DISCIPLINE")
        self.assertEqual(m.findings[0].finding, "SUBSTANTIATED")

    def test_history_and_actor_rules(self):
        m = matter()
        with self.assertRaises(StandardsError):
            set_status(m, status="SCREENING", actor_ref="player",
                tick=0, event_id="E2", reason="Backwards time")
        with self.assertRaises(PermissionError):
            create_matter(matter_id="PS2", matter_type="INTERNAL",
                subject_refs=(), actor_ref="unregistered", tick=1,
                event_id="E1", reason="Bad actor")


class BP31PlayerCommandAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)
        self.assertTrue(self.interface.execute(
            'standards create PS-PLAYER COMPLAINT OFFICER-1 "Player complaint intake"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards source PS-PLAYER INCIDENT-1 "Link source record"'
        ).ok)

    def test_standards_show_requires_matter_subject_and_source_grants(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "standards:PS-PLAYER"
            )
        )
        denied_subject = self.interface.execute("standards show PS-PLAYER")
        self.assertFalse(denied_subject.ok)
        self.assertIn("BP42 access denied", denied_subject.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "standards:PS-PLAYER", "person:OFFICER-1"
                }
            )
        )
        denied_source = self.interface.execute("standards show PS-PLAYER")
        self.assertFalse(denied_source.ok)
        self.assertIn("BP42 access denied", denied_source.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        visible = self.interface.execute("standards show PS-PLAYER")
        self.assertTrue(visible.ok, visible.message)
        self.assertIn("INCIDENT-1", visible.message)

    def test_standards_list_filters_matter_without_record_and_subject_grants(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "list" and resource == "standards:register"
            )
        )
        hidden = self.interface.execute("standards list")
        self.assertTrue(hidden.ok, hidden.message)
        self.assertNotIn("PS-PLAYER", hidden.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        visible = self.interface.execute("standards list")
        self.assertIn("PS-PLAYER", visible.message)

    def test_standards_create_and_mutations_require_action_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: False)
        denied_create = self.interface.execute(
            'standards create PS-DENIED COMPLAINT OFFICER-2 "Denied intake"'
        )
        self.assertFalse(denied_create.ok)
        self.assertNotIn("PS-DENIED", self.interface._standards_matters)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        denied_allegation = self.interface.execute(
            'standards allegation PS-PLAYER ALG-1 "Allowed allegation"'
        )
        self.assertTrue(denied_allegation.ok, denied_allegation.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp31.standards.source"
        )
        denied_source = self.interface.execute(
            'standards source PS-PLAYER INCIDENT-2 "Denied source link"'
        )
        self.assertFalse(denied_source.ok)
        self.assertIn("BP42 access denied", denied_source.message)
        self.assertNotIn("INCIDENT-2", self.interface._standards_matters["PS-PLAYER"].source_refs)


if __name__ == "__main__":
    unittest.main()
