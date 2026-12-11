import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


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


if __name__ == "__main__":
    unittest.main()
