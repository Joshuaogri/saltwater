"""Focused BP41 mailbox tests using the BP38 in-memory reference adapter."""
from __future__ import annotations

import unittest
from uuid import uuid4

from runtime.bp38_record_store import InMemoryRecordStore
from runtime.bp41_mailbox import BP41MailboxService, MailboxError, PostgresBP41PersonnelDirectory


class BP41MailboxTests(unittest.TestCase):
    def setUp(self):
        self.store = InMemoryRecordStore()
        self.player = f"player:{uuid4()}"
        self.tick = [12]
        self.mailbox = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: ref in {"person:1001", "person:1002"},
            lambda ref: ref == "person:1001",
            recipient_lister=lambda query: ({"person_ref":"person:1001","display_name":"Test Officer"},) if not query else (),
            authorize=lambda actor, action, resource, purpose: True,
        )

    def test_postgres_directory_uses_only_active_non_player_police_personnel(self):
        class Cursor:
            def __init__(self):
                self.query = None
                self.params = None
            def execute(self, query, params):
                self.query, self.params = query, params
            def fetchone(self):
                return (True,)
            def fetchall(self):
                return [(1001, "Test Officer")]
            def __enter__(self): return self
            def __exit__(self, *args): return False
        class Connection:
            def __init__(self): self.cursor_value = Cursor()
            def cursor(self): return self.cursor_value
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def close(self): pass
        connection = Connection()
        directory = PostgresBP41PersonnelDirectory(lambda: connection)
        self.assertTrue(directory.exists("person:1001"))
        self.assertFalse(directory.exists("npc-director:main"))
        self.assertTrue(directory.npc_exists("person:1002"))
        self.assertFalse(directory.npc_exists("npc-director:main"))
        self.assertEqual(
            directory.list_recipients(),
            ({"person_ref": "person:1001", "display_name": "Test Officer"},),
        )


    def test_bp26_custody_review_and_safeguarding_events_create_idempotent_notifications(self):
        from types import SimpleNamespace

        for code, expected_title in (
            ("CUSTODY_AUTHORITY_REVIEW_DUE", "Custody authority review due"),
            ("CUSTODY_AUTHORITY_EXPIRED", "Custody authority expired"),
            ("CUSTODY_SAFEGUARDING_ESCALATED", "Custody safeguarding review escalated"),
        ):
            work = SimpleNamespace(
                event_code=code, event_id=100000 + len(code), due_tick=15,
            )
            self.assertTrue(self.mailbox.supports_completed_event(work))
            first = self.mailbox.notify_completed_event(
                work, 15, actor_ref="npc-director:main",
            )
            second = self.mailbox.notify_completed_event(
                work, 15, actor_ref="npc-director:main",
            )
            self.assertEqual(first.message_id, second.message_id)
            self.assertEqual(first.subject, expected_title)
            self.assertEqual(first.recipient_ref, self.player)
            self.assertEqual(first.created_tick, 15)
        self.assertEqual(len(self.mailbox.list_folder("notifications", actor_ref=self.player)), 3)

    def test_send_and_sent_folder(self):
        item = self.mailbox.send("person:1001", "Shift update", "Please review the handover.", actor_ref=self.player)
        self.assertEqual(item.sender_ref, self.player)
        self.assertEqual(self.mailbox.list_folder("sent", actor_ref=self.player), (item,))
        self.assertEqual(self.mailbox.list_folder("inbox", actor_ref=self.player), ())

    def test_draft_is_durable_in_drafts_folder_and_not_sent(self):
        item = self.mailbox.save_draft(
            "person:1001", "Draft subject", "Draft body.", actor_ref=self.player,
        )
        self.assertEqual(item.message_kind, "draft")
        self.assertEqual(self.mailbox.list_folder("drafts", actor_ref=self.player), (item,))
        self.assertEqual(self.mailbox.list_folder("sent", actor_ref=self.player), ())
        self.assertEqual(self.mailbox.list_folder("inbox", actor_ref=self.player), ())

    def test_saved_draft_sends_once_and_moves_to_sent_folder(self):
        draft = self.mailbox.save_draft(
            "person:1001", "Approved subject", "Approved body.", actor_ref=self.player,
        )
        self.tick[0] += 1
        sent = self.mailbox.send_draft(draft.message_id, actor_ref=self.player)
        self.assertEqual(sent.message_id, draft.message_id)
        self.assertEqual(sent.message_kind, "direct")
        self.assertEqual(sent.created_tick, draft.created_tick)
        self.assertEqual(self.mailbox.list_folder("drafts", actor_ref=self.player), ())
        self.assertEqual(self.mailbox.list_folder("sent", actor_ref=self.player), (sent,))
        replay = self.mailbox.send_draft(draft.message_id, actor_ref=self.player)
        self.assertEqual(replay, sent)
        self.assertEqual(len(self.mailbox.list_folder("sent", actor_ref=self.player)), 1)

    def test_draft_save_and_send_recheck_authority_and_recipient(self):
        denied = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: True, lambda ref: True,
            authorize=lambda actor, action, resource, purpose: action != "mailbox.send",
        )
        with self.assertRaises(MailboxError):
            denied.save_draft("person:1001", "No", "No.", actor_ref=self.player)
        draft = self.mailbox.save_draft(
            "person:1001", "Recipient removed", "Must not send.", actor_ref=self.player,
        )
        self.mailbox._recipient_exists = lambda ref: False
        with self.assertRaises(MailboxError):
            self.mailbox.send_draft(draft.message_id, actor_ref=self.player)
        self.assertEqual(self.mailbox.list_folder("drafts", actor_ref=self.player)[0].message_kind, "draft")

    def test_npc_director_delivery(self):
        item = self.mailbox.receive_from_npc(
            "person:1001", "Incident update", "The report is filed.",
            actor_ref="npc-director:main",
        )
        self.assertEqual(item.recipient_ref, self.player)
        self.assertEqual(self.mailbox.list_folder("inbox", actor_ref=self.player), (item,))

    def test_completed_event_notification_is_durable_idempotent_and_separate(self):
        from types import SimpleNamespace
        work = SimpleNamespace(
            event_id=77, event_code="UNIT_DEPLOYMENT_ISSUED",
            source_ref="deployment:550",
        )
        first = self.mailbox.notify_completed_event(
            work, 12, actor_ref="npc-director:main"
        )
        second = self.mailbox.notify_completed_event(
            work, 12, actor_ref="npc-director:main"
        )
        self.assertEqual(first.message_id, second.message_id)
        self.assertEqual(self.mailbox.list_folder("notifications", actor_ref=self.player), (first,))
        self.assertEqual(self.mailbox.list_folder("inbox", actor_ref=self.player), ())
        self.assertEqual(len(self.store.list_records("bp41", "mail_message")), 1)
        with self.assertRaises(MailboxError):
            self.mailbox.notify_completed_event(
                work, 12, actor_ref="player"
            )

    def test_bp16_overdue_notification_does_not_copy_protected_task_payload(self):
        from types import SimpleNamespace
        digest = "a" * 64
        work = SimpleNamespace(
            event_id=88, event_code="BP16_TASK_OVERDUE",
            source_ref=f"bp16-task-overdue:{digest}",
            payload={
                "investigation_id": "INV-SECRET-CASE",
                "occurrence_truth": "SECRET_OCCURRENCE_TRUTH",
                "suspect_identity": "SECRET_SUSPECT",
            },
        )
        message = self.mailbox.notify_completed_event(
            work, 19, actor_ref="npc-director:main"
        )
        self.assertEqual(message.subject, "Investigative task overdue")
        self.assertIn(digest, message.body)
        self.assertNotIn("INV-SECRET-CASE", message.body)
        self.assertNotIn("SECRET_OCCURRENCE_TRUTH", message.body)
        self.assertNotIn("SECRET_SUSPECT", message.body)

    def test_unsupported_event_codes_do_not_create_notifications(self):
        from types import SimpleNamespace
        self.assertFalse(self.mailbox.supports_completed_event(
            SimpleNamespace(event_code="UNREGISTERED_EVENT")
        ))
        self.assertIsNone(self.mailbox.notify_completed_event(
            SimpleNamespace(event_id=99, event_code="UNREGISTERED_EVENT"),
            12, actor_ref="npc-director:main",
        ))
        self.assertEqual(self.mailbox.list_folder("notifications", actor_ref=self.player), ())

    def test_unknown_recipient_and_untrusted_npc_are_rejected(self):
        with self.assertRaises(MailboxError):
            self.mailbox.send("person:9999", "Hello", "Not a real recipient.", actor_ref=self.player)
        with self.assertRaises(MailboxError):
            self.mailbox.receive_from_npc(
                "person:1001", "Hello", "No authority.",
                actor_ref="player",
            )

    def test_read_archive_and_immutable_versions(self):
        item = self.mailbox.receive_from_npc(
            "person:1001", "Update", "A new update.",
            actor_ref="npc-director:main",
        )
        self.assertFalse(self.mailbox.mark_read(item.message_id, actor_ref=self.player).unread)
        self.tick[0] += 1
        archived = self.mailbox.archive(item.message_id, actor_ref=self.player)
        self.assertTrue(archived.archived)
        self.assertEqual(self.mailbox.list_folder("inbox", actor_ref=self.player), ())
        latest = self.store.list_records("bp41", "mail_message")[0]
        self.assertEqual(latest.version, 3)
        self.assertTrue(latest.payload()["archived"])

    def test_sender_can_open_sent_copy_without_changing_recipient_read_state(self):
        item = self.mailbox.send("person:1001", "Outbound", "Sent to another officer.", actor_ref=self.player)
        opened = self.mailbox.open_message(item.message_id, actor_ref=self.player)
        self.assertEqual(opened.message_id, item.message_id)
        self.assertTrue(opened.unread)
        with self.assertRaises(MailboxError):
            self.mailbox.mark_read(item.message_id, actor_ref=self.player)

    def test_only_recipient_can_read_or_archive(self):
        item = self.mailbox.send("person:1001", "Outbound", "Sent to another officer.", actor_ref=self.player)
        with self.assertRaises(MailboxError):
            self.mailbox.mark_read(item.message_id, actor_ref=self.player)
        with self.assertRaises(MailboxError):
            self.mailbox.archive(item.message_id, actor_ref=self.player)


    def test_mailbox_reads_and_actions_require_bp42_authorization(self):
        item = self.mailbox.receive_from_npc(
            "person:1001", "Restricted", "Sensitive body.",
            actor_ref="npc-director:main",
        )
        denied_calls = []
        denied = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: True, lambda ref: True,
            authorize=lambda actor, action, resource, purpose:
                denied_calls.append((actor, action, resource, purpose)) or False,
        )
        with self.assertRaises(MailboxError):
            denied.list_folder("inbox", actor_ref=self.player)
        with self.assertRaises(MailboxError):
            denied.open_message(item.message_id, actor_ref=self.player)
        with self.assertRaises(MailboxError):
            denied.mark_read(item.message_id, actor_ref=self.player)
        with self.assertRaises(MailboxError):
            denied.archive(item.message_id, actor_ref=self.player)
        self.assertEqual(len(denied_calls), 4)
        latest = self.store.list_records("bp41", "mail_message")[0].payload()
        self.assertIsNone(latest["read_tick"])
        self.assertFalse(latest["archived"])

    def test_mailbox_fails_closed_without_bp42_provider_or_for_wrong_actor(self):
        item = self.mailbox.receive_from_npc(
            "person:1001", "Fail closed", "No bypass.",
            actor_ref="npc-director:main",
        )
        unconfigured = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: True, lambda ref: True,
        )
        with self.assertRaises(MailboxError):
            unconfigured.list_folder("inbox", actor_ref=self.player)
        with self.assertRaises(MailboxError):
            self.mailbox.open_message(item.message_id, actor_ref="npc-director:main")

    def test_mailbox_authorizes_each_visible_message_independently(self):
        first = self.mailbox.receive_from_npc(
            "person:1001", "Allowed", "First.", actor_ref="npc-director:main")
        second = self.mailbox.receive_from_npc(
            "person:1001", "Denied", "Second.", actor_ref="npc-director:main")
        calls = []
        restricted = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: True, lambda ref: True,
            authorize=lambda actor, action, resource, purpose:
                calls.append(resource) or True,
        )
        listed = restricted.list_folder("inbox", actor_ref=self.player)
        self.assertEqual({item.message_id for item in listed}, {first.message_id, second.message_id})
        self.assertIn("message:" + str(first.message_id), calls)
        self.assertIn("message:" + str(second.message_id), calls)


    def test_directory_and_send_require_bp42_permissions(self):
        calls = []
        def directory_policy(actor, action, resource, purpose):
            calls.append((action, resource, purpose))
            return action != "mailbox.recipient.read"

        denied = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: ref in {"person:1001", "person:1002"},
            lambda ref: ref == "person:1001",
            recipient_lister=lambda query: (
                {"person_ref": "person:1001", "display_name": "Test Officer"},
                {"person_ref": "person:1002", "display_name": "Second Officer"},
            ),
            authorize=directory_policy,
        )
        rows = denied.list_recipients(actor_ref=self.player)
        self.assertEqual(rows, ())
        self.assertIn(("mailbox.directory.read", "personnel:directory", "mailbox_recipient_lookup"), calls)
        self.assertIn(("mailbox.recipient.read", "person:1001", "mailbox_recipient_lookup"), calls)

        send_denied = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: ref == "person:1001", lambda ref: ref == "person:1001",
            authorize=lambda actor, action, resource, purpose: action != "mailbox.send",
        )
        before = len(self.store.list_records("bp41", "mail_message"))
        with self.assertRaises(MailboxError):
            send_denied.send("person:1001", "Blocked", "Must not persist.", actor_ref=self.player)
        self.assertEqual(len(self.store.list_records("bp41", "mail_message")), before)

    def test_mailbox_source_references_are_rechecked_before_disclosure(self):
        item = self.mailbox.notify_completed_event(
            type("Work", (), {"event_id": 88, "event_code": "UNIT_DEPLOYMENT_ISSUED", "source_ref": "deployment:550", "due_tick": 12})(),
            12, actor_ref="npc-director:main",
        )
        denied_source = BP41MailboxService(
            self.store, self.player, lambda: self.tick[0],
            lambda ref: True, lambda ref: True,
            authorize=lambda actor, action, resource, purpose:
                not (action == "read" and resource == "source:deployment:550"),
        )
        with self.assertRaises(MailboxError):
            denied_source.list_folder("notifications", actor_ref=self.player)
        with self.assertRaises(MailboxError):
            denied_source.open_message(item.message_id, actor_ref=self.player)

    def test_bp38_record_adapter_always_receives_canonical_authorization_actor(self):
        delegate = InMemoryRecordStore()
        calls = {"create": [], "list": [], "correct": []}

        class StrictRecordStore:
            def create_record(self, *, authorization_actor_ref, **kwargs):
                calls["create"].append(authorization_actor_ref)
                return delegate.create_record(
                    authorization_actor_ref=authorization_actor_ref, **kwargs
                )

            def list_records(self, owner_domain, record_type, *, actor_ref):
                calls["list"].append(actor_ref)
                return delegate.list_records(
                    owner_domain, record_type, actor_ref=actor_ref
                )

            def correct_record(self, record_id, *, authorization_actor_ref, **kwargs):
                calls["correct"].append(authorization_actor_ref)
                return delegate.correct_record(
                    record_id, authorization_actor_ref=authorization_actor_ref,
                    **kwargs,
                )

        strict_store = StrictRecordStore()
        mailbox = BP41MailboxService(
            strict_store, self.player, lambda: self.tick[0],
            lambda ref: ref == "person:1001", lambda ref: ref == "person:1001",
            authorize=lambda actor, action, resource, purpose: True,
        )
        direct = mailbox.send(
            "person:1001", "Shift update", "Please review.", actor_ref=self.player
        )
        npc = mailbox.receive_from_npc(
            "person:1001", "Case update", "New source received.",
            actor_ref="npc-director:main",
        )
        notification = mailbox.notify_completed_event(
            type("Work", (), {
                "event_id": 901, "event_code": "UNIT_DEPLOYMENT_ISSUED",
                "source_ref": "deployment:901", "due_tick": self.tick[0],
            })(),
            self.tick[0], actor_ref="npc-director:main",
        )

        mailbox.list_folder("sent", actor_ref=self.player)
        mailbox.list_folder("inbox", actor_ref=self.player)
        mailbox.list_folder("notifications", actor_ref=self.player)
        mailbox.mark_read(npc.message_id, actor_ref=self.player)
        mailbox.archive(npc.message_id, actor_ref=self.player)

        self.assertEqual(
            calls["create"],
            [self.player, "npc-director:main", "npc-director:main"],
        )
        self.assertTrue(calls["list"])
        self.assertTrue(all(actor == self.player for actor in calls["list"]))
        self.assertEqual(calls["correct"], [self.player, self.player])
        self.assertEqual(direct.sender_ref, self.player)
        self.assertEqual(npc.recipient_ref, self.player)
        self.assertEqual(notification.recipient_ref, self.player)

    def test_mailbox_directory_and_send_reject_wrong_actor(self):
        with self.assertRaises(MailboxError):
            self.mailbox.list_recipients(actor_ref="npc-director:main")
        with self.assertRaises(MailboxError):
            self.mailbox.send("person:1001", "Wrong actor", "Denied.", actor_ref="npc-director:main")

if __name__ == "__main__":
    unittest.main()
