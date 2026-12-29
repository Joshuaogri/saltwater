import os
import unittest
from uuid import uuid4

import psycopg

from runtime.bp44_change_control import ChangeControlError, ChangeStatus, ConfigValue
from runtime.bp44_change_control_postgres import PostgresBP44ControlRegister


def runtime_connect():
    conn = psycopg.connect(os.environ["DATABASE_URL"])
    conn.execute("SET ROLE sw_change_control_runtime")
    return conn


class BP44PostgresRuntimeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.register = PostgresBP44ControlRegister(runtime_connect)
        cls.prefix = "BP44-IT-" + uuid4().hex[:12].upper()

    def test_change_lifecycle_persists_across_register_instances(self):
        change_id = self.prefix + "-CHANGE"
        item = self.register.create_change(
            change_id, "player:primary", "Connect BP44 to persistent storage",
            "neon_write", ("runtime/bp44_change_control_postgres.py",), ("BP44",),
        )
        self.assertEqual(item.status, ChangeStatus.PROPOSED)
        assessed = self.register.assess_impact(change_id, ("impact:runtime", "impact:database"))
        self.assertEqual(assessed.status, ChangeStatus.IMPACT_ASSESSED)
        pending = self.register.submit_for_approval(change_id)
        self.assertEqual(pending.status, ChangeStatus.PENDING_APPROVAL)
        with self.assertRaises(ChangeControlError):
            self.register.approve(change_id, "player:primary", item.content_hash)
        approved = self.register.approve(
            change_id, "player:primary", item.content_hash, explicit_user_approval=True,
        )
        self.assertEqual(approved.status, ChangeStatus.APPROVED)
        self.register.mark_implemented(change_id)
        self.register.mark_verified(change_id, "ci:bp44-postgres-runtime")
        released = self.register.mark_released(change_id, "release:bp44-runtime-test")
        self.assertEqual(released.status, ChangeStatus.RELEASED)
        restored = PostgresBP44ControlRegister(runtime_connect).get_change(change_id)
        self.assertEqual(restored.history, (
            "proposed", "triaged", "impact_assessed", "pending_approval",
            "approved", "scheduled", "implemented", "tested", "verified", "released",
        ))
        self.assertEqual(restored.content_hash, item.content_hash)
        self.assertEqual(restored.approval_hash, item.content_hash)
        self.assertEqual(restored.impact_refs, ("impact:runtime", "impact:database"))

    def test_runtime_role_cannot_mutate_immutable_records(self):
        change_id = self.prefix + "-IMMUTABLE"
        self.register.create_change(
            change_id, "player:primary", "Check append-only policy",
            "code", ("runtime/example.py",), ("BP44",),
        )
        with runtime_connect() as conn:
            with self.assertRaises(psycopg.Error) as raised:
                with conn.transaction():
                    conn.execute(
                        "UPDATE sw_change_control.change_request SET reason='tampered' WHERE change_id=%s",
                        (change_id,),
                    )
            self.assertEqual(raised.exception.sqlstate, "42501")

    def test_snapshot_and_decision_survive_new_repository_instance(self):
        decision_id = self.prefix + "-DECISION"
        self.register.record_decision(decision_id, "Should BP44 persist?", "Yes", "player:primary")
        self.register.record_decision(decision_id, "Should BP44 persist?", "Yes", "player:primary")
        snapshot_id = self.prefix + "-SNAPSHOT"
        values = (
            ConfigValue("world.population_admission_policy", "uncapped", "BP03",
                        "No fixed or dynamic citywide admission ceiling", allowed_values=("uncapped",)),
            ConfigValue("runtime.paused", True, "BP37", "Freeze world clock while paused"),
        )
        expected = self.register.create_snapshot(
            snapshot_id, "test", "1", "a" * 40, values,
            ("world.population_admission_policy",),
        )
        restored = PostgresBP44ControlRegister(runtime_connect).get_snapshot(snapshot_id)
        self.assertEqual(restored, expected)

    def test_unknown_change_fails_closed(self):
        with self.assertRaises(ChangeControlError):
            self.register.get_change(self.prefix + "-MISSING")


if __name__ == "__main__":
    unittest.main()
