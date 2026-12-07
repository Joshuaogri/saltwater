import unittest
from unittest.mock import Mock
from uuid import uuid4
from runtime.bp11_dispatch_creation import PostgresDispatchCreationService
from runtime.security import PrincipalKind

ROUTE_EVIDENCE = {
    "feasible": True, "release_id": "BP02:ROUTE:1", "graph_version": "GEO-V1",
    "policy_ref": "BP10:ROUTE-POLICY", "policy_version": "1", "mode": "vehicle",
    "origin_node_ref": "LOC-UNIT", "destination_node_ref": "LOC-INCIDENT",
    "route_edge_refs": [], "route_leg_ticks": [], "total_ticks": 0, "world_tick": 10,
}

class Auth:
    def decide(self,*a,**k):
        return Mock(allowed=True,active_person_id=42)

class Port:
    def __init__(self): self.command=None
    def create_deployment(self,**kw):
        self.command=kw
        return {"deployment_id":uuid4(),"status":"authorised","unit_id":kw["unit_id"],
                "assigned_members":len(kw["membership_ids"]),"event_id":91}

class DispatchCreationServiceTests(unittest.TestCase):
    def test_creation_requires_officer_and_passes_verified_actor(self):
        port=Port(); service=PostgresDispatchCreationService(Auth(),uuid4(),port)
        member=uuid4()
        result=service.create("session",unit_id="SWPS-UNIT-PATROL",capability_code="patrol",incident_id=5,
            membership_ids=[member],objective="Respond",priority=2,authority_ref="AUTH:1",
            source_ref="CAD:5",idempotency_key="create:5",effective_tick=10,route_evidence=ROUTE_EVIDENCE)
        self.assertEqual(result["status"],"authorised")
        self.assertEqual(port.command["actor_ref"],"officer-person:42")
        self.assertEqual(port.command["capability_code"],"patrol")

    def test_service_principal_is_attributed_to_director_not_officer(self):
        class ServiceAuth:
            def decide(self, *args, **kwargs):
                self.kwargs = kwargs
                return Mock(allowed=True, active_person_id=None)
        auth = ServiceAuth()
        port = Port()
        principal_id = uuid4()
        service = PostgresDispatchCreationService(auth, principal_id, port, principal_kind=PrincipalKind.SERVICE)
        service.create("npc-session", unit_id="SWPS-UNIT-PATROL", capability_code="patrol", incident_id=5,
            membership_ids=[uuid4()], objective="Respond", priority=2, authority_ref="NPC:AUTH",
            source_ref="CAD:5", idempotency_key="create:npc:5", effective_tick=10,
            route_evidence={"feasible": True, "total_ticks": 0, "route_edge_refs": [], "route_leg_ticks": []})
        self.assertEqual(auth.kwargs["expected_principal_kind"], PrincipalKind.SERVICE)
        self.assertEqual(port.command["actor_ref"], "npc-director:" + str(principal_id))

    def test_exact_replay_may_return_existing_non_authorised_state(self):
        class ReplayedPort(Port):
            def create_deployment(self, **kw):
                self.command=kw
                return {"deployment_id":uuid4(),"status":"issued","unit_id":kw["unit_id"],
                        "assigned_members":len(kw["membership_ids"]),"event_id":91}
        service=PostgresDispatchCreationService(Auth(),uuid4(),ReplayedPort())
        result=service.create("session",unit_id="SWPS-UNIT-PATROL",capability_code="patrol",incident_id=5,
            membership_ids=[uuid4()],objective="Respond",priority=2,authority_ref="AUTH:1",
            source_ref="CAD:5",idempotency_key="create:5",effective_tick=10)
        self.assertEqual(result["status"],"issued")

    def test_missing_or_invalid_capability_is_rejected(self):
        service=PostgresDispatchCreationService(Auth(),uuid4(),Port())
        for code in ("", "Patrol", "not a code"):
            with self.assertRaises(ValueError):
                service.create("session",unit_id="u",capability_code=code,incident_id=1,
                    membership_ids=[uuid4()],objective="Respond",priority=2,authority_ref="a",
                    source_ref="s",idempotency_key="k",effective_tick=10,route_evidence=ROUTE_EVIDENCE)

    def test_invalid_or_empty_crew_is_rejected(self):
        service=PostgresDispatchCreationService(Auth(),uuid4(),Port())
        with self.assertRaises(ValueError):
            service.create("session",unit_id="u",capability_code="patrol",incident_id=1,membership_ids=[],
                objective="Respond",priority=2,authority_ref="a",source_ref="s",
                idempotency_key="k",effective_tick=10,route_evidence=ROUTE_EVIDENCE)

if __name__=="__main__": unittest.main()
