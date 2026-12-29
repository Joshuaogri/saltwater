"""BP41 internal mailbox service over the shared BP38 record contract.

The service is durable when composed with PostgresRecordStore and the BP41
mail_message schema contract (global migration 0026). InMemoryRecordStore is
reserved for deterministic tests and previews; this module never selects a DB.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Callable, Any
from uuid import UUID, uuid4, uuid5, NAMESPACE_URL
import re



class MailboxError(ValueError):
    pass


_REF = re.compile(r"^(?:player:[0-9a-fA-F-]{36}|person:[1-9][0-9]{0,11}|npc-director:[A-Za-z0-9][A-Za-z0-9:._/-]{0,114})$")


@dataclass(frozen=True, slots=True)
class MailMessage:
    message_id: UUID
    sender_ref: str
    recipient_ref: str
    subject: str
    body: str
    created_tick: int
    read_tick: int | None
    archived: bool
    message_kind: str = "direct"

    @property
    def unread(self) -> bool:
        return self.read_tick is None


class PostgresBP41PersonnelDirectory:
    """Read-only resolver for active, non-player police personnel in BP03/BP06."""

    def __init__(self, connect: Callable[[], Any]) -> None:
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    @staticmethod
    def _person_id(person_ref: str) -> int | None:
        match = re.fullmatch(r"person:([1-9][0-9]{0,11})", person_ref or "")
        return int(match.group(1)) if match else None

    def exists(self, person_ref: str) -> bool:
        person_id = self._person_id(person_ref)
        if person_id is None:
            return False
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT EXISTS (
                            SELECT 1
                            FROM sw_police.personnel p
                            JOIN sw_police.personnel_service_current service
                              ON service.personnel_id=p.personnel_id
                             AND service.service_state IN ('active','probationary')
                            JOIN sw_police.career_episode career
                              ON career.personnel_id=p.personnel_id
                             AND career.player_id IS NULL
                             AND career.career_status='active'
                            WHERE p.person_id=%s
                              AND NOT EXISTS (
                                  SELECT 1 FROM sw_player.identity_binding binding
                                  WHERE binding.person_id=p.person_id
                              )
                        )
                        """,
                        (person_id,),
                    )
                    return bool(cur.fetchone()[0])
        finally:
            conn.close()

    def npc_exists(self, person_ref: str) -> bool:
        """Resolve any current BP03 person who is not bound to the player."""
        person_id = self._person_id(person_ref)
        if person_id is None:
            return False
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT EXISTS (
                            SELECT 1 FROM sw_people.person p
                            WHERE p.person_id=%s
                              AND NOT EXISTS (
                                  SELECT 1 FROM sw_player.identity_binding binding
                                  WHERE binding.person_id=p.person_id
                              )
                        )
                        """,
                        (person_id,),
                    )
                    return bool(cur.fetchone()[0])
        finally:
            conn.close()

    def list_recipients(self, query: str = "", limit: int = 50) -> tuple[dict, ...]:
        if not isinstance(query, str) or len(query.strip()) > 80:
            raise MailboxError("directory search must be 80 characters or fewer")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise MailboxError("directory result limit must be between 1 and 100")
        term = query.strip()
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT p.person_id,
                               trim(concat_ws(' ',p.given_name,p.middle_name,p.family_name)) AS display_name
                        FROM sw_police.personnel personnel
                        JOIN sw_people.person p ON p.person_id=personnel.person_id
                        JOIN sw_police.personnel_service_current service
                          ON service.personnel_id=personnel.personnel_id
                         AND service.service_state IN ('active','probationary')
                        JOIN sw_police.career_episode career
                          ON career.personnel_id=personnel.personnel_id
                         AND career.player_id IS NULL
                         AND career.career_status='active'
                        WHERE NOT EXISTS (
                            SELECT 1 FROM sw_player.identity_binding binding
                            WHERE binding.person_id=p.person_id
                        )
                          AND (%s='' OR lower(concat_ws(' ',p.given_name,p.middle_name,p.family_name)) LIKE lower(%s))
                        ORDER BY display_name,p.person_id
                        LIMIT %s
                        """,
                        (term, f"%{term}%", limit),
                    )
                    return tuple(
                        {"person_ref": f"person:{row[0]}", "display_name": row[1] or f"Personnel {row[0]}"}
                        for row in cur.fetchall()
                    )
        finally:
            conn.close()


