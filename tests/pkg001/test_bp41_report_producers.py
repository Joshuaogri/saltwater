import json
import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp41_report_producers import (
    BP41DailyInvestigationReportHandler,
    BP41DailyInvestigationReportScheduleRegistrar,
    BP41InvestigationReportDataset,
    PostgresBP41InvestigationReportReader,
    register_bp41_daily_investigation_report_schedule,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.scheduling import InMemoryScheduleStore, TickScheduler


class _Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.query = None

    def execute(self, query, params=None):
        self.query = query

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class _Connection:
    def __init__(self, rows):
        self.cursor_value = _Cursor(rows)
        self.closed = False

    def cursor(self):
        return self.cursor_value

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def close(self):
        self.closed = True


class _Kernel:
    def __init__(self, tick=50):
        self.tick = tick

    def status(self):
        return SimpleNamespace(
            lifecycle=Lifecycle.RUNNING, player_present=True, world_tick=self.tick,
        )


class _Reader:
    def __init__(self, dataset):
        self.dataset = dataset
        self.ticks = []

    def read_overdue(self, world_tick):
        self.ticks.append(world_tick)
        return self.dataset


class _Reports:
    def __init__(self):
        self.items = []
        self.actors = []

    def list_reports(self, *, actor_ref):
        self.actors.append(actor_ref)
        return tuple(self.items)


class _Director:
    def __init__(self, reports):
        self.director_actor = SimpleNamespace(ref="npc-director:main")
        self.reports = reports
        self.calls = []

    def issue_report_snapshot(self, **kwargs):
        self.calls.append(kwargs)
        item = SimpleNamespace(
            report_id=uuid4(), idempotency_key=kwargs["idempotency_key"],
        )
        self.reports.items.append(item)
        return item


class BP41ReportProducerTests(unittest.TestCase):
    def test_reader_uses_authoritative_bp16_snapshots_and_omits_task_narrative(self):
        rows = [
            ("INV-1", 2, {
                "tasks": [
                    {"task_id": "T-1", "due_tick": 50, "status": "OPEN",
                     "description": "PRIVATE DESCRIPTION"},
                    {"task_id": "T-2", "due_tick": 99, "status": "IN_PROGRESS"},
                    {"task_id": "T-3", "due_tick": 100, "status": "OPEN"},
                    {"task_id": "T-4", "due_tick": 1, "status": "CLOSED"},
                ],
            }),
            ("INV-2", 4, json.dumps({
                "tasks": [
                    {"task_id": "T-5", "due_tick": 25, "status": "ASSIGNED"},
                ],
            })),
        ]
        connection = _Connection(rows)
        reader = PostgresBP41InvestigationReportReader(lambda: connection)
        dataset = reader.read_overdue(100)
        self.assertEqual(len(dataset.source_refs), 3)
        self.assertEqual(dataset.source_versions, ("v2", "v2", "v4"))
        self.assertIn("Overdue investigative tasks: 3.", dataset.content)
        self.assertIn("ASSIGNED: 1", dataset.content)
        self.assertIn("IN_PROGRESS: 1", dataset.content)
        self.assertIn("OPEN: 1", dataset.content)
        self.assertNotIn("PRIVATE DESCRIPTION", dataset.content)
        self.assertTrue(all(ref.startswith("bp16-task-overdue:") for ref in dataset.source_refs))
        self.assertEqual(dataset.reconciliation_state, "reconciled")
        self.assertTrue(connection.closed)
        self.assertIn("sw_police.investigation_record", connection.cursor_value.query)

    def test_reader_emits_explicit_zero_result_source(self):
        connection = _Connection([])
        dataset = PostgresBP41InvestigationReportReader(lambda: connection).read_overdue(1440)
        self.assertEqual(dataset.content.splitlines()[0], "Overdue investigative tasks: 0.")
        self.assertEqual(dataset.source_refs, ("bp16-task-overdue:scan:1440",))
        self.assertEqual(dataset.source_versions, ("bp16-investigation-record-scan-v1",))

    def test_reader_marks_bounded_scan_partial(self):
        rows = [("INV", 1, {"tasks": [
            {"task_id": f"T-{i}", "due_tick": i, "status": "OPEN"}
            for i in range(4)
        ]})]
        dataset = PostgresBP41InvestigationReportReader(
            lambda: _Connection(rows), scan_limit=2,
        ).read_overdue(100)
        self.assertEqual(len(dataset.source_refs), 2)
        self.assertEqual(dataset.reconciliation_state, "partial")
        self.assertTrue(dataset.limitations)
        self.assertIn("At least 2", dataset.content)

    def test_handler_issues_one_report_per_due_period_and_replays_durably(self):
        dataset = BP41InvestigationReportDataset(
            source_refs=("bp16-task-overdue:abc",),
            source_versions=("v3",),
            content="Overdue investigative tasks: 1.",
            limitations=(),
            reconciliation_state="reconciled",
            query_definition="read authoritative BP16 task snapshots",
        )
        reader = _Reader(dataset)
        reports = _Reports()
        director = _Director(reports)
        handler = BP41DailyInvestigationReportHandler(reader, reports, director)
        schedule = SimpleNamespace(
            owner_domain="bp41", subject_ref="daily-investigation-overdue",
            due_tick=1440, interval_ticks=1440,
        )
        result = handler(schedule, world_tick=1440)
        self.assertTrue(result.success)
        self.assertEqual(len(director.calls), 1)
        issued = director.calls[0]
        self.assertEqual(issued["report_type"], "daily-investigation-overdue")
        self.assertEqual(issued["scope"], "police:investigations")
        self.assertEqual(issued["period_label"], "ticks 1-1440")
        self.assertEqual(issued["generated_tick"], 1440)
        self.assertEqual(issued["reconciliation_state"], "reconciled")
        self.assertEqual(issued["source_refs"], dataset.source_refs)
        self.assertTrue(issued["authorize"](issued["scope"], issued["source_refs"]))
        self.assertEqual(issued["redact"](issued["content"], issued["source_refs"]), issued["content"])
        replay = handler(schedule, world_tick=1441)
        self.assertTrue(replay.success)
        self.assertEqual(len(director.calls), 1)
        self.assertEqual(len(reader.ticks), 1)
        self.assertEqual(handler.last_report_id, reports.items[0].report_id)

    def test_handler_rejects_wrong_schedule_without_issuing_report(self):
        dataset = BP41InvestigationReportDataset(
            ("bp16-task-overdue:abc",), ("v1",), "summary", (), "reconciled", "query",
        )
        reports = _Reports()
        director = _Director(reports)
        handler = BP41DailyInvestigationReportHandler(_Reader(dataset), reports, director)
        wrong = SimpleNamespace(
            owner_domain="police", subject_ref="daily-investigation-overdue",
            due_tick=10, interval_ticks=1440,
        )
        result = handler(wrong, world_tick=10)
        self.assertFalse(result.success)
        self.assertEqual(director.calls, [])

    def test_registered_daily_report_runs_only_when_the_canonical_clock_reaches_due_tick(self):
        dataset = BP41InvestigationReportDataset(
            ("bp16-task-overdue:abc",), ("v1",), "summary", (), "reconciled", "query",
        )
        reader = _Reader(dataset)
        reports = _Reports()
        director = _Director(reports)
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        scheduler = TickScheduler(kernel, InMemoryScheduleStore(), {})

        schedule_id, handler = register_bp41_daily_investigation_report_schedule(
            scheduler, reader, reports, director,
        )
        self.assertFalse(scheduler.dispatch_one())
        self.assertEqual(reader.ticks, [])
        for _ in range(1440):
            kernel.advance_tick()

        self.assertEqual(kernel.status().world_tick, 1440)
        self.assertTrue(scheduler.dispatch_one())
        self.assertEqual(reader.ticks, [1440])
        self.assertEqual(len(director.calls), 1)
        self.assertTrue(scheduler.last_dispatch_succeeded)
        recurring = scheduler.store.inspect(schedule_id)
        self.assertEqual(recurring["status"], "pending")
        self.assertEqual(recurring["definition"].due_tick, 2880)
        self.assertEqual(handler.last_report_id, reports.items[0].report_id)

    def test_schedule_registrar_defers_creation_until_player_present_runtime(self):
        dataset = BP41InvestigationReportDataset(
            ("bp16-task-overdue:abc",), ("v1",), "summary", (), "reconciled", "query",
        )
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        scheduler = TickScheduler(kernel, InMemoryScheduleStore(), {})
        reports = _Reports()
        director = _Director(reports)
        registrar = BP41DailyInvestigationReportScheduleRegistrar(
            scheduler, _Reader(dataset), reports, director,
        )

        self.assertIsNone(registrar.schedule_id)
        self.assertIsNone(registrar.schedule_due_terms())
        self.assertEqual(scheduler.store._rows, {})
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        self.assertIsNone(registrar.schedule_due_terms())
        self.assertEqual(scheduler.store._rows, {})

        kernel.transition(Lifecycle.RUNNING, player_present=True)
        first = registrar.schedule_due_terms()
        second = registrar.schedule_due_terms()
        self.assertEqual(first, 1)
        self.assertEqual(second, first)
        self.assertEqual(scheduler.store.inspect(first)["definition"].due_tick, 1440)
        self.assertEqual(len(scheduler.store._rows), 1)

    def test_registration_uses_shared_pause_aware_bp37_scheduler(self):
        dataset = BP41InvestigationReportDataset(
            ("bp16-task-overdue:abc",), ("v1",), "summary", (), "reconciled", "query",
        )
        reports = _Reports()
        director = _Director(reports)
        kernel = _Kernel(tick=50)
        scheduler = TickScheduler(kernel, InMemoryScheduleStore(), {})
        schedule_id, handler = register_bp41_daily_investigation_report_schedule(
            scheduler, _Reader(dataset), reports, director,
        )
        self.assertEqual(schedule_id, 1)
        self.assertIsInstance(handler, BP41DailyInvestigationReportHandler)
        self.assertEqual(scheduler.store.inspect(schedule_id)["definition"].due_tick, 1490)
        self.assertEqual(
            scheduler.store.inspect(schedule_id)["definition"].interval_ticks, 1440,
        )


if __name__ == "__main__":
    unittest.main()
