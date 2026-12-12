"""BP05 accepted Chief renewal appointment scheduler tests."""
import unittest
from types import SimpleNamespace
from uuid import uuid4
from runtime.bp05_chief_renewal_scheduler import (
    ChiefRenewalAppointmentScheduleHandler,
    PostgresChiefRenewalAppointmentRegistrar,
)
from runtime.kernel import InMemoryRuntimeStore,Lifecycle,RuntimeKernel
from runtime.scheduling import DueSchedule,InMemoryScheduleStore,TickScheduler


class Cursor:
    def __init__(self,due=None,missed=0,relation_exists=True):
        self.due=due or []
        self.missed=missed
        self.relation_exists=relation_exists
        self.result=None
        self.calls=[]
    def __enter__(self): return self
    def __exit__(self,*_): return False
    def execute(self,q,p=None):
        self.calls.append((q,p))
        if "to_regclass('sw_police.chief_term')" in q: self.result=(self.relation_exists,)
        elif "SELECT t.term_id,t.ends_at_tick_exclusive" in q: self.result=self.due
        elif "SELECT count(*)" in q: self.result=(self.missed,)
        else: raise AssertionError(q)
    def fetchall(self): return self.result
    def fetchone(self): return self.result

class Connection:
    def __init__(self,cursor): self.c=cursor
    def __enter__(self): return self
    def __exit__(self,*_): return False
    def cursor(self): return self.c
    def close(self): pass

class RenewalSchedulerTests(unittest.TestCase):
    def setUp(self):
        self.kernel=RuntimeKernel(InMemoryRuntimeStore())
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING,player_present=True)
        self.store=InMemoryScheduleStore()
        self.scheduler=TickScheduler(self.kernel,self.store,{})

    def test_missing_chief_schema_is_a_safe_empty_registration(self):
        cursor=Cursor(relation_exists=False)
        registrar=PostgresChiefRenewalAppointmentRegistrar(lambda:Connection(cursor),self.scheduler)
        report=registrar.schedule_due_terms()
        self.assertEqual((report.examined,report.scheduled,report.missed),(0,0,0))
        self.assertEqual(report.schedule_ids,())

    def test_registrar_schedules_accepted_renewal_at_exclusive_boundary(self):
        term=uuid4()
        cursor=Cursor([(term,10)],missed=1)
        registrar=PostgresChiefRenewalAppointmentRegistrar(
            lambda:Connection(cursor),self.scheduler
        )
        first=registrar.schedule_due_terms()
        second=registrar.schedule_due_terms()
        self.assertEqual(first.examined,2)
        self.assertEqual(first.scheduled,1)
        self.assertEqual(first.schedule_ids,second.schedule_ids)
        definition=self.store.inspect(first.schedule_ids[0])["definition"]
        self.assertEqual(definition.owner_domain,"police_chief_renewal")
        self.assertEqual(definition.subject_ref,str(term))
        self.assertEqual(definition.due_tick,10)
        self.assertEqual(definition.priority,900)

    def test_handler_invokes_same_incumbent_renewal_service(self):
        term=uuid4()
        calls=[]
        class Appointment:
            def renew(self,term_id):
                calls.append(term_id)
                return SimpleNamespace(event_id=77)
        handler=ChiefRenewalAppointmentScheduleHandler(Appointment())
        schedule=DueSchedule(
            schedule_id=1,owner_domain="police_chief_renewal",subject_ref=str(term),
            due_tick=10,interval_ticks=None,priority=900,attempt_count=1,
            claim_token=uuid4(),idempotency_key="renewal-appointment",
        )
        result=handler(schedule,world_tick=10)
        self.assertTrue(result.success)
        self.assertEqual(calls,[term])
        self.assertEqual(handler.last_event_id,77)

    def test_failed_renewal_appointment_holds_boundary_for_retry(self):
        class Appointment:
            def renew(self,_term_id): raise RuntimeError("not ready")
        handler=ChiefRenewalAppointmentScheduleHandler(Appointment())
        schedule=DueSchedule(
            schedule_id=2,owner_domain="police_chief_renewal",subject_ref=str(uuid4()),
            due_tick=10,interval_ticks=None,priority=900,attempt_count=1,
            claim_token=uuid4(),idempotency_key="renewal-fail",
        )
        result=handler(schedule,world_tick=10)
        self.assertFalse(result.success)
        self.assertEqual(result.error_code,"chief_renewal_appointment_failed")
        self.assertEqual(result.retry_after_tick,10)

if __name__=="__main__": unittest.main()
