"""BP16 overdue investigative task notification bridge tests."""
import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp16_task_deadline_notifications import (
    BP16TaskDeadlineScheduleHandler,
    BP16TaskOverdueReconciler,
    bp16_task_overdue_handler_spec,
    _task_digest,
)
from runtime.event_engine import EventWork


class Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.calls = []
        self.last = None
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def execute(self, sql, params=None):
        self.calls.append((sql, params))
        self.last = self.rows if "jsonb_array_elements" in sql else (1,)
    def fetchall(self): return self.last
    def fetchone(self): return self.last


class Connection:
    def __init__(self, rows):
        self.cursor_obj = Cursor(rows)
        self.closed = False
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def cursor(self): return self.cursor_obj
    def close(self): self.closed = True


class Reader:
    def __init__(self, task): self.task = task
    def find_overdue_task(self, digest, current_tick):
        return self.task if self.task and self.task["digest"] == digest else None


def work(source_ref=None, key=None, **changes):
    digest = _task_digest("INV-1", "TASK-1", 8)
    values = dict(
        event_id=901, event_code="BP16_TASK_OVERDUE", owner_domain="police",
        handler_key="bp16:task:overdue", handler_version=1, schema_version=1,
        due_tick=10, priority=10, attempt_count=1, claim_token=uuid4(),
        idempotency_key=key or f"bp16:task-overdue:{digest}",
        actor_ref="SWPS:BP16:DEADLINE-SCHEDULER", source_division="bp16",
        source_ref=source_ref or f"bp16-task-overdue:{digest}",
        causation_event_id=None, correlation_id=None, visibility_class="internal",
        prerequisite_event_ids=(), max_attempts=5,
    )
    values.update(changes)
    return EventWork(**values)


class BP16TaskDeadlineNotificationTests(unittest.TestCase):
    def test_schedule_scans_only_overdue_open_tasks_and_queues_bp35(self):
        conn = Connection([("INV-1", "TASK-1", 8)])
        handler = BP16TaskDeadlineScheduleHandler(lambda: conn)
        schedule = SimpleNamespace(owner_domain="police", subject_ref="bp16-task-deadline-scan")
        result = handler(schedule, world_tick=10)
        self.assertTrue(result.success)
        self.assertEqual(len(handler.last_queued), 1)
        self.assertIn("sw_runtime.submit_event_work", conn.cursor_obj.calls[1][0])
        self.assertEqual(conn.cursor_obj.calls[1][1][2], 10)
        self.assertTrue(conn.closed)

    def test_schedule_rejects_wrong_subject(self):
        conn = Connection([])
        handler = BP16TaskDeadlineScheduleHandler(lambda: conn)
        result = handler(SimpleNamespace(owner_domain="police", subject_ref="wrong"), world_tick=10)
        self.assertFalse(result.success)
        self.assertEqual(result.error_code, "bp16_deadline_schedule_mismatch")

    def test_reconciler_accepts_only_currently_overdue_task(self):
        digest = _task_digest("INV-1", "TASK-1", 8)
        reader = Reader({
            "digest": digest, "investigation_id": "INV-1", "task_id": "TASK-1",
        })
        receipt = BP16TaskOverdueReconciler(reader).handle(work(), 10)
        self.assertTrue(receipt.success)
        self.assertEqual(receipt.outcome_ref, "bp16:overdue:INV-1:TASK-1")

    def test_reconciler_fails_closed_when_task_is_resolved_or_missing(self):
        receipt = BP16TaskOverdueReconciler(Reader(None)).handle(work(), 10)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "bp16_task_no_longer_overdue")

    def test_reconciler_rejects_mismatched_contract(self):
        receipt = BP16TaskOverdueReconciler(Reader(None)).handle(
            work(event_code="INCIDENT_CREATED"), 10
        )
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "bp16_task_overdue_contract_invalid")

    def test_handler_spec_is_scoped_to_bp16_event(self):
        spec = bp16_task_overdue_handler_spec(Reader(None))
        self.assertEqual(spec.event_codes, frozenset({"BP16_TASK_OVERDUE"}))
        self.assertEqual(spec.permission_action, "reconcile_bp16_task_overdue")


if __name__ == "__main__":
    unittest.main()
