"""BP05 exact-final-tick Chief renewal offer scheduling tests."""
import unittest
from uuid import uuid4
from types import SimpleNamespace

from runtime.bp05_chief_term_scheduler import (
    ChiefTermRenewalOfferScheduleHandler,
    PostgresChiefTermScheduleRegistrar,
)
from runtime.bp07_retirement_scheduler import RetirementTickCoordinator
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.scheduling import (
    DueSchedule,
    InMemoryScheduleStore,
    ScheduleDefinition,
    ScheduleExecutionResult,
    TickScheduler,
)


class FakeCursor:
    def __init__(self, due_terms=None, missed=0, term_row=None, event_id=91, fail_writer=False, player_bound=False, npc_decision="renewal_accepted", relation_exists=True):
        self.due_terms = list(due_terms or [])
        self.missed = missed
        self.term_row = term_row
        self.event_id = event_id
        self.fail_writer = fail_writer
        self.player_bound = player_bound
        self.npc_decision = npc_decision
        self.relation_exists = relation_exists
        self.query = None
        self.params = None
        self.calls = []

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, query, params=None):
        self.query, self.params = query, params
        self.calls.append((query, params))
        if "to_regclass('sw_police.chief_term')" in query:
            self.result = (self.relation_exists,)
        elif "SELECT t.term_id,t.ends_at_tick_exclusive-1" in query:
            self.result = self.due_terms
        elif "SELECT count(*)" in query and "sw_police.chief_term" in query:
            self.result = (self.missed,)
        elif "SELECT t.ends_at_tick_exclusive" in query:
            self.result = self.term_row
        elif "record_chief_term_event" in query:
            if self.fail_writer:
                raise RuntimeError("writer unavailable")
            self.result = (self.event_id,)
        elif "SELECT EXISTS" in query and "sw_player.identity_binding" in query:
            self.result = (self.player_bound,)
        elif "evaluate_npc_chief_renewal" in query:
            self.result = (self.npc_decision,)
        else:
            raise AssertionError(f"Unexpected query: {query}")

    def fetchall(self):
        return self.result

    def fetchone(self):
        return self.result


class FakeConnection:
    def __init__(self, cursor):
        self.cursor_instance = cursor
        self.closed = False

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self.cursor_instance

    def close(self):
        self.closed = True


class ChiefTermSchedulerTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING, player_present=True)
        self.store = InMemoryScheduleStore()
        self.scheduler = TickScheduler(self.kernel,self.store,{})

    def test_missing_chief_schema_is_a_safe_empty_registration(self):
        cursor = FakeCursor(relation_exists=False)
        registrar = PostgresChiefTermScheduleRegistrar(
            lambda: FakeConnection(cursor), self.scheduler
        )
        report = registrar.schedule_due_terms()
        self.assertEqual((report.examined, report.scheduled, report.missed), (0, 0, 0))
        self.assertEqual(report.schedule_ids, ())

    def test_registrar_schedules_each_unresolved_term_final_tick_idempotently(self):
        term_a,term_b=uuid4(),uuid4()
        cursor=FakeCursor(due_terms=[(term_a,8),(term_b,20)],missed=1)
        connections=[]
        def connect():
            conn=FakeConnection(cursor)
            connections.append(conn)
            return conn
        registrar=PostgresChiefTermScheduleRegistrar(connect,self.scheduler)

        first=registrar.schedule_due_terms()
        second=registrar.schedule_due_terms()

        self.assertEqual(first.examined,3)
        self.assertEqual(first.scheduled,2)
        self.assertEqual(first.missed,1)
        self.assertEqual(first.schedule_ids,second.schedule_ids)
        self.assertEqual(len(self.store._rows),2)
        definition=self.store.inspect(first.schedule_ids[0])["definition"]
        self.assertEqual(definition.owner_domain,"police_chief")
        self.assertEqual(definition.subject_ref,str(term_a))
        self.assertEqual(definition.due_tick,8)
        self.assertEqual(definition.expires_at_tick,8)
        self.assertEqual(definition.priority,950)
        self.assertEqual(connections[0].closed,True)

    def test_registrar_gives_mandatory_retirement_precedence_over_renewal(self):
        term_id,person_id=uuid4(),uuid4()
        cursor=FakeCursor(due_terms=[(term_id,8,person_id)],missed=0)
        class Reader:
            def read(self, personnel_id, tick):
                self.asserted=(personnel_id,tick)
                return SimpleNamespace(
                    status="resolved",
                    projection=SimpleNamespace(thirty_fifth_anniversary_tick=9),
                )
        reader=Reader()
        registrar=PostgresChiefTermScheduleRegistrar(lambda:FakeConnection(cursor),self.scheduler,reader)
        report=registrar.schedule_due_terms()
        self.assertEqual(report.scheduled,0)
        self.assertEqual(report.schedule_ids,())
        self.assertEqual(reader.asserted,(person_id,0))

    def test_handler_records_offer_and_automatically_evaluates_unbound_npc(self):
        term_id=uuid4()
        cursor=FakeCursor(term_row=(35,None),event_id=101)
        conn=FakeConnection(cursor)
        handler=ChiefTermRenewalOfferScheduleHandler(lambda:conn)
        schedule=DueSchedule(
            schedule_id=1,owner_domain="police_chief",subject_ref=str(term_id),
            due_tick=34,interval_ticks=None,priority=950,attempt_count=1,
            claim_token=uuid4(),idempotency_key="chief-offer",
        )

        result=handler(schedule,world_tick=34)

        self.assertTrue(result.success)
        self.assertEqual(handler.last_offered_term_id,term_id)
        self.assertEqual(handler.last_event_id,101)
        self.assertEqual(handler.last_npc_decision,"renewal_accepted")
        self.assertTrue(any("evaluate_npc_chief_renewal" in query for query,_ in cursor.calls))
        self.assertTrue(any("record_chief_term_event" in query for query,_ in cursor.calls))
        writer_call=next((query,params) for query,params in cursor.calls if "record_chief_term_event" in query)
        self.assertEqual(writer_call[1][0],term_id)
        self.assertEqual(writer_call[1][1],"SWPS:BP05:CHIEF-TERM-SCHEDULER")
        self.assertEqual(writer_call[1][3],"The five-year Chief term reached its final tick; a renewal decision is now due.")

    def test_handler_leaves_player_bound_incumbent_for_player_response(self):
        term_id=uuid4()
        cursor=FakeCursor(term_row=(35,None),event_id=102,player_bound=True)
        handler=ChiefTermRenewalOfferScheduleHandler(lambda:FakeConnection(cursor))
        schedule=DueSchedule(
            schedule_id=7,owner_domain="police_chief",subject_ref=str(term_id),
            due_tick=34,interval_ticks=None,priority=950,attempt_count=1,
            claim_token=uuid4(),idempotency_key="chief-offer-player",
        )
        result=handler(schedule,world_tick=34)
        self.assertTrue(result.success)
        self.assertIsNone(handler.last_npc_decision)
        self.assertFalse(any("evaluate_npc_chief_renewal" in query for query,_ in cursor.calls))

    def test_handler_skips_a_term_already_offered_or_terminal(self):
        term_id=uuid4()
        cursor=FakeCursor(term_row=(35,"renewal_offered"))
        handler=ChiefTermRenewalOfferScheduleHandler(lambda:FakeConnection(cursor))
        schedule=DueSchedule(
            schedule_id=2,owner_domain="police_chief",subject_ref=str(term_id),
            due_tick=34,interval_ticks=None,priority=950,attempt_count=1,
            claim_token=uuid4(),idempotency_key="chief-offer-existing",
        )

        result=handler(schedule,world_tick=34)

        self.assertTrue(result.success)
        self.assertFalse(any("record_chief_term_event" in query for query,_ in cursor.calls))

    def test_handler_holds_the_same_tick_when_offer_writer_fails(self):
        term_id=uuid4()
        cursor=FakeCursor(term_row=(35,None),fail_writer=True)
        handler=ChiefTermRenewalOfferScheduleHandler(lambda:FakeConnection(cursor))
        schedule=DueSchedule(
            schedule_id=3,owner_domain="police_chief",subject_ref=str(term_id),
            due_tick=34,interval_ticks=None,priority=950,attempt_count=1,
            claim_token=uuid4(),idempotency_key="chief-offer-fail",
        )

        result=handler(schedule,world_tick=34)

        self.assertFalse(result.success)
        self.assertEqual(result.error_code,"chief_term_offer_failed")
        self.assertEqual(result.retry_after_tick,34)

    def test_rejected_npc_renewal_opens_selection_cycle_before_tick_advances(self):
        term_id=uuid4()
        opened=[]
        class CycleService:
            def open_for_current_outgoing_term(self):
                opened.append(True)
                return uuid4()
        cursor=FakeCursor(term_row=(35,None),event_id=103,npc_decision="renewal_rejected")
        handler=ChiefTermRenewalOfferScheduleHandler(lambda:FakeConnection(cursor),CycleService())
        schedule=DueSchedule(
            schedule_id=10,owner_domain="police_chief",subject_ref=str(term_id),
            due_tick=34,interval_ticks=None,priority=950,attempt_count=1,
            claim_token=uuid4(),idempotency_key="chief-offer-rejected",
        )
        result=handler(schedule,world_tick=34)
        self.assertTrue(result.success)
        self.assertEqual(opened,[])

    def test_rejected_npc_renewal_retries_cycle_open_from_terminal_event(self):
        term_id=uuid4()
        opened=[]
        class CycleService:
            def open_for_current_outgoing_term(self):
                opened.append(True)
                return uuid4()
        cursor=FakeCursor(term_row=(35,"renewal_rejected"))
        handler=ChiefTermRenewalOfferScheduleHandler(lambda:FakeConnection(cursor),CycleService())
        schedule=DueSchedule(
            schedule_id=11,owner_domain="police_chief",subject_ref=str(term_id),
            due_tick=34,interval_ticks=None,priority=950,attempt_count=2,
            claim_token=uuid4(),idempotency_key="chief-offer-rejected-retry",
        )
        result=handler(schedule,world_tick=34)
        self.assertTrue(result.success)
        self.assertEqual(opened,[])

    def test_coordinator_registers_chief_offers_before_advancing_and_dispatches_at_due_tick(self):
        calls=[]
        def handler(schedule,*,world_tick):
            calls.append((schedule.subject_ref,world_tick))
            return ScheduleExecutionResult(True)
        scheduler=TickScheduler(self.kernel,self.store,{"police_chief":handler})
        class RetirementRegistrar:
            def schedule_active_workforce(self):
                return None
        class ChiefRegistrar:
            def schedule_due_terms(self):
                scheduler.register(ScheduleDefinition(
                    "police_chief","chief-term-1",1,"chief-offer-1",expires_at_tick=1
                ))
        coordinator=RetirementTickCoordinator(
            self.kernel,scheduler,RetirementRegistrar(),
            additional_registrars=(ChiefRegistrar(),),
        )

        state=coordinator.advance_one_tick()

        self.assertEqual(state.world_tick,1)
        self.assertEqual(calls,[("chief-term-1",1)])

    def test_failed_chief_offer_holds_tick_for_same_tick_retry(self):
        calls=[]
        def handler(schedule,*,world_tick):
            calls.append(world_tick)
            if len(calls)==1:
                return ScheduleExecutionResult(False,"chief_term_offer_failed",world_tick)
            return ScheduleExecutionResult(True)
        scheduler=TickScheduler(self.kernel,self.store,{"police_chief":handler})
        class RetirementRegistrar:
            def schedule_active_workforce(self):
                return None
        class ChiefRegistrar:
            def schedule_due_terms(self):
                scheduler.register(ScheduleDefinition(
                    "police_chief","chief-term-retry",1,"chief-offer-retry",expires_at_tick=1
                ))
        coordinator=RetirementTickCoordinator(
            self.kernel,scheduler,RetirementRegistrar(),
            additional_registrars=(ChiefRegistrar(),),
        )

        with self.assertRaisesRegex(RuntimeError,"world time is held"):
            coordinator.advance_one_tick()
        self.assertEqual(self.kernel.status().world_tick,1)
        state=coordinator.advance_one_tick()
        self.assertEqual(state.world_tick,2)
        self.assertEqual(calls,[1,1])


if __name__ == "__main__":
    unittest.main()
