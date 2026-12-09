import unittest

from runtime.bp16_specialist_bridge import SpecialistDispatchError
from runtime.bp42_game_access import (GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit)
from runtime.postgres_bp16_specialist_workflow_service import (
    PostgresBP16SpecialistWorkflowService,
)


class _InvestigationPort:
    def __init__(self):
        self.reads = 0

    def get_versioned(self, investigation_id):
        self.reads += 1
        raise AssertionError("BP16 investigation data must not be read before BP42")

    def save_in_transaction(self, *args, **kwargs):
        raise AssertionError("unexpected persistence")


class _OwnerPort:
    def __init__(self):
        self.reads = 0

    def load_registry(self, investigation_id):
        self.reads += 1
        raise AssertionError("specialist owner data must not be read before BP42")

    def save_dispatch_in_transaction(self, *args, **kwargs):
        raise AssertionError("unexpected persistence")


class _Authority:
    def require_authority(self, **kwargs):
        raise AssertionError("BP30 must not be consulted after BP42 denial")


class BP16SpecialistReadAuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.investigations = _InvestigationPort()
        self.owners = _OwnerPort()
        self.service = PostgresBP16SpecialistWorkflowService(
            lambda: None, self.investigations, self.owners,
            GameAccessPolicy((), InMemoryGameAccessAudit(), "deny-all"),
            _Authority(),
        )

    def test_dispatch_denial_precedes_investigation_and_owner_record_reads(self):
        with self.assertRaisesRegex(SpecialistDispatchError, "BP42 denied"):
            self.service.dispatch(
                "INV-DENIED", "REQ-DENIED", {"interview_id": "INT-DENIED"},
                actor_ref="player", tick=1, event_id="EV-DENIED",
                reason="Denied test",
                investigation_idempotency_key="bp16:denied:investigation",
                owner_event_id="EV-DENIED-OWNER",
                owner_idempotency_key="bp16:denied:owner",
            )
        self.assertEqual(self.investigations.reads, 0)
        self.assertEqual(self.owners.reads, 0)

    def test_dispatch_source_read_denial_precedes_investigation_and_owner_record_reads(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "dispatch_specialist",
                      "investigation:INV-DENIED", "specialist_request", True),
            GameGrant(GameActorKind.PLAYER, "read",
                      "source:*", "specialist_dispatch_source", False),
        ), InMemoryGameAccessAudit(), "deny-specialist-source")
        service = PostgresBP16SpecialistWorkflowService(
            lambda: None, self.investigations, self.owners, policy, _Authority(),
        )
        with self.assertRaisesRegex(SpecialistDispatchError, "source"):
            service.dispatch(
                "INV-DENIED", "REQ-DENIED",
                {"interview_id": "INT-DENIED", "participants": ["PERSON-1"],
                 "purpose": "Interview", "source_refs": ["BP19:RESTRICTED"]},
                actor_ref="player", tick=1, event_id="EV-DENIED",
                reason="Denied source test",
                investigation_idempotency_key="bp16:denied-source:investigation",
                owner_event_id="EV-DENIED-OWNER",
                owner_idempotency_key="bp16:denied-source:owner",
            )
        self.assertEqual(self.investigations.reads, 0)
        self.assertEqual(self.owners.reads, 0)
        self.assertEqual(policy._audit.records[-1].resource, "source:BP19:RESTRICTED")
        self.assertFalse(policy._audit.records[-1].allowed)

    def test_progression_source_read_denial_precedes_investigation_and_owner_record_reads(self):
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "dispatch_specialist",
                      "investigation:INV-DENIED", "specialist_request", True),
            GameGrant(GameActorKind.PLAYER, "read",
                      "source:BP19:RESTRICTED", "specialist_progress_source", False),
        ), InMemoryGameAccessAudit(), "deny-specialist-progress-source")
        service = PostgresBP16SpecialistWorkflowService(
            lambda: None, self.investigations, self.owners, policy, _Authority(),
        )
        with self.assertRaisesRegex(SpecialistDispatchError, "source"):
            service.progress(
                "INV-DENIED", "REQ-DENIED", "INTERVIEW",
                operation="TURN", actor_ref="player",
                authority_ref="AUTH-DENIED", tick=1, reason="Denied source test",
                event_id="EV-DENIED-PROGRESS",
                idempotency_key="bp16:denied-progress-source",
                source_ref="BP19:RESTRICTED",
            )
        self.assertEqual(self.investigations.reads, 0)
        self.assertEqual(self.owners.reads, 0)
        self.assertEqual(policy._audit.records[-1].resource, "source:BP19:RESTRICTED")
        self.assertFalse(policy._audit.records[-1].allowed)

    def test_progression_denial_precedes_investigation_and_owner_record_reads(self):
        with self.assertRaisesRegex(SpecialistDispatchError, "BP42 denied"):
            self.service.progress(
                "INV-DENIED", "REQ-DENIED", "INTERVIEW",
                operation="STATE", actor_ref="player",
                authority_ref="AUTH-DENIED", tick=1, reason="Denied test",
                event_id="EV-DENIED-PROGRESS",
                idempotency_key="bp16:denied:progress",
                state="ACTIVE",
            )
        self.assertEqual(self.investigations.reads, 0)
        self.assertEqual(self.owners.reads, 0)


if __name__ == "__main__":
    unittest.main()
