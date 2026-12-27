import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.bp22_crime_scene_store import PostgresBP22CrimeSceneStore
from runtime.bp38_record_store import InMemoryRecordStore


class BP22ScenePlayerAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_scene_creation_requires_location_and_authority_grants(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp22.scene.create"
        )
        denied = self.interface.execute(
            'scene create SC-DENIED ROBBERY LOC-1 AUTH-1 "Protect the scene"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertNotIn("SC-DENIED", self.interface._scenes)

    def test_scene_show_requires_record_location_authority_person_and_source_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute(
            'scene create SC-SECURE ROBBERY LOC-1 AUTH-1 "Protect the scene"'
        )
        self.assertTrue(created.ok, created.message)
        self.assertTrue(self.interface.execute(
            'scene state SC-SECURE DESIGNATED "Scene authority confirmed"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'scene state SC-SECURE ASSESSED "Scene assessment completed"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'scene state SC-SECURE CONTROLLED "Scene control established"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'scene access SC-SECURE ACCESS-1 PERSON-1 OFFICER ENTER "Scene examination" ZONE-1 "Access limits"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'scene note SC-SECURE NOTE-1 "Recovered trace" SRC-1 HIGH "Limited visibility"'
        ).ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "scene:SC-SECURE", "location:LOC-1", "authority:AUTH-1"
                }
            )
        )
        denied_person = self.interface.execute("scene show SC-SECURE")
        self.assertFalse(denied_person.ok)
        self.assertIn("BP42 access denied", denied_person.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "scene:SC-SECURE", "location:LOC-1", "authority:AUTH-1",
                    "person:PERSON-1"
                }
            )
        )
        denied_source = self.interface.execute("scene show SC-SECURE")
        self.assertFalse(denied_source.ok)
        self.assertIn("BP42 access denied", denied_source.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        shown = self.interface.execute("scene show SC-SECURE")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("SRC-1", shown.message)

    def test_scene_note_and_access_mutations_require_linked_source_and_person_grants(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute(
            'scene create SC-MUTATE ROBBERY LOC-2 AUTH-2 "Mutation test"'
        ).ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp22.scene.note"
                or (action == "read" and resource in {
                    "scene:SC-MUTATE", "location:LOC-2", "authority:AUTH-2"
                })
            )
        )
        denied_note = self.interface.execute(
            'scene note SC-MUTATE NOTE-1 "Protected note" SRC-2 HIGH "Unverified"'
        )
        self.assertFalse(denied_note.ok)
        self.assertIn("BP42 access denied", denied_note.message)
        self.assertEqual(self.interface._scenes["SC-MUTATE"].notes, ())

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp22.scene.access"
                or (action == "read" and resource in {
                    "scene:SC-MUTATE", "location:LOC-2", "authority:AUTH-2"
                })
            )
        )
        denied_access = self.interface.execute(
            'scene access SC-MUTATE ACCESS-1 PERSON-2 OFFICER ENTER "Scene examination" ZONE-2 "Access limits"'
        )
        self.assertFalse(denied_access.ok)
        self.assertIn("BP42 access denied", denied_access.message)
        self.assertEqual(self.interface._scenes["SC-MUTATE"].access_log, ())


    def test_scene_commands_restore_from_bp38_store_after_interface_restart(self):
        records = InMemoryRecordStore()
        scene_store = PostgresBP22CrimeSceneStore(records)

        def new_interface():
            kernel = RuntimeKernel(InMemoryRuntimeStore())
            interface = PlayerCommandInterface(
                kernel, PlayerProfile("player-1", "Saltwater Player"),
                scene_store=scene_store,
            )
            interface.set_bp42_authorizer(lambda action, resource, purpose: True)
            kernel.transition(Lifecycle.READY)
            kernel.close_bootstrap()
            self.assertTrue(interface.execute("start").ok)
            return interface

        first = new_interface()
        self.assertTrue(first.execute(
            'scene create SC-PERSIST ROBBERY LOC-PERSIST AUTH-PERSIST "Protect the scene"'
        ).ok)
        self.assertTrue(first.execute(
            'scene state SC-PERSIST DESIGNATED "Authority confirmed"'
        ).ok)
        self.assertTrue(first.execute(
            'scene state SC-PERSIST ASSESSED "Initial assessment complete"'
        ).ok)
        self.assertTrue(first.execute(
            'scene state SC-PERSIST CONTROLLED "Scene control established"'
        ).ok)
        self.assertTrue(first.execute(
            'scene area SC-PERSIST AREA-1 "North room" "Furniture obstructs part of area"'
        ).ok)
        self.assertTrue(first.execute(
            'scene area-status SC-PERSIST AREA-1 PARTIAL "One section inaccessible" "Incomplete coverage"'
        ).ok)
        self.assertTrue(first.execute(
            'scene note SC-PERSIST NOTE-1 "Visible mark recorded" SRC-PERSIST HIGH "Origin unknown"'
        ).ok)
        boundary_result = first.execute(
            'scene boundary SC-PERSIST BND-1 "North edge" AP-PERSIST UNCERTAIN "Exact edge not surveyed"'
        )
        self.assertTrue(boundary_result.ok, boundary_result.message)
        self.assertTrue(first.execute(
            'scene boundary-status SC-PERSIST BND-1 REVISED ESTIMATED "Property plan used" "Boundary reviewed"'
        ).ok)
        self.assertTrue(first.execute(
            'scene hazard SC-PERSIST HZ-1 CONTAMINATION "Potential cross-contamination" HIGH "Restricted access" SRC-HAZARD "Source not confirmed"'
        ).ok)
        self.assertTrue(first.execute(
            'scene hazard-status SC-PERSIST HZ-1 ESCALATED "Specialist review requested" "Risk remains" "Escalated"'
        ).ok)
        self.assertTrue(first.execute(
            'scene search SC-PERSIST SEARCH-1 AREA-1 "Visual examination" PERSON-PERSIST "No obvious damage" "Low-light conditions"'
        ).ok)
        self.assertTrue(first.execute(
            'scene recovery-detail SC-PERSIST REC-PERSIST SRC-PERSIST PERSON-PERSIST "Located during search" "Condition not assessed"'
        ).ok)
        self.assertTrue(first.execute(
            'scene handover SC-PERSIST npc-director:scene-manager "Scene examination" "Next shift assumes control"'
        ).ok)

        restarted = new_interface()
        listed = restarted.execute("scene list")
        self.assertTrue(listed.ok, listed.message)
        self.assertIn("SC-PERSIST", listed.message)
        shown = restarted.execute("scene show SC-PERSIST")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("CONTROLLED", shown.message)
        self.assertIn("AREA-1 | PARTIAL", shown.message)
        self.assertIn("NOTE-1", shown.message)
        self.assertIn("BND-1 | REVISED", shown.message)
        self.assertIn("HZ-1 | CONTAMINATION | HIGH | ESCALATED", shown.message)
        self.assertIn("SEARCH-1", shown.message)
        self.assertIn("REC-PERSIST", shown.message)
        self.assertIn("SCENE_HANDED_OVER", shown.message)


if __name__ == "__main__":
    unittest.main()
