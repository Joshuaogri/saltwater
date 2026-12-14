"""BP05 rejected-renewal succession cycle boundary scheduler tests."""
import unittest
from uuid import uuid4
from runtime.bp05_chief_succession_scheduler import (
    ChiefSuccessionCycleScheduleHandler, PostgresChiefSuccessionCycleRegistrar,
)
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.scheduling import DueSchedule, InMemoryScheduleStore, TickScheduler

class Cursor:
    def __init__(self,due=None,missed=0,relation_exists=True):
        self.due=due or []; self.missed=missed; self.relation_exists=relation_exists; self.result=None
    def __enter__(self): return self
    def __exit__(self,*_): return False
    def execute(self,q,p=None):
        if "to_regclass('sw_police.chief_term')" in q: self.result=(self.relation_exists,)
        elif "SELECT t.term_id,t.ends_at_tick_exclusive" in q: self.result=self.due
        elif "SELECT count(*)" in q: self.result=(self.missed,)
        else: raise AssertionError(q)
    def fetchall(self): return self.result
    def fetchone(self): return self.result

class Connection:
    def __init__(self,c): self.c=c
    def __enter__(self): return self
    def __exit__(self,*_): return False
    def cursor(self): return self.c
    def close(self): pass

class SuccessionBoundarySchedulerTests(unittest.TestCase):
    def setUp(self):
        self.kernel=RuntimeKernel(InMemoryRuntimeStore())
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.kernel.transition(Lifecycle.RUNNING,player_present=True)
        self.store=InMemoryScheduleStore()
        self.scheduler=TickScheduler(self.kernel,self.store,{})

    def test_missing_chief_schema_is_a_safe_empty_registration(self):
        cursor=Cursor(relation_exists=False)
        registrar=PostgresChiefSuccessionCycleRegistrar(lambda:Connection(cursor),self.scheduler)
        report=registrar.schedule_due_terms()
        self.assertEqual((report.examined,report.scheduled,report.missed),(0,0,0))
        self.assertEqual(report.schedule_ids,())

    def test_registrar_schedules_cycle_at_outgoing_term_exclusive_boundary(self):
        term=uuid4()
        cursor=Cursor([(term,9)],missed=0)
        registrar=PostgresChiefSuccessionCycleRegistrar(lambda:Connection(cursor),self.scheduler)
        first=registrar.schedule_due_terms()
        second=registrar.schedule_due_terms()
        self.assertEqual(first.scheduled,1)
        self.assertEqual(first.schedule_ids,second.schedule_ids)
        definition=self.store.inspect(first.schedule_ids[0])["definition"]
        self.assertEqual(definition.owner_domain,"police_chief_succession")
        self.assertEqual(definition.subject_ref,str(term))
        self.assertEqual(definition.due_tick,9)
        self.assertEqual(definition.priority,850)

    def test_handler_opens_cycle_only_at_boundary_tick(self):
        term=uuid4(); opened=[]
        class Service:
            def open_for_current_outgoing_term(self):
                opened.append(True); return uuid4()
        handler=ChiefSuccessionCycleScheduleHandler(Service())
        schedule=DueSchedule(
            schedule_id=1,owner_domain="police_chief_succession",subject_ref=str(term),
            due_tick=9,interval_ticks=None,priority=850,attempt_count=1,
            claim_token=uuid4(),idempotency_key="succession-cycle",
        )
        failed=handler(schedule,world_tick=8)
        self.assertFalse(failed.success)
        self.assertEqual(opened,[])
        passed=handler(schedule,world_tick=9)
        self.assertTrue(passed.success)
        self.assertEqual(opened,[True])

if __name__=="__main__": unittest.main()
