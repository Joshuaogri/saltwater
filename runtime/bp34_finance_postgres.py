"""Durable BP34 finance records over the BP38 canonical record store.

No second finance database or generic JSON dump is introduced: BP34 owns the
budget/commitment/journal meaning; BP38 owns immutable record versions and
transactional audit events. Budget reservations are serialized by a
transaction-scoped advisory lock before reading and appending commitment state.
"""
from __future__ import annotations

from contextlib import contextmanager
from dataclasses import asdict
import json

from runtime.bp34_finance import (
    Budget, Commitment, Journal, JournalLine, FinanceError,
    create_budget, create_commitment, close_commitment, post_journal,
)
from runtime.bp38_record_store import RecordStoreError


class PostgresFinanceError(RuntimeError):
    """A BP34 durable operation failed closed."""


class PostgresFinanceStore:
    def __init__(self, connect, record_store, authorize, authorization_actor_ref: str):
        if not callable(connect) or not callable(authorize):
            raise PostgresFinanceError("trusted PostgreSQL connection and BP42 authorizer are required")
        if record_store is None:
            raise PostgresFinanceError("the BP38 canonical record store is required")
        if not isinstance(authorization_actor_ref, str) or not authorization_actor_ref.strip():
            raise PostgresFinanceError("a canonical BP42 authorization actor is required")
        self._connect = connect
        self._records = record_store
        self._authorize = authorize
        self._authorization_actor_ref = authorization_actor_ref

    def _require(self, action: str, resource: str, purpose: str) -> None:
        if self._authorize(self._authorization_actor_ref, action, resource, purpose) is not True:
            raise PermissionError("BP42 denied durable finance access")

    @contextmanager
    def _budget_lock(self, budget_ref: str, *, action: str, purpose: str):
        self._require(action, f"budget:{budget_ref}", purpose)
        conn = self._connect()
        try:
            with conn:
                conn.execute(
                    "SELECT pg_advisory_xact_lock(1112552500, hashtext(%s))",
                    ("bp34-budget:" + budget_ref,),
                )
                yield
        finally:
            conn.close()

    @staticmethod
    def _source_ref(value: str, prefix: str = "bp34") -> str:
        if not isinstance(value, str) or not value.strip():
            raise FinanceError("source_ref is required")
        value = value.strip()
        return value if value.startswith("source:") else f"source:{prefix}:{value}"

    @staticmethod
    def _payload(record) -> dict:
        value = record.payload()
        if not isinstance(value, dict):
            raise PostgresFinanceError("canonical finance record payload is invalid")
        return value

    def _records_of(self, record_type: str):
        return self._records.list_records(
            "finance", record_type, actor_ref=self._authorization_actor_ref,
        )

    def list_budgets(self) -> tuple[Budget, ...]:
        return tuple(self._budget(self._payload(r)) for r in self._records_of("budget"))

    def list_commitments(self) -> tuple[Commitment, ...]:
        return tuple(self._commitment(self._payload(r)) for r in self._records_of("commitment"))

    def list_journals(self) -> tuple[Journal, ...]:
        return tuple(self._journal(self._payload(r)) for r in self._records_of("journal"))

    def get_budget(self, budget_ref: str) -> Budget | None:
        return next((x for x in self.list_budgets() if x.budget_ref == budget_ref), None)

    def get_commitment(self, commitment_ref: str) -> Commitment | None:
        return next((x for x in self.list_commitments() if x.commitment_ref == commitment_ref), None)

    def get_journal(self, journal_ref: str) -> Journal | None:
        return next((x for x in self.list_journals() if x.journal_ref == journal_ref), None)

    @staticmethod
    def _budget(p: dict) -> Budget:
        return Budget(
            p["budget_ref"], p["currency"], int(p["approved_minor"]),
            p["authority_ref"], int(p["effective_from_tick"]),
            None if p.get("effective_to_tick") is None else int(p["effective_to_tick"]),
        )

    @staticmethod
    def _commitment(p: dict) -> Commitment:
        return Commitment(
            p["commitment_ref"], p["budget_ref"], int(p["amount_minor"]),
            p["status"], p["source_ref"], p["authority_ref"],
        )

    @staticmethod
    def _journal(p: dict) -> Journal:
        lines = tuple(JournalLine(
            line["account_ref"], int(line["debit_minor"]), int(line["credit_minor"])
        ) for line in p["lines"])
        return Journal(
            p["journal_ref"], p["currency"], p["source_ref"], p["authority_ref"],
            int(p["tick"]), lines, p["actor_ref"], p["reason"],
        )

    def create_budget(self, *, budget_ref, currency, approved_minor, authority_ref,
                      effective_from_tick, effective_to_tick, recorded_tick,
                      actor_ref="npc-director:finance"):
        budget = create_budget(
            budget_ref=budget_ref, currency=currency, approved_minor=approved_minor,
            authority_ref=authority_ref, effective_from_tick=effective_from_tick,
            effective_to_tick=effective_to_tick,
        )
        existing = self.get_budget(budget_ref)
        if existing is not None:
            if existing == budget:
                return existing
            raise FinanceError("Budget reference conflicts with an existing canonical record.")
        payload = asdict(budget) | {"recorded_tick": recorded_tick}
        self._records.create_record(
            owner_domain="finance", record_type="budget", schema_version=1,
            payload=payload, references=(f"bp34:budget:{budget_ref}",),
            source_ref=self._source_ref(authority_ref, "budget-authority"), actor_ref=actor_ref,
            authorization_actor_ref=self._authorization_actor_ref,
            recorded_tick=recorded_tick, idempotency_key=f"bp34:budget:{budget_ref}",
        )
        return budget

    def create_commitment(self, *, commitment_ref, budget_ref, amount_minor, currency,
                          source_ref, authority_ref, tick,
                          actor_ref="npc-director:finance"):
        with self._budget_lock(
            budget_ref, action="create", purpose="bp34_finance:commit",
        ):
            existing = self.get_commitment(commitment_ref)
            if existing is not None:
                if (
                    existing.budget_ref == budget_ref
                    and existing.amount_minor == amount_minor
                    and existing.source_ref == source_ref
                    and existing.authority_ref == authority_ref
                    and existing.status == "OPEN"
                ):
                    return existing
                raise FinanceError("Commitment reference conflicts with an existing canonical record.")
            budget = self.get_budget(budget_ref)
            if budget is None:
                raise FinanceError("Budget not found.")
            already = sum(
                item.amount_minor for item in self.list_commitments()
                if item.budget_ref == budget_ref and item.status in {"OPEN", "SETTLED"}
            )
            commitment = create_commitment(
                commitment_ref=commitment_ref, budget=budget,
                amount_minor=amount_minor, currency=currency,
                already_committed_minor=already, source_ref=source_ref,
                authority_ref=authority_ref, actor_ref=actor_ref, tick=tick,
            )
            payload = asdict(commitment) | {"created_tick": tick}
            self._records.create_record(
                owner_domain="finance", record_type="commitment", schema_version=1,
                payload=payload,
                references=(f"bp34:budget:{budget_ref}",),
                source_ref=self._source_ref(source_ref), actor_ref=actor_ref,
                authorization_actor_ref=self._authorization_actor_ref,
                recorded_tick=tick,
                idempotency_key=f"bp34:commitment:{commitment_ref}",
            )
            return commitment

    def close_commitment(self, commitment_ref: str, *, outcome: str,
                         authority_ref: str, tick: int,
                         actor_ref="npc-director:finance"):
        current_record = next((
            r for r in self._records_of("commitment")
            if self._payload(r).get("commitment_ref") == commitment_ref
        ), None)
        if current_record is None:
            raise FinanceError("Commitment not found.")
        current_payload = self._payload(current_record)
        budget_ref = current_payload["budget_ref"]
        with self._budget_lock(
            budget_ref, action="correct", purpose="bp34_finance:close",
        ):
            # Re-read after acquiring the same lock used by commitment creation.
            current_record = next((
                r for r in self._records_of("commitment")
                if self._payload(r).get("commitment_ref") == commitment_ref
            ), None)
            if current_record is None:
                raise FinanceError("Commitment not found.")
            current_payload = self._payload(current_record)
            current = self._commitment(current_payload)
            if current.status == outcome:
                if current_payload.get("closure_authority_ref") == authority_ref:
                    return current
                raise FinanceError("Commitment closure replay conflicts with its original authority.")
            updated = close_commitment(
                current, outcome=outcome, authority_ref=authority_ref,
                actor_ref=actor_ref,
            )
            payload = asdict(updated) | {
                "created_tick": current_payload["created_tick"],
                "closed_tick": tick,
                "closed_actor_ref": actor_ref,
                "closure_authority_ref": authority_ref,
            }
            self._records.correct_record(
                current_record.record_id, payload=payload,
                source_ref=current_record.source_ref, actor_ref=actor_ref,
                authorization_actor_ref=self._authorization_actor_ref,
                recorded_tick=tick, reason=f"Commitment closed as {outcome}",
                idempotency_key=f"bp34:commitment-close:{commitment_ref}:{outcome}",
            )
            return updated

    def post_journal(self, *, journal_ref, currency, source_ref, authority_ref,
                     tick, lines, reason, actor_ref="npc-director:finance"):
        journal = post_journal(
            journal_ref=journal_ref, currency=currency, source_ref=source_ref,
            authority_ref=authority_ref, tick=tick, lines=lines,
            actor_ref=actor_ref, reason=reason,
        )
        existing = self.get_journal(journal_ref)
        if existing is not None:
            if existing == journal:
                return existing
            raise FinanceError("Journal reference conflicts with an existing canonical record.")
        payload = {
            "journal_ref": journal.journal_ref, "currency": journal.currency,
            "source_ref": journal.source_ref, "authority_ref": journal.authority_ref,
            "tick": journal.tick, "lines": [asdict(line) for line in journal.lines],
            "actor_ref": journal.actor_ref, "reason": journal.reason,
        }
        self._records.create_record(
            owner_domain="finance", record_type="journal", schema_version=1,
            payload=payload, references=(f"bp34:journal:{journal_ref}",),
            source_ref=source_ref, actor_ref=actor_ref,
            authorization_actor_ref=self._authorization_actor_ref,
            recorded_tick=tick, idempotency_key=f"bp34:journal:{journal_ref}",
        )
        return journal
