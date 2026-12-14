import unittest

from runtime.bp16_specialist_bridge import SpecialistDispatchError, SpecialistDispatch, SpecialistRegistry
from runtime.bp19_interviews import create_interview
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
        self.registry = None

    def load_registry(self, investigation_id, **kwargs):
        self.reads += 1
        if self.registry is None:
            raise AssertionError("specialist owner data must not be read before BP42")
        return self.registry, {item.request_id: 1 for item in self.registry.dispatches}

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


    def test_interview_read_denial_precedes_owner_record_retrieval(self):
        with self.assertRaisesRegex(SpecialistDispatchError, "BP42 denied interview access"):
            self.service.read_interview("INV-DENIED", "REQ-DENIED")
        self.assertEqual(self.owners.reads, 0)

    def test_authorised_interview_read_returns_bp19_owner_record(self):
        interview = create_interview(
            interview_id="INT-READ-1", case_id="CASE-1",
            participants=("PERSON-1", "OFFICER-1"),
            purpose="Establish the timeline", actor="npc-director:director-1",
            tick=1, event_id="INT-READ-1:CREATED",
        )
        dispatch = SpecialistDispatch(
            request_id="REQ-READ-1", owner_division="BP19",
            record_ref="INT-READ-1", payload_digest="a" * 64,
            dispatched_by="player", dispatched_tick=1,
            source_record=interview,
        )
        self.owners.registry = SpecialistRegistry((dispatch,))
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "investigation:INV-1", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read", "source:INT-READ-1", "specialist_owner_record_read", True),
        ), InMemoryGameAccessAudit(), "allow-interview-read")
        service = PostgresBP16SpecialistWorkflowService(
            lambda: None, self.investigations, self.owners, policy, _Authority(),
        )
        result = service.read_interview("INV-1", "REQ-READ-1")
        self.assertEqual(result.interview_id, "INT-READ-1")
        self.assertEqual(result.turns, ())
        self.assertEqual(self.owners.reads, 1)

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
