import unittest
from unittest.mock import patch

from runtime.bp30_authority_gate import (
    AuthorityGateError, require_action_authority, progress_specialist_owner_governed,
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
            actor_ref="npc-director:governor", tick=3, event_id="AUTH-EVENT-1",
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


    def test_specialist_progression_requires_its_own_bp30_action_grant(self):
        with self.assertRaises(AuthorityGateError):
            progress_specialist_owner_governed(self.inv, object(),
                authority_register=self.register,
                authority_ref="BP30:GRANT:001",
                owner_operation="BP19_INTERVIEW",
                actor_ref="npc-director:judge", tick=3,
                request_id="INTERVIEW-1", access_policy=object(),
                operation="STATE", state="CLOSED", event_id="E-1")
        # The same grant is scoped to court_proceeding, not interview_progress.
        with self.assertRaises(AuthorityGateError):
            progress_specialist_owner_governed(self.inv, object(),
                authority_register=self.register,
                authority_ref="BP30:GRANT:001",
                owner_operation="BP19_INTERVIEW",
                actor_ref="npc-director:judge", tick=3,
                request_id="INTERVIEW-1", access_policy=object(),
                operation="STATE", state="CLOSED", event_id="E-1")

    def test_matching_specialist_grant_reaches_owner_api(self):
        specialist_grant = grant_authority(AuthorityRegister(),
            authority_ref="BP30:GRANT:INTERVIEW", holder_ref="npc-director:judge",
            action="interview_progress", scope_ref="investigation:INV-AUTH-GATE",
            effective_from_tick=3, expires_at_tick=20,
            actor_ref="npc-director:governor", tick=2,
            event_id="AUTH-EVENT-INTERVIEW", reason="Interview progression delegation")
        with patch("runtime.bp16_specialist_bridge.progress_bp19_interview",
                   return_value=("registry-updated", "interview-updated")) as owner_api:
            result = progress_specialist_owner_governed(self.inv, "registry",
                authority_register=specialist_grant,
                authority_ref="BP30:GRANT:INTERVIEW",
                owner_operation="BP19_INTERVIEW",
                actor_ref="npc-director:judge", tick=3,
                request_id="INTERVIEW-1", access_policy="policy",
                operation="STATE", state="CLOSED", event_id="E-1")
        self.assertEqual(result, ("registry-updated", "interview-updated"))
        owner_api.assert_called_once()

    def test_specialist_progression_rejects_unlisted_owner_route(self):
        with self.assertRaises(AuthorityGateError):
            progress_specialist_owner_governed(self.inv, object(),
                authority_register=self.register,
                authority_ref="BP30:GRANT:001",
                owner_operation="CALLER_SUPPLIED_FUNCTION",
                actor_ref="npc-director:judge", tick=3)


    def test_every_specialist_owner_route_targets_the_real_bp19_to_bp27_api(self):
        from runtime import bp16_specialist_bridge as bridge
        routes = (
            ("BP19_INTERVIEW", "interview_progress", "progress_bp19_interview"),
            ("BP20_SURVEILLANCE", "surveillance_progress", "progress_bp20_surveillance"),
            ("BP21_INTELLIGENCE", "intelligence_progress", "progress_bp21_intelligence"),
            ("BP23_EXHIBIT", "evidence_custody_progress", "progress_bp23_exhibit"),
            ("BP24_FORENSIC", "forensic_examination_progress", "progress_bp24_examination"),
            ("BP25_ARREST", "arrest_execution_progress", "record_bp25_arrest_execution"),
            ("BP25_WARRANT", "warrant_progress", "progress_bp25_warrant"),
            ("BP25_SEARCH", "search_progress", "progress_bp25_search"),
            ("BP27_LEGAL_REFERRAL", "legal_referral_progress", "progress_bp27_legal_referral"),
        )
        for index, (owner_operation, action, function_name) in enumerate(routes, start=1):
            with self.subTest(owner_operation=owner_operation):
                authority_ref = f"BP30:GRANT:{index}"
                register = grant_authority(AuthorityRegister(),
                    authority_ref=authority_ref, holder_ref="npc-director:owner",
                    action=action, scope_ref="investigation:INV-AUTH-GATE",
                    effective_from_tick=3, expires_at_tick=20,
                    actor_ref="npc-director:governor", tick=2,
                    event_id=f"AUTH-ROUTE-{index}", reason="Delegated owner progression")
                sentinel = (owner_operation, "accepted")
                with patch.object(bridge, function_name, return_value=sentinel) as owner_api:
                    result = progress_specialist_owner_governed(
                        self.inv, "registry", authority_register=register,
                        authority_ref=authority_ref, owner_operation=owner_operation,
                        actor_ref="npc-director:owner", tick=3,
                        request_id=f"OWNER-RECORD-{index}", access_policy="policy",
                        operation="STATE", state="REVIEWED", event_id=f"OWNER-EVENT-{index}")
                self.assertEqual(result, sentinel)
                owner_api.assert_called_once()



if __name__ == "__main__":
    unittest.main()
