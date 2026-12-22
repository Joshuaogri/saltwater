"""Regression sentinel: superseded BP09 proposal-only SQL contract is retired."""
from pathlib import Path
import unittest

class BP09RetiredStockSubstituteContractTests(unittest.TestCase):
    def test_legacy_proposal_is_absent_and_excluded_from_live_test_groups(self):
        self.assertFalse(Path("db/proposals/0184_bp09_stock_request_substitute_approval.sql").exists())
        workflow = Path(".github/workflows/saltwater-fast-feedback.yml").read_text()
        live = workflow.split("name: legacy-artifact-retirement", 1)[0]
        self.assertNotIn("test_bp09_stock_substitute_sql_contract", live)
