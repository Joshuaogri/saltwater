"""BP15 PostgreSQL adapter contract tests; SQL authority is tested in PKG-001."""
import unittest

from runtime.postgres_case_port import PostgresCasePort, PostgresCasePortError


class Cursor:
    def __init__(self, row=None, rows=None, fetchone_rows=None):
        self.row = row
        self.rows = list(rows or [])
        self.fetchone_rows = list(fetchone_rows or [])
        self.calls = []

    def execute(self, query, params=None):
        self.calls.append((query, params))

    def fetchone(self):
        return self.fetchone_rows.pop(0) if self.fetchone_rows else self.row

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class Connection:
    def __init__(self, cursor):
        self._cursor = cursor

    def cursor(self):
        return self._cursor

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class BP15PostgresCasePortTests(unittest.TestCase):
    def test_register_calls_atomic_case_writer(self):
        cursor = Cursor(("SW-CASE-1", "REGISTERED", "npc-director:case-owner", False))
        port = PostgresCasePort(lambda: Connection(cursor))
        result = port.register_case(
            case_id="SW-CASE-1", title="Theft at terminal",
            creation_basis="Incident referral", actor_ref="player", tick=10,
            source_ref="source:incident-1", idempotency_key="case:create:1",
            owner_ref="npc-director:case-owner", incident_refs=["incident:1"],
        )
        self.assertEqual(result["case_state"], "REGISTERED")
        self.assertIn("register_case_record", cursor.calls[0][0])
        self.assertEqual(cursor.calls[0][1][0], "SW-CASE-1")

    def test_transition_and_owner_change_use_atomic_writers(self):
        cursor = Cursor(("SW-CASE-1", "ACTIVE", False))
        port = PostgresCasePort(lambda: Connection(cursor))
        result = port.transition_case(
            case_id="SW-CASE-1", expected_state="REGISTERED",
            new_state="ACTIVE", actor_ref="player", tick=11,
            reason="Case opened", source_ref="source:case-1",
            idempotency_key="case:activate:1",
        )
        self.assertEqual(result["case_state"], "ACTIVE")
        self.assertIn("change_case_state", cursor.calls[0][0])

        owner_cursor = Cursor(fetchone_rows=[
            ("SW-CASE-1", "npc-director:case-owner-2", False),
            (91, "SW-CASE-1", "npc-director:case-owner", "npc-director:case-owner-2",
             "player", 12, "Reallocate case", "source:case-1", "case:owner:1"),
            (501,),
            (502,),
        ])
        owner_port = PostgresCasePort(lambda: Connection(owner_cursor))
        result = owner_port.assign_case_owner(
            case_id="SW-CASE-1", expected_owner_ref="npc-director:case-owner",
            new_owner_ref="npc-director:case-owner-2", actor_ref="player",
            tick=12, reason="Reallocate case", source_ref="source:case-1",
            idempotency_key="case:owner:1",
        )
        self.assertEqual(result["owner_ref"], "npc-director:case-owner-2")
        self.assertIn("assign_case_owner", owner_cursor.calls[0][0])
        self.assertIn("sw_core.simulation_event", owner_cursor.calls[2][0])
        self.assertIn("submit_event_work", owner_cursor.calls[3][0])
        self.assertEqual(owner_cursor.calls[3][1][0:3], (
            "CASE_OWNER_ASSIGNED", "police", "bp15:case:owner:assigned"
        ))

    def test_case_reader_returns_canonical_case(self):
        cursor = Cursor(("SW-CASE-1", "Theft at terminal", "ACTIVE",
                         "npc-director:case-owner", "Incident referral",
                         ["incident:1"], None, "player", 10, 11, "source:incident-1",
                         2, {"priority": "HIGH"}))
        port = PostgresCasePort(lambda: Connection(cursor))
        result = port.get_case("SW-CASE-1")
        self.assertEqual(result["case_state"], "ACTIVE")
        self.assertEqual(result["incident_refs"], ["incident:1"])
        self.assertEqual(result["case_admin_version"], 2)
        self.assertEqual(result["case_admin_payload"]["priority"], "HIGH")
        self.assertIn("sw_police.case_record", cursor.calls[0][0])

    def test_history_reader_preserves_order(self):
        cursor = Cursor(rows=[
            (1, "CASE_REGISTERED", None, "REGISTERED", None, "npc-director:one",
             "player", 10, "Created", "source:1", "case:create:1"),
            (2, "CASE_STATE_CHANGED", "REGISTERED", "ACTIVE", None, None,
             "player", 11, "Opened", "source:1", "case:activate:1", None),
            (3, "CASE_ADMINISTRATION_UPDATED", None, None, None, None,
             "player", 12, "Triage", "source:1", "case:admin:1", {"priority": "HIGH"}),
        ])
        port = PostgresCasePort(lambda: Connection(cursor))
        history = port.get_case_history("SW-CASE-1")
        self.assertEqual([x["event_kind"] for x in history],
                         ["CASE_REGISTERED", "CASE_STATE_CHANGED", "CASE_ADMINISTRATION_UPDATED"])
        self.assertEqual(history[-1]["case_admin_payload"]["priority"], "HIGH")
        self.assertIn("ORDER BY effective_tick,case_event_id", cursor.calls[0][0])

    def test_owner_assignment_rejects_overlong_event_key_before_database_call(self):
        cursor = Cursor(None)
        port = PostgresCasePort(lambda: Connection(cursor))
        with self.assertRaises(ValueError):
            port.assign_case_owner(
                case_id="SW-CASE-1", expected_owner_ref=None,
                new_owner_ref="npc-director:owner-1", actor_ref="player",
                tick=1, reason="Initial allocation", source_ref="BP15:PLAYER-REQUEST",
                idempotency_key="x" * 101,
            )
        self.assertEqual(cursor.calls, [])

    def test_validates_inputs_before_database_call(self):
        cursor = Cursor(None)
        port = PostgresCasePort(lambda: Connection(cursor))
        with self.assertRaises(ValueError):
            port.transition_case(
                case_id="", expected_state="REGISTERED", new_state="ACTIVE",
                actor_ref="player", tick=1, reason="x", source_ref="source:1",
                idempotency_key="case:1",
            )
        self.assertEqual(cursor.calls, [])

    def test_case_administration_writer_persists_versioned_json_snapshot(self):
        cursor = Cursor(("SW-CASE-1", 1, False))
        port = PostgresCasePort(lambda: Connection(cursor))
        payload = {
            "summary": "Priority warehouse case",
            "priority": "HIGH",
            "urgency": "URGENT",
            "complexity": "COMPLEX",
            "sensitivity": "RESTRICTED",
            "assisting_officer_refs": ["npc-director:officer-2"],
            "related_case_refs": ["SW-CASE-2"],
            "party_refs": [{"party_ref": "BP17:PARTY-1", "role": "WITNESS"}],
            "document_refs": [{"document_ref": "BP41:DOC-1", "category": "REPORT_REFERENCE",
                               "version_ref": "BP38:VERSION-1"}],
            "referrals": [], "reviews": [], "handovers": [],
            "next_review_tick": 80, "closure_outcome": None,
            "supervisor_ref": "npc-director:supervisor", "unit_ref": "SW-UNIT-1",
        }
        result = port.save_case_administration(
            case_id="SW-CASE-1", expected_version=0, payload=payload,
            actor_ref="player", tick=20, reason="Supervisor triage",
            source_ref="source:case-1", idempotency_key="case:admin:1",
        )
        self.assertEqual(result, {
            "case_id": "SW-CASE-1", "case_admin_version": 1, "replayed": False,
        })
        query, params = cursor.calls[0]
        self.assertIn("update_case_administration", query)
        self.assertEqual(params[0:2], ("SW-CASE-1", 0))
        self.assertIn('"priority":"HIGH"', params[2])

    def test_case_administration_writer_validates_before_database_call(self):
        cursor = Cursor(None)
        port = PostgresCasePort(lambda: Connection(cursor))
        with self.assertRaises(ValueError):
            port.save_case_administration(
                case_id="SW-CASE-1", expected_version=-1, payload={},
                actor_ref="player", tick=1, reason="x",
                source_ref="source:1", idempotency_key="case:admin:1",
            )
        with self.assertRaises(ValueError):
            port.save_case_administration(
                case_id="SW-CASE-1", expected_version=0, payload={"bad": object()},
                actor_ref="player", tick=1, reason="x",
                source_ref="source:1", idempotency_key="case:admin:1",
            )
        self.assertEqual(cursor.calls, [])

    def test_database_failure_is_wrapped(self):
        class Broken:
            def __enter__(self):
                raise RuntimeError("offline")
            def __exit__(self, *_args):
                return False
        port = PostgresCasePort(lambda: Broken())
        with self.assertRaises(PostgresCasePortError):
            port.get_case("SW-CASE-1")


if __name__ == "__main__":
    unittest.main()
