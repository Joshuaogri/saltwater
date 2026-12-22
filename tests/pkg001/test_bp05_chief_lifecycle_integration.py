"""Integrated BP05 player/NPC renewal and succession boundary routing tests."""
import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp05_chief_renewal_scheduler import (
    ChiefRenewalAppointmentScheduleHandler,
    PostgresChiefRenewalAppointmentRegistrar,
)
from runtime.bp05_chief_succession_scheduler import (
    ChiefSuccessionCycleScheduleHandler,
    PostgresChiefSuccessionCycleRegistrar,
)
from runtime.bp07_retirement_scheduler import RetirementTickCoordinator
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.scheduling import ScheduleDefinition, ScheduleExecutionResult, InMemoryScheduleStore, TickScheduler


class LifecycleLedger:
    def __init__(self):
        self.accepted_term = None
        self.rejected_term = None
        self.successor_created = False


class LifecycleCursor:
    def __init__(self, ledger, scheduler):
        self.ledger=ledger
        self.scheduler=scheduler
        self.result=None

    def __enter__(self): return self
    def __exit__(self,*_): return False

    def execute(self,query,params=None):
        tick=self.scheduler.kernel.status().world_tick
        if "SELECT count(*)" in query:
            if "renewal_accepted" in query:
                item=self.ledger.accepted_term
            elif "renewal_rejected" in query:
                item=self.ledger.rejected_term
            else:
                raise AssertionError(query)
            self.result=(0 if item is None or item[1]>=tick or self.ledger.successor_created else 0,)
            return
        if "renewal_accepted" in query:
            item=self.ledger.accepted_term
        elif "renewal_rejected" in query:
            item=self.ledger.rejected_term
        else:
            raise AssertionError(query)
        self.result=[] if item is None or item[1]<tick or self.ledger.successor_created else [item]

    def fetchall(self): return self.result
    def fetchone(self): return self.result


class LifecycleConnection:
    def __init__(self,ledger,scheduler):
        self.cursor_value=LifecycleCursor(ledger,scheduler)
    def __enter__(self): return self
    def __exit__(self,*_): return False
    def cursor(self): return self.cursor_value
    def close(self): pass


class LifecycleDecisionHandler:
    def __init__(self,ledger,decision,term_id):
        self.ledger=ledger
        self.decision=decision
        self.term_id=term_id
    def __call__(self,schedule,*,world_tick):
        if world_tick!=0: return ScheduleExecutionResult(False,"decision_tick_mismatch",world_tick)
        if self.decision=="accept": self.ledger.accepted_term=(self.term_id,1)
        else: self.ledger.rejected_term=(self.term_id,1)
        return ScheduleExecutionResult(True)


class LifecycleAppointmentService:
    def __init__(self,kernel,ledger):
        self.kernel=kernel
        self.ledger=ledger
        self.calls=[]
    def renew(self,term_id):
        self.calls.append((term_id,self.kernel.status().world_tick))
        self.ledger.successor_created=True
        return SimpleNamespace(event_id=101)


class LifecycleCycleService:
    def __init__(self,kernel,ledger):
        self.kernel=kernel
        self.ledger=ledger
        self.calls=[]
    def open_for_current_outgoing_term(self):
        self.calls.append(self.kernel.status().world_tick)
        self.ledger.successor_created=True
        return uuid4()


class EmptyRetirementRegistrar:
    def schedule_active_workforce(self): return None


class ChiefLifecycleIntegrationTests(unittest.TestCase):
    def build(self,decision,source):
        kernel=RuntimeKernel(InMemoryRuntimeStore())
        kernel.transition(Lifecycle.READY)
        kernel.close_bootstrap()
        kernel.transition(Lifecycle.RUNNING,player_present=True)
        schedule_store=InMemoryScheduleStore()
        ledger=LifecycleLedger()
        scheduler=TickScheduler(kernel,schedule_store,{})
        term_id=uuid4()
        appointment=LifecycleAppointmentService(kernel,ledger)
        cycle=LifecycleCycleService(kernel,ledger)
        connect=lambda:LifecycleConnection(ledger,scheduler)
        accepted_registrar=PostgresChiefRenewalAppointmentRegistrar(connect,scheduler)
        rejected_registrar=PostgresChiefSuccessionCycleRegistrar(connect,scheduler)
        scheduler.handlers["police_chief_renewal"]=ChiefRenewalAppointmentScheduleHandler(appointment)
        scheduler.handlers["police_chief_succession"]=ChiefSuccessionCycleScheduleHandler(cycle)
        if source=="npc":
            scheduler.handlers["police_chief"]=LifecycleDecisionHandler(ledger,decision,term_id)
            scheduler.register(ScheduleDefinition(
                owner_domain="police_chief",subject_ref=str(term_id),due_tick=0,
                idempotency_key=f"bp05-integration-decision:{term_id}",priority=950,
            ))
        elif decision=="accept":
            ledger.accepted_term=(term_id,1)
        else:
            ledger.rejected_term=(term_id,1)
        coordinator=RetirementTickCoordinator(
            kernel,scheduler,EmptyRetirementRegistrar(),
            additional_registrars=(accepted_registrar,rejected_registrar),
        )
        return coordinator,kernel,ledger,appointment,cycle,term_id

    def test_player_acceptance_creates_next_term_at_vacant_boundary(self):
        coordinator,kernel,ledger,appointment,cycle,term=self.build("accept","player")
        coordinator.advance_one_tick()
        self.assertEqual(kernel.status().world_tick,1)
        self.assertEqual(appointment.calls,[(term,1)])
        self.assertEqual(cycle.calls,[])
        self.assertTrue(ledger.successor_created)

    def test_npc_acceptance_created_during_final_tick_dispatch_is_scheduled_before_advance(self):
        coordinator,kernel,ledger,appointment,cycle,term=self.build("accept","npc")
        coordinator.advance_one_tick()
        self.assertEqual(kernel.status().world_tick,1)
        self.assertEqual(appointment.calls,[(term,1)])
        self.assertEqual(cycle.calls,[])
        self.assertTrue(ledger.successor_created)

    def test_player_rejection_opens_succession_only_after_post_vacates(self):
        coordinator,kernel,ledger,appointment,cycle,term=self.build("reject","player")
        coordinator.advance_one_tick()
        self.assertEqual(kernel.status().world_tick,1)
        self.assertEqual(appointment.calls,[])
        self.assertEqual(cycle.calls,[1])
        self.assertTrue(ledger.successor_created)

    def test_npc_rejection_created_during_final_tick_dispatch_opens_cycle_at_boundary(self):
        coordinator,kernel,ledger,appointment,cycle,term=self.build("reject","npc")
        coordinator.advance_one_tick()
        self.assertEqual(kernel.status().world_tick,1)
        self.assertEqual(appointment.calls,[])
        self.assertEqual(cycle.calls,[1])
        self.assertTrue(ledger.successor_created)


if __name__=="__main__":
    unittest.main()
