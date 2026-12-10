import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP25PlayerCommandTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(self.kernel, PlayerProfile("player-1", "Saltwater Player"))
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_arrest_warrant_search_and_seizure_player_flow(self):
        r = self.interface.execute('arrest consider AR-1 CASE-1 PERSON-1 SRC-1,SRC-2 AUTH-1 "Fictional grounds"')
        self.assertTrue(r.ok, r.message)
        self.assertTrue(self.interface.execute('arrest decide AR-1 AUTHORISED DEC-1 "NPC decision"').ok)
        self.assertTrue(self.interface.execute('arrest execute AR-1 COMPLETED "NPC completed arrest"').ok)
        shown = self.interface.execute("arrest show AR-1")
        self.assertIn("COMPLETED", shown.message)
        self.assertIn("npc-director:arresting-officer", shown.message)

        self.assertTrue(self.interface.execute("arrest warrant WR-1 CASE-1 PREMISES-1 PREMISES ROOM-A,ROOM-B AUTH-2 EXP-1").ok)
        self.assertTrue(self.interface.execute('arrest warrant-decide WR-1 ISSUED "NPC issuer approved"').ok)
        self.assertTrue(self.interface.execute('arrest warrant-update WR-1 SUSPENDED - "Pause execution"').ok)
        self.assertTrue(self.interface.execute('arrest warrant-update WR-1 ISSUED EXP-2 "Explicit variation"').ok)
        warrant = self.interface.execute("arrest warrant-show WR-1")
        self.assertIn("v2", warrant.message)
        self.assertIn("EXP-2", warrant.message)

        self.assertTrue(self.interface.execute("arrest search SR-1 CASE-1 PREMISES-1 PREMISES AUTH-3 ROOM-A").ok)
        self.assertTrue(self.interface.execute('arrest search-state SR-1 AUTHORISED "NPC approved search"').ok)
        self.assertTrue(self.interface.execute('arrest search-state SR-1 IN_PROGRESS "NPC began search"').ok)
        self.assertTrue(self.interface.execute('arrest seizure SR-1 EX-1 AUTH-3 "Item recovered"').ok)
        search = self.interface.execute("arrest search-show SR-1")
        self.assertIn("EX-1", search.message)
        self.assertIn("BP23", search.message)
        self.assertIn("AR-1", self.interface.execute("arrest list").message)
        self.assertIn("WR-1", self.interface.execute("arrest list").message)
        self.assertIn("SR-1", self.interface.execute("arrest list").message)

    def test_arrest_execution_and_seizure_cannot_skip_required_steps(self):
        self.assertTrue(self.interface.execute('arrest consider AR-2 CASE-1 PERSON-2 SRC-1 AUTH-1 "Grounds"').ok)
        denied = self.interface.execute('arrest execute AR-2 COMPLETED "Attempt"')
        self.assertFalse(denied.ok)
        self.assertTrue(self.interface.execute("arrest search SR-2 CASE-1 PLACE-2 PREMISES AUTH-2 ROOM-A").ok)
        seizure = self.interface.execute('arrest seizure SR-2 EX-2 AUTH-2 "Attempt before authorisation"')
        self.assertFalse(seizure.ok)


if __name__ == "__main__":
    unittest.main()
