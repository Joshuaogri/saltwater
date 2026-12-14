import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP29PlayerCommandTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def _sentence(self, include_release=False):
        commands = [
            'legal create LR-29 CASE-29 PERSON-29 OFFENCE-29 SRC-29 "Send for review"',
            'legal submit LR-29 "Submit referral"',
            'legal decide LR-29 CHARGE DEC-29 CHG-29 "NPC legal officer authorises charge"',
            'legal file LR-29 COURT-29 FILING-29 "NPC prosecutor files charge"',
            "court receive CP-29 LR-29 FILING-29",
            'court hearing CP-29 HEARING-29 "List hearing"',
            'court hear CP-29 HELD "NPC judge holds hearing"',
            'court verdict CP-29 GUILTY JUDGMENT-29 "NPC judge records guilty verdict"',
            'court order CP-29 SENTENCE-ORDER SENTENCE SENTENCE-29 "NPC judge issues sentence"',
        ]
        if include_release:
            commands.append(
                'court order CP-29 RELEASE-ORDER RELEASE - "NPC judge orders release"'
            )
        for command in commands:
            result = self.interface.execute(command)
            self.assertTrue(result.ok, f"{command}: {result.message}")

    def test_corrections_record_requires_court_person_and_action_grants(self):
        self._sentence(include_release=True)
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp29.corrections.receive"
        )
        denied_court = self.interface.execute(
            'corrections receive EX-DENIED CP-29 PERSON-29 SENTENCE-29 CUSTODIAL FACILITY-29 "Denied receive"'
        )
        self.assertFalse(denied_court.ok)
        self.assertIn("BP42 access denied", denied_court.message)
        self.assertNotIn("EX-DENIED", self.interface._corrections)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        received = self.interface.execute(
            'corrections receive EX-SECURE CP-29 PERSON-29 SENTENCE-29 CUSTODIAL FACILITY-29 "Receive protected sentence"'
        )
        self.assertTrue(received.ok, received.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "corrections:EX-SECURE"
            )
        )
        denied_person = self.interface.execute("corrections show EX-SECURE")
        self.assertFalse(denied_person.ok)
        self.assertIn("BP42 access denied", denied_person.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "person:PERSON-29", "court:CP-29"
                }
            )
        )
        denied_action = self.interface.execute(
            'corrections admit EX-SECURE ADMISSION-SECURE "Admit without person grant"'
        )
        self.assertFalse(denied_action.ok)
        self.assertIn("BP42 access denied", denied_action.message)
        self.assertEqual(self.interface._corrections["EX-SECURE"].status, "RECEIVED")

    def test_custodial_sentence_admission_and_court_ordered_release(self):
        self._sentence(include_release=True)
        received = self.interface.execute(
            'corrections receive EX-29 CP-29 PERSON-29 SENTENCE-29 CUSTODIAL FACILITY-29 "Receive sentence"'
        )
        self.assertTrue(received.ok, received.message)
        admitted = self.interface.execute(
            'corrections admit EX-29 ADMISSION-29 "Receiving NPC accepts admission"'
        )
        self.assertTrue(admitted.ok, admitted.message)
        wrong_order = self.interface.execute(
            'corrections release EX-29 WRONG-RELEASE SENTENCE-ORDER "Sentence order is not a release order"'
        )
        self.assertFalse(wrong_order.ok)
        released = self.interface.execute(
            'corrections release EX-29 RELEASE-29 RELEASE-ORDER "Execute court release order"'
        )
        self.assertTrue(released.ok, released.message)
        shown = self.interface.execute("corrections show EX-29")
        self.assertIn("RELEASED", shown.message)
        self.assertIn("FACILITY-29", shown.message)
        self.assertIn("ADMISSION-29", shown.message)
        self.assertIn("RELEASE-29", shown.message)
        self.assertIn("npc-director:receiving-officer", shown.message)
        self.assertIn("EX-29", self.interface.execute("corrections list").message)

    def test_community_supervision_and_authorised_completion(self):
        self._sentence()
        received = self.interface.execute(
            'corrections receive EX-COMM CP-29 PERSON-29 SENTENCE-29 COMMUNITY - "Receive community sentence"'
        )
        self.assertTrue(received.ok, received.message)
        started = self.interface.execute(
            'corrections supervise EX-COMM SUP-29 "NPC supervisor starts supervision"'
        )
        self.assertTrue(started.ok, started.message)
        completed = self.interface.execute(
            'corrections complete EX-COMM AUTH-29 "NPC officer confirms completion"'
        )
        self.assertTrue(completed.ok, completed.message)
        shown = self.interface.execute("corrections show EX-COMM")
        self.assertIn("COMPLETED", shown.message)
        self.assertIn("SUP-29", shown.message)
        self.assertIn("AUTH-29", shown.message)

    def test_rejects_unlinked_sentence_and_release_without_release_order(self):
        self._sentence()
        wrong_person = self.interface.execute(
            'corrections receive EX-BAD CP-29 OTHER-PERSON SENTENCE-29 CUSTODIAL FACILITY-29 "Wrong person"'
        )
        self.assertFalse(wrong_person.ok)
        self.assertTrue(self.interface.execute(
            'corrections receive EX-OK CP-29 PERSON-29 SENTENCE-29 CUSTODIAL FACILITY-29 "Receive sentence"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'corrections admit EX-OK ADMISSION-OK "Accepted"'
        ).ok)
        blocked = self.interface.execute(
            'corrections release EX-OK RELEASE-OK NOT-A-COURT-ORDER "Invalid release"'
        )
        self.assertFalse(blocked.ok)

    def test_corrections_command_grammar(self):
        commands = (
            "corrections list",
            "corrections show EX-1",
            'corrections receive EX-1 CP-1 PERSON-1 SENT-1 CUSTODIAL FACILITY-1 "Receive"',
            'corrections receive EX-2 CP-1 PERSON-1 SENT-1 COMMUNITY - "Receive"',
            'corrections admit EX-1 ADM-1 "Accepted"',
            'corrections supervise EX-2 SUP-1 "Start"',
            'corrections complete EX-2 AUTH-1 "Complete"',
            'corrections release EX-1 REL-1 ORDER-1 "Release"',
        )
        for command in commands:
            self.assertTrue(parse_player_command(command).ok, command)
        self.assertFalse(parse_player_command(
            'corrections receive EX-1 CP-1 PERSON-1 SENT-1 CUSTODIAL - "Missing facility"'
        ).ok)
        self.assertFalse(parse_player_command(
            'corrections receive EX-1 CP-1 PERSON-1 SENT-1 COMMUNITY FACILITY-1 "Unexpected facility"'
        ).ok)
        self.assertFalse(parse_player_command("corrections admit EX-1").ok)


if __name__ == "__main__":
    unittest.main()
