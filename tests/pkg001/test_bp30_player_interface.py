import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP30GovernancePlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_record_show_list_suspend_and_reactivate(self):
        recorded = self.interface.execute(
            'governance record DEC-30 POLICY POLICE_SERVICE APPROVED AUTH-30 "NPC governor approves the policy"'
        )
        self.assertTrue(recorded.ok, recorded.message)
        shown = self.interface.execute("governance show DEC-30")
        self.assertIn("APPROVED", shown.message)
        self.assertIn("Active: YES", shown.message)
        self.assertIn("npc-director:governor", shown.message)
        self.assertIn("DEC-30", self.interface.execute("governance list").message)

        suspended = self.interface.execute(
            'governance status DEC-30 SUSPENDED AUTH-31 "NPC governor suspends pending review"'
        )
        self.assertTrue(suspended.ok, suspended.message)
        self.assertIn("Active: NO", self.interface.execute("governance show DEC-30").message)

        resumed = self.interface.execute(
            'governance status DEC-30 APPROVED AUTH-32 "NPC governor restores approval"'
        )
        self.assertTrue(resumed.ok, resumed.message)
        self.assertIn("Active: YES", self.interface.execute("governance show DEC-30").message)

    def test_revoked_decision_cannot_be_reactivated(self):
        self.assertTrue(self.interface.execute(
            'governance record DEC-REVOKE ORDER UNIT-01 APPROVED AUTH-1 "Approve unit direction"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'governance status DEC-REVOKE REVOKED AUTH-2 "NPC governor revokes decision"'
        ).ok)
        blocked = self.interface.execute(
            'governance status DEC-REVOKE APPROVED AUTH-3 "Attempt to restore revoked decision"'
        )
        self.assertFalse(blocked.ok)
        self.assertIn("invalid decision transition", blocked.message)

    def test_refused_and_deferred_decisions_are_not_active(self):
        for decision_id, status in (("DEC-REFUSED", "REFUSED"), ("DEC-DEFERRED", "DEFERRED")):
            result = self.interface.execute(
                f'governance record {decision_id} POLICY SCOPE-1 {status} AUTH-1 "NPC governor records outcome"'
            )
            self.assertTrue(result.ok, result.message)
            shown = self.interface.execute(f"governance show {decision_id}")
            self.assertIn("Active: NO", shown.message)

    def test_governance_command_grammar(self):
        for command in (
            "governance list",
            "governance show DEC-1",
            'governance record DEC-1 POLICY SCOPE-1 APPROVED AUTH-1 "Approved"',
            'governance record DEC-2 POLICY SCOPE-1 APPROVED_WITH_CONDITIONS AUTH-1 "Conditional"',
            'governance record DEC-3 POLICY SCOPE-1 REFUSED AUTH-1 "Refused"',
            'governance record DEC-4 POLICY SCOPE-1 DEFERRED AUTH-1 "Deferred"',
            'governance status DEC-1 SUSPENDED AUTH-2 "Suspend"',
            'governance status DEC-1 REVOKED AUTH-2 "Revoke"',
        ):
            self.assertTrue(parse_player_command(command).ok, command)
        self.assertFalse(parse_player_command(
            'governance record DEC-1 POLICY SCOPE-1 INVALID AUTH-1 "Bad status"'
        ).ok)
        self.assertFalse(parse_player_command("governance show").ok)
        self.assertFalse(parse_player_command(
            'governance status DEC-1 INVALID AUTH-2 "Bad transition"'
        ).ok)


if __name__ == "__main__":
    unittest.main()
