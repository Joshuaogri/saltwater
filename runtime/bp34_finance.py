"""BP34 compact finance ledger and budget controls for fictional Saltwater.

Amounts are integer minor units. Journals must balance. No payroll, tax or
procurement authority is invented here; BP34 consumes approved source records.
No I/O or database persistence.
"""
from dataclasses import dataclass


class FinanceError(ValueError):
    pass


def _req(value, name):
    if not isinstance(value, str) or not value.strip():
        raise FinanceError(f"{name} is required")
    return value.strip()


def _actor(value):
    value = _req(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("finance actions require player or NPC Director attribution")


@dataclass(frozen=True, slots=True)
class JournalLine:
    account_ref: str
    debit_minor: int
    credit_minor: int


@dataclass(frozen=True, slots=True)
class Journal:
    journal_ref: str
    currency: str
    source_ref: str
    authority_ref: str
    tick: int
    lines: tuple[JournalLine, ...]
    actor_ref: str
    reason: str


@dataclass(frozen=True, slots=True)
class Budget:
    budget_ref: str
    currency: str
    approved_minor: int
    authority_ref: str
    effective_from_tick: int
    effective_to_tick: int | None


@dataclass(frozen=True, slots=True)
class Commitment:
    commitment_ref: str
    budget_ref: str
    amount_minor: int
    status: str
    source_ref: str
    authority_ref: str


def post_journal(*, journal_ref, currency, source_ref, authority_ref,
                 tick, lines, actor_ref, reason):
    ref = _req(journal_ref, "journal_ref")
    curr = _req(currency, "currency").upper()
    if len(curr) != 3 or not curr.isalpha():
        raise FinanceError("currency must be a three-letter code")
    if type(tick) is not int or tick < 0:
        raise FinanceError("tick must be a non-negative integer")
    if not isinstance(lines, (tuple, list)) or len(lines) < 2:
        raise FinanceError("journal requires at least two lines")
    normalized = []
    for line in lines:
        account = _req(line.account_ref, "account_ref")
        debit, credit = line.debit_minor, line.credit_minor
        if type(debit) is not int or type(credit) is not int or debit < 0 or credit < 0:
            raise FinanceError("journal amounts must be non-negative integer minor units")
        if (debit == 0) == (credit == 0):
            raise FinanceError("each journal line must contain either debit or credit")
        normalized.append(JournalLine(account, debit, credit))
    if sum(x.debit_minor for x in normalized) != sum(x.credit_minor for x in normalized):
        raise FinanceError("journal debits and credits must balance")
    return Journal(ref, curr, _req(source_ref, "source_ref"),
        _req(authority_ref, "authority_ref"), tick, tuple(normalized),
        _actor(actor_ref), _req(reason, "reason"))


def create_budget(*, budget_ref, currency, approved_minor, authority_ref,
                  effective_from_tick, effective_to_tick=None):
    ref, curr = _req(budget_ref, "budget_ref"), _req(currency, "currency").upper()
    if len(curr) != 3 or not curr.isalpha():
        raise FinanceError("currency must be a three-letter code")
    if type(approved_minor) is not int or approved_minor < 0:
        raise FinanceError("budget must be non-negative integer minor units")
    if type(effective_from_tick) is not int or effective_from_tick < 0:
        raise FinanceError("budget start tick must be non-negative")
    if effective_to_tick is not None and (type(effective_to_tick) is not int or effective_to_tick <= effective_from_tick):
        raise FinanceError("budget end must follow its start")
    return Budget(ref, curr, approved_minor, _req(authority_ref, "authority_ref"),
        effective_from_tick, effective_to_tick)


def _budget_active(budget, tick):
    return (tick >= budget.effective_from_tick and
        (budget.effective_to_tick is None or tick < budget.effective_to_tick))


def create_commitment(*, commitment_ref, budget, amount_minor, currency,
                      already_committed_minor, source_ref, authority_ref,
                      actor_ref, tick):
    _actor(actor_ref)
    if type(tick) is not int or tick < 0 or not _budget_active(budget, tick):
        raise FinanceError("budget is not effective at this simulation tick")
    if _req(currency, "currency").upper() != budget.currency:
        raise FinanceError("commitment currency must match budget currency")
    if type(amount_minor) is not int or amount_minor <= 0:
        raise FinanceError("commitment amount must be a positive integer")
    if type(already_committed_minor) is not int or already_committed_minor < 0:
        raise FinanceError("existing commitments must be non-negative")
    _req(source_ref, "source_ref")
    _req(authority_ref, "authority_ref")
    if already_committed_minor + amount_minor > budget.approved_minor:
        raise FinanceError("commitment exceeds available approved budget")
    return Commitment(_req(commitment_ref, "commitment_ref"), budget.budget_ref,
        amount_minor, "OPEN", source_ref, authority_ref)


def close_commitment(commitment, *, outcome, authority_ref, actor_ref):
    _actor(actor_ref)
    if commitment.status != "OPEN":
        raise FinanceError("only open commitments can be closed")
    if outcome not in {"SETTLED", "CANCELLED"}:
        raise FinanceError("outcome must be SETTLED or CANCELLED")
    _req(authority_ref, "authority_ref")
    return Commitment(commitment.commitment_ref, commitment.budget_ref,
        commitment.amount_minor, outcome, commitment.source_ref,
        commitment.authority_ref)



class BP34AccessError(PermissionError):
    """Financial record disclosure was denied."""


def prepare_journal_output(policy, *, actor, journal: Journal,
                           action: str, purpose: str,
                           fields: tuple[str, ...]) -> dict:
    """Expose only BP42-authorised journal fields and linked source/authority refs."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor,
    )
    if not isinstance(policy, GameAccessPolicy) or not isinstance(actor, GameActor):
        raise BP34AccessError("canonical BP42 policy and actor are required")
    if not isinstance(journal, Journal):
        raise BP34AccessError("a canonical finance journal is required")
    if action not in {"read", "export"}:
        raise BP34AccessError("unsupported finance output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP34AccessError("a declared finance access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP34AccessError("an explicit unique field projection is required")
    record = asdict(journal)
    if any(name not in record for name in fields):
        raise BP34AccessError("requested finance field is not part of the journal")
    try:
        policy.require(actor, action=action,
                       resource=f"journal:{journal.journal_ref}", purpose=purpose)
        policy.require_sources(
            actor, (journal.source_ref,), action="read",
            purpose=f"{purpose}:source",
        )
        policy.require(
            actor, action="finance.authority.read",
            resource=f"authority:{journal.authority_ref}",
            purpose=purpose,
        )
        return policy.filter_fields(
            actor, {name: record[name] for name in fields},
            action="finance.read_field",
            resource=f"journal:{journal.journal_ref}", purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP34AccessError("BP42 denied financial disclosure") from exc
