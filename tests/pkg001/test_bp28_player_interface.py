import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP28PlayerCommandTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def _file_charge(self):
        commands = [
            'legal create LR-1 CASE-1 PERSON-1 OFFENCE-1 SRC-1 "Refer for review"',
            'legal submit LR-1 "Submit referral"',
            'legal decide LR-1 CHARGE DEC-1 CHG-1 "NPC legal officer authorises charge"',
            'legal file LR-1 COURT-1 FILING-1 "NPC prosecutor files charge"',
        ]
        for command in commands:
            result = self.interface.execute(command)
            self.assertTrue(result.ok, result.message)

    def test_court_show_and_material_require_record_person_and_source_permissions(self):
        self._file_charge()
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute("court receive CP-SECURE LR-1 FILING-1").ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "court:CP-SECURE"
            )
        )
        denied_case = self.interface.execute("court show CP-SECURE")
        self.assertFalse(denied_case.ok)
        self.assertIn("BP42 access denied", denied_case.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "court:CP-SECURE", "case:CASE-1", "person:PERSON-1"
                }
            )
        )
        shown = self.interface.execute("court show CP-SECURE")
        self.assertTrue(shown.ok, shown.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp28.court.material"
                or (action == "read" and resource in {
                    "court:CP-SECURE", "case:CASE-1", "person:PERSON-1"
                })
            )
        )
        denied_material = self.interface.execute(
            'court material CP-SECURE EVIDENCE-SECURE ADMITTED "Admit evidence"'
        )
        self.assertFalse(denied_material.ok)
        self.assertIn("BP42 access denied", denied_material.message)
        self.assertEqual(self.interface._court_proceedings["CP-SECURE"].material_refs, ())

    def test_court_command_grammar(self):
        for command in (
            "court list",
            "court receive CP-1 LR-1 FILING-1",
            "court show CP-1",
            'court hearing CP-1 HEARING-1 "List hearing"',
            'court hear CP-1 HELD "Hearing held"',
            'court material CP-1 EXHIBIT-V2 ADMITTED "Admitted"',
            'court verdict CP-1 GUILTY JUDGMENT-1 "Verdict"',
            'court order CP-1 ORDER-1 SENTENCE SENT-1 "Sentence"',
        ):
            self.assertTrue(parse_player_command(command).ok, command)
        self.assertFalse(parse_player_command("court hear CP-1 MAYBE \"Bad\"").ok)
        self.assertFalse(parse_player_command('court order CP-1 ORDER-1 SENTENCE - "Bad"').ok)

    def test_bp27_filing_to_court_hearing_verdict_and_order(self):
        self._file_charge()
        received = self.interface.execute("court receive CP-1 LR-1 FILING-1")
        self.assertTrue(received.ok, received.message)
        self.assertTrue(self.interface.execute('court hearing CP-1 H-1 "First hearing"').ok)
        self.assertTrue(self.interface.execute('court hear CP-1 HELD "Hearing held by NPC judge"').ok)
        self.assertTrue(self.interface.execute('court material CP-1 EXHIBIT-V2 ADMITTED "NPC judge admits exhibit version"').ok)
        verdict = self.interface.execute('court verdict CP-1 GUILTY JUDGMENT-1 "NPC judge records verdict"')
        self.assertTrue(verdict.ok, verdict.message)
        self.assertIn("DECIDED", verdict.message)
        order = self.interface.execute('court order CP-1 ORDER-1 SENTENCE SENTENCE-1 "NPC judge issues sentence order"')
        self.assertTrue(order.ok, order.message)
        shown = self.interface.execute("court show CP-1")
        self.assertIn("GUILTY", shown.message)
        self.assertIn("SENTENCE-1", shown.message)
        self.assertIn("EXHIBIT-V2", shown.message)
        self.assertIn("npc-director:judge", shown.message)
        self.assertIn("CP-1", self.interface.execute("court list").message)

    def test_court_rejects_unfiled_or_non_charge_bp27_referral(self):
        self.assertTrue(self.interface.execute(
            'legal create LR-NO CASE-1 PERSON-1 OFFENCE-1 SRC-1 "Review"'
        ).ok)
        self.assertTrue(self.interface.execute('legal submit LR-NO "Submit"').ok)
        self.assertTrue(self.interface.execute(
            'legal decide LR-NO NO_CHARGE DEC-NO - "No charge"'
        ).ok)
        blocked = self.interface.execute("court receive CP-NO LR-NO FILING-NO")
        self.assertFalse(blocked.ok)
        self.assertFalse(self.interface.execute("court show CP-NO").ok)


if __name__ == "__main__":
    unittest.main()
