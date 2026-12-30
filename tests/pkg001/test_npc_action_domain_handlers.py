import unittest
from uuid import NAMESPACE_URL, uuid4, uuid5

from runtime.event_engine import HandlerReceipt
from runtime.npc_action_domain_handlers import (
    NPCActionExtensionRouter, PostgresNPCActionPolicePatrolHandler,
    PostgresNPCActionPoliceResponseHandler,
)
from runtime.npc_action_extension_catalogue import NPC_ACTION_EXTENSIONS, POLICE_PATROL_ACTIVITY_TYPES
from runtime.npc_action_supervisor import NPCActionSubject


class FakeCursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.statements = []
    def execute(self, sql, params=()):
        self.statements.append((sql, params))
    def fetchone(self):
        return self.rows.pop(0) if self.rows else None
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False


class FakeConnection:
    def __init__(self, rows):
        self.cursor_obj = FakeCursor(rows)
    def cursor(self):
        return self.cursor_obj
    def __enter__(self, *args):
        return self
    def __exit__(self, *args):
        return False


class HandlerStub:
    outcome_handler = "saltwater_police_response_outcome"
    def __init__(self):
        self.checks = []
        self.executions = []
    def check(self, subject, tick, requirement):
        self.checks.append((subject.npc_ref, tick, requirement))
        return True
    def execute(self, npc_ref, action, tick):
        self.executions.append((npc_ref, action.action_id, tick))
        return HandlerReceipt(True, outcome_ref=f"stub:{action.action_id}")


