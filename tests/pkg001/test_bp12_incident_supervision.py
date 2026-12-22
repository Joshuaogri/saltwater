import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.scheduling import (
    InMemoryScheduleStore, ScheduleDefinition, ScheduleExecutionResult, TickScheduler,
)
from runtime.simulation_director import SimulationDirector
from runtime.bp12_incident_supervision import (
    BP12IncidentSupervisor, PostgresBP12IncidentSupervisionProvider,
)


class Writer:
    def __init__(self, result=101):
        self.calls = []
        self.result = result

    def record(self, *args, **kwargs):
        self.calls.append({"args": args, **kwargs})
        return self.result


def supervisor():
    assessments, decisions, handovers = Writer(), Writer(202), Writer(303)
    def select_commander(*, exclude_ref, purpose):
        return "npc:incoming" if exclude_ref else "npc:major-commander"
    return BP12IncidentSupervisor(
        assessment_writer=assessments, decision_writer=decisions,
        handover_writer=handovers, select_commander=select_commander,
    ), assessments, decisions, handovers


class BP12IncidentSupervisionTests(unittest.TestCase):
    def test_cycle_provider_runs_escalation_and_returns_bounded_summary(self):
        assessments, decisions, handovers = Writer(), Writer(202), Writer(303)
        seen = []
        def provider(tick):
            seen.append(tick)
            return {"escalations": [{
                "incident": {
                    "incident_id": 9, "status": "ACTIVE_MANAGEMENT",
                    "priority": 4, "severity_code": "moderate",
                    "category_code": "public_order",
                },
                "repeat_contact_count": 3,
            }]}
        service = BP12IncidentSupervisor(
            assessment_writer=assessments, decision_writer=decisions,
            handover_writer=handovers,
            select_commander=lambda **kwargs: "npc:commander",
            cycle_provider=provider,
        )
        result = service.run_cycle(world_tick=22)
        self.assertEqual(seen, [22])
        self.assertEqual(result["world_tick"], 22)
        self.assertEqual(result["escalations"][0]["incident_id"], 9)
        self.assertEqual(result["major_commands"], [])
        self.assertEqual(result["shift_handovers"], [])

    def test_repeat_calls_escalate_priority_and_append_assessment(self):
        service, assessments, _, _ = supervisor()
        result = service.escalate({
            "incident_id": 7, "status": "ACTIVE_MANAGEMENT",
            "priority": 4, "severity_code": "moderate",
            "category_code": "public_order",
        }, tick=12, repeat_contact_count=3)
        self.assertEqual(result["priority"], 3)
        self.assertEqual(result["severity_code"], "high")
        self.assertEqual(assessments.calls[0]["actor_ref"], "npc-director:main")

    def test_terminal_incident_is_not_escalated(self):
        service, assessments, _, _ = supervisor()
        self.assertIsNone(service.escalate({
            "incident_id": 7, "status": "CLOSED", "priority": 3,
            "severity_code": "high",
        }, tick=12, response_wait_ticks=8))
        self.assertEqual(assessments.calls, [])

    def test_no_escalation_without_a_trigger(self):
        service, assessments, _, _ = supervisor()
        self.assertIsNone(service.escalate({
            "incident_id": 7, "status": "RECEIVED", "priority": 4,
            "severity_code": "low",
        }, tick=12))
        self.assertEqual(assessments.calls, [])

    def test_critical_incident_declares_major_command_and_records_decision(self):
        service, _, decisions, _ = supervisor()
        result = service.declare_major_incident([{
            "incident_id": 7, "incident_ref": "SWI-7",
            "status": "ACTIVE_MANAGEMENT", "priority": 1,
            "severity_code": "critical",
        }], tick=15)
        self.assertEqual(result["commander_ref"], "npc:major-commander")
        self.assertEqual(decisions.calls[0]["decision_type"], "MAJOR_INCIDENT_COMMAND_DECLARED")

    def test_three_related_active_incidents_trigger_major_command(self):
        service, _, decisions, _ = supervisor()
        rows = [{
            "incident_id": i, "incident_ref": f"SWI-{i}",
            "cluster_ref": "cluster:abc", "status": "ACTIVE_MANAGEMENT",
            "priority": 3, "severity_code": "moderate",
        } for i in (1, 2, 3)]
        result = service.declare_major_incident(rows, tick=20)
        self.assertEqual(result["incident_ids"], [1, 2, 3])
        self.assertEqual(len(decisions.calls), 1)

    def test_unrelated_incident_groups_are_rejected(self):
        service, _, decisions, _ = supervisor()
        rows = [
            {"incident_id": 1, "cluster_ref": "cluster:a", "status": "ACTIVE_MANAGEMENT"},
            {"incident_id": 2, "cluster_ref": "cluster:b", "status": "ACTIVE_MANAGEMENT"},
            {"incident_id": 3, "cluster_ref": "cluster:c", "status": "ACTIVE_MANAGEMENT"},
        ]
        with self.assertRaises(ValueError):
            service.declare_major_incident(rows, tick=20)
        self.assertEqual(decisions.calls, [])

    def test_shift_handover_uses_npc_selection_and_existing_bp12_writer(self):
        service, _, _, handovers = supervisor()
        reconciliation = {
            "incident_id": 7, "incident_status": "ACTIVE_MANAGEMENT",
            "as_of_world_tick": 10, "assignments": [],
            "unresolved_assignment_refs": [], "discrepancies": [],
            "handover_ready": True, "read_only": True,
        }
        result = service.handover_shift([{
            "incident_id": 7, "outgoing_commander_ref": "npc:outgoing",
            "reconciliation": reconciliation,
        }], tick=11)
        self.assertEqual(result[0]["record_id"], 303)
        self.assertEqual(result[0]["incoming_commander_ref"], "npc:incoming")
        self.assertTrue(handovers.calls[0]["args"][0]["handover_ready"])

    def test_shift_handover_fails_closed_with_unresolved_deployment(self):
        service, _, _, handovers = supervisor()
        reconciliation = {
            "incident_id": 7, "incident_status": "ACTIVE_MANAGEMENT",
            "as_of_world_tick": 10, "assignments": [],
            "unresolved_assignment_refs": ["assignment:1"], "discrepancies": [],
            "handover_ready": False, "read_only": True,
        }
        with self.assertRaises(ValueError):
            service.handover_shift([{
                "incident_id": 7, "outgoing_commander_ref": "npc:outgoing",
                "reconciliation": reconciliation,
            }], tick=11)
        self.assertEqual(handovers.calls, [])


