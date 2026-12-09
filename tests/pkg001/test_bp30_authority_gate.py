import unittest

from runtime.bp30_authority_gate import (
    AuthorityGateError, require_action_authority,
)
from runtime.bp30_governance import AuthorityRegister, grant_authority, revoke_authority
from runtime.bp16_investigation import create_investigation


class BP30AuthorityGateTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(investigation_id="INV-AUTH-GATE",
            case_id="CASE-AUTH-GATE", title="Authority gate test",
            actor_ref="player", tick=1)
        self.register = grant_authority(AuthorityRegister(),
            authority_ref="BP30:GRANT:001", holder_ref="npc-director:judge",
            action="court_proceeding", scope_ref="investigation:INV-AUTH-GATE",
            effective_from_tick=3, expires_at_tick=20,
            actor_ref="npc-director:governor", tick=2, event_id="AUTH-EVENT-1",
            reason="Delegated authority for this fictional court proceeding")

    def test_real_grant_authorises_only_matching_holder_action_scope_and_time(self):
        require_action_authority(self.register, authority_ref="BP30:GRANT:001",
            actor_ref="npc-director:judge", action="court_proceeding",
            investigation=self.inv, tick=3)
        with self.assertRaises(AuthorityGateError):
            require_action_authority(self.register, authority_ref="BP30:GRANT:001",
                actor_ref="npc-director:clerk", action="court_proceeding",
                investigation=self.inv, tick=3)
        with self.assertRaises(AuthorityGateError):
            require_action_authority(self.register, authority_ref="BP30:GRANT:001",
                actor_ref="npc-director:judge", action="sentence_execution",
                investigation=self.inv, tick=3)
        with self.assertRaises(AuthorityGateError):
            require_action_authority(self.register, authority_ref="BP30:GRANT:001",
                actor_ref="npc-director:judge", action="court_proceeding",
                investigation=self.inv, tick=20)

    def test_unknown_or_reference_only_authority_is_denied(self):
        with self.assertRaises(AuthorityGateError):
            require_action_authority(AuthorityRegister(),
                authority_ref="AUTH:MADE-UP", actor_ref="npc-director:judge",
                action="court_proceeding", investigation=self.inv, tick=3)

    def test_revocation_takes_effect_at_its_recorded_tick(self):
        revoked = revoke_authority(self.register, authority_ref="BP30:GRANT:001",
            actor_ref="npc-director:governor", tick=5, event_id="AUTH-EVENT-2",
            reason="Delegation withdrawn")
        require_action_authority(revoked, authority_ref="BP30:GRANT:001",
            actor_ref="npc-director:judge", action="court_proceeding",
            investigation=self.inv, tick=4)
        with self.assertRaises(AuthorityGateError):
            require_action_authority(revoked, authority_ref="BP30:GRANT:001",
                actor_ref="npc-director:judge", action="court_proceeding",
                investigation=self.inv, tick=5)


if __name__ == "__main__":
    unittest.main()
