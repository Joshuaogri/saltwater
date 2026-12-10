"""BP15 player case command integration tests."""
import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class FakeCasePort:
    def __init__(self):
        self.calls = []

    def get_case(self, case_id):
        self.calls.append(("show", case_id))
        if case_id != "SW-CASE-15":
            return None
        return {
            "case_id": case_id, "title": "Terminal theft", "case_state": "ACTIVE",
            "owner_ref": "npc-director:owner-1", "last_event_tick": 8,
        }

    def assign_case_owner(self, **kwargs):
        self.calls.append(("assign", kwargs))
        return {
            "case_id": kwargs["case_id"],
            "owner_ref": kwargs["new_owner_ref"],
            "replayed": False,
        }


class BP15PlayerCaseCommandTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.port = FakeCasePort()
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-15", "Saltwater Player"),
            case_port=self.port,
        )

    def test_case_show_reads_the_existing_case_ledger(self):
        result = self.interface.execute("case show SW-CASE-15")
        self.assertTrue(result.ok, result.message)
        self.assertIn("Terminal theft", result.message)
        self.assertIn("npc-director:owner-1", result.message)
        self.assertEqual(self.port.calls, [("show", "SW-CASE-15")])

    def test_owner_assignment_uses_player_actor_current_tick_and_expected_owner(self):
        result = self.interface.execute(
            'case assign SW-CASE-15 npc-director:owner-1 npc-director:owner-2 "Reallocate workload" BP15:PLAYER-REQUEST case:owner:15'
        )
        self.assertTrue(result.ok, result.message)
        self.assertIn("assigned to npc-director:owner-2", result.message)
        call = self.port.calls[0][1]
        self.assertEqual(call["case_id"], "SW-CASE-15")
        self.assertEqual(call["expected_owner_ref"], "npc-director:owner-1")
        self.assertEqual(call["new_owner_ref"], "npc-director:owner-2")
        self.assertEqual(call["actor_ref"], "player-15")
        self.assertEqual(call["tick"], self.kernel.status().world_tick)
        self.assertEqual(call["idempotency_key"], "case:owner:15")

    def test_unassigned_case_uses_explicit_dash_and_missing_port_fails_closed(self):
        result = self.interface.execute(
            'case assign SW-CASE-15 - npc-director:owner-2 "Initial allocation" BP15:PLAYER-REQUEST case:owner:16'
        )
        self.assertTrue(result.ok, result.message)
        self.assertIsNone(self.port.calls[0][1]["expected_owner_ref"])
        disconnected = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-16", "Saltwater Player")
        )
        self.assertFalse(disconnected.execute("case show SW-CASE-15").ok)

    def test_invalid_assignment_never_calls_the_case_adapter(self):
        result = self.interface.execute(
            'case assign SW-CASE-15 npc-director:owner-1 npc-director:owner-1 "No change" BP15:SRC case:owner:17'
        )
        self.assertFalse(result.ok)
        self.assertEqual(self.port.calls, [])


if __name__ == "__main__":
    unittest.main()