if __name__ == "__main__":
    unittest.main()


class PostgresNPCCommanderSelectorTests(unittest.TestCase):
    def test_selects_effective_active_npc_command_holder(self):
        from runtime.bp12_incident_supervision import PostgresNPCCommanderSelector

        class Cursor:
            def __init__(self):
                self.calls = []
                self.result = None
            def execute(self, sql, params=None):
                self.calls.append((sql, params))
                if "SELECT world_tick" in sql:
                    self.result = (42,)
                else:
                    self.result = ("00000000-0000-0000-0000-000000000123",)
            def fetchone(self):
                return self.result
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
        class Connection:
            def __init__(self):
                self.cursor_value = Cursor()
            def __enter__(self):
                return self
            def __exit__(self, *args):
                return False
            def cursor(self):
                return self.cursor_value
        connection = Connection()
        selector = PostgresNPCCommanderSelector(lambda: connection)
        selected = selector(exclude_ref="personnel:00000000-0000-0000-0000-000000000999",
                            purpose="shift_handover")
        self.assertEqual(selected, "personnel:00000000-0000-0000-0000-000000000123")
        query, params = connection.cursor_value.calls[1]
        self.assertIn("sw_police.unit_command_roles_at_tick", query)
        self.assertIn("ce.player_id IS NULL", query)
        self.assertIn("sw_player.identity_binding", query)
        self.assertEqual(params, (42, 42,
            "personnel:00000000-0000-0000-0000-000000000999",
            "personnel:00000000-0000-0000-0000-000000000999"))

    def test_fails_closed_when_no_active_npc_command_holder_exists(self):
        from runtime.bp12_incident_supervision import PostgresNPCCommanderSelector

        class Cursor:
            def __init__(self): self.result = None
            def execute(self, sql, params=None):
                self.result = (7,) if "SELECT world_tick" in sql else None
            def fetchone(self): return self.result
        class Connection:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor()
        selector = PostgresNPCCommanderSelector(Connection)
        with self.assertRaises(RuntimeError):
            selector(exclude_ref=None, purpose="major_incident")


class UndefinedTableError(Exception):
    sqlstate = "42P01"


class FailingCursor:
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def execute(self, *args):
        raise UndefinedTableError("relation sw_incident.incident does not exist")


class FailingConnection:
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def cursor(self):
        return FailingCursor()


class PsycopgUndefinedTableError(Exception):
    pgcode = "42P01"


class PsycopgFailingCursor:
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def execute(self, *args):
        raise PsycopgUndefinedTableError("relation sw_incident.incident does not exist")


class PsycopgFailingConnection:
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def cursor(self):
        return PsycopgFailingCursor()


class BP12OptionalSchemaTests(unittest.TestCase):
    def test_missing_bp12_relations_report_unavailable_without_blocking_cycle(self):
        provider = PostgresBP12IncidentSupervisionProvider(FailingConnection)
        batch = provider(1)
        self.assertEqual(batch["availability"], "unavailable")
        self.assertEqual(batch["performance_incidents"], [])
        service, _, _, _ = supervisor()
        # A provider result with no incident work remains a valid no-op cycle.
        service.cycle_provider = lambda tick: batch
        result = service.run_cycle(world_tick=1)
        self.assertEqual(result["availability"], "unavailable")
        self.assertIn("not provisioned", result["unavailable_reason"])
        self.assertEqual(result["escalations"], [])

    def test_missing_bp12_relations_do_not_block_due_director_schedules(self):
        provider = PostgresBP12IncidentSupervisionProvider(FailingConnection)
        service, _, _, _ = supervisor()
        service.cycle_provider = provider
        kernel = RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING, player_present=True)
        calls = []
        def handler(schedule, *, world_tick):
            calls.append((schedule.subject_ref, world_tick))
            return ScheduleExecutionResult(True)
        scheduler = TickScheduler(kernel, InMemoryScheduleStore(), {"world": handler})
        scheduler.register(ScheduleDefinition(
            "world", "due-after-bp12-unavailable", 0, "test:bp12-optional-schema"
        ))
        director = SimulationDirector(
            kernel, scheduler, incident_supervisor=service, max_schedules_per_cycle=1
        )
        result = director.run_cycle()
        self.assertEqual(result.incident_supervision_result["availability"], "unavailable")
        self.assertEqual(result.schedules_dispatched, 1)
        self.assertEqual(calls, [("due-after-bp12-unavailable", 0)])

    def test_psycopg2_pgcode_undefined_table_is_treated_as_unavailable(self):
        provider = PostgresBP12IncidentSupervisionProvider(PsycopgFailingConnection)
        batch = provider(1)
        self.assertEqual(batch["availability"], "unavailable")
