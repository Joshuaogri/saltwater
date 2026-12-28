"""BP34 durable finance lifecycle acceptance against disposable PostgreSQL."""
# Production install is gated on this complete disposable BP34/BP36 suite.
# This acceptance run must pass before the approved production contract migrations.
from __future__ import annotations

import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from uuid import uuid4

import psycopg

from runtime.bp34_finance import FinanceError, JournalLine
from runtime.bp34_finance_postgres import PostgresFinanceStore
from runtime.bp38_record_store import PostgresRecordStore


class BP34FinancePostgresTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.database_url = os.environ.get("DATABASE_URL")
        if not cls.database_url:
            raise unittest.SkipTest("DATABASE_URL is required for disposable BP34 persistence acceptance")

    def connect(self):
        return psycopg.connect(self.database_url)

    def store(self):
        authorize = lambda *_args: True
        records = PostgresRecordStore(self.connect, authorize)
        return PostgresFinanceStore(
            self.connect, records, authorize, "npc-director:main",
        )

    def test_bp34_and_bp36_contracts_are_registered_with_exact_owners(self):
        with self.connect() as conn:
            rows = conn.execute(
                "SELECT owning_blueprint,owner_domain,count(*) FROM sw_core.record_schema_contract "
                "WHERE owning_blueprint IN ('BP-34','BP-36') "
                "GROUP BY owning_blueprint,owner_domain ORDER BY owning_blueprint,owner_domain"
            ).fetchall()
        self.assertEqual(rows, [
            ("BP-34", "finance", 3),
            ("BP-36", "social_context", 3),
        ])

    def test_budget_commitment_and_journal_are_durable_and_fail_closed(self):
        suffix = uuid4().hex
        store = self.store()
        budget_ref = f"BUDGET-{suffix}"
        budget = store.create_budget(
            budget_ref=budget_ref, currency="SWC", approved_minor=1000,
            authority_ref=f"BP30-AUTH-{suffix}", effective_from_tick=1,
            effective_to_tick=100, recorded_tick=1,
        )
        self.assertEqual(store.get_budget(budget_ref), budget)
        self.assertEqual(store.create_budget(
            budget_ref=budget_ref, currency="SWC", approved_minor=1000,
            authority_ref=f"BP30-AUTH-{suffix}", effective_from_tick=1,
            effective_to_tick=100, recorded_tick=99,
        ), budget)

        opened = store.create_commitment(
            commitment_ref=f"COMMIT-{suffix}", budget_ref=budget_ref,
            amount_minor=700, currency="SWC", source_ref=f"REQ-{suffix}",
            authority_ref=f"BP30-COMMIT-{suffix}", tick=5,
        )
        self.assertEqual(opened.status, "OPEN")
        self.assertEqual(store.create_commitment(
            commitment_ref=f"COMMIT-{suffix}", budget_ref=budget_ref,
            amount_minor=700, currency="SWC", source_ref=f"REQ-{suffix}",
            authority_ref=f"BP30-COMMIT-{suffix}", tick=5,
        ), opened)
        with self.assertRaises(FinanceError):
            store.create_commitment(
                commitment_ref=f"OVER-{suffix}", budget_ref=budget_ref,
                amount_minor=400, currency="SWC", source_ref=f"REQ-OVER-{suffix}",
                authority_ref=f"BP30-COMMIT-{suffix}", tick=5,
            )

        cancelled = store.close_commitment(
            opened.commitment_ref, outcome="CANCELLED",
            authority_ref=f"BP30-CANCEL-{suffix}", tick=6,
        )
        self.assertEqual(cancelled.status, "CANCELLED")
        self.assertEqual(store.close_commitment(
            opened.commitment_ref, outcome="CANCELLED",
            authority_ref=f"BP30-CANCEL-{suffix}", tick=7,
        ), cancelled)
        settled = store.create_commitment(
            commitment_ref=f"SETTLED-{suffix}", budget_ref=budget_ref,
            amount_minor=900, currency="SWC", source_ref=f"REQ-SETTLED-{suffix}",
            authority_ref=f"BP30-COMMIT-{suffix}", tick=7,
        )
        settled = store.close_commitment(
            settled.commitment_ref, outcome="SETTLED",
            authority_ref=f"BP30-SETTLE-{suffix}", tick=8,
        )
        self.assertEqual(settled.status, "SETTLED")
        with self.assertRaises(FinanceError):
            store.create_commitment(
                commitment_ref=f"OVER-SETTLED-{suffix}", budget_ref=budget_ref,
                amount_minor=101, currency="SWC", source_ref=f"REQ-OVER-SETTLED-{suffix}",
                authority_ref=f"BP30-COMMIT-{suffix}", tick=9,
            )

        journal_ref = f"JOURNAL-{suffix}"
        lines = (
            JournalLine("EXPENSE", 250, 0),
            JournalLine("PAYABLE", 0, 250),
        )
        journal = store.post_journal(
            journal_ref=journal_ref, currency="SWC",
            source_ref=f"INVOICE-{suffix}", authority_ref=f"BP30-JOURNAL-{suffix}",
            tick=10, lines=lines, reason="Disposable balanced journal",
        )
        self.assertEqual(store.get_journal(journal_ref), journal)
        self.assertEqual(store.post_journal(
            journal_ref=journal_ref, currency="SWC",
            source_ref=f"INVOICE-{suffix}", authority_ref=f"BP30-JOURNAL-{suffix}",
            tick=10, lines=lines, reason="Disposable balanced journal",
        ), journal)
        with self.assertRaises(FinanceError):
            store.post_journal(
                journal_ref=f"BAD-JOURNAL-{suffix}", currency="SWC",
                source_ref=f"INVOICE-BAD-{suffix}", authority_ref=f"BP30-JOURNAL-{suffix}",
                tick=10,
                lines=(JournalLine("EXPENSE", 250, 0), JournalLine("PAYABLE", 0, 249)),
                reason="Unbalanced disposable journal",
            )

        with self.connect() as conn:
            contracts = conn.execute(
                "SELECT count(*) FROM sw_core.record_schema_contract "
                "WHERE owner_domain='finance' AND owning_blueprint='BP-34' AND schema_version=1"
            ).fetchone()[0]
            self.assertEqual(contracts, 3)
            count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record "
                "WHERE owner_domain='finance' AND record_type='budget' "
                "AND payload_json->>'budget_ref'=%s",
                (budget_ref,),
            ).fetchone()[0]
            self.assertEqual(count, 1)
            commitment_versions = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record "
                "WHERE owner_domain='finance' AND record_type='commitment' "
                "AND payload_json->>'budget_ref'=%s",
                (budget_ref,),
            ).fetchone()[0]
            self.assertGreaterEqual(commitment_versions, 4)
            events = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event e "
                "JOIN sw_core.canonical_record r USING(record_id) "
                "WHERE r.owner_domain='finance' AND r.record_type IN ('budget','commitment','journal') "
                "AND r.recorded_tick BETWEEN 1 AND 10"
            ).fetchone()[0]
            self.assertGreaterEqual(events, 4)

    def test_concurrent_commitments_cannot_over_reserve_one_budget(self):
        suffix = uuid4().hex
        store = self.store()
        budget_ref = f"RACE-BUDGET-{suffix}"
        store.create_budget(
            budget_ref=budget_ref, currency="SWC", approved_minor=500,
            authority_ref=f"BP30-AUTH-{suffix}", effective_from_tick=0,
            effective_to_tick=100, recorded_tick=0,
        )

        def reserve(ref):
            try:
                store.create_commitment(
                    commitment_ref=ref, budget_ref=budget_ref,
                    amount_minor=300, currency="SWC",
                    source_ref=f"RACE-SOURCE-{ref}",
                    authority_ref=f"BP30-AUTH-COMMIT-{suffix}", tick=1,
                )
                return "accepted"
            except FinanceError:
                return "rejected"

        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(reserve, (f"RACE-A-{suffix}", f"RACE-B-{suffix}")))
        self.assertEqual(sorted(outcomes), ["accepted", "rejected"])
        active = [
            item for item in store.list_commitments()
            if item.budget_ref == budget_ref and item.status in {"OPEN", "SETTLED"}
        ]
        self.assertEqual(len(active), 1)
        self.assertEqual(sum(item.amount_minor for item in active), 300)


if __name__ == "__main__":
    unittest.main()
