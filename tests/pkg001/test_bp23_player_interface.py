import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.bp23_evidence_store import PostgresBP23EvidenceStore
from runtime.bp38_record_store import InMemoryRecordStore


class BP23EvidencePlayerAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_exhibit_registration_requires_source_scene_and_case_grants(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp23.evidence.register"
        )
        denied = self.interface.execute(
            'evidence register EX-DENIED BIOLOGICAL SRC-1 SCENE-1 CASE-1 "Protected exhibit"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertNotIn("EX-DENIED", self.interface._exhibits)

    def test_exhibit_show_requires_record_source_scene_case_and_custodian_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute(
            'evidence register EX-SECURE BIOLOGICAL SRC-1 SCENE-1 CASE-1 "Protected exhibit"'
        )
        self.assertTrue(created.ok, created.message)
        self.assertTrue(self.interface.execute(
            "evidence custody EX-SECURE CUSTODIAN-1 LOCATION-1"
        ).ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "exhibit:EX-SECURE"
            )
        )
        denied_source = self.interface.execute("evidence show EX-SECURE")
        self.assertFalse(denied_source.ok)
        self.assertIn("BP42 access denied", denied_source.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                (action == "read" and resource in {
                    "exhibit:EX-SECURE", "source:SRC-1", "scene:SCENE-1",
                    "case:CASE-1", "custodian:CUSTODIAN-1", "location:LOCATION-1"
                }) or (
                    action == "read_field" and resource.startswith("exhibit:EX-SECURE/field/")
                )
            )
        )
        shown = self.interface.execute("evidence show EX-SECURE")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("EX-SECURE", shown.message)

    def test_durable_exhibit_is_restored_by_a_new_player_interface(self):
        store = PostgresBP23EvidenceStore(InMemoryRecordStore())

        def new_interface():
            kernel = RuntimeKernel(InMemoryRuntimeStore())
            interface = PlayerCommandInterface(
                kernel, PlayerProfile("bp23-player", "BP23 Player"),
                evidence_store=store,
            )
            interface.set_bp42_authorizer(lambda action, resource, purpose: True)
            kernel.transition(Lifecycle.READY)
            kernel.close_bootstrap()
            self.assertTrue(interface.execute("start").ok)
            return interface

        first = new_interface()
        created = first.execute(
            'evidence register EX-RESTART BIOLOGICAL SRC-RESTART SCENE-RESTART CASE-RESTART "Recovered sample"'
        )
        self.assertTrue(created.ok, created.message)

        restarted = new_interface()
        shown = restarted.execute("evidence show EX-RESTART")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("EX-RESTART", shown.message)
        self.assertIn("Recovered sample", shown.message)

    def test_disclosure_and_court_production_return_only_selected_fields(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute(
            'evidence register EX-DISC BIOLOGICAL SRC-DISC - - "Protected exhibit description"'
        ).ok)
        disclosure = self.interface.execute(
            'evidence disclose EX-DISC DISC-1 RECIPIENT-1 BP27:AUTH-1 description "Authorised disclosure"'
        )
        self.assertTrue(disclosure.ok, disclosure.message)
        self.assertIn("Protected exhibit description", disclosure.message)
        self.assertNotIn("BIOLOGICAL", disclosure.message)
        stored = self.interface._exhibits["EX-DISC"]
        self.assertTrue(stored.disclosures[0].source_version_ref.startswith("BP23-SHA256:"))

        production = self.interface.execute(
            'evidence court EX-DISC PROD-1 BP28:COURT-1 BP28:ORDER-1 category "Court production"'
        )
        self.assertTrue(production.ok, production.message)
        self.assertIn("category: 'BIOLOGICAL'", production.message)
        self.assertNotIn("Protected exhibit description", production.message)
        self.assertEqual(len(self.interface._exhibits['EX-DISC'].court_productions), 1)

    def test_evidence_transfer_requires_action_and_recipient_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute(
            'evidence register EX-TRANSFER BIOLOGICAL SRC-2 - CASE-2 "Transfer test"'
        ).ok)
        self.assertTrue(self.interface.execute(
            "evidence custody EX-TRANSFER CUSTODIAN-1 LOCATION-1"
        ).ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp23.evidence.transfer"
                or (action == "read" and resource in {
                    "exhibit:EX-TRANSFER", "source:SRC-2", "case:CASE-2",
                    "custodian:CUSTODIAN-1", "location:LOCATION-1"
                })
            )
        )
        denied = self.interface.execute(
            'evidence transfer EX-TRANSFER TR-1 CUSTODIAN-2 "Move to secure store"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertEqual(self.interface._exhibits["EX-TRANSFER"].current_custodian_ref, "CUSTODIAN-1")


if __name__ == "__main__":
    unittest.main()
