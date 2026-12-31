"""Shared Simulation Director coordination tests."""
import unittest
from uuid import uuid4

from runtime.event_engine import (
    EventEngine, EventWorkDefinition, HandlerReceipt, HandlerSpec,
    InMemoryEventWorkStore,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.bp38_record_store import InMemoryRecordStore
from runtime.bp41_mailbox import BP41MailboxService
from runtime.bp41_notifications_reporting import NotificationReportService
from runtime.bp42_game_access import (
    GameAccessError, GameAccessPolicy, GameActor, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)
from runtime.scheduling import (
    InMemoryScheduleStore, ScheduleDefinition, ScheduleExecutionResult, TickScheduler,
)
from runtime.simulation_director import SimulationDirector, SimulationDirectorError
from runtime.bp33_civilian_employment import EmploymentAssignment
from runtime.bp33_civilian_roster_supervisor import BP33CivilianRosterSupervisor
from runtime.bp33_civilian_roster_plan_provider import BP33CivilianRosterPlanProvider


class SimulationDirectorTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.schedule_store = InMemoryScheduleStore()
        self.schedule_calls = []
        self.scheduler = TickScheduler(
            self.kernel, self.schedule_store, {"world": self.schedule_handler}
        )
        self.event_store = InMemoryEventWorkStore()
        self.event_calls = []
        self.events = EventEngine(self.kernel, self.event_store, lambda work, spec: True)
        self.events.register(HandlerSpec(
            owner_domain="world", handler_key="world.activity", handler_version=1,
            event_codes=frozenset({"NPC_ACTIVITY"}), schema_versions=frozenset({1}),
            permission_action="world.npc_activity.execute", handle=self.event_handler,
        ))
        self.director = SimulationDirector(self.kernel, self.scheduler, self.events)

    def start(self):
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)

    def schedule_handler(self, schedule, *, world_tick):
        self.schedule_calls.append((schedule.subject_ref, world_tick))
        return ScheduleExecutionResult(True)

    def event_handler(self, work, world_tick):
        self.event_calls.append((work.idempotency_key, world_tick))
        return HandlerReceipt(True, outcome_ref=f"npc-activity:{work.event_id}")

    def test_bp26_custody_record_access_is_read_only_and_owner_scoped(self):
        policy = self.director.game_access_policy
        actor = self.director.director_actor
        allowed = (
            ("list", "record-set:custody:custody.episode", "canonical_record_list"),
            ("read", "record:custody:custody.episode:record-1", "canonical_record_read"),
            ("read_field", "record:custody:custody.episode:record-1/field/status", "canonical_record_field"),
            ("find", "reference:bp26:custody:0123456789abcdef", "canonical_record_lookup"),
            ("list", "record-set:custody:custody.handover_offer", "canonical_record_list"),
            ("read", "record:custody:custody.handover_offer:offer-1", "canonical_record_read"),
            ("read_field", "record:custody:custody.handover_offer:offer-1/field/status", "canonical_record_field"),
            ("find", "reference:bp26:handover:0123456789abcdef", "canonical_record_lookup"),
            ("find", "reference:bp29:sentence-execution:EXEC-1", "canonical_record_lookup"),
            ("read", "record:corrections:sentence.execution:record-1", "canonical_record_read"),
            ("read_field", "record:corrections:sentence.execution:record-1/field/status", "canonical_record_field"),
            ("list", "record-set:corrections:sentence.execution", "canonical_record_list"),
        )
        for action, resource, purpose in allowed:
            with self.subTest(action=action, resource=resource):
                self.assertTrue(policy.decide(
                    actor, action=action, resource=resource, purpose=purpose,
                ).allowed)

        denied = (
            ("create", "record-set:custody:custody.episode", "canonical_record_create"),
            ("correct", "record:custody:custody.episode:record-1", "canonical_record_correct"),
            ("list", "record-set:investigations:case.record", "canonical_record_list"),
        )
        for action, resource, purpose in denied:
            with self.subTest(action=action, resource=resource):
                self.assertFalse(policy.decide(
                    actor, action=action, resource=resource, purpose=purpose,
                ).allowed)

    def test_director_can_issue_and_recover_a_redacted_bp41_report_snapshot(self):
        store = InMemoryRecordStore()
        reports = NotificationReportService(
            authorize=self.director.game_access_policy.authorizer(),
            authorize_service=lambda actor, action, resource: False,
            record_store=store,
        )
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events, bp41_reports=reports,
        )
        report = director.issue_report_snapshot(
            report_type="daily-operations", scope="department",
            period_label="tick 0", source_refs=("incident:12",),
            source_versions=("incident:12:v1",), query_definition="daily incident summary v1",
            content="raw incident detail", generated_tick=0,
            authorize=lambda scope, refs: scope == "department" and refs == ("incident:12",),
            redact=lambda content, refs: "[REDACTED]",
        )
        self.assertEqual(report.actor_ref, "npc-director:main")
        self.assertEqual(report.content, "[REDACTED]")
        self.assertEqual(report.reconciliation_state, "unverified")
        self.assertEqual(director.bp41_reports.list_reports(actor_ref="npc-director:main"), (report,))
        self.assertEqual(
            director.bp41_reports.get_report(report.report_id, actor_ref="npc-director:main"),
            report,
        )

    def test_failed_supervisor_does_not_block_other_director_channels(self):
        self.start()
        schedule_id = self.scheduler.register(ScheduleDefinition(
            "world", "independent-work", 0, "world:independent-work"
        ))
        class BrokenSupervisor:
            def run_cycle(self, *, world_tick):
                raise RuntimeError("fixture failure")
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            business_lifecycle_supervisor=BrokenSupervisor(),
        )

        result = director.run_cycle()

        self.assertEqual(result.schedules_dispatched, 1)
        self.assertEqual(result.schedule_results, (True,))
        self.assertEqual(self.schedule_store.inspect(schedule_id)["status"], "completed")
        self.assertEqual(result.supervision_errors, ("business_lifecycle:RuntimeError",))

    def test_one_director_cycle_runs_both_blueprint_activity_channels(self):
        self.start()
        schedule_id = self.scheduler.register(ScheduleDefinition(
            "world", "daily-world-activity", 0, "world:daily:0"
        ))
        event_id = self.events.submit(EventWorkDefinition(
            event_code="NPC_ACTIVITY", owner_domain="world",
            handler_key="world.activity", handler_version=1, schema_version=1,
            due_tick=0, idempotency_key="world:npc:activity:1",
        ))

        result = self.director.run_cycle()

        self.assertEqual(result.world_tick, 0)
        self.assertTrue(result.runtime_running)
        self.assertEqual(result.activities_dispatched, 2)
        self.assertEqual(result.schedules_dispatched, 1)
        self.assertEqual(result.schedule_results, (True,))
        self.assertEqual([x.event_id for x in result.event_results], [event_id])
        self.assertEqual(self.schedule_store.inspect(schedule_id)["status"], "completed")
        self.assertEqual(self.event_store.inspect(event_id)["status"], "completed")
        self.assertEqual(self.schedule_calls, [("daily-world-activity", 0)])
        self.assertEqual(self.event_calls, [("world:npc:activity:1", 0)])

    def test_each_channel_has_an_independent_bounded_budget(self):
        self.start()
        for i in range(3):
            self.scheduler.register(ScheduleDefinition(
                "world", f"schedule-{i}", 0, f"world:schedule:{i}"
            ))
            self.events.submit(EventWorkDefinition(
                event_code="NPC_ACTIVITY", owner_domain="world",
                handler_key="world.activity", handler_version=1, schema_version=1,
                due_tick=0, idempotency_key=f"world:event:{i}",
            ))
        result = self.director.run_cycle()
        self.assertEqual(result.schedules_dispatched, 1)
        self.assertEqual(result.schedule_results, (True,))
        self.assertEqual(len(result.event_results), 1)
        self.assertEqual(len(self.schedule_calls), 1)
        self.assertEqual(len(self.event_calls), 1)

    def test_paused_or_absent_player_freezes_all_npc_activity(self):
        self.start()
        sid = self.scheduler.register(ScheduleDefinition(
            "world", "paused", 0, "world:paused"
        ))
        eid = self.events.submit(EventWorkDefinition(
            event_code="NPC_ACTIVITY", owner_domain="world",
            handler_key="world.activity", handler_version=1, schema_version=1,
            due_tick=0, idempotency_key="world:paused:event",
        ))
        self.kernel.transition(Lifecycle.PAUSED)
        result = self.director.run_cycle()
        self.assertFalse(result.runtime_running)
        self.assertEqual(result.activities_dispatched, 0)
        self.assertEqual(self.schedule_store.inspect(sid)["status"], "pending")
        self.assertEqual(self.event_store.inspect(eid)["status"], "pending")
        self.assertEqual(self.schedule_calls, [])
        self.assertEqual(self.event_calls, [])

    def test_bp04_business_lifecycle_supervision_runs_inside_director_cycle(self):
        self.start()
        class Supervisor:
            def __init__(self): self.ticks = []
            def run_cycle(self, *, world_tick):
                self.ticks.append(world_tick)
                return {"status": "idle", "events_written": 0, "world_tick": world_tick}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            business_lifecycle_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.ticks, [0])
        self.assertEqual(
            result.business_lifecycle_supervision_result,
            {"status": "idle", "events_written": 0, "world_tick": 0},
        )
        decision = next(
            item for item in director.game_access_audit.records
            if item.action == "npc.business.lifecycle.persist"
        )
        self.assertTrue(decision.allowed)
        self.assertEqual(decision.resource, "business:*")
        self.assertEqual(decision.purpose, "bp04_business_lifecycle")

    def test_bp04_business_lifecycle_supervision_is_frozen_when_paused(self):
        self.start()
        class Supervisor:
            def __init__(self): self.calls = 0
            def run_cycle(self, *, world_tick): self.calls += 1; return {}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            business_lifecycle_supervisor=supervisor,
        )
        self.kernel.transition(Lifecycle.PAUSED)
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertIsNone(result.business_lifecycle_supervision_result)

    def test_bp42_denial_blocks_bp04_business_lifecycle_supervision(self):
        self.start()
        class Supervisor:
            def __init__(self): self.calls = 0
            def run_cycle(self, *, world_tick): self.calls += 1; return {}
        supervisor = Supervisor()
        audit = InMemoryGameAccessAudit()
        deny_all = GameAccessPolicy((GameGrant(
            GameActorKind.NPC_DIRECTOR, "npc.act", "npc/simulation/activity", "simulation_cycle"
        ),), audit, policy_version="bp42-deny-bp04")
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            game_access_policy=deny_all,
            director_actor=GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR),
            business_lifecycle_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertTrue(any(not decision.allowed for decision in audit.records))
        self.assertTrue(any(error.startswith("business_lifecycle:") for error in result.supervision_errors))

    def test_bp33_civilian_employment_supervision_runs_inside_director_cycle(self):
        self.start()
        class Supervisor:
            def __init__(self): self.ticks = []
            def run_cycle(self, *, world_tick):
                self.ticks.append(world_tick)
                return {"status": "assigned", "assigned": 1, "world_tick": world_tick}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            civilian_employment_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.ticks, [0])
        self.assertEqual(
            result.civilian_employment_supervision_result,
            {"status": "assigned", "assigned": 1, "world_tick": 0},
        )
        decision = director.game_access_audit.records[-1]
        self.assertTrue(decision.allowed)
        self.assertEqual(decision.action, "npc.employment.process")
        self.assertEqual(decision.resource, "npc/simulation/civilian_employment")

    def test_bp33_civilian_employment_supervision_is_frozen_when_paused(self):
        self.start()
        class Supervisor:
            def __init__(self): self.calls = 0
            def run_cycle(self, *, world_tick): self.calls += 1; return {}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            civilian_employment_supervisor=supervisor,
        )
        self.kernel.transition(Lifecycle.PAUSED)
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertIsNone(result.civilian_employment_supervision_result)

    def test_bp42_denial_blocks_bp33_civilian_employment_supervision(self):
        self.start()
        class Supervisor:
            def __init__(self): self.calls = 0
            def run_cycle(self, *, world_tick): self.calls += 1; return {}
        supervisor = Supervisor()
        audit = InMemoryGameAccessAudit()
        deny_all = GameAccessPolicy((GameGrant(
            GameActorKind.NPC_DIRECTOR, "npc.act", "npc/simulation/activity", "simulation_cycle"
        ),), audit, policy_version="bp42-deny-bp33")
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            game_access_policy=deny_all,
            director_actor=GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR),
            civilian_employment_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertTrue(any(not decision.allowed for decision in audit.records))
        self.assertTrue(any(error.startswith("civilian_employment:") for error in result.supervision_errors))


    def test_bp33_postgres_provider_pipeline_runs_through_director_and_bp42(self):
        self.start()
        assignment = EmploymentAssignment(
            assignment_id="EMP-E2E-1", person_ref="100", employer_ref="BUS-100",
            occupation_id="OCC-ADM-001", specialisation="Administration",
            career_level="experienced", skill_ids=(), qualification_refs=(),
            schedule_template_id="standard_day", weekly_hours=40,
            start_tick=0, status="active",
        )
        snapshot = {
            "assignment": assignment,
            "employer_status": "active",
            "employer_operating_hours": {
                1: (480, 1020), 2: (480, 1020), 3: (480, 1020),
                4: (480, 1020), 5: (480, 1020),
            },
            "existing_shifts": (),
        }
        provider = BP33CivilianRosterPlanProvider(
            next_employment=lambda **kwargs: snapshot
        )

        class Store:
            def __init__(self): self.calls = []
            def record_roster(self, shifts, **kwargs):
                self.calls.append((shifts, kwargs))
                return tuple(type("Result", (), {"replayed": False})() for _ in shifts)

        store = Store()
        holder = {}
        def authorize(action, resource, purpose):
            director = holder.get("director")
            if director is None:
                return False
            try:
                director.game_access_policy.require(
                    director.director_actor,
                    action=action, resource=resource, purpose=purpose,
                )
                return True
            except (TypeError, ValueError, RuntimeError):
                return False

        supervisor = BP33CivilianRosterSupervisor(
            roster_store=store, next_roster=provider, authorize=authorize
        )
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            civilian_roster_supervisor=supervisor,
        )
        holder["director"] = director

        result = director.run_cycle()

        self.assertEqual(result.civilian_roster_supervision_result["status"], "recorded")
        self.assertEqual(result.civilian_roster_supervision_result["shifts_recorded"], 5)
        self.assertEqual(len(store.calls), 1)
        shifts, metadata = store.calls[0]
        self.assertEqual(len(shifts), 5)
        self.assertEqual(metadata["actor_ref"], "npc-director:main")
        self.assertEqual(metadata["recorded_tick"], 0)
        self.assertEqual(metadata["source_ref"], "bp33:bp04-hours+template:EMP-E2E-1:0")
        decisions = director.game_access_audit.records
        self.assertTrue(any(
            item.allowed and item.action == "npc.employment.process"
            for item in decisions
        ))

    def test_bp33_civilian_roster_supervision_runs_inside_director_cycle(self):
        self.start()
        class Supervisor:
            def __init__(self): self.ticks = []
            def run_cycle(self, *, world_tick):
                self.ticks.append(world_tick)
                return {"status": "recorded", "shifts_recorded": 5, "world_tick": world_tick}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            civilian_roster_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.ticks, [0])
        self.assertEqual(
            result.civilian_roster_supervision_result,
            {"status": "recorded", "shifts_recorded": 5, "world_tick": 0},
        )
        decision = director.game_access_audit.records[-1]
        self.assertTrue(decision.allowed)
        self.assertEqual(decision.action, "npc.employment.process")

    def test_bp33_civilian_roster_supervision_is_frozen_when_paused(self):
        self.start()
        class Supervisor:
            def __init__(self): self.calls = 0
            def run_cycle(self, *, world_tick): self.calls += 1; return {}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            civilian_roster_supervisor=supervisor,
        )
        self.kernel.transition(Lifecycle.PAUSED)
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertIsNone(result.civilian_roster_supervision_result)

    def test_bp42_denial_blocks_bp33_civilian_roster_supervision(self):
        self.start()
        class Supervisor:
            def __init__(self): self.calls = 0
            def run_cycle(self, *, world_tick): self.calls += 1; return {}
        supervisor = Supervisor()
        audit = InMemoryGameAccessAudit()
        deny_all = GameAccessPolicy((GameGrant(
            GameActorKind.NPC_DIRECTOR, "npc.act", "npc/simulation/activity", "simulation_cycle"
        ),), audit, policy_version="bp42-deny-bp33-roster")
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            game_access_policy=deny_all,
            director_actor=GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR),
            civilian_roster_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertTrue(any(not decision.allowed for decision in audit.records))
        self.assertTrue(any(error.startswith("civilian_roster:") for error in result.supervision_errors))

    def test_bp12_supervision_runs_inside_authorised_director_cycle(self):
        self.start()
        class Supervisor:
            def __init__(self):
                self.ticks = []
            def run_cycle(self, *, world_tick):
                self.ticks.append(world_tick)
                return {"world_tick": world_tick, "escalations": []}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            incident_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.ticks, [0])
        self.assertEqual(result.incident_supervision_result["world_tick"], 0)

    def test_bp16_npc_investigation_supervision_runs_inside_shared_director_cycle(self):
        self.start()
        class Supervisor:
            def __init__(self): self.ticks = []
            def run_cycle(self, *, world_tick):
                self.ticks.append(world_tick)
                return {"status": "ASSIGNED", "world_tick": world_tick}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            investigation_supervisor=supervisor,
        )
        result = director.run_cycle()
        self.assertEqual(supervisor.ticks, [0])
        self.assertEqual(result.investigation_supervision_result,
            {"status": "ASSIGNED", "world_tick": 0})

    def test_bp16_npc_investigation_supervision_is_frozen_when_paused(self):
        self.start()
        class Supervisor:
            def __init__(self): self.calls = 0
            def run_cycle(self, *, world_tick): self.calls += 1; return {}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            investigation_supervisor=supervisor,
        )
        self.kernel.transition(Lifecycle.PAUSED)
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertIsNone(result.investigation_supervision_result)

    def test_bp12_supervision_is_frozen_when_simulation_is_paused(self):
        self.start()
        class Supervisor:
            def __init__(self):
                self.calls = 0
            def run_cycle(self, *, world_tick):
                self.calls += 1
                return {}
        supervisor = Supervisor()
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            incident_supervisor=supervisor,
        )
        self.kernel.transition(Lifecycle.PAUSED)
        result = director.run_cycle()
        self.assertEqual(supervisor.calls, 0)
        self.assertIsNone(result.incident_supervision_result)

    def test_bp41_npc_director_delivers_existing_person_message_to_player(self):
        self.start()
        player_ref = f"player:{uuid4()}"
        mailbox = BP41MailboxService(
            InMemoryRecordStore(), player_ref, lambda: self.kernel.status().world_tick,
            lambda ref: False, lambda ref: ref == "person:1001",
            authorize=lambda actor, action, resource, purpose: True,
        )
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events, bp41_mailbox=mailbox,
        )
        item = director.deliver_player_message(
            "person:1001", "Incident update", "The report has been filed."
        )
        self.assertEqual(item.sender_ref, "person:1001")
        self.assertEqual(item.recipient_ref, player_ref)
        self.assertEqual(mailbox.list_folder("inbox", actor_ref=player_ref), (item,))
        decision = director.game_access_audit.records[-1]
        self.assertTrue(decision.allowed)
        self.assertEqual(decision.action, "bp41.message.deliver")

    def test_bp41_event_notification_is_delivered_before_event_commit(self):
        self.start()
        player_ref = f"player:{uuid4()}"
        records = InMemoryRecordStore()
        mailbox = BP41MailboxService(
            records, player_ref, lambda: self.kernel.status().world_tick,
            lambda ref: False, lambda ref: False,
            authorize=lambda actor, action, resource, purpose: True,
        )
        director = SimulationDirector(
            self.kernel, self.scheduler, self.events, bp41_mailbox=mailbox,
        )
        self.events.register(HandlerSpec(
            owner_domain="world", handler_key="world.deployment", handler_version=1,
            event_codes=frozenset({"UNIT_DEPLOYMENT_ISSUED"}), schema_versions=frozenset({1}),
            permission_action="world.deployment.execute", handle=self.event_handler,
        ))
        self.events.register_completion_listener(director.deliver_completed_event_notification)
        event_id = self.events.submit(EventWorkDefinition(
            event_code="UNIT_DEPLOYMENT_ISSUED", owner_domain="world",
            handler_key="world.deployment", handler_version=1, schema_version=1,
            due_tick=0, idempotency_key="world:deployment:issued:1",
            source_division="bp08", source_ref="deployment:550",
        ))

        result = self.events.dispatch_one()

        self.assertEqual(result.status, "completed")
        notifications = mailbox.list_folder("notifications", actor_ref=player_ref)
        self.assertEqual(len(notifications), 1)
        self.assertIn("deployment:550", notifications[0].body)
        self.assertEqual(self.event_store.inspect(event_id)["status"], "completed")
        decision = director.game_access_audit.records[-1]
        self.assertTrue(decision.allowed)
        self.assertEqual(decision.action, "bp41.notification.deliver")

    def test_director_does_not_advance_the_canonical_clock(self):
        self.start()
        self.director.run_cycle()
        self.assertEqual(self.kernel.status().world_tick, 0)

    def test_components_must_share_one_canonical_kernel(self):
        other_kernel = RuntimeKernel(InMemoryRuntimeStore())
        other_scheduler = TickScheduler(other_kernel, InMemoryScheduleStore(), {})
        with self.assertRaises(SimulationDirectorError):
            SimulationDirector(self.kernel, other_scheduler, self.events)


    def test_bp42_explicitly_authorizes_the_shared_npc_director(self):
        self.start()
        self.director.run_cycle()
        self.assertEqual(len(self.director.game_access_audit.records), 1)
        decision = self.director.game_access_audit.records[0]
        self.assertTrue(decision.allowed)
        self.assertEqual(decision.actor_ref, "npc-director:main")
        self.assertEqual(decision.action, "npc.act")
        self.assertEqual(decision.resource, "npc/simulation/activity")
        self.assertEqual(decision.purpose, "simulation_cycle")
        self.assertEqual(decision.policy_version, "bp42-director-baseline-6")
        review = self.director.game_access_policy.require(
            self.director.director_actor,
            action="bp11.emergency_override.review",
            resource="bp11/emergency_override/incident:7/priority",
            purpose="post_event_review",
        )
        self.assertTrue(review.allowed)
        self.assertEqual(review.reason, "explicit_allow")
        appointment = self.director.game_access_policy.require(
            self.director.director_actor,
            action="academy.recruit.appoint",
            resource="academy-application:recruit-application:42:2027/appointment:academy-approved-appointment:recruit-application:42:2027",
            purpose="academy_appointment",
        )
        self.assertTrue(appointment.allowed)
        self.assertEqual(len(self.director.game_access_audit.records), 3)


    def test_bp19_director_knowledge_grants_are_limited_to_bp03_and_bp20(self):
        actor = GameActor(
            "npc-director:00000000-0000-0000-0000-000000000001",
            GameActorKind.NPC_DIRECTOR,
        )
        policy = self.director.game_access_policy
        allowed = (
            ("social_context.person_knowledge.read", "person:17", "npc_knowledge_projection"),
            ("read", "BP20:OBSERVATION-17", "npc_knowledge_projection:information"),
            ("read", "source:bp20:surveillance:abc", "npc_knowledge_projection:source"),
            ("find", "reference:bp20:surveillance:abc", "canonical_record_lookup"),
            ("read", "record:investigations:surveillance.operation:abc", "canonical_record_read"),
            ("read_field", "record:investigations:surveillance.operation:abc/field/observations", "canonical_record_field"),
        )
        for action, resource, purpose in allowed:
            decision = policy.require(
                actor, action=action, resource=resource, purpose=purpose,
            )
            self.assertTrue(decision.allowed, (action, resource, purpose))
        with self.assertRaises(GameAccessError):
            policy.require(
                actor, action="read",
                resource="record:cases:crime_occurrence:abc",
                purpose="canonical_record_read",
            )

    def test_bp42_denial_blocks_all_director_activity(self):
        self.start()
        audit = InMemoryGameAccessAudit()
        deny_all = GameAccessPolicy((), audit, policy_version="bp42-deny-test-1")
        guarded = SimulationDirector(
            self.kernel, self.scheduler, self.events,
            game_access_policy=deny_all,
            director_actor=GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR),
        )
        schedule_id = self.scheduler.register(ScheduleDefinition(
            "world", "must-not-run", 0, "world:must-not-run"
        ))
        with self.assertRaises(GameAccessError):
            guarded.run_cycle()
        self.assertEqual(self.schedule_calls, [])
        self.assertEqual(self.event_calls, [])
        self.assertEqual(self.schedule_store.inspect(schedule_id)["status"], "pending")
        self.assertEqual(len(audit.records), 1)
        self.assertFalse(audit.records[0].allowed)
        self.assertEqual(audit.records[0].reason, "default_deny")

    def test_bp42_guard_rejects_a_non_director_actor(self):
        with self.assertRaises(SimulationDirectorError):
            SimulationDirector(
                self.kernel, self.scheduler, self.events,
                game_access_policy=GameAccessPolicy((), InMemoryGameAccessAudit()),
                director_actor=GameActor("player:primary", GameActorKind.PLAYER),
            )

    def test_zero_work_budgets_are_rejected(self):
        with self.assertRaises(SimulationDirectorError):
            SimulationDirector(
                self.kernel, self.scheduler, self.events,
                max_schedules_per_cycle=0, max_events_per_cycle=0,
            )


if __name__ == "__main__":
    unittest.main()
