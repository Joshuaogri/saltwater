import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP25PlayerCommandTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(self.kernel, PlayerProfile("player-1", "Saltwater Player"))
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_arrest_record_requires_case_person_and_ground_permissions(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp25.arrest.consider"
        )
        denied = self.interface.execute(
            'arrest consider AR-DENIED CASE-DENIED PERSON-DENIED GROUND-1 AUTH-1 "Test denial"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertNotIn("AR-DENIED", self.interface._arrests)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute(
            'arrest consider AR-SECURE CASE-SECURE PERSON-SECURE GROUND-1 AUTH-1 "Protected grounds"'
        )
        self.assertTrue(created.ok, created.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "arrest:AR-SECURE"
            )
        )
        denied_case = self.interface.execute("arrest show AR-SECURE")
        self.assertFalse(denied_case.ok)
        self.assertIn("BP42 access denied", denied_case.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "arrest:AR-SECURE", "case:CASE-SECURE", "person:PERSON-SECURE"
                }
            )
        )
        denied_ground = self.interface.execute("arrest show AR-SECURE")
        self.assertFalse(denied_ground.ok)
        self.assertIn("BP42 access denied", denied_ground.message)

    def test_warrant_and_search_creation_require_target_and_scope_permissions(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp25.warrant.create" or
                (action == "read" and resource == "case:CASE-1")
            )
        )
        denied_warrant = self.interface.execute(
            "arrest warrant WR-DENIED CASE-1 PERSON-1 PERSON ROOM-A AUTH-1 EXP-1"
        )
        self.assertFalse(denied_warrant.ok)
        self.assertIn("BP42 access denied", denied_warrant.message)
        self.assertNotIn("WR-DENIED", self.interface._warrants)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        warrant = self.interface.execute(
            "arrest warrant WR-SECURE CASE-1 PERSON-1 PERSON ROOM-A AUTH-1 EXP-1"
        )
        self.assertTrue(warrant.ok, warrant.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp25.search.create" or
                (action == "read" and resource in {
                    "case:CASE-1", "person:PERSON-1"
                })
            )
        )
        denied_search = self.interface.execute(
            "arrest search SR-DENIED CASE-1 PERSON-1 PERSON AUTH-1 ROOM-A"
        )
        self.assertFalse(denied_search.ok)
        self.assertIn("BP42 access denied", denied_search.message)
        self.assertNotIn("SR-DENIED", self.interface._searches)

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


    def test_canonical_store_restores_arrest_warrant_and_search_after_interface_restart(self):
        from runtime.bp25_arrests_store import PostgresBP25ArrestStore
        from runtime.bp38_record_store import InMemoryRecordStore

        store = PostgresBP25ArrestStore(InMemoryRecordStore())
        first_kernel = RuntimeKernel(InMemoryRuntimeStore())
        first = PlayerCommandInterface(first_kernel, PlayerProfile("player-persist", "Saltwater Player"), bp25_store=store)
        first.set_bp42_authorizer(lambda action, resource, purpose: True)
        first_kernel.transition(Lifecycle.READY)
        first_kernel.close_bootstrap()
        self.assertTrue(first.execute("start").ok)
        self.assertTrue(first.execute('arrest consider AR-PERSIST CASE-P PERSON-P GROUND-P AUTH-P "Persistent grounds"').ok)
        self.assertTrue(first.execute('arrest decide AR-PERSIST AUTHORISED DEC-P "Approved"').ok)
        self.assertTrue(first.execute("arrest warrant WR-PERSIST CASE-P PLACE-P PREMISES ROOM-P AUTH-P EXP-P").ok)
        self.assertTrue(first.execute('arrest warrant-decide WR-PERSIST ISSUED "Approved"').ok)
        self.assertTrue(first.execute("arrest search SR-PERSIST CASE-P PLACE-P PREMISES AUTH-P ROOM-P").ok)

        second_kernel = RuntimeKernel(InMemoryRuntimeStore())
        second = PlayerCommandInterface(second_kernel, PlayerProfile("player-persist", "Saltwater Player"), bp25_store=store)
        second.set_bp42_authorizer(lambda action, resource, purpose: True)
        second_kernel.transition(Lifecycle.READY)
        second_kernel.close_bootstrap()
        self.assertTrue(second.execute("start").ok)
        self.assertIn("AUTHORISED", second.execute("arrest show AR-PERSIST").message)
        self.assertIn("ISSUED", second.execute("arrest warrant-show WR-PERSIST").message)
        self.assertIn("PLANNED", second.execute("arrest search-show SR-PERSIST").message)

    def test_player_records_arrest_safeguards_execution_detail_and_personal_property(self):
        self.assertTrue(self.interface.execute(
            'arrest consider AR-SAFEGUARD CASE-1 PERSON-1 GROUND-1 AUTH-1 "Grounds recorded"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'arrest decide AR-SAFEGUARD AUTHORISED DEC-1 "Decision rationale recorded"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'arrest execute AR-SAFEGUARD COMPLETED "Arrest completed"'
        ).ok)
        safeguards = self.interface.execute(
            'arrest safeguards AR-SAFEGUARD NOTICE-1,SERVICE-NOTICE-2 SUPPORT-1 INTERPRETER-1 WELFARE-1 "Safeguards delivered"'
        )
        self.assertTrue(safeguards.ok, safeguards.message)
        details = self.interface.execute(
            'arrest execution-detail AR-SAFEGUARD LOC-1 OFFICER-1,PERSON-1 DEVIATION-1 "Execution details recorded"'
        )
        self.assertTrue(details.ok, details.message)
        property_result = self.interface.execute(
            'arrest property AR-SAFEGUARD PROPERTY-1 "Personal property inventoried"'
        )
        self.assertTrue(property_result.ok, property_result.message)
        shown = self.interface.execute("arrest show AR-SAFEGUARD")
        self.assertIn("NOTICE-1, SERVICE-NOTICE-2", shown.message)
        self.assertIn("INTERPRETER-1 / WELFARE-1", shown.message)
        self.assertIn("LOC-1 / OFFICER-1, PERSON-1", shown.message)
        self.assertIn("PROPERTY-1", shown.message)
        self.assertNotIn("PROPERTY-1", self.interface._bp25_get("arrest", "AR-SAFEGUARD").grounds_refs)

    def test_player_warrant_service_and_execution_lifecycle(self):
        self.assertTrue(self.interface.execute(
            "arrest warrant WR-LIFECYCLE CASE-1 PLACE-1 PREMISES ROOM-A AUTH-1 EXP-1"
        ).ok)
        self.assertTrue(self.interface.execute(
            'arrest warrant-submit WR-LIFECYCLE "Application submitted"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'arrest warrant-decide WR-LIFECYCLE ISSUED "NPC issuer approved"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'arrest warrant-serve WR-LIFECYCLE SERVICE-1 "Warrant served"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'arrest warrant-execute WR-LIFECYCLE EXECUTED LOC-1 OFFICER-1,PERSON-1 "Execution completed"'
        ).ok)
        shown = self.interface.execute("arrest warrant-show WR-LIFECYCLE")
        self.assertIn("EXECUTED", shown.message)
        self.assertIn("SERVICE-1", shown.message)
        self.assertIn("LOC-1", shown.message)
        self.assertIn("OFFICER-1, PERSON-1", shown.message)

    def test_arrest_execution_and_seizure_cannot_skip_required_steps(self):
        self.assertTrue(self.interface.execute('arrest consider AR-2 CASE-1 PERSON-2 SRC-1 AUTH-1 "Grounds"').ok)
        denied = self.interface.execute('arrest execute AR-2 COMPLETED "Attempt"')
        self.assertFalse(denied.ok)
        self.assertTrue(self.interface.execute("arrest search SR-2 CASE-1 PLACE-2 PREMISES AUTH-2 ROOM-A").ok)
        seizure = self.interface.execute('arrest seizure SR-2 EX-2 AUTH-2 "Attempt before authorisation"')
        self.assertFalse(seizure.ok)


if __name__ == "__main__":
    unittest.main()
