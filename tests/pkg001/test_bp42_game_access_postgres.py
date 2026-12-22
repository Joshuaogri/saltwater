from __future__ import annotations

import os
import unittest
from datetime import datetime, timezone
from uuid import uuid4

import psycopg

from runtime.bp42_game_access import (
    GameAccessDecision, NPC_DIRECTOR_AUDIT_PRINCIPAL_ID,
    PostgresGameAccessAuditSink,
)


@unittest.skipUnless(os.environ.get("DATABASE_URL"), "requires BP42 disposable PostgreSQL")
class BP42GameAccessPostgresTests(unittest.TestCase):
    def test_npc_director_decision_is_written_to_durable_immutable_audit(self):
        resource = f"bp42-disposable-test:{uuid4()}"
        decision = GameAccessDecision(
            "npc-director:main", "read", resource, "npc_patrol_input",
            True, "test grant", "bp42-director-baseline-3",
            datetime.now(timezone.utc),
        )
        sink = PostgresGameAccessAuditSink(
            lambda: psycopg.connect(os.environ["DATABASE_URL"])
        )
        sink.append(decision)
        self.assertTrue(sink.verify())
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    SELECT action, resource, purpose, allowed, reason, policy_version
                    FROM sw_auth.audit
                    WHERE principal_id=%s AND resource=%s
                    """,
                    (NPC_DIRECTOR_AUDIT_PRINCIPAL_ID, resource),
                )
                row = cur.fetchone()
        self.assertEqual(
            row,
            ("read", resource, "npc_patrol_input", True,
             "test grant", "bp42-director-baseline-3"),
        )


if __name__ == "__main__":
    unittest.main()
