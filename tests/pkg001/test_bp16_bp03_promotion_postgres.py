"""BP16-to-BP03 person promotion and BP42 player exclusion on disposable PostgreSQL."""
import os
import unittest
import uuid

import psycopg

from runtime.bp16_investigation import create_investigation, link_source
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)
from runtime.postgres_case_port import PostgresCasePort
from runtime.postgres_investigation_port import PostgresInvestigationPort
from runtime.postgres_bp16_specialist_owner_port import PostgresBP16SpecialistOwnerPort
from runtime.postgres_bp16_specialist_workflow_service import (
    PostgresBP16SpecialistWorkflowService, SpecialistDispatchError,
)


@unittest.skipUnless(os.environ.get("DATABASE_URL"), "disposable PostgreSQL is required")
class BP16BP03PromotionPostgresTests(unittest.TestCase):
    def connect(self):
        conn = psycopg.connect(os.environ["DATABASE_URL"])
        conn.execute("SET ROLE sw_game_command")
        return conn

    def set_tick(self, tick):
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            conn.execute("SET ROLE sw_runtime_owner")
            conn.execute("UPDATE sw_runtime.state SET world_tick=%s WHERE singleton=1", (tick,))

    def test_promotion_is_atomic_monotonic_and_never_converts_player_person_to_npc(self):
        case_id = "SW-CASE-BP16-BP03-PROMOTION"
        case_port = PostgresCasePort(self.connect)
        case_port.register_case(
            case_id=case_id,
            title="BP16 BP03 person promotion acceptance",
            creation_basis="Disposable owner-integration test for persistent person detail",
            actor_ref="player",
            tick=83000,
            source_ref="acceptance:bp16:bp03-promotion:case",
            idempotency_key="bp16:bp03-promotion:case:create",
            owner_ref="npc-director:case-owner",
        )
        investigation_id = "INV-BP16-BP03-PROMOTION"
        investigation = create_investigation(
            investigation_id=investigation_id, case_id=case_id,
            title="Relevant person promotion", actor_ref="player", tick=83001,
        )
        investigation = link_source(
            investigation, source_ref="BP19:PERSON:2", source_version="BP19:OWNER-V1",
            actor_ref="player", tick=83002, reason="Link canonical person owner record",
            event_id="INV-BP16-BP03:SOURCE-PERSON-2",
        )
        port = PostgresInvestigationPort(self.connect)
        port.save(
            investigation, expected_version=0, actor_ref="player",
            authority_ref="BP30:TEST:SOURCE-LINK", tick=83002,
            reason="Persist canonical person source link",
            idempotency_key="bp16:bp03-promotion:source-link",
        )

        policy = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "write",
                f"investigation:{investigation_id}", "person_detail_promotion", True),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                "source:BP19:PERSON:2", "person_detail_promotion_source", True),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                "source:BP21:PERSON:2", "person_detail_promotion_source", True),
            GameGrant(GameActorKind.NPC_DIRECTOR, "read",
                "source:BP19:PERSON:1", "person_detail_promotion_source", True),
        ), InMemoryGameAccessAudit(), "bp16-bp03-promotion-disposable")

        class Authority:
            def __init__(self):
                self.calls = []
            def require_authority(self, **kwargs):
                self.calls.append(kwargs)

        authority = Authority()
        workflow = PostgresBP16SpecialistWorkflowService(
            self.connect, port, PostgresBP16SpecialistOwnerPort(self.connect),
            policy, authority,
        )
        args = dict(
            person_id=2, source_ref="BP19:PERSON:2", source_version="BP19:OWNER-V1",
            actor_ref="npc-director:bp16", authority_ref="BP30:PERSON:2",
            tick=83003, reason="Investigation established a relevant canonical person",
            event_id="BP16:PERSON-2:PROMOTION-V1",
            idempotency_key="bp16:person-2:promotion-v1",
        )
        self.set_tick(83003)
        first = workflow.promote_relevant_person(investigation_id, **args)
        self.assertEqual(first["detail_level"], "FULL")
        self.assertFalse(first["replayed"])
        self.assertEqual(authority.calls[-1]["scope_ref"], "person:2")
        self.assertEqual(authority.calls[-1]["action"], "person_detail_promotion")

        replay = workflow.promote_relevant_person(investigation_id, **args)
        self.assertTrue(replay["replayed"])
        self.assertEqual(replay["promotion_id"], first["promotion_id"])

        investigation, version = port.get_versioned(investigation_id)
        investigation = link_source(
            investigation, source_ref="BP21:PERSON:2", source_version="BP21:OWNER-V2",
            actor_ref="player", tick=83004, reason="Link second independent person source",
            event_id="INV-BP16-BP03:SOURCE-PERSON-2-SECOND",
        )
        port.save(
            investigation, expected_version=version, actor_ref="player",
            authority_ref="BP30:TEST:SOURCE-LINK-2", tick=83004,
            reason="Persist second canonical person source link",
            idempotency_key="bp16:bp03-promotion:source-link-2",
        )
        self.set_tick(83005)
        second = workflow.promote_relevant_person(
            investigation_id, **{
                **args,
                "source_ref": "BP21:PERSON:2",
                "source_version": "BP21:OWNER-V2",
                "tick": 83005,
                "reason": "Independent owner record confirms the same person",
                "event_id": "BP16:PERSON-2:PROMOTION-V2",
                "idempotency_key": "bp16:person-2:promotion-v2",
                "authority_ref": "BP30:PERSON:2:SECOND",
            }
        )
        self.assertEqual(second["detail_level"], "FULL")
        self.assertNotEqual(second["promotion_id"], first["promotion_id"])

        # A person already bound to the player principal is never promoted as an NPC.
        investigation, version = port.get_versioned(investigation_id)
        investigation = link_source(
            investigation, source_ref="BP19:PERSON:1", source_version="BP19:OWNER-V1",
            actor_ref="player", tick=83006, reason="Link player-bound person source",
            event_id="INV-BP16-BP03:SOURCE-PERSON-1",
        )
        port.save(
            investigation, expected_version=version, actor_ref="player",
            authority_ref="BP30:TEST:SOURCE-LINK-3", tick=83006,
            reason="Persist player-bound source reference",
            idempotency_key="bp16:bp03-promotion:source-link-3",
        )
        self.set_tick(83007)
        with self.assertRaisesRegex(SpecialistDispatchError, "player-bound"):
            workflow.promote_relevant_person(
                investigation_id, **{
                    **args,
                    "person_id": 1,
                    "source_ref": "BP19:PERSON:1",
                    "source_version": "BP19:OWNER-V1",
                    "tick": 83007,
                    "reason": "Attempt to promote player character as NPC",
                    "event_id": "BP16:PLAYER:PROMOTION-BLOCKED",
                    "idempotency_key": "bp16:player:promotion:blocked",
                    "authority_ref": "BP30:PERSON:1",
                }
            )

        case_port.transition_case(
            case_id=case_id, expected_state="REGISTERED", new_state="CLOSED",
            actor_ref="player", tick=83008,
            reason="Close the investigation case after the promotion work",
            source_ref="BP16:PERSON-PROMOTION-CLOSEOUT",
            idempotency_key="bp16:bp03-promotion:case-close",
        )
        # The append-only BP03 owner ledger has no downgrade path, even after closure.
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            conn.execute("SET ROLE sw_people_owner")
            with self.assertRaises(psycopg.Error):
                conn.execute(
                    "UPDATE sw_people.person_detail_promotion SET reason='downgraded' WHERE person_id=2"
                )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            conn.execute("SET ROLE sw_people_owner")
            with self.assertRaises(psycopg.Error):
                conn.execute(
                    "DELETE FROM sw_people.person_detail_promotion WHERE person_id=2"
                )
        with self.connect() as conn:
            status = conn.execute(
                "SELECT detail_level,promotion_evidence_count FROM sw_people.person_detail_status WHERE person_id=2"
            ).fetchone()
            player_status = conn.execute(
                "SELECT detail_level,promotion_evidence_count FROM sw_people.person_detail_status WHERE person_id=1"
            ).fetchone()
            self.assertEqual(status, ("FULL", 2))
            self.assertEqual(player_status, ("BASIC", 0))
            self.assertTrue(conn.execute(
                "SELECT sw_auth.is_player_person_bound(1)"
            ).fetchone()[0])
            self.assertFalse(conn.execute(
                "SELECT sw_auth.is_player_person_bound(2)"
            ).fetchone()[0])

        restored = port.get(investigation_id)
        promotion_items = [item for item in restored.items if item.kind == "PERSON_PROMOTION"]
        self.assertEqual(len(promotion_items), 2)
        self.assertTrue(all(dict(item.attributes)["detail_level"] == "FULL"
                            for item in promotion_items))
