import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP31ProfessionalStandardsPlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_full_complaint_to_finding_and_outcome(self):
        commands = (
            'standards create PS-31 COMPLAINT NPC-OFFICER-31 "Player files a conduct complaint"',
            'standards allegation PS-31 ALLEGATION-31 "Complaint alleges misuse of authority"',
            'standards source PS-31 SOURCE-31 "Link the original incident record"',
            'standards status PS-31 SCREENING "NPC standards officer screens the matter"',
            'standards status PS-31 ACCEPTED "NPC standards officer accepts the matter"',
            'standards status PS-31 INVESTIGATING "NPC investigator opens an investigation"',
            'standards status PS-31 REVIEW "NPC investigator submits the matter for review"',
            'standards finding PS-31 ALLEGATION-31 SUBSTANTIATED SOURCE-31 "Evidence supports the allegation" "NPC reviewer records a substantiated finding"',
            'standards status PS-31 DECIDED "NPC standards authority finalises the finding"',
            'standards outcome PS-31 GUIDANCE AUTH-31 "NPC authority records guidance outcome"',
            'standards status PS-31 CLOSED "NPC officer closes the completed matter"',
        )
        for command in commands:
            result = self.interface.execute(command)
            self.assertTrue(result.ok, f"{command}: {result.message}")

        shown = self.interface.execute("standards show PS-31")
        self.assertIn("CLOSED", shown.message)
        self.assertIn("ALLEGATION-31 | SUBSTANTIATED", shown.message)
        self.assertIn("SOURCE-31", shown.message)
        self.assertIn("GUIDANCE", shown.message)
        self.assertIn("npc-director:standards-reviewer", shown.message)
        self.assertIn("PS-31", self.interface.execute("standards list").message)

    def test_finding_requires_an_allegation_and_linked_source(self):
        self.assertTrue(self.interface.execute(
            'standards create PS-BAD INTERNAL_REFERRAL NPC-2 "Internal referral received"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards allegation PS-BAD ALLEGATION-BAD "Record the allegation before investigation"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards status PS-BAD SCREENING "Screen matter"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards status PS-BAD ACCEPTED "Accept matter"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards status PS-BAD INVESTIGATING "Investigate matter"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards status PS-BAD REVIEW "Submit for review"'
        ).ok)
        blocked = self.interface.execute(
            'standards finding PS-BAD ALLEGATION-BAD INCONCLUSIVE SOURCE-MISSING "No source" "Attempt finding"'
        )
        self.assertFalse(blocked.ok)
        self.assertIn("linked source references", blocked.message)

    def test_cannot_decide_without_finding_or_record_outcome_early(self):
        self.assertTrue(self.interface.execute(
            'standards create PS-EARLY COMPLAINT NPC-3 "Complaint received"'
        ).ok)
        blocked = self.interface.execute(
            'standards outcome PS-EARLY NO_ACTION AUTH-3 "Premature outcome"'
        )
        self.assertFalse(blocked.ok)
        self.assertTrue(self.interface.execute(
            'standards allegation PS-EARLY ALG-EARLY "Record an allegation"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards status PS-EARLY SCREENING "Screen matter"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards status PS-EARLY ACCEPTED "Accept matter"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'standards status PS-EARLY INVESTIGATING "Investigate matter"'
        ).ok)
        blocked = self.interface.execute(
            'standards status PS-EARLY DECIDED "Skip review and finding"'
        )
        self.assertFalse(blocked.ok)

    def test_standards_command_grammar(self):
        commands = (
            "standards list",
            "standards show PS-1",
            'standards create PS-1 COMPLAINT NPC-1,NPC-2 "Create complaint"',
            'standards create PS-2 INTERNAL_REFERRAL NPC-3 "Create referral"',
            'standards allegation PS-1 ALG-1 "Record allegation"',
            'standards source PS-1 SRC-1 "Link source"',
            'standards status PS-1 SCREENING "Screen"',
            'standards finding PS-1 ALG-1 INCONCLUSIVE SRC-1 "Rationale" "Reason"',
            'standards outcome PS-1 NO_ACTION AUTH-1 "No action"',
        )
        for command in commands:
            self.assertTrue(parse_player_command(command).ok, command)
        self.assertFalse(parse_player_command(
            'standards create PS-1 INVALID NPC-1 "Bad type"'
        ).ok)
        self.assertFalse(parse_player_command(
            'standards finding PS-1 ALG-1 GUILTY SRC-1 "Rationale" "Reason"'
        ).ok)
        self.assertFalse(parse_player_command("standards show").ok)
        self.assertFalse(parse_player_command(
            'standards create PS-1 COMPLAINT NPC-1, "Bad subject list"'
        ).ok)


if __name__ == "__main__":
    unittest.main()
