"""Regression sentinel for BP09's retired proposal-only SQL chain."""
from pathlib import Path
import unittest

class BP09RetiredProposalChainTests(unittest.TestCase):
    def test_fast_feedback_uses_current_runtime_contract_not_removed_sql_proposals(self):
        workflow = Path(".github/workflows/saltwater-fast-feedback.yml").read_text()
        live = workflow.split("name: legacy-artifact-retirement", 1)[0]
        self.assertIn("tests.pkg001.test_bp09_resource_service", live)
        self.assertNotIn("test_bp09_lifecycle_chain_contract", live)
        for retired in ("0170_bp09_staged_asset_receipt_acceptance.sql",
                        "0184_bp09_stock_request_substitute_approval.sql",
                        "0188_bp09_extensible_resource_category_catalogue.sql"):
            self.assertFalse((Path("db/proposals") / retired).exists())