class BP41MailboxService:
    """Internal messages stored as versioned BP38 records, with recipient checks."""

    OWNER = "bp41"
    RECORD_TYPE = "mail_message"
    EVENT_TITLES = {
        "INCIDENT_CREATED": "New incident reported",
        "CASE_OWNER_ASSIGNED": "Case owner assigned",
        "CHIEF_TERM_LIFECYCLE_RECORDED": "Chief term update",
        "BP16_TASK_OVERDUE": "Investigative task overdue",
        "UNIT_DEPLOYMENT_ISSUED": "Unit deployment issued",
        "UNIT_DEPLOYMENT_ACKNOWLEDGED": "Unit deployment acknowledged",
        "UNIT_DEPLOYMENT_CHANGED": "Unit deployment status changed",
        "UNIT_DEPLOYMENT_STARTED": "Unit deployment started",
        "UNIT_DEPLOYMENT_COMPLETED": "Unit deployment completed",
        "UNIT_DEPLOYMENT_CANCELLED": "Unit deployment cancelled",
        "FIELD_ACTIVITY_HANDED_OVER": "Field activity handover recorded",
        "ORGANISATIONAL_COMMAND_HANDOVER_RECORDED": "Command handover recorded",
        "CUSTODY_AUTHORITY_REVIEW_DUE": "Custody authority review due",
        "CUSTODY_AUTHORITY_EXPIRED": "Custody authority expired",
        "CUSTODY_SAFEGUARDING_ESCALATED": "Custody safeguarding review escalated",
    }

    def __init__(
        self,
        record_store: Any,
        player_ref: str,
        tick_provider: Callable[[], int],
        recipient_exists: Callable[[str], bool],
        npc_exists: Callable[[str], bool],
        director_actor_ref: str = "npc-director:main",
        recipient_lister: Callable[[str], tuple[dict, ...]] | None = None,
        authorize: Callable[[str, str, str, str], bool] | None = None,
    ) -> None:
        if not callable(getattr(record_store, "create_record", None)) or not callable(
            getattr(record_store, "list_records", None)
        ) or not callable(getattr(record_store, "correct_record", None)):
            raise TypeError("mailbox requires the BP38 record-store contract")
        if not isinstance(player_ref, str) or not player_ref.startswith("player:"):
            raise TypeError("player_ref must be the active player reference")
        if not all(callable(x) for x in (tick_provider, recipient_exists, npc_exists)):
            raise TypeError("mailbox requires tick and authoritative identity resolvers")
        self._store = record_store
        self._player_ref = player_ref
        self._tick = tick_provider
        self._recipient_exists = recipient_exists
        self._npc_exists = npc_exists
        if not isinstance(director_actor_ref, str) or not re.fullmatch(r"npc-director:[A-Za-z0-9][A-Za-z0-9:._-]{0,114}", director_actor_ref):
            raise TypeError("director_actor_ref must be a canonical NPC Director actor reference")
        self._director_actor_ref = director_actor_ref
        if recipient_lister is not None and not callable(recipient_lister):
            raise TypeError("recipient_lister must be callable")
        self._recipient_lister = recipient_lister
        if authorize is not None and not callable(authorize):
            raise TypeError("authorize must be a trusted BP42 authorization callback")
        self._authorize = authorize

    def supports_completed_event(self, work: Any) -> bool:
        return getattr(work, "event_code", None) in self.EVENT_TITLES

    @staticmethod
    def _text(value: str, label: str, maximum: int) -> str:
        if not isinstance(value, str) or not value.strip() or len(value.strip()) > maximum:
            raise MailboxError(f"{label} must contain 1 to {maximum} characters")
        return value.strip()

    def _now(self) -> int:
        value = self._tick()
        if type(value) is not int or value < 0:
            raise MailboxError("simulation tick is unavailable")
        return value

    @staticmethod
    def _decode(record) -> MailMessage:
        data = record.payload()
        return MailMessage(
            UUID(data["message_id"]), data["sender_ref"], data["recipient_ref"],
            data["subject"], data["body"], data["created_tick"],
            data.get("read_tick"), bool(data.get("archived", False)),
            data.get("message_kind", "direct"),
        )

    def list_recipients(self, query: str = "", *, actor_ref: str) -> tuple[dict, ...]:
        self._require_access(
            actor_ref, "mailbox.directory.read", "personnel:directory",
            "mailbox_recipient_lookup",
        )
        if self._recipient_lister is None:
            raise MailboxError("authoritative personnel directory is not connected")
        rows = self._recipient_lister(query)
        visible = []
        for row in rows:
            recipient_ref = row.get("person_ref") if isinstance(row, dict) else None
            if not isinstance(recipient_ref, str) or not _REF.fullmatch(recipient_ref):
                continue
            try:
                self._require_access(
                    actor_ref, "mailbox.recipient.read", recipient_ref,
                    "mailbox_recipient_lookup",
                )
            except MailboxError:
                continue
            visible.append(row)
        return tuple(visible)

    def send(self, recipient_ref: str, subject: str, body: str, *, actor_ref: str) -> MailMessage:
        self._require_access(
            actor_ref, "mailbox.send", "mailbox:outbound", "mailbox_send",
        )
        recipient_ref = self._text(recipient_ref, "recipient reference", 160)
        if not _REF.fullmatch(recipient_ref) or recipient_ref == self._player_ref:
            raise MailboxError("select an existing department recipient")
        if self._recipient_exists(recipient_ref) is not True:
            raise MailboxError("recipient is not present in the authoritative personnel directory")
        self._require_access(
            actor_ref, "mailbox.recipient.read", recipient_ref,
            "mailbox_send",
        )
        subject = self._text(subject, "subject", 200)
        body = self._text(body, "message", 8000)
        tick = self._now()
        message_id = uuid4()
        source_ref = f"message:{message_id}"
        payload = {
            "message_id": str(message_id), "sender_ref": self._player_ref,
            "recipient_ref": recipient_ref, "subject": subject, "body": body,
            "created_tick": tick, "read_tick": None, "archived": False,
            "message_kind": "direct",
        }
        record = self._store.create_record(
            owner_domain=self.OWNER, record_type=self.RECORD_TYPE,
            schema_version=1, payload=payload,
            references=(self._player_ref, recipient_ref),
            source_ref=source_ref, actor_ref="player", recorded_tick=tick,
            authorization_actor_ref=actor_ref,
            idempotency_key=f"bp41-message:{message_id}",
        )
        return self._decode(record)

    def save_draft(self, recipient_ref: str, subject: str, body: str, *, actor_ref: str) -> MailMessage:
        """Persist an addressed draft without delivering it to the recipient."""
        self._require_access(actor_ref, "mailbox.send", "mailbox:outbound", "mailbox_send")
        recipient_ref = self._text(recipient_ref, "recipient reference", 160)
        if not _REF.fullmatch(recipient_ref) or recipient_ref == self._player_ref:
            raise MailboxError("select an existing department recipient")
        if self._recipient_exists(recipient_ref) is not True:
            raise MailboxError("recipient is not present in the authoritative personnel directory")
        self._require_access(actor_ref, "mailbox.recipient.read", recipient_ref, "mailbox_send")
        subject = self._text(subject, "subject", 200)
        body = self._text(body, "message", 8000)
        tick = self._now()
        message_id = uuid4()
        payload = {
            "message_id": str(message_id), "sender_ref": self._player_ref,
            "recipient_ref": recipient_ref, "subject": subject, "body": body,
            "created_tick": tick, "read_tick": None, "archived": False,
            "message_kind": "draft",
        }
        record = self._store.create_record(
            owner_domain=self.OWNER, record_type=self.RECORD_TYPE,
            schema_version=1, payload=payload,
            references=(self._player_ref, recipient_ref),
            source_ref=f"message:{message_id}", actor_ref="player", recorded_tick=tick,
            authorization_actor_ref=actor_ref,
            idempotency_key=f"bp41-draft:{message_id}",
        )
        return self._decode(record)

    def send_draft(self, message_id: UUID, *, actor_ref: str) -> MailMessage:
        """Send a saved draft once; repeated calls return its already-sent version."""
        if not isinstance(message_id, UUID):
            raise MailboxError("message ID must be a UUID")
        self._require_access(actor_ref, "mailbox.send", "mailbox:outbound", "mailbox_send")
        record = next((row for row in self._store.list_records(
            self.OWNER, self.RECORD_TYPE, actor_ref=actor_ref
        ) if row.payload().get("message_id") == str(message_id)), None)
        if record is None:
            raise MailboxError("draft not found")
        data = record.payload()
        if data.get("sender_ref") != self._player_ref:
            raise MailboxError("only the author can send this draft")
        if data.get("message_kind") == "direct":
            return self._decode(record)
        if data.get("message_kind") != "draft" or data.get("recipient_ref") == self._player_ref:
            raise MailboxError("message is not a sendable draft")
        recipient_ref = data.get("recipient_ref")
        if not isinstance(recipient_ref, str) or not _REF.fullmatch(recipient_ref):
            raise MailboxError("draft recipient is invalid")
        if self._recipient_exists(recipient_ref) is not True:
            raise MailboxError("draft recipient is no longer in the authoritative personnel directory")
        self._require_access(actor_ref, "mailbox.recipient.read", recipient_ref, "mailbox_send")
        tick = self._now()
        data["message_kind"] = "direct"
        corrected = self._store.correct_record(
            record.record_id, payload=data, source_ref=record.source_ref,
            actor_ref="player", recorded_tick=tick,
            authorization_actor_ref=actor_ref,
            reason="player sent saved mailbox draft",
            idempotency_key=f"bp41-send-draft:{message_id}",
        )
        return self._decode(corrected)

    def notify_completed_event(self, work: Any, world_tick: int, *, actor_ref: str) -> MailMessage | None:
        """Persist one player notification for a completed, allow-listed simulation event."""
        event_code = getattr(work, "event_code", None)
        if event_code not in self.EVENT_TITLES:
            return None
        event_id = getattr(work, "event_id", None)
        if type(event_id) is not int or event_id < 1:
            raise MailboxError("completed event requires a valid event ID")
        if type(world_tick) is not int or world_tick < 0:
            raise MailboxError("notification tick is invalid")
        if actor_ref != self._director_actor_ref:
            raise MailboxError("event notifications require the authorised NPC Director")
        event_tick = getattr(work, "due_tick", world_tick)
        if type(event_tick) is not int or event_tick < 0:
            raise MailboxError("event due tick is invalid")
        message_id = uuid5(NAMESPACE_URL, f"saltwater:bp41:event-notification:{event_id}")
        source_ref = f"notification:{message_id}"
        title = self.EVENT_TITLES[event_code]
        source = getattr(work, "source_ref", None) or f"event:{event_id}"
        body = f"{title}. Reference: {source}. Simulation event #{event_id}."
        payload = {
            "message_id": str(message_id), "sender_ref": self._director_actor_ref,
            "recipient_ref": self._player_ref, "subject": title, "body": body,
            "created_tick": event_tick, "read_tick": None, "archived": False,
            "message_kind": "notification", "event_id": event_id,
            "event_code": event_code, "source_ref": source,
        }
        record = self._store.create_record(
            owner_domain=self.OWNER, record_type=self.RECORD_TYPE,
            schema_version=1, payload=payload,
            references=(self._director_actor_ref, self._player_ref, f"event:{event_id}"),
            source_ref=source_ref, actor_ref=actor_ref, recorded_tick=event_tick,
            authorization_actor_ref=actor_ref,
            idempotency_key=f"bp41-event-notification:{event_id}",
        )
        return self._decode(record)

    def receive_from_npc(
        self, sender_ref: str, subject: str, body: str, *, actor_ref: str
    ) -> MailMessage:
        sender_ref = self._text(sender_ref, "NPC sender reference", 160)
        if not sender_ref.startswith("person:") or actor_ref != self._director_actor_ref:
            raise MailboxError("NPC messages must be submitted by the authorised NPC Director for an existing person identity")
        if self._npc_exists(sender_ref) is not True:
            raise MailboxError("NPC sender is not present in the authoritative personnel directory")
        subject = self._text(subject, "subject", 200)
        body = self._text(body, "message", 8000)
        tick = self._now()
        message_id = uuid4()
        source_ref = f"message:{message_id}"
        payload = {
            "message_id": str(message_id), "sender_ref": sender_ref,
            "recipient_ref": self._player_ref, "subject": subject, "body": body,
            "created_tick": tick, "read_tick": None, "archived": False,
            "message_kind": "direct",
        }
        record = self._store.create_record(
            owner_domain=self.OWNER, record_type=self.RECORD_TYPE,
            schema_version=1, payload=payload,
            references=(sender_ref, self._player_ref),
            source_ref=source_ref, actor_ref=actor_ref, recorded_tick=tick,
            authorization_actor_ref=actor_ref,
            idempotency_key=f"bp41-message:{message_id}",
        )
        return self._decode(record)

    def _require_message_sources(self, data: dict, actor_ref: str) -> None:
        source_ref = data.get("source_ref")
        if source_ref is None:
            return
        if not isinstance(source_ref, str) or not source_ref.strip():
            raise MailboxError("mail source reference is invalid")
        self._require_access(
            actor_ref, "read", f"source:{source_ref}", "mailbox_source_read",
        )

    def _require_access(self, actor_ref: str, action: str, resource: str, purpose: str) -> None:
        if actor_ref != self._player_ref:
            raise MailboxError("mailbox access is restricted to the active player actor")
        if self._authorize is None:
            raise MailboxError("BP42 mailbox authorization provider is not connected")
        try:
            allowed = self._authorize(actor_ref, action, resource, purpose)
        except Exception as exc:
            raise MailboxError("BP42 mailbox authorization is unavailable") from exc
        if allowed is not True:
            raise MailboxError("BP42 mailbox access denied")

    def list_folder(self, folder: str = "inbox", *, actor_ref: str) -> tuple[MailMessage, ...]:
        if folder not in {"inbox", "sent", "archive", "notifications", "drafts"}:
            raise MailboxError("folder must be inbox, sent, archive, notifications or drafts")
        records = self._store.list_records(self.OWNER, self.RECORD_TYPE, actor_ref=actor_ref)
        items: list[MailMessage] = []
        for row in records:
            data = row.payload()
            sender, recipient = data.get("sender_ref"), data.get("recipient_ref")
            archived = bool(data.get("archived", False))
            kind = data.get("message_kind", "direct")
            if folder == "drafts":
                visible = sender == self._player_ref and not archived and kind == "draft"
            elif folder == "inbox":
                visible = recipient == self._player_ref and not archived and kind == "direct"
            elif folder == "notifications":
                visible = recipient == self._player_ref and not archived and kind == "notification"
            elif folder == "sent":
                visible = sender == self._player_ref and kind == "direct"
            else:
                visible = archived and (sender == self._player_ref or recipient == self._player_ref)
            if not visible:
                continue
            message_id = data.get("message_id")
            if not isinstance(message_id, str):
                raise MailboxError("mail record has an invalid message identifier")
            self._require_access(actor_ref, "mailbox.read", f"message:{message_id}", "mailbox_access")
            self._require_message_sources(data, actor_ref)
            items.append(self._decode(row))
        return tuple(sorted(items, key=lambda m: (m.created_tick, str(m.message_id)), reverse=True))

    def open_message(self, message_id: UUID, *, actor_ref: str) -> MailMessage:
        """Open a message for either participant; only recipient opens change read state."""
        if not isinstance(message_id, UUID):
            raise MailboxError("message ID must be a UUID")
        record = next((row for row in self._store.list_records(self.OWNER, self.RECORD_TYPE, actor_ref=actor_ref)
                       if row.payload().get("message_id") == str(message_id)), None)
        if record is None:
            raise MailboxError("message not found")
        data = record.payload()
        if self._player_ref not in {data.get("sender_ref"), data.get("recipient_ref")}:
            raise MailboxError("message is not addressed to this player")
        self._require_access(actor_ref, "mailbox.read", f"message:{message_id}", "mailbox_access")
        self._require_message_sources(data, actor_ref)
        if data.get("recipient_ref") == self._player_ref:
            return self.mark_read(message_id, actor_ref=actor_ref)
        return self._decode(record)

    def mark_read(self, message_id: UUID, *, actor_ref: str) -> MailMessage:
        if not isinstance(message_id, UUID):
            raise MailboxError("message ID must be a UUID")
        record = next((row for row in self._store.list_records(self.OWNER, self.RECORD_TYPE, actor_ref=actor_ref)
                       if row.payload().get("message_id") == str(message_id)), None)
        if record is None:
            raise MailboxError("message not found")
        data = record.payload()
        if data.get("recipient_ref") != self._player_ref:
            raise MailboxError("only the recipient can mark this message as read")
        self._require_access(actor_ref, "mailbox.mark_read", f"message:{message_id}", "mailbox_interaction")
        if data.get("read_tick") is not None:
            return self._decode(record)
        tick = self._now()
        data["read_tick"] = tick
        corrected = self._store.correct_record(
            record.record_id, payload=data, source_ref=record.source_ref,
            actor_ref="player", recorded_tick=tick,
            authorization_actor_ref=actor_ref,
            reason="recipient marked message as read",
            idempotency_key=f"bp41-read:{message_id}:{tick}",
        )
        return self._decode(corrected)

    def archive(self, message_id: UUID, *, actor_ref: str) -> MailMessage:
        if not isinstance(message_id, UUID):
            raise MailboxError("message ID must be a UUID")
        record = next((row for row in self._store.list_records(self.OWNER, self.RECORD_TYPE, actor_ref=actor_ref)
                       if row.payload().get("message_id") == str(message_id)), None)
        if record is None:
            raise MailboxError("message not found")
        data = record.payload()
        if data.get("recipient_ref") != self._player_ref:
            raise MailboxError("only the recipient can archive this message")
        self._require_access(actor_ref, "mailbox.archive", f"message:{message_id}", "mailbox_interaction")
        if data.get("archived"):
            return self._decode(record)
        tick = self._now()
        data["archived"] = True
        corrected = self._store.correct_record(
            record.record_id, payload=data, source_ref=record.source_ref,
            actor_ref="player", recorded_tick=tick,
            authorization_actor_ref=actor_ref,
            reason="recipient archived message",
            idempotency_key=f"bp41-archive:{message_id}:{tick}",
        )
        return self._decode(corrected)
