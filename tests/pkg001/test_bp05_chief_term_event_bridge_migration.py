"""Static guard for the BP05 Chief-term event-to-BP35 migration."""
from pathlib import Path
import unittest


class BP05ChiefTermEventBridgeMigrationTests(unittest.TestCase):
    def test_trigger_queues_work_from_the_canonical_lifecycle_row(self):
        path = Path("db/migrations/0104_bp05_chief_term_event_bp35_bridge.sql")
        sql = path.read_text(encoding="utf-8")
        self.assertIn("AFTER INSERT ON sw_police.chief_term_event", sql)
        self.assertIn("sw_runtime.submit_event_work(", sql)
        self.assertIn("v_queued bigint", sql)
        self.assertIn("'CHIEF_TERM_LIFECYCLE_RECORDED'", sql)
        self.assertIn("NEW.source_event_id", sql)
        self.assertIn("'bp05:chief-term:work:'||NEW.source_event_id", sql)
        self.assertIn("RAISE EXCEPTION", sql)

    def test_migration_is_transactional_and_does_not_apply_itself(self):
        path = Path("db/migrations/0104_bp05_chief_term_event_bp35_bridge.sql")
        sql = path.read_text(encoding="utf-8").upper()
        self.assertTrue(sql.startswith("--"))
        self.assertIn("BEGIN;", sql)
        self.assertIn("COMMIT;", sql)
        self.assertNotIn("NEON", sql)


if __name__ == "__main__":
    unittest.main()
