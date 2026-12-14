import unittest
from runtime.bp34_finance import (
    FinanceError, JournalLine, post_journal, create_budget,
    create_commitment, close_commitment, prepare_journal_output, BP34AccessError,
)


def budget():
    return create_budget(budget_ref="BUDGET1", currency="SWC",
        approved_minor=100000, authority_ref="BP30-APPROVAL",
        effective_from_tick=1, effective_to_tick=100)


class BP34FinanceTests(unittest.TestCase):
    def test_journal_disclosure_requires_bp42_record_source_authority_and_field_grants(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        journal = post_journal(journal_ref="J1", currency="SWC", source_ref="INVOICE1",
            authority_ref="AUTH1", tick=5,
            lines=[JournalLine("EXPENSE", 2500, 0), JournalLine("PAYABLE", 0, 2500)],
            actor_ref="npc-director:finance", reason="Approved invoice")
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "journal:J1", "finance_review"),
            GameGrant(GameActorKind.PLAYER, "read", "source:INVOICE1", "finance_review:source"),
            GameGrant(GameActorKind.PLAYER, "finance.authority.read",
                      "authority:AUTH1", "finance_review"),
            GameGrant(GameActorKind.PLAYER, "finance.read_field",
                      "journal:J1/field/currency", "finance_review"),
        ), InMemoryGameAccessAudit(), "bp34-output-test")
        visible = prepare_journal_output(
            policy, actor=actor, journal=journal, action="read",
            purpose="finance_review", fields=("currency",),
        )
        self.assertEqual(visible, {"currency": "SWC"})
        with self.assertRaises(BP34AccessError):
            prepare_journal_output(
                policy, actor=actor, journal=journal, action="export",
                purpose="finance_review", fields=("currency",),
            )

    def test_journal_disclosure_denies_when_source_or_authority_is_unavailable(self):
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameActor, GameActorKind, GameGrant,
            InMemoryGameAccessAudit,
        )
        journal = post_journal(journal_ref="J1", currency="SWC", source_ref="INVOICE1",
            authority_ref="AUTH1", tick=5,
            lines=[JournalLine("EXPENSE", 2500, 0), JournalLine("PAYABLE", 0, 2500)],
            actor_ref="npc-director:finance", reason="Approved invoice")
        actor = GameActor("player:primary", GameActorKind.PLAYER)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "journal:J1", "finance_review"),
            GameGrant(GameActorKind.PLAYER, "finance.authority.read",
                      "authority:AUTH1", "finance_review"),
            GameGrant(GameActorKind.PLAYER, "finance.read_field",
                      "journal:J1/field/currency", "finance_review"),
        ), InMemoryGameAccessAudit(), "bp34-source-denial")
        with self.assertRaises(BP34AccessError):
            prepare_journal_output(
                policy, actor=actor, journal=journal, action="read",
                purpose="finance_review", fields=("currency",),
            )

    def test_balanced_journal_posts_with_provenance(self):
        j = post_journal(journal_ref="J1", currency="SWC", source_ref="INVOICE1",
            authority_ref="AUTH1", tick=5,
            lines=[JournalLine("EXPENSE", 2500, 0), JournalLine("PAYABLE", 0, 2500)],
            actor_ref="npc-director:finance", reason="Record approved invoice")
        self.assertEqual(j.lines[0].debit_minor, 2500)
        self.assertEqual(j.actor_ref, "npc-director:finance")

    def test_unbalanced_journal_is_rejected(self):
        with self.assertRaises(FinanceError):
            post_journal(journal_ref="J1", currency="SWC", source_ref="S",
                authority_ref="A", tick=1,
                lines=[JournalLine("A", 10, 0), JournalLine("B", 0, 9)],
                actor_ref="player", reason="Unbalanced")

    def test_journal_rejects_zero_or_both_sides_on_a_line(self):
        for line in (JournalLine("A", 0, 0), JournalLine("A", 1, 1)):
            with self.subTest(line=line), self.assertRaises(FinanceError):
                post_journal(journal_ref="J", currency="SWC", source_ref="S",
                    authority_ref="A", tick=1, lines=[line, JournalLine("B", 0, 1)],
                    actor_ref="player", reason="Invalid line")

    def test_amounts_are_integer_minor_units(self):
        with self.assertRaises(FinanceError):
            post_journal(journal_ref="J", currency="SWC", source_ref="S",
                authority_ref="A", tick=1,
                lines=[JournalLine("A", 1.5, 0), JournalLine("B", 0, 1.5)],
                actor_ref="player", reason="Fractional minor units")

    def test_budget_has_effective_interval(self):
        b = budget()
        self.assertEqual(b.approved_minor, 100000)
        with self.assertRaises(FinanceError):
            create_commitment(commitment_ref="C", budget=b, amount_minor=1,
                currency="SWC", already_committed_minor=0, source_ref="S",
                authority_ref="A", actor_ref="player", tick=100)

    def test_commitment_cannot_exceed_available_budget(self):
        with self.assertRaises(FinanceError):
            create_commitment(commitment_ref="C", budget=budget(),
                amount_minor=20000, currency="SWC",
                already_committed_minor=85000, source_ref="REQ1",
                authority_ref="AUTH1", actor_ref="player", tick=5)

    def test_commitment_requires_matching_currency_and_authority(self):
        with self.assertRaises(FinanceError):
            create_commitment(commitment_ref="C", budget=budget(),
                amount_minor=100, currency="USD", already_committed_minor=0,
                source_ref="REQ1", authority_ref="AUTH1",
                actor_ref="player", tick=5)

    def test_commitment_close_is_explicit_and_one_way(self):
        c = create_commitment(commitment_ref="C1", budget=budget(),
            amount_minor=1000, currency="SWC", already_committed_minor=0,
            source_ref="REQ1", authority_ref="AUTH1",
            actor_ref="npc-director:finance", tick=5)
        settled = close_commitment(c, outcome="SETTLED",
            authority_ref="SETTLE-AUTH", actor_ref="npc-director:finance")
        self.assertEqual(settled.status, "SETTLED")
        with self.assertRaises(FinanceError):
            close_commitment(settled, outcome="CANCELLED",
                authority_ref="AUTH2", actor_ref="player")


if __name__ == "__main__":
    unittest.main()
