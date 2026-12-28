"""BP41 BP42 permission migration scope regression tests."""
from pathlib import Path
import unittest


MIGRATION = Path(__file__).resolve().parents[2] / "db/domain-migrations/bp42/0019_bp42_bp41_mailbox_player_grants.sql"


class BP41BP42GrantMigrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sql = MIGRATION.read_text(encoding="utf-8")

    def test_player_mailbox_and_canonical_record_grants_are_explicit(self):
        expected = (
            "('player.command.mail','player:*','gameplay')",
            "('mailbox.directory.read','personnel:directory','mailbox_recipient_lookup')",
            "('mailbox.recipient.read','person:*','mailbox_recipient_lookup')",
            "('mailbox.recipient.read','person:*','mailbox_send')",
            "('mailbox.send','mailbox:outbound','mailbox_send')",
            "('mailbox.read','message:*','mailbox_access')",
            "('mailbox.mark_read','message:*','mailbox_interaction')",
            "('mailbox.archive','message:*','mailbox_interaction')",
            "('create','record-set:bp41:mail_message','canonical_record_create')",
            "('correct','record:bp41:mail_message:*','canonical_record_correct')",
            "('list','record-set:bp41:mail_message','canonical_record_list')",
            "('read','record:bp41:mail_message:*','canonical_record_read')",
        )
        for grant in expected:
            with self.subTest(grant=grant):
                self.assertIn(grant, self.sql)

    def test_source_and_reference_permissions_are_narrow_and_no_hidden_truth_is_granted(self):
        self.assertIn("('read','source:message:*','canonical_record_source')", self.sql)
        self.assertIn("('read','source:notification:*','canonical_record_source')", self.sql)
        self.assertIn("('read','reference:player:*','canonical_record_reference')", self.sql)
        self.assertIn("('read','reference:person:*','canonical_record_reference')", self.sql)
        self.assertIn("('read','reference:npc-director:*','canonical_record_reference')", self.sql)
        self.assertIn("('read','reference:event:*','canonical_record_reference')", self.sql)
        self.assertIn("('list','record-set:bp41:report_snapshot','canonical_record_list')", self.sql)
        self.assertIn("('read','record:bp41:report_snapshot:*','canonical_record_read')", self.sql)
        self.assertIn("('read','source:report:*','canonical_record_source')", self.sql)
        self.assertIn("('report.list','reports:all','report_access')", self.sql)
        self.assertIn("('report.read','report:*','report_access')", self.sql)
        self.assertIn("('report.history','*','report_access')", self.sql)
        self.assertIn("('report.source.read','incident:*','report_access')", self.sql)
        self.assertIn("('report.source.read','case:*','report_access')", self.sql)
        self.assertNotIn("('report.export','report:*','report_export')", self.sql)
        self.assertNotIn("('report.issue','*','report_generation')", self.sql)
        self.assertNotIn("('read','source:*','mailbox_source_read')", self.sql)
        self.assertNotIn("('read','source:bp*:*','mailbox_source_read')", self.sql)
        self.assertIn("BP41 mailbox must not receive hidden-truth permission", self.sql)


if __name__ == "__main__":
    unittest.main()
