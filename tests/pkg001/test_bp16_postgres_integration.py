"""End-to-end BP16 adapter integration against disposable PostgreSQL."""
import os
import unittest

import psycopg

from runtime.postgres_case_port import PostgresCasePort
from runtime.bp16_investigation import create_investigation, add_lead, add_objective
from runtime.postgres_investigation_port import PostgresInvestigationPort


@unittest.skipUnless(os.environ.get("DATABASE_URL"), "disposable PostgreSQL is required")
class BP16PostgresIntegrationTests(unittest.TestCase):
    def test_case_linked_investigation_snapshot_replay_update_and_restore(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        case_port = PostgresCasePort(connect)
        case_port.register_case(
            case_id="SW-CASE-BP16-PORT", title="BP16 adapter integration",
            creation_basis="Disposable PostgreSQL integration test",
            actor_ref="player", tick=71000, source_ref="acceptance:bp16:port",
            idempotency_key="bp16:port:case:create",
            owner_ref="npc-director:case-owner",
        )
        inv = create_investigation(
            investigation_id="INV-BP16-PORT", case_id="SW-CASE-BP16-PORT",
            title="Persistent investigation integration", actor_ref="player", tick=71001,
        )
        inv = add_lead(inv, lead_id="BP16-PORT-LEAD", description="Unverified account",
            basis="Linked source reference", actor_ref="player", tick=71002,
            reason="Record an open line of enquiry", source_refs=("BP19:STATEMENT-PORT",))
        port = PostgresInvestigationPort(connect)

        first = port.save(inv, expected_version=0, actor_ref="player", tick=71002,
            reason="Initial investigation snapshot", idempotency_key="bp16:port:save:1")
        self.assertEqual(first["record_version"], 1)
        self.assertFalse(first["replayed"])

        replay = port.save(inv, expected_version=0, actor_ref="player", tick=71002,
            reason="Initial investigation snapshot", idempotency_key="bp16:port:save:1")
        self.assertTrue(replay["replayed"])
        self.assertEqual(replay["record_version"], 1)

        restored = port.get("INV-BP16-PORT")
        self.assertIsNotNone(restored)
        self.assertEqual(restored.case_id, "SW-CASE-BP16-PORT")
        self.assertEqual(restored.items[0].record_id, "BP16-PORT-LEAD")

        updated = add_objective(restored, objective_id="BP16-PORT-OBJ",
            statement="Reconcile the source account", rationale="Open enquiry",
            actor_ref="player", tick=71003, reason="Add investigative objective")
        saved = port.save(updated, expected_version=1, actor_ref="player", tick=71003,
            reason="Add objective to durable investigation", idempotency_key="bp16:port:save:2")
        self.assertEqual(saved["record_version"], 2)

        final = port.get("INV-BP16-PORT")
        self.assertEqual(len(final.items), 2)
        history = port.history("INV-BP16-PORT")
        self.assertEqual(len(history), 2)
        self.assertEqual([x["effective_tick"] for x in history], [71002, 71003])


if __name__ == "__main__":
    unittest.main()
