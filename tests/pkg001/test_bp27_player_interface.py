import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.bp27_legal_store import PostgresBP27LegalStore
from runtime.bp38_record_store import InMemoryRecordStore


class BP27PlayerCommandTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def _referral(self, referral_id="LR-1"):
        result = self.interface.execute(
            f'legal create {referral_id} CASE-1 PERSON-1 OFFENCE-1 SRC-1,SRC-2 "Refer for NPC legal review"'
        )
        self.assertTrue(result.ok, result.message)
        self.assertTrue(self.interface.execute(
            f'legal submit {referral_id} "Submit for NPC legal review"'
        ).ok)

    def test_legal_record_requires_case_person_and_source_permissions(self):
        # The fixture normally allows access; revoke all grants for this attempt.
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: action == "bp27.legal.create")
        denied = self.interface.execute(
            'legal create LR-DENIED CASE-DENIED PERSON-DENIED OFFENCE-DENIED SRC-DENIED "Denied"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertNotIn("LR-DENIED", self.interface._legal_processes)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute(
            'legal create LR-SECURE CASE-SECURE PERSON-SECURE OFFENCE-SECURE SRC-SECURE "Create protected referral"'
        )
        self.assertTrue(created.ok, created.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "legal:LR-SECURE"
            )
        )
        denied_case = self.interface.execute("legal show LR-SECURE")
        self.assertFalse(denied_case.ok)
        self.assertIn("BP42 access denied", denied_case.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "legal:LR-SECURE", "case:CASE-SECURE", "person:PERSON-SECURE"
                }
            )
        )
        denied_source = self.interface.execute("legal show LR-SECURE")
        self.assertFalse(denied_source.ok)
        self.assertIn("BP42 access denied", denied_source.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        shown = self.interface.execute("legal show LR-SECURE")
        self.assertTrue(shown.ok, shown.message)

    def test_charge_decision_disclosure_and_bp28_filing(self):
        self._referral()
        decision = self.interface.execute(
            'legal decide LR-1 CHARGE DEC-1 CHG-1 "NPC legal officer authorises charge"'
        )
        self.assertTrue(decision.ok, decision.message)
        self.assertIn("CHARGE_AUTHORISED", decision.message)
        self.assertTrue(self.interface.execute(
            'legal disclose LR-1 BP24:REPORT-1:V2 "Reference exact report version"'
        ).ok)
        filed = self.interface.execute(
            'legal file LR-1 BP28:COURT-1 FILING-1 "NPC prosecutor files authorised charge"'
        )
        self.assertTrue(filed.ok, filed.message)
        shown = self.interface.execute("legal show LR-1")
        self.assertIn("FILED", shown.message)
        self.assertIn("CHG-1", shown.message)
        self.assertIn("BP24:REPORT-1:V2", shown.message)
        self.assertIn("BP28:COURT-1", shown.message)
        self.assertIn("npc-director:legal-officer", shown.message)
        self.assertIn("npc-director:prosecutor", shown.message)
        self.assertIn("LR-1", self.interface.execute("legal list").message)

    def test_no_charge_and_defer_remain_distinct_and_cannot_be_filed(self):
        self._referral("LR-NO")
        no_charge = self.interface.execute(
            'legal decide LR-NO NO_CHARGE DEC-NO - "NPC legal officer declines charge"'
        )
        self.assertTrue(no_charge.ok, no_charge.message)
        self.assertIn("NO_CHARGE", no_charge.message)
        blocked = self.interface.execute(
            'legal file LR-NO BP28:COURT-1 FILING-NO "Attempt invalid filing"'
        )
        self.assertFalse(blocked.ok)

        self._referral("LR-DEFER")
        deferred = self.interface.execute(
            'legal decide LR-DEFER DEFER DEC-DEFER - "NPC legal officer requests more material"'
        )
        self.assertTrue(deferred.ok, deferred.message)
        self.assertIn("DEFERRED", deferred.message)
        shown = self.interface.execute("legal show LR-DEFER")
        self.assertIn("DEFERRED", shown.message)
        self.assertNotIn("CHG-", shown.message)


    def test_durable_legal_referral_survives_new_player_interface(self):
        records = InMemoryRecordStore()
        legal_store = PostgresBP27LegalStore(records)
        self.interface.legal_store = legal_store
        self._referral("LR-DURABLE")
        self.assertTrue(self.interface.execute(
            'legal decide LR-DURABLE CHARGE DEC-DURABLE CHG-DURABLE "Authorised by NPC legal officer"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'legal disclose LR-DURABLE BP24:REPORT-9:V3 "Exact report version"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'legal file LR-DURABLE BP28:COURT-9 FILING-DURABLE "File authorised charge"'
        ).ok)

        restarted = PlayerCommandInterface(
            RuntimeKernel(InMemoryRuntimeStore()),
            PlayerProfile("player-1", "Saltwater Player"),
            legal_store=legal_store,
        )
        restarted.set_bp42_authorizer(lambda action, resource, purpose: True)
        restarted.kernel.transition(Lifecycle.READY)
        restarted.kernel.close_bootstrap()
        self.assertTrue(restarted.execute("start").ok)
        shown = restarted.execute("legal show LR-DURABLE")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("FILED", shown.message)
        self.assertIn("CHG-DURABLE", shown.message)


if __name__ == "__main__":
    unittest.main()
