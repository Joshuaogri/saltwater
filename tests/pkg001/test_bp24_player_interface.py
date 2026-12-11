import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP24ForensicPlayerAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_forensic_request_requires_case_and_exhibit_grants(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp24.forensics.request"
        )
        denied = self.interface.execute(
            'forensics request FX-DENIED CASE-1 EX-1 "Case question" "What can be established?" TRACE METHOD-1 AUTH-1'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertNotIn("FX-DENIED", self.interface._forensic_examinations)

    def test_forensic_show_requires_record_case_and_exhibit_source_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute(
            'forensics request FX-SECURE CASE-1 EX-1 "Case question" "What can be established?" TRACE METHOD-1 AUTH-1'
        )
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

    def test_forensic_mutations_require_action_specific_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute(
            'forensics request FX-ACTION CASE-1 EX-1 "Case question" "What can be established?" TRACE METHOD-1 AUTH-1'
        ).ok)
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "forensic:FX-ACTION", "case:CASE-1", "exhibit:EX-1", "source:EX-1"
                }
            )
        )
        denied = self.interface.execute(
            'forensics status FX-ACTION ACCEPTED NPC-EXAMINER METHOD-1 "Assign examiner"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertEqual(self.interface._forensic_examinations["FX-ACTION"].status, "REQUESTED")


if __name__ == "__main__":
    unittest.main()
