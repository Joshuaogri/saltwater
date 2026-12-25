from pathlib import Path
import unittest


class BP09StockSubstituteSqlContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sql = Path(
            "db/proposals/0184_bp09_stock_request_substitute_approval.sql"
        ).read_text(encoding="utf-8")

    def test_substitute_requires_matching_units_of_measure(self):
        self.assertIn("SELECT unit_of_measure INTO STRICT v_requested_uom", self.sql)
        self.assertIn("SELECT unit_of_measure INTO STRICT v_substitute_uom", self.sql)
        self.assertIn(
            "IF v_requested_uom IS DISTINCT FROM v_substitute_uom THEN",
            self.sql,
        )
        self.assertIn(
            "substitute stock item must use the same unit of measure",
            self.sql,
        )

    def test_original_item_and_quantities_remain_protected(self):
        self.assertIn("OLD.quantity_reserved<>0 OR OLD.quantity_issued<>0", self.sql)
        self.assertIn("a.requested_stock_item_id=OLD.stock_item_id", self.sql)
        self.assertIn("a.substitute_stock_item_id=NEW.stock_item_id", self.sql)

    def test_substitute_approval_remains_authorised_and_append_only(self):
        self.assertIn("'resource.stock.approve_substitute'", self.sql)
        self.assertIn("BEFORE UPDATE OR DELETE ON sw_police.stock_request_substitute_approval", self.sql)
        self.assertIn("ON CONFLICT(event_code) DO NOTHING", self.sql)

    def test_idempotent_replay_is_checked_before_lifecycle_guards(self):
        replay = self.sql.index("SELECT * INTO v_prior")
        lifecycle = self.sql.index("IF v_req.request_state IN")
        self.assertLess(replay, lifecycle)


if __name__ == "__main__":
    unittest.main()
