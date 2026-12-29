import unittest

from runtime.npc_action_catalogue import NPC_ACTIONS, NPC_ACTION_BY_ID
from runtime.npc_action_extension_catalogue import (
    NPC_ACTION_EXTENSIONS, NPC_ACTION_EXTENSION_BY_ID, validate_extension_catalogue,
)


class BP43NPCActionScaleTests(unittest.TestCase):
    def test_base_and_extension_catalogues_contain_4000_unique_actions(self):
        self.assertEqual(len(NPC_ACTIONS), 2000)
        self.assertEqual(len(NPC_ACTION_BY_ID), 2000)
        self.assertEqual(len(NPC_ACTION_EXTENSIONS), 2000)
        self.assertEqual(len(NPC_ACTION_EXTENSION_BY_ID), 2000)
        ids = [item.action_id for item in NPC_ACTIONS + NPC_ACTION_EXTENSIONS]
        self.assertEqual(len(ids), 4000)
        self.assertEqual(len(set(ids)), 4000)
        self.assertEqual(ids[0], "NPC-ACT-0001")
        self.assertEqual(ids[-1], "NPC-ACT-4000")

    def test_all_base_actions_have_prerequisites_durations_and_outcomes(self):
        self.assertTrue(all(
            item.prerequisites and item.duration_ticks > 0 and item.outcome_code
            for item in NPC_ACTIONS
        ))
        self.assertEqual(len({item.name.casefold() for item in NPC_ACTIONS}), 2000)

    def test_extension_catalogue_preserves_implemented_and_unimplemented_boundaries(self):
        validate_extension_catalogue()
        self.assertEqual(
            sum(item.runtime_status == "implemented" for item in NPC_ACTION_EXTENSIONS),
            120,
        )
        self.assertEqual(
            sum(item.runtime_status == "not_implemented" for item in NPC_ACTION_EXTENSIONS),
            1880,
        )
        self.assertEqual(
            {item.domain for item in NPC_ACTION_EXTENSIONS if item.runtime_status == "implemented"},
            {"police_patrol", "police_response"},
        )

    def test_every_extension_action_has_stable_owner_handler_and_prerequisites(self):
        self.assertTrue(all(
            item.action_id and item.domain and item.outcome_handler and item.prerequisites
            for item in NPC_ACTION_EXTENSIONS
        ))
        self.assertEqual(
            {item.action_id for item in NPC_ACTION_EXTENSIONS},
            {f"NPC-ACT-{number:04d}" for number in range(2001, 4001)},
        )


if __name__ == "__main__":
    unittest.main()
