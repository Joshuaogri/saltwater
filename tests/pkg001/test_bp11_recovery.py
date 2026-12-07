import unittest

from runtime.bp11_recovery import BP11RecoverySnapshotError, PostgresBP11RecoveryReader


class Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.query = None

    def execute(self, query, params=None):
        self.query = query
        self.params = params

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class Connection:
    def __init__(self, rows):
        self.cursor_value = Cursor(rows)

    def cursor(self):
        return self.cursor_value

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


# Recovery is deliberately read-only; only the NPC Director chooses when to resume.
class BP11RecoveryReaderTests(unittest.TestCase):
    def test_snapshot_lists_unfinished_work_without_automatic_resume(self):
        connection = Connection([
            ("contact", "CONTACT-1", "officer-person:1", "transfer_pending", 12,
             "resume_or_handover_contact", "CONTACT-SOURCE-1"),
            ("dispatch", "DEPLOYMENT-1", None, "active", 13,
             "reconcile_deployment_and_bp10_activity", "DISPATCH-SOURCE-1"),
        ])
        reader = PostgresBP11RecoveryReader(lambda: connection)

        result = reader.snapshot()

        self.assertEqual(result["status"], "reconciliation_required")
        self.assertEqual(result["item_count"], 2)
        self.assertFalse(result["automatic_resume"])
        self.assertTrue(all(item["requires_owner_reconciliation"] for item in result["items"]))
        self.assertIn("sw_comms.bp11_recovery_work_item_extended", connection.cursor_value.query)

    def test_empty_snapshot_is_clear(self):
        result = PostgresBP11RecoveryReader(lambda: Connection([])).snapshot()
        self.assertEqual(result["status"], "clear")
        self.assertEqual(result["item_count"], 0)
        self.assertFalse(result["automatic_resume"])

    def test_malformed_snapshot_fails_closed(self):
        reader = PostgresBP11RecoveryReader(lambda: Connection([
            ("contact", "CONTACT-1", None, "received", "12",
             "resume_or_handover_contact", "SOURCE-1"),
        ]))
        with self.assertRaises(BP11RecoverySnapshotError):
            reader.snapshot()


if __name__ == "__main__":
    unittest.main()