class NPCActionExtensionDomainHandlerTests(unittest.TestCase):
    def test_router_fails_closed_for_unregistered_domains_and_caches_per_tick(self):
        handler = HandlerStub()
        router = NPCActionExtensionRouter({"police_patrol": handler})
        subject = NPCActionSubject("person:12", "police_officer")
        req = "authorised_police_patrol_task_available"
        self.assertTrue(router.check(subject, 1, req))
        self.assertTrue(router.check(subject, 1, req))
        self.assertEqual(len(handler.checks), 1)
        self.assertFalse(router.check(subject, 1, "authorised_healthcare_task_available"))
        self.assertTrue(router.check(subject, 2, req))
        self.assertEqual(len(handler.checks), 2)

    def test_router_delegates_only_to_the_matching_domain_owner(self):
        handler = HandlerStub()
        router = NPCActionExtensionRouter({"police_response": handler})
        action = next(x for x in NPC_ACTION_EXTENSIONS
                      if x.domain == "police_response" and x.base_action == "Acknowledge a dispatched incident")
        result = router.execute("person:12", action, 3)
        self.assertTrue(result.success)
        self.assertEqual(handler.executions, [("person:12", action.action_id, 3)])

    def test_shared_game_handler_executes_directed_patrol_action(self):
        handler = HandlerStub()
        handler.outcome_handler = "saltwater_police_patrol_outcome"
        router = NPCActionExtensionRouter({"police_patrol": handler})
        action = next(x for x in NPC_ACTION_EXTENSIONS
                      if x.domain == "police_patrol"
                      and x.base_action == "Conduct a directed patrol")
        self.assertEqual(action.runtime_status, "implemented")
        result = router.execute("person:12", action, 3)
        self.assertTrue(result.success)
        self.assertEqual(handler.executions, [("person:12", action.action_id, 3)])

    def test_civilian_daily_life_action_fails_closed_without_owner_handler(self):
        action = next(
            item for item in NPC_ACTION_EXTENSIONS
            if item.domain == "healthcare"
        )
        self.assertEqual(action.runtime_status, "not_implemented")
        router = NPCActionExtensionRouter({})
        subject = NPCActionSubject("person:42", "resident")
        self.assertFalse(
            router.check(subject, 12, "authorised_healthcare_task_available")
        )
        receipt = router.execute("person:42", action, 12)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "npc_action_domain_unavailable")

    def test_unimplemented_civilian_action_cannot_be_enabled_by_a_stub_handler(self):
        class HealthcareStub(HandlerStub):
            outcome_handler = "saltwater_healthcare_outcome"

        handler = HealthcareStub()
        router = NPCActionExtensionRouter({"healthcare": handler})
        action = next(
            item for item in NPC_ACTION_EXTENSIONS
            if item.domain == "healthcare"
        )
        self.assertEqual(action.runtime_status, "not_implemented")
        receipt = router.execute("person:42", action, 12)
        self.assertFalse(receipt.success)
        self.assertEqual(receipt.error_code, "npc_action_handler_contract_mismatch")
        self.assertEqual(handler.executions, [])

    def test_police_response_handler_acknowledges_an_issued_bp11_deployment(self):
        deployment_id = uuid4()
        connections = [
            FakeConnection([
                (True,),
                (deployment_id, uuid4(), "location:7", "authority:8", 45, 12, True, True,
                 "general_patrol", ("patrol",)),
            ]),
            FakeConnection([
                (True,),
                (deployment_id, uuid4(), "location:7", "authority:8", 45, 12, True, True,
                 "general_patrol", ("patrol",)),
            ]),
        ]
        class Lifecycle:
            def __init__(self):
                self.calls = []
            def transition(self, credential, deployment_id, **kwargs):
                self.calls.append((credential, deployment_id, kwargs))
                return {"deployment_id": deployment_id, "status": "acknowledged", "event_id": 902}
        lifecycle = Lifecycle()
        authorised = []
        handler = PostgresNPCActionPoliceResponseHandler(
            lambda: connections.pop(0),
            lambda action, resource, purpose: authorised.append((action, resource, purpose)) or True,
            lambda: lifecycle, lambda: "bp36:npc-director-credential",
        )
        subject = NPCActionSubject("person:12", "police_officer")
        self.assertTrue(handler.check(subject, 5, "authorised_police_response_task_available"))
        self.assertTrue(handler.check(subject, 5, "action:police_response:Acknowledge a dispatched incident"))
        action = next(x for x in NPC_ACTION_EXTENSIONS
                      if x.domain == "police_response"
                      and x.base_action == "Acknowledge a dispatched incident")
        receipt = handler.execute("person:12", action, 5)
        self.assertTrue(receipt.success)
        self.assertEqual(lifecycle.calls[0][0], "bp36:npc-director-credential")
        self.assertEqual(lifecycle.calls[0][1], deployment_id)
        self.assertEqual(lifecycle.calls[0][2]["command"], "acknowledge")
        self.assertEqual(lifecycle.calls[0][2]["expected_status"], "issued")
        self.assertIn(("npc.act", "npc/simulation/dispatch_execute", "simulation_cycle"), authorised)

    def test_police_response_handler_mobilises_an_acknowledged_deployment(self):
        deployment_id = uuid4()
        connections = [
            FakeConnection([
                (True,),
                (deployment_id, uuid4(), "location:7", "authority:8", 45, 12, True, True,
                 "general_patrol", ("patrol",)),
            ]),
            FakeConnection([
                (True,),
                (deployment_id, uuid4(), "location:7", "authority:8", 45, 12, True, True,
                 "general_patrol", ("patrol",)),
            ]),
        ]
        class Lifecycle:
            def __init__(self): self.calls = []
            def transition(self, credential, deployment_id, **kwargs):
                self.calls.append((credential, deployment_id, kwargs))
                return {"deployment_id": deployment_id, "status": "mobilising", "event_id": 903}
        lifecycle = Lifecycle()
        handler = PostgresNPCActionPoliceResponseHandler(
            lambda: connections.pop(0),
            lambda action, resource, purpose: True,
            lambda: lifecycle, lambda: "bp36:npc-director-credential",
        )
        subject = NPCActionSubject("person:12", "police_officer")
        action = next(x for x in NPC_ACTION_EXTENSIONS
                      if x.domain == "police_response"
                      and x.base_action == "Update dispatch on progress")
        self.assertEqual(action.runtime_status, "implemented")
        self.assertTrue(handler.check(subject, 5,
            "action:police_response:Update dispatch on progress"))
        receipt = handler.execute("person:12", action, 5)
        self.assertTrue(receipt.success)
        self.assertEqual(lifecycle.calls[0][2]["command"], "mobilise")
        self.assertEqual(lifecycle.calls[0][2]["expected_status"], "acknowledged")

    def test_police_patrol_handler_checks_only_supported_action_families(self):
        rows = [
            (True,),
            (uuid4(), uuid4(), "location:7", "authority:8", 45, 12, True, True,
             "general_patrol", ("patrol",)),
        ]
        conn = FakeConnection(rows)
        authorised = []
        handler = PostgresNPCActionPolicePatrolHandler(
            lambda: conn,
            lambda action, resource, purpose: authorised.append((action, resource, purpose)) or True,
        )
        subject = NPCActionSubject("person:12", "police_officer")
        self.assertTrue(handler.check(subject, 5, "authorised_police_patrol_task_available"))
        self.assertTrue(handler.check(subject, 5, "action:police_patrol:Conduct a directed patrol"))
        self.assertTrue(handler.check(subject, 5, "action:police_patrol:Respond to a priority call"))
        self.assertTrue(handler.check(subject, 5, "action:police_patrol:Review a patrol handover"))
        self.assertEqual(set(handler.ACTIVITY_TYPES), set(POLICE_PATROL_ACTIVITY_TYPES))
        self.assertIn(("npc.act", "npc/simulation/patrol_input", "simulation_cycle"), authorised)

    def test_police_patrol_executor_starts_bp10_activity_through_canonical_writer(self):
        deployment_id, unit_id = uuid4(), uuid4()
        action = next(x for x in NPC_ACTION_EXTENSIONS
                      if x.domain == "police_patrol" and x.base_action == "Conduct a directed patrol")
        expected_activity_id = uuid5(NAMESPACE_URL, f"npcact-{action.action_id}-12-5")
        conn = FakeConnection([
            (True,),
            (deployment_id, unit_id, "location:7", "authority:8", 45, 12, True, True,
             "general_patrol", ("patrol",)),
            (expected_activity_id, "en_route", 901),
        ])
        authorised = []
        handler = PostgresNPCActionPolicePatrolHandler(
            lambda: conn,
            lambda action, resource, purpose: authorised.append((action, resource, purpose)) or True,
        )
        receipt = handler.execute("person:12", action, 5)
        self.assertTrue(receipt.success)
        self.assertTrue(receipt.outcome_ref.startswith("bp10-field-activity:"))
        writer = conn.cursor_obj.statements[-1]
        self.assertIn("sw_police.start_field_activity", writer[0])
        self.assertEqual(writer[1][1], deployment_id)
        self.assertEqual(writer[1][2], "directed_patrol")
        self.assertEqual(writer[1][3], "officer-person:12")
        self.assertIn(("npc.act", "npc/simulation/patrol_execute", "simulation_cycle"), authorised)


if __name__ == "__main__":
    unittest.main()


def test_all_ten_patrol_action_families_have_real_bp10_activity_types():
    assert len(POLICE_PATROL_ACTIVITY_TYPES) == 10
    assert set(POLICE_PATROL_ACTIVITY_TYPES.values()) <= {
        "incident_response", "general_patrol", "directed_patrol", "public_contact",
        "welfare_check", "assistance",
    }
    active = [item for item in NPC_ACTION_EXTENSIONS
              if item.domain == "police_patrol" and item.runtime_status == "implemented"]
    assert len(active) == 100
    assert {item.base_action for item in active} == set(POLICE_PATROL_ACTIVITY_TYPES)
