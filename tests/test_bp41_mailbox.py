from uuid import uuid4

import pytest

from runtime.bp38_record_store import InMemoryRecordStore
from runtime.bp41_mailbox import BP41MailboxService, MailboxError


def build_mailbox():
    store = InMemoryRecordStore()
    player = f"player:{uuid4()}"
    known_people = {"person:1001", "person:1002"}
    known_npcs = {"npc-director:officer-1001"}
    tick = [12]
    mailbox = BP41MailboxService(
        store, player, lambda: tick[0],
        lambda ref: ref in known_people,
        lambda ref: ref in known_npcs,
    )
    return mailbox, store, player, tick


def test_send_and_list_sent():
    mailbox, _, player, _ = build_mailbox()
    message = mailbox.send("person:1001", "Shift update", "Please review the handover.")
    assert message.sender_ref == player
    assert message.recipient_ref == "person:1001"
    assert mailbox.list_folder("sent") == (message,)
    assert mailbox.list_folder("inbox") == ()


def test_npc_director_can_deliver_message_to_player():
    mailbox, _, player, _ = build_mailbox()
    message = mailbox.receive_from_npc(
        "npc-director:officer-1001", "Incident update", "The report is filed.",
        actor_ref="npc-director:officer-1001",
    )
    assert message.recipient_ref == player
    assert mailbox.list_folder("inbox") == (message,)


def test_unknown_recipients_and_untrusted_npc_sender_are_rejected():
    mailbox, _, _, _ = build_mailbox()
    with pytest.raises(MailboxError):
        mailbox.send("person:9999", "Hello", "Not a real recipient.")
    with pytest.raises(MailboxError):
        mailbox.receive_from_npc(
            "npc-director:officer-1001", "Hello", "No authority.",
            actor_ref="player",
        )


def test_read_and_archive_are_recipient_scoped_and_versioned():
    mailbox, store, _, tick = build_mailbox()
    incoming = mailbox.receive_from_npc(
        "npc-director:officer-1001", "Update", "A new update.",
        actor_ref="npc-director:officer-1001",
    )
    assert mailbox.mark_read(incoming.message_id).unread is False
    tick[0] += 1
    archived = mailbox.archive(incoming.message_id)
    assert archived.archived is True
    assert mailbox.list_folder("inbox") == ()
    latest = store.list_records("bp41", "mail_message")[0]
    assert latest.version == 3
    assert latest.payload()["archived"] is True
