import unittest
from unittest.mock import patch

from runtime.bp42_game_access import GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit

from runtime.bp19_interviews import create_interview
from runtime.postgres_bp16_specialist_owner_port import (
    PostgresBP16SpecialistOwnerPort, PostgresSpecialistOwnerPortError, _encode,
)


class _Cursor:
    def __init__(self, row):
        self.row = row
        self.query = ""

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, query, params):
        self.query = query
        self.params = params

    def fetchall(self):
        return [self.row]


class _Connection:
    def __init__(self, row):
        self.cursor_instance = _Cursor(row)

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def cursor(self):
        return self.cursor_instance


class BP16SpecialistOwnerIntegrityTests(unittest.TestCase):
    def setUp(self):
        self.record = create_interview(
            interview_id="INT-OWNER-INTEGRITY",
            case_id="CASE-OWNER-INTEGRITY",
            participants=("PERSON-OWNER-INTEGRITY",),
            purpose="Verify owner snapshot integrity",
            actor="player", tick=10, event_id="EV-OWNER-INTEGRITY-CREATE",
        )
        self.snapshot = _encode(self.record)
        self.row = (
            "REQ-OWNER-INTEGRITY", "BP19", "INT-OWNER-INTEGRITY",
            "a" * 64, "player", 10, 1, self.snapshot,
            "player", 10,
            "runtime.bp19_interviews.Interview",
            True, 1, 1, True, self.snapshot,
        )

    def _port(self, row):
        connection = _Connection(row)
        return PostgresBP16SpecialistOwnerPort(lambda: connection), connection

    def _allow_policy(self):
        return GameAccessPolicy((GameGrant(
            GameActorKind.PLAYER, "read", "source:INT-OWNER-INTEGRITY",
            "specialist_owner_record_read", True,
        ),), InMemoryGameAccessAudit(), "specialist-owner-read-test")

    def _restore(self, port):
        return port.get_dispatches(
            "INV-OWNER-INTEGRITY", access_policy=self._allow_policy(), actor_ref="player",
        )

    def test_restore_accepts_matching_typed_snapshot_and_complete_event_history(self):
        port, connection = self._port(self.row)
        restored = self._restore(port)
        self.assertEqual(len(restored), 1)
        self.assertEqual(restored[0].record_version, 1)
        self.assertEqual(restored[0].dispatch.source_record, self.record)
        self.assertIn("md5(owner_record.snapshot::text)", connection.cursor_instance.query)
        self.assertIn("investigation_specialist_owner_event", connection.cursor_instance.query)

    def test_restore_denial_precedes_snapshot_decoding(self):
        port, _ = self._port(self.row)
        denied = GameAccessPolicy((), InMemoryGameAccessAudit(), "deny-owner-read")
        with patch("runtime.postgres_bp16_specialist_owner_port._decode") as decode:
            with self.assertRaises(PermissionError):
                port.get_dispatches(
                    "INV-OWNER-INTEGRITY", access_policy=denied, actor_ref="player",
                )
            decode.assert_not_called()

    def test_restore_fails_closed_when_current_snapshot_digest_is_invalid(self):
        row = (*self.row[:11], False, *self.row[12:])
        port, _ = self._port(row)
        with self.assertRaisesRegex(PostgresSpecialistOwnerPortError, "restore failed"):
            port.get_dispatches("INV-OWNER-INTEGRITY")

    def test_restore_fails_closed_when_event_history_has_a_gap(self):
        row = (*self.row[:12], 2, *self.row[13:])
        port, _ = self._port(row)
        with self.assertRaises(PostgresSpecialistOwnerPortError):
            port.get_dispatches("INV-OWNER-INTEGRITY")

    def test_restore_fails_closed_when_latest_event_snapshot_differs(self):
        altered = dict(self.snapshot)
        altered["$fields"] = dict(altered["$fields"])
        altered["$fields"]["purpose"] = "Changed outside the event history"
        row = (*self.row[:15], altered)
        port, _ = self._port(row)
        with self.assertRaises(PostgresSpecialistOwnerPortError):
            port.get_dispatches("INV-OWNER-INTEGRITY")


if __name__ == "__main__":
    unittest.main()
