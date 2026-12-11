import unittest

from runtime.bp11_emergency_override import (
    EmergencyOverrideError, authorise_emergency_override, review_emergency_override,
)
from runtime.bp30_governance import record_decision, change_decision_status
from runtime.bp42_game_access import (
    GameAccessError, GameAccessPolicy, GameActor, GameActorKind, GameGrant,
    InMemoryGameAccessAudit,
)


class BP11EmergencyOverrideTests(unittest.TestCase):
    def setUp(self):
        self.actor = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        self.audit = InMemoryGameAccessAudit()
        self.policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.NPC_DIRECTOR,
                "bp11.emergency_override.invoke",
                "bp11/emergency_override/*",
                "priority_override",
            ),
        ), self.audit, policy_version="bp42-emergency-override-test-1")
        self.approval = record_decision(
            decision_id="BP30:DECISION:OVERRIDE-01",
            decision_type="BP11_EMERGENCY_OVERRIDE",
            scope_ref="incident/SWI-0000012/priority",
            status="APPROVED",
            authority_ref="BP30:DELEGATION:COMMS-SUPERVISOR",
            effective_tick=10,
            expires_tick=20,
            actor_ref="npc-director:main",
            event_id="BP30:EVENT:OVERRIDE-01",
            reason="Explicitly delegated, incident-specific emergency priority override",
        )

    def _invoke(self, **changes):
        values = dict(
            override_id="BP11:OVERRIDE:0001",
            actor=self.actor,
            authority=self.approval,
            scope_ref="incident/SWI-0000012/priority",
            purpose="priority_override",
            reason="Immediate threat to life; preserve urgent response priority",
            tick=11,
            access_policy=self.policy,
        )
        values.update(changes)
        return authorise_emergency_override(**values)

    def test_bp30_approval_and_bp42_permission_authorise_exact_scope(self):
        record = self._invoke()
        self.assertEqual(record.authority_decision_ref, self.approval.decision_id)
        self.assertEqual(record.authority_ref, self.approval.authority_ref)
        self.assertEqual(record.scope_ref, self.approval.scope_ref)
        self.assertEqual(record.effective_tick, 11)
        self.assertEqual(record.expires_tick, 20)
        self.assertEqual(record.access_policy_version, "bp42-emergency-override-test-1")
        self.assertEqual(len(self.audit.records), 1)
        self.assertTrue(self.audit.records[0].allowed)

    def test_missing_or_wrong_bp30_approval_fails_closed(self):
        with self.assertRaisesRegex(EmergencyOverrideError, "not an emergency-override"):
            self._invoke(authority=record_decision(
                decision_id="D-WRONG", decision_type="GENERAL_POLICY",
                scope_ref="incident/SWI-0000012/priority", status="APPROVED",
                authority_ref="BP30:AUTH", effective_tick=1,
                actor_ref="npc-director:main", event_id="E-WRONG", reason="Not override authority",
            ))
        with self.assertRaisesRegex(EmergencyOverrideError, "exact override scope"):
            self._invoke(scope_ref="incident/SWI-OTHER/priority")
        with self.assertRaisesRegex(EmergencyOverrideError, "not active"):
            self._invoke(tick=9)

    def test_emergency_override_requires_bounded_unexpired_approval(self):
        unbounded = record_decision(
            decision_id="BP30:DECISION:UNBOUNDED", decision_type="BP11_EMERGENCY_OVERRIDE",
            scope_ref="incident/SWI-0000012/priority", status="APPROVED",
            authority_ref="BP30:AUTH", effective_tick=10,
            actor_ref="npc-director:main", event_id="BP30:EVENT:UNBOUNDED",
            reason="Test missing expiry",
        )
        with self.assertRaisesRegex(EmergencyOverrideError, "bounded expiry"):
            self._invoke(authority=unbounded)
        with self.assertRaisesRegex(EmergencyOverrideError, "not active"):
            self._invoke(tick=20)

    def test_revoked_bp30_approval_fails_closed(self):
        revoked = change_decision_status(
            self.approval, status="REVOKED", authority_ref="BP30:REVOCATION",
            actor_ref="npc-director:main", tick=11,
            event_id="BP30:EVENT:REVOKE-01", reason="Delegation withdrawn",
        )
        with self.assertRaisesRegex(EmergencyOverrideError, "not active"):
            self._invoke(authority=revoked, tick=12)

    def test_bp42_default_deny_blocks_even_with_bp30_approval(self):
        denied_policy = GameAccessPolicy((), InMemoryGameAccessAudit())
        with self.assertRaises(GameAccessError):
            self._invoke(access_policy=denied_policy)

    def test_emergency_override_keeps_audit_and_hidden_truth_firewall(self):
        audit = InMemoryGameAccessAudit()
        policy = GameAccessPolicy((
            GameGrant(
                GameActorKind.NPC_DIRECTOR,
                "bp11.emergency_override.invoke",
                "bp11/emergency_override/*",
                "priority_override",
            ),
            GameGrant(
                GameActorKind.NPC_DIRECTOR,
                "read_hidden_truth",
                "hidden_truth/*",
                "ordinary_gameplay",
            ),
        ), audit, policy_version="bp42-emergency-override-firewall-1")
        record = self._invoke(access_policy=policy)
        self.assertEqual(record.access_policy_version, "bp42-emergency-override-firewall-1")
        with self.assertRaises(GameAccessError):
            policy.require(
                self.actor,
                action="read_hidden_truth",
                resource="hidden_truth/case/SECRET",
                purpose="ordinary_gameplay",
            )
        self.assertEqual(len(audit.records), 2)
        self.assertTrue(audit.records[0].allowed)
        self.assertFalse(audit.records[1].allowed)
        self.assertEqual(audit.records[1].reason, "hidden_truth_requires_exact_player_trigger")

    def test_invocation_requires_reason_and_audits_denial(self):
        with self.assertRaisesRegex(EmergencyOverrideError, "reason is required"):
            self._invoke(reason=" ")
        self.assertEqual(self.audit.records, ())

    def test_post_event_review_is_independent_and_append_once(self):
        record = self._invoke()
        reviewed = review_emergency_override(
            record, reviewer_ref="npc:independent-command-reviewer",
            reviewed_tick=12, outcome="CONFIRMED",
            reason="Scope and urgency were proportionate; no unrelated authority used",
        )
        self.assertEqual(reviewed.review.outcome, "CONFIRMED")
        with self.assertRaisesRegex(EmergencyOverrideError, "independent"):
            review_emergency_override(
                record, reviewer_ref=record.actor_ref, reviewed_tick=12,
                outcome="CONFIRMED", reason="Self-review",
            )
        with self.assertRaisesRegex(EmergencyOverrideError, "already has"):
            review_emergency_override(
                reviewed, reviewer_ref="npc:second-reviewer", reviewed_tick=13,
                outcome="NO_FURTHER_ACTION", reason="Duplicate review",
            )


if __name__ == "__main__":
    unittest.main()
