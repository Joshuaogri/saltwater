import unittest

from runtime.bp42_game_access import (
    GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit,
)
from runtime.bp16_access import BP16AccessError, require_investigation_access


class BP16AccessTests(unittest.TestCase):
    def test_default_deny_and_audited_denial(self):
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy((), audit, policy_version="bp42-test-1")
        with self.assertRaises(BP16AccessError):
            require_investigation_access(policy, actor_ref="npc-director:officer-1",
                action="read", investigation_id="INV-1", purpose="assigned_casework")
        self.assertEqual(len(audit.records), 1)
        self.assertFalse(audit.records[0].allowed)

    def test_explicit_grant_allows_only_scoped_action_resource_and_purpose(self):
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "read", "investigation:INV-1",
                      "assigned_casework", True),
        ), audit, policy_version="bp42-test-2")
        decision = require_investigation_access(policy, actor_ref="npc-director:officer-1",
            action="read", investigation_id="INV-1", purpose="assigned_casework")
        self.assertTrue(decision.allowed)
        with self.assertRaises(BP16AccessError):
            require_investigation_access(policy, actor_ref="npc-director:officer-1",
                action="export", investigation_id="INV-1", purpose="assigned_casework")
        with self.assertRaises(BP16AccessError):
            require_investigation_access(policy, actor_ref="npc-director:officer-1",
                action="read", investigation_id="INV-2", purpose="assigned_casework")
        self.assertEqual(len(audit.records), 3)

    def test_explicit_deny_overrides_broader_allow(self):
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "investigation:*", "casework", True),
            GameGrant(GameActorKind.PLAYER, "read", "investigation:INV-SECRET", "casework", False),
        ), audit)
        with self.assertRaises(BP16AccessError):
            require_investigation_access(policy, actor_ref="player",
                action="read", investigation_id="INV-SECRET", purpose="casework")
        self.assertFalse(audit.records[-1].allowed)

    def test_unknown_actor_and_unapproved_action_fail_closed(self):
        policy = GameAccessPolicy((), InMemoryGameAccessAudit())
        with self.assertRaises(BP16AccessError):
            require_investigation_access(policy, actor_ref="unknown",
                action="read", investigation_id="INV-1", purpose="casework")
        with self.assertRaises(BP16AccessError):
            require_investigation_access(policy, actor_ref="player",
                action="delete", investigation_id="INV-1", purpose="casework")


if __name__ == "__main__":
    unittest.main()
