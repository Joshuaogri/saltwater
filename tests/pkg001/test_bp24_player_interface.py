import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.bp23_evidence_management import (
    register_exhibit, accept_initial_custody, record_condition, submit_for_forensics,
)
from runtime.bp23_evidence_store import PostgresBP23EvidenceStore
from runtime.bp24_forensic_store import PostgresBP24ForensicStore
from runtime.bp38_record_store import InMemoryRecordStore


class BP24ForensicPlayerAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.evidence_store = PostgresBP23EvidenceStore(self.records)
        self.forensic_store = PostgresBP24ForensicStore(self.records)
        self.actor_ref = "player:player-1"
        self.seed_exhibit()
        self.interface = self.new_interface()
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)

    def seed_exhibit(self):
        exhibit = register_exhibit(
            exhibit_id="EX-1", description="Trace sample", category="TRACE",
            source_refs=("bp22:recovery-1",), scene_refs=("scene:SC-1",),
            case_refs=("CASE-1",), actor_ref="player", tick=1,
            event_id="EX-1:registered",
        )
        exhibit = accept_initial_custody(
            exhibit, custodian_ref="person:OFFICER-1", location_ref="location:STORE-1",
            actor_ref="npc-director:handler", tick=2, event_id="EX-1:custody",
        )
        exhibit = record_condition(
            exhibit, condition_id="COND-1", description="Sealed and intact",
            assessor_ref="person:OFFICER-1", tick=3,
            event_id="EX-1:condition", limitation="Visual assessment only",
            actor_ref="player",
        )
        exhibit = submit_for_forensics(
            exhibit, submission_ref="SUB-1", lab_ref="lab:TRACE-1",
            authority_ref="AUTH-1", actor_ref="player", tick=4,
            event_id="EX-1:submitted", purpose="Trace examination",
        )
        self.evidence_store.save_exhibit(exhibit, actor_ref=self.actor_ref)

    def new_interface(self):
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        interface = PlayerCommandInterface(
            kernel, PlayerProfile("player-1", "Saltwater Player"),
            evidence_store=self.evidence_store,
            forensic_store=self.forensic_store,
        )
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertTrue(interface.execute("start").ok)
        return interface

    def request(self, examination_id="FX-1"):
        return self.interface.execute(
            f'forensics request {examination_id} CASE-1 EX-1 "Trace examination" "What can be established?" TRACE METHOD-1 AUTH-1'
        )

    def test_forensic_request_requires_case_and_exhibit_grants(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp24.forensics.request"
        )
        denied = self.request("FX-DENIED")
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertIsNone(self.forensic_store.get_examination("FX-DENIED", actor_ref=self.actor_ref))

    def test_forensic_show_requires_record_case_and_exhibit_source_grants(self):
        created = self.request("FX-SECURE")
        self.assertTrue(created.ok, created.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "forensic:FX-SECURE"
            )
        )
        denied_case = self.interface.execute("forensics show FX-SECURE")
        self.assertFalse(denied_case.ok)
        self.assertIn("BP42 access denied", denied_case.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {"forensic:FX-SECURE", "case:CASE-1"}
            )
        )
        denied_exhibit = self.interface.execute("forensics show FX-SECURE")
        self.assertFalse(denied_exhibit.ok)
        self.assertIn("BP42 access denied", denied_exhibit.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        shown = self.interface.execute("forensics show FX-SECURE")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("EX-1", shown.message)
        self.assertIn("SUB-1", shown.message)
        self.assertIn("bp23", shown.message)

    def test_forensic_mutations_require_action_specific_grants(self):
        self.assertTrue(self.request("FX-ACTION").ok)
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "forensic:FX-ACTION", "case:CASE-1", "exhibit:EX-1", "source:EX-1"
                }
            )
        )
        denied = self.interface.execute(
            'forensics status FX-ACTION ACCEPTED npc-director:examiner-1 METHOD-1 v1 EQ-1 STD-1 COMP-1 VAL-1 "Method limitations" "Assign examiner"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertEqual(
            self.forensic_store.get_examination("FX-ACTION", actor_ref=self.actor_ref).status,
            "REQUESTED",
        )

    def test_durable_examination_survives_player_interface_restart(self):
        created = self.request("FX-RESTART")
        self.assertTrue(created.ok, created.message)
        restarted = self.new_interface()
        restarted.set_bp42_authorizer(lambda action, resource, purpose: True)
        shown = restarted.execute("forensics show FX-RESTART")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("FX-RESTART", shown.message)
        self.assertIn("SUB-1", shown.message)


if __name__ == "__main__":
    unittest.main()
