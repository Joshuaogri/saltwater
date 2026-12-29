"""BP41 real PostgreSQL mailbox integration tests; disposable database only."""
import os
import unittest
from types import SimpleNamespace
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp38_record_store import PostgresRecordStore
from runtime.bp41_mailbox import BP41MailboxService


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP41PostgresMailboxIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.player = f"player:{uuid4()}"
        self.tick = [41]
        self.store = PostgresRecordStore(
            lambda: psycopg.connect(os.environ["DATABASE_URL"]),
            authorize=lambda actor, action, resource, purpose: True,
        )
        self.directory = lambda ref: ref in {"person:1001", "person:1002"}
        self.mailbox = self.new_mailbox()

    def new_mailbox(self):
        return BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            self.directory, self.directory,
            recipient_lister=lambda query: (
                {"person_ref": "person:1001", "display_name": "Test Officer"},
            ) if not query else (),
            authorize=lambda actor, action, resource, purpose: True,
        )

    def test_player_send_is_durable_and_survives_service_recreation(self):
        sent = self.mailbox.send(
            "person:1001", "Shift handover", "Please review the shift handover.",
            actor_ref=self.player,
        )
        restarted = self.new_mailbox()
        rows = restarted.list_folder("sent", actor_ref=self.player)
        self.assertEqual([row.message_id for row in rows], [sent.message_id])
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            row = conn.execute(
                "SELECT owner_domain,record_type,version,payload_json->>'subject' "
                "FROM sw_core.canonical_record_current WHERE payload_json->>'message_id'=%s",
                (str(sent.message_id),),
            ).fetchone()
        self.assertEqual(row, ("bp41", "mail_message", 1, "Shift handover"))

    def test_saved_draft_survives_restart_and_sends_as_one_successor(self):
        draft = self.mailbox.save_draft(
            "person:1001", "Draft handover", "Review the proposed handover.",
            actor_ref=self.player,
        )
        restarted = self.new_mailbox()
        self.assertEqual(
            [item.message_id for item in restarted.list_folder("drafts", actor_ref=self.player)],
            [draft.message_id],
        )
        self.assertEqual(restarted.list_folder("sent", actor_ref=self.player), ())
        self.tick[0] = 42
        sent = restarted.send_draft(draft.message_id, actor_ref=self.player)
        replay = self.new_mailbox().send_draft(draft.message_id, actor_ref=self.player)
        self.assertEqual(sent.message_kind, "direct")
        self.assertEqual(replay.message_id, sent.message_id)
        self.assertEqual(self.new_mailbox().list_folder("drafts", actor_ref=self.player), ())
        self.assertEqual(
            [item.message_id for item in self.new_mailbox().list_folder("sent", actor_ref=self.player)],
            [draft.message_id],
        )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            versions = conn.execute(
                "SELECT version,payload_json->>'message_kind' "
                "FROM sw_core.canonical_record WHERE source_ref=%s ORDER BY version",
                (f"message:{draft.message_id}",),
            ).fetchall()
        self.assertEqual(versions, [(1, "draft"), (2, "direct")])

    def test_npc_direct_message_is_durable_and_visible_in_player_inbox(self):
        message = self.mailbox.receive_from_npc(
            "person:1001", "Duty update", "Your supervisor has sent an update.",
            actor_ref="npc-director:main",
        )
        restarted = self.new_mailbox()
        inbox = restarted.list_folder("inbox", actor_ref=self.player)
        self.assertEqual([item.message_id for item in inbox], [message.message_id])
        self.assertEqual(inbox[0].sender_ref, "person:1001")

    def test_completed_event_notification_is_durable_and_idempotent(self):
        work = SimpleNamespace(
            event_id=901, event_code="UNIT_DEPLOYMENT_ISSUED",
            source_ref="deployment:550", due_tick=41,
        )
        first = self.mailbox.notify_completed_event(
            work, 41, actor_ref="npc-director:main",
        )
        replay = self.new_mailbox().notify_completed_event(
            work, 41, actor_ref="npc-director:main",
        )
        self.assertEqual(first.message_id, replay.message_id)
        notifications = self.new_mailbox().list_folder(
            "notifications", actor_ref=self.player,
        )
        self.assertEqual([item.message_id for item in notifications], [first.message_id])
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            counts = conn.execute(
                "SELECT count(*),count(DISTINCT idempotency_key) "
                "FROM sw_core.canonical_record WHERE owner_domain='bp41' "
                "AND record_type='mail_message' AND payload_json->>'event_id'='901'"
            ).fetchone()
        self.assertEqual(counts, (1, 1))

    def test_read_and_archive_are_append_only_successor_versions(self):
        message = self.mailbox.receive_from_npc(
            "person:1001", "Read test", "Read then archive this message.",
            actor_ref="npc-director:main",
        )
        read = self.mailbox.open_message(message.message_id, actor_ref=self.player)
        self.assertEqual(read.read_tick, 41)
        self.tick[0] = 42
        archived = self.mailbox.archive(message.message_id, actor_ref=self.player)
        self.assertTrue(archived.archived)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute(
                "SELECT version,payload_json->>'read_tick',payload_json->>'archived' "
                "FROM sw_core.canonical_record WHERE source_ref=%s ORDER BY version",
                (f"message:{message.message_id}",),
            ).fetchall()
        self.assertEqual([row[0] for row in rows], [1, 2, 3])
        self.assertEqual(rows[-1][2], "true")
        self.assertEqual(self.new_mailbox().list_folder("inbox", actor_ref=self.player), ())
        self.assertEqual(
            self.new_mailbox().list_folder("archive", actor_ref=self.player)[0].message_id,
            message.message_id,
        )

    def test_unknown_typed_references_and_unregistered_message_contract_fail_closed(self):
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            with self.assertRaises(psycopg.Error):
                conn.execute(
                    "INSERT INTO sw_core.canonical_record("
                    "owner_domain,record_type,schema_version,version,payload_json,references_json,"
                    "source_ref,actor_ref,recorded_tick,idempotency_key,content_digest) "
                    "VALUES('bp41','mail_message',1,1,'{}'::jsonb,'[\"unknown:ref\"]'::jsonb,"
                    "'message:bad','player',0,%s,repeat('a',64))",
                    (f"bp41:invalid:{uuid4().hex}",),
                )
            conn.rollback()


if __name__ == "__main__":
    unittest.main()
