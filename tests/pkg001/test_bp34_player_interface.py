import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP34FinancePlayerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def _budget(self, amount="1000", ref="BUDGET-34"):
        result = self.interface.execute(
            f"finance budget {ref} SWC {amount} BP30-AUTH 1 -"
        )
        self.assertTrue(result.ok, result.message)

    def test_budget_commitment_cancel_releases_reserved_amount(self):
        self._budget()
        opened = self.interface.execute(
            "finance commit COMMIT-1 BUDGET-34 700 SWC REQ-1 BP30-COMMIT-AUTH"
        )
        self.assertTrue(opened.ok, opened.message)
        blocked = self.interface.execute(
            "finance commit COMMIT-2 BUDGET-34 400 SWC REQ-2 BP30-COMMIT-AUTH"
        )
        self.assertFalse(blocked.ok)
        self.assertIn("exceeds available approved budget", blocked.message)

        cancelled = self.interface.execute(
            "finance close COMMIT-1 CANCELLED BP30-CANCEL-AUTH"
        )
        self.assertTrue(cancelled.ok, cancelled.message)
        reopened = self.interface.execute(
            "finance commit COMMIT-3 BUDGET-34 900 SWC REQ-3 BP30-COMMIT-AUTH"
        )
        self.assertTrue(reopened.ok, reopened.message)
        shown = self.interface.execute("finance budget-show BUDGET-34")
        self.assertIn("Committed/spent: 900 | available: 100", shown.message)

    def test_settled_commitment_remains_spent(self):
        self._budget()
        self.assertTrue(self.interface.execute(
            "finance commit COMMIT-SETTLED BUDGET-34 700 SWC REQ-1 AUTH-1"
        ).ok)
        self.assertTrue(self.interface.execute(
            "finance close COMMIT-SETTLED SETTLED AUTH-SETTLE"
        ).ok)
        blocked = self.interface.execute(
            "finance commit COMMIT-OVER BUDGET-34 400 SWC REQ-2 AUTH-2"
        )
        self.assertFalse(blocked.ok)
        self.assertIn("exceeds available approved budget", blocked.message)

    def test_balanced_journal_and_provenance(self):
        posted = self.interface.execute(
            'finance journal JOURNAL-34 SWC INVOICE-34 AUTH-34 EXPENSE:2500:0,PAYABLE:0:2500 "Record approved invoice"'
        )
        self.assertTrue(posted.ok, posted.message)
        shown = self.interface.execute("finance journal-show JOURNAL-34")
        self.assertIn("INVOICE-34", shown.message)
        self.assertIn("AUTH-34", shown.message)
        self.assertIn("EXPENSE | debit 2500 | credit 0", shown.message)
        self.assertIn("npc-director:finance", shown.message)
        blocked = self.interface.execute(
            'finance journal JOURNAL-BAD SWC INVOICE-BAD AUTH-34 EXPENSE:2500:0,PAYABLE:0:2400 "Unbalanced invoice"'
        )
        self.assertFalse(blocked.ok)
        self.assertIn("must balance", blocked.message)

    def test_currency_and_effective_budget_controls(self):
        self._budget(amount="1000", ref="BUDGET-CUR")
        mismatch = self.interface.execute(
            "finance commit COMMIT-USD BUDGET-CUR 100 USD REQ-USD AUTH-USD"
        )
        self.assertFalse(mismatch.ok)
        self.assertIn("currency must match", mismatch.message)
        self.assertTrue(self.interface.execute(
            "finance budget BUDGET-FUTURE SWC 1000 AUTH-FUTURE 100 200"
        ).ok)
        inactive = self.interface.execute(
            "finance commit COMMIT-FUTURE BUDGET-FUTURE 10 SWC REQ-FUTURE AUTH-FUTURE"
        )
        self.assertFalse(inactive.ok)
        self.assertIn("not effective", inactive.message)

    def test_finance_budget_commitment_and_journal_require_record_source_and_authority_grants(self):
        self._budget()
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "budget:BUDGET-34"
            )
        )
        denied_budget = self.interface.execute("finance budget-show BUDGET-34")
        self.assertFalse(denied_budget.ok)
        self.assertIn("BP42 access denied", denied_budget.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp34.finance.commit.create"
                or (action == "read" and resource == "budget:BUDGET-34")
            )
        )
        denied_commit = self.interface.execute(
            "finance commit COMMIT-DENIED BUDGET-34 1000 SWC REQ-1 AUTH-1"
        )
        self.assertFalse(denied_commit.ok)
        self.assertIn("BP42 access denied", denied_commit.message)
        self.assertNotIn("COMMIT-DENIED", self.interface._finance_commitments)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp34.finance.journal.post"
                or (action == "read" and resource in {
                    "source:SRC-2", "authority:AUTH-2"
                })
            )
        )
        denied_account = self.interface.execute(
            'finance journal JOURNAL-ACCOUNT-DENIED SWC SRC-2 AUTH-2 EXPENSE:100:0,PAYABLE:0:100 "No account grants"'
        )
        self.assertFalse(denied_account.ok)
        self.assertIn("BP42 access denied", denied_account.message)
        self.assertNotIn("JOURNAL-ACCOUNT-DENIED", self.interface._finance_journals)

    def test_finance_register_hides_commitments_without_authority_read(self):
        self._budget()
        self.assertTrue(self.interface.execute(
            "finance commit COMMIT-LIST BUDGET-34 100 SWC REQ-LIST AUTH-LIST"
        ).ok)
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                (action == "list" and resource == "finance:register")
                or (action == "read" and resource in {
                    "commitment:COMMIT-LIST", "budget:BUDGET-34", "source:REQ-LIST"
                })
            )
        )
        hidden = self.interface.execute("finance list")
        self.assertNotIn("COMMITMENT COMMIT-LIST", hidden.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        visible = self.interface.execute("finance list")
        self.assertIn("COMMITMENT COMMIT-LIST", visible.message)

    def test_finance_command_grammar(self):
        commands = (
            "finance list",
            "finance budget BUDGET-1 SWC 1000 AUTH-1 1 -",
            "finance budget-show BUDGET-1",
            "finance commit COMMIT-1 BUDGET-1 100 SWC REQ-1 AUTH-1",
            "finance commit-show COMMIT-1",
            "finance close COMMIT-1 SETTLED AUTH-2",
            'finance journal J-1 SWC SRC-1 AUTH-1 DEBIT:100:0,CREDIT:0:100 "Balanced"',
            "finance journal-show J-1",
        )
        for command in commands:
            self.assertTrue(parse_player_command(command).ok, command)
        self.assertFalse(parse_player_command(
            "finance budget BUDGET-1 SWC -1 AUTH-1 1 -"
        ).ok)
        self.assertFalse(parse_player_command(
            "finance commit COMMIT-1 BUDGET-1 0 SWC REQ-1 AUTH-1"
        ).ok)
        self.assertFalse(parse_player_command(
            "finance close COMMIT-1 REOPEN AUTH-2"
        ).ok)
        self.assertFalse(parse_player_command(
            'finance journal J-1 SWC SRC-1 AUTH-1 BAD-LINE "Bad journal"'
        ).ok)


if __name__ == "__main__":
    unittest.main()
