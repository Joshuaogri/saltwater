import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.security import PrincipalKind
from runtime.bp11_dispatch_assignment import (
    DispatchAssignmentError,
    PostgresAutomaticDispatchAssignmentService,
)


class Authorization:
    def __init__(self, *, allowed=True, active_person_id=42):
        self.allowed = allowed
        self.active_person_id = active_person_id
        self.calls = []

    def decide(self, credential, **kwargs):
        self.calls.append((credential, kwargs))
        return SimpleNamespace(allowed=self.allowed, active_person_id=self.active_person_id)


class Cursor:
    def __init__(self, *, incident=None, tick=50, units=None, crews=None, existing=None, coverage_plans=0):
        self.incident = incident or ("SWI-0000005", "ASSESSED", "traffic", 1, "LOC-INCIDENT")
        self.tick = tick
        self.units = units if units is not None else [
            ("SWPS-UNIT-PATROL", "general_patrol", "general_patrol", ["patrol"], 2, 4, "LOC-PATROL"),
            ("SWPS-UNIT-TRAFFIC", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-TRAFFIC"),
        ]
        self.crews = crews or {}
        self.existing = existing
        self.coverage_plans = coverage_plans
        self.calls = []
        self._one = None
        self._many = []

    def execute(self, query, params=None):
        self.calls.append((query, params))
        if "FROM sw_incident.incident i" in query:
            self._one = self.incident
            self._many = []
        elif "SELECT world_tick FROM sw_runtime.state" in query:
            self._one = (self.tick,)
            self._many = []
        elif "FROM sw_police.patrol_coverage_plan p" in query:
            self._one = (self.coverage_plans,)
            self._many = []
        elif "FROM sw_police.unit_deployment d" in query:
            self._one = self.existing
            self._many = []
        elif "SELECT membership_id" in query and "unit_deployment_member" in query:
            self._one = None
            self._many = self.crews.get("existing", [])
        elif "SELECT evidence FROM sw_police.dispatch_route_assessment" in query:
            self._one = ({"feasible": True, "world_tick": self.tick, "total_ticks": 1},)
            self._many = []
        elif "FROM sw_police.unit_profile u" in query:
            self._one = None
            excluded = set(params[0]) if params else set()
            self._many = [row for row in self.units if row[0] not in excluded]
        elif "bp11_dispatch_crew_candidates_at_tick" in query:
            self._one = None
            self._many = self.crews.get(params[0], [])
        elif "FROM sw_police.unit_membership m" in query:
            self._one = None
            self._many = self.crews.get(params[0], [])
        else:
            raise AssertionError(f"Unexpected SQL: {query}")

    def fetchone(self):
        return self._one

    def fetchall(self):
        return list(self._many)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class Connection:
    def __init__(self, cursor):
        self._cursor = cursor

    def cursor(self):
        return self._cursor

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class CreationService:
    def __init__(self, status="authorised"):
        self.calls = []
        self.status = status

    def create(self, credential, **command):
        self.calls.append((credential, command))
        return {
            "deployment_id": uuid4(),
            "status": self.status,
            "unit_id": command["unit_id"],
            "assigned_members": len(command["membership_ids"]),
            "event_id": 101,
        }


class RouteFeasibility:
    def __init__(self):
        self.last_route_evidence = {}

    def __call__(self, origin_ref, checkpoint_refs, *, world_tick, unit_type_code):
        self.last_route_evidence = {
            "feasible": True,
            "world_tick": world_tick,
            "total_ticks": 1,
            "origin_node_ref": origin_ref,
            "destination_node_ref": checkpoint_refs[-1],
        }
        return True


def make_service(cursor, *, allowed=True, creation=None, principal_kind=PrincipalKind.OFFICER, active_person_id=42):
    auth = Authorization(allowed=allowed, active_person_id=active_person_id)
    creation = creation or CreationService()
    service = PostgresAutomaticDispatchAssignmentService(
        lambda: Connection(cursor), auth, uuid4(), creation,
        route_feasibility=RouteFeasibility(), principal_kind=principal_kind,
    )
    return service, auth, creation


# BP11 dispatch regressions include current-tick location and multi-unit idempotency.
class PostgresAutomaticDispatchAssignmentTests(unittest.TestCase):
    def test_selects_specialist_ready_unit_and_supervised_crew(self):
        supervisor, officer = uuid4(), uuid4()
        cursor = Cursor(coverage_plans=2, crews={
            "SWPS-UNIT-TRAFFIC": [
                (supervisor, 3, "supervisory"),
                (officer, 1, "operational"),
            ],
            "SWPS-UNIT-PATROL": [
                (uuid4(), 3, "supervisory"),
                (uuid4(), 1, "operational"),
            ],
        })
        service, auth, creation = make_service(cursor)
        result = service.assign("trusted-session", 5)

        self.assertEqual(result["unit_id"], "SWPS-UNIT-TRAFFIC")
        self.assertEqual(result["coverage_impact"], {
            "active_coverage_plans_at_dispatch_tick": 2,
            "active_coverage_plans_disrupted": 0,
            "active_coverage_plans_preserved": 2,
            "selected_unit_has_active_coverage_plan": False,
        })
        self.assertEqual(result["functional_domain"], "traffic")
        self.assertEqual(creation.calls[0][0], "trusted-session")
        command = creation.calls[0][1]
        self.assertEqual(command["membership_ids"], [supervisor, officer])
        self.assertEqual(command["priority"], 1)
        self.assertEqual(command["effective_tick"], 50)
        self.assertEqual(command["idempotency_key"], "dispatch:SWI-0000005")
        self.assertEqual(auth.calls[0][1]["action"], "bp11.dispatch.create")
        self.assertTrue(any("unit_readiness" in query for query, _ in cursor.calls))
        crew_query = next(
            query for query, _ in cursor.calls
            if "FROM sw_police.unit_membership m" in query
        )
        self.assertIn("JOIN sw_police.personnel personnel", crew_query)
        self.assertIn("JOIN sw_people.person person", crew_query)
        self.assertIn("sw_player.identity_binding player_binding", crew_query)

    def test_service_principal_dispatches_without_officer_person_identity(self):
        cursor = Cursor(crews={
            "SWPS-UNIT-TRAFFIC": [(uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")],
        })
        service, auth, creation = make_service(
            cursor, principal_kind=PrincipalKind.SERVICE, active_person_id=None,
        )
        service.assign("npc-director-session", 5)
        self.assertEqual(auth.calls[0][1]["expected_principal_kind"], PrincipalKind.SERVICE)
        self.assertTrue(creation.calls)

    def test_explicit_burglary_category_uses_patrol_capability(self):
        cursor = Cursor(incident=("SWI-0000006", "ASSESSED", "burglary", 2, "LOC-INCIDENT"))
        cursor.units = [
            ("SWPS-UNIT-TRAFFIC", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-TRAFFIC"),
            ("SWPS-UNIT-PATROL", "general_patrol", "general_patrol", ["patrol"], 2, 3, "LOC-PATROL"),
        ]
        supervisor, officer = uuid4(), uuid4()
        cursor.crews = {
            "SWPS-UNIT-TRAFFIC": [
                (uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")
            ],
            "SWPS-UNIT-PATROL": [
                (supervisor, 3, "supervisory"), (officer, 1, "operational")
            ],
        }
        service, _, creation = make_service(cursor)
        result = service.assign("trusted-session", 6)
        self.assertEqual(result["unit_id"], "SWPS-UNIT-PATROL")
        self.assertEqual(creation.calls[0][1]["priority"], 2)

    def test_officer_distress_uses_only_existing_patrol_capability(self):
        cursor = Cursor(
            incident=("SWI-0000009", "ASSESSED", "officer_distress", 1, "LOC-INCIDENT")
        )
        cursor.units = [
            ("SWPS-UNIT-TRAFFIC", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-TRAFFIC"),
            ("SWPS-UNIT-PATROL", "general_patrol", "general_patrol", ["patrol"], 2, 3, "LOC-PATROL"),
        ]
        supervisor, officer = uuid4(), uuid4()
        cursor.crews = {
            "SWPS-UNIT-TRAFFIC": [
                (uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")
            ],
            "SWPS-UNIT-PATROL": [
                (supervisor, 3, "supervisory"), (officer, 1, "operational")
            ],
        }
        service, _, creation = make_service(cursor)
        result = service.assign("trusted-session", 9)
        self.assertEqual(result["unit_id"], "SWPS-UNIT-PATROL")
        self.assertEqual(creation.calls[0][1]["capability_code"], "patrol")
        self.assertEqual(creation.calls[0][1]["priority"], 1)

    def test_officer_distress_uses_last_known_location_and_preserves_low_confidence(self):
        cursor = Cursor(
            incident=(
                "SWI-0000010", "ASSESSED", "officer_distress", 1,
                "LOC-LAST-KNOWN", "low", "last_known", "road",
                "BP12:LOCATION:LAST-KNOWN",
            )
        )
        cursor.units = [
            ("SWPS-UNIT-PATROL", "general_patrol", "general_patrol", ["patrol"], 2, 3, "LOC-PATROL")
        ]
        supervisor, officer = uuid4(), uuid4()
        cursor.crews = {
            "SWPS-UNIT-PATROL": [
                (supervisor, 3, "supervisory"), (officer, 1, "operational")
            ]
        }
        service, _, creation = make_service(cursor)
        result = service.assign("trusted-session", 10)
        self.assertEqual(result["incident_location_role"], "last_known")
        self.assertEqual(result["incident_location_confidence"], "low")
        route = creation.calls[0][1]["route_evidence"]
        self.assertEqual(route["incident_location_role"], "last_known")
        self.assertEqual(route["incident_location_confidence"], "low")
        self.assertEqual(route["incident_location_source_ref"], "BP12:LOCATION:LAST-KNOWN")

    def test_unverified_distress_location_blocks_dispatch(self):
        cursor = Cursor(
            incident=(
                "SWI-0000011", "ASSESSED", "officer_distress", 1,
                "LOC-UNVERIFIED", "unverified", "primary", "raw",
                "BP12:LOCATION:UNVERIFIED",
            )
        )
        service, _, creation = make_service(cursor)
        with self.assertRaisesRegex(DispatchAssignmentError, "No available"):
            service.assign("trusted-session", 11)
        self.assertEqual(creation.calls, [])

    def test_unknown_incident_category_fails_closed(self):
        cursor = Cursor(incident=("SWI-0000008", "ASSESSED", "unmapped_category", 2, "LOC-INCIDENT"))
        service, _, creation = make_service(cursor)
        with self.assertRaisesRegex(
            DispatchAssignmentError, "no configured task capability"
        ):
            service.assign("trusted-session", 8)
        self.assertEqual(creation.calls, [])

    def test_no_eligible_unit_leaves_incident_unassigned_without_fabrication(self):
        cursor = Cursor(units=[], crews={})
        service, _, creation = make_service(cursor)

        with self.assertRaisesRegex(
            DispatchAssignmentError, "No available, staffed, supervised and equipped unit"
        ):
            service.assign("npc-director-session", 5)

        self.assertEqual(creation.calls, [])
        candidate_query = next(
            query for query, _ in cursor.calls if "FROM sw_police.unit_profile u" in query
        )
        self.assertIn("dispatch_eligible", candidate_query)
        self.assertIn("NOT EXISTS", candidate_query)

    def test_unstaffed_or_unsupervised_units_are_not_assigned(self):
        cursor = Cursor(crews={
            "SWPS-UNIT-PATROL": [
                (uuid4(), 1, "operational"), (uuid4(), 1, "operational")
            ],
            "SWPS-UNIT-TRAFFIC": [],
        })
        service, _, creation = make_service(cursor)
        with self.assertRaisesRegex(
            DispatchAssignmentError, "No available, staffed, supervised and equipped unit"
        ):
            service.assign("trusted-session", 5)
        self.assertEqual(creation.calls, [])

    def test_authorization_denial_prevents_all_database_reads(self):
        cursor = Cursor()
        service, _, creation = make_service(cursor, allowed=False)
        with self.assertRaises(PermissionError):
            service.assign("untrusted-session", 5)
        self.assertEqual(cursor.calls, [])
        self.assertEqual(creation.calls, [])

    def test_exact_replay_reuses_original_unit_and_crew_at_current_tick(self):
        supervisor, officer = uuid4(), uuid4()
        existing = (
            uuid4(), "SWPS-UNIT-PATROL", "patrol",
            "Respond to traffic incident SWI-0000005",
            2, "officer-authority:42", "BP12:SWI-0000005", 12,
        )
        cursor = Cursor(existing=existing, tick=80, crews={
            "existing": [(supervisor,), (officer,)]
        })
        service, _, creation = make_service(cursor)
        result = service.assign("trusted-session", 5)
        self.assertEqual(result["status"], "authorised")
        self.assertEqual(creation.calls[0][1]["unit_id"], "SWPS-UNIT-PATROL")
        self.assertEqual(creation.calls[0][1]["capability_code"], "patrol")
        self.assertEqual(creation.calls[0][1]["membership_ids"], [supervisor, officer])
        self.assertEqual(creation.calls[0][1]["effective_tick"], 80)
        self.assertEqual(creation.calls[0][1]["idempotency_key"], "dispatch:SWI-0000005")
        route_query = next(
            query for query, _ in cursor.calls
            if "SELECT evidence FROM sw_police.dispatch_route_assessment" in query
        )
        self.assertIn("ORDER BY effective_tick DESC,recorded_at DESC,assessment_id DESC", route_query)
        self.assertIn("LIMIT 1", route_query)


    def test_unit_without_explicit_required_capability_is_not_selected(self):
        cursor = Cursor(incident=("SWI-0000007", "ASSESSED", "vehicle_collision", 2, "LOC-INCIDENT"))
        cursor.units = [
            ("SWPS-UNIT-TRAFFIC", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-TRAFFIC"),
            ("SWPS-UNIT-PATROL", "general_patrol", "general_patrol", ["patrol"], 2, 3, "LOC-PATROL"),
        ]
        cursor.crews = {
            "SWPS-UNIT-TRAFFIC": [
                (uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")
            ],
            "SWPS-UNIT-PATROL": [
                (uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")
            ],
        }
        service, _, creation = make_service(cursor)
        with self.assertRaisesRegex(
            DispatchAssignmentError, "No available, staffed, supervised and equipped unit"
        ):
            service.assign("trusted-session", 7)
        self.assertEqual(creation.calls, [])


    def test_equal_route_candidates_use_stable_unit_id_tiebreak(self):
        cursor = Cursor()
        cursor.units = [
            ("SWPS-UNIT-TRAFFIC-Z", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-Z"),
            ("SWPS-UNIT-TRAFFIC-A", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-A"),
        ]
        crew = [(uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")]
        cursor.crews = {
            "SWPS-UNIT-TRAFFIC-Z": crew,
            "SWPS-UNIT-TRAFFIC-A": crew,
        }
        service, _, creation = make_service(cursor)

        result = service.assign("trusted-session", 5)

        self.assertEqual(result["unit_id"], "SWPS-UNIT-TRAFFIC-A")
        self.assertEqual(len(creation.calls), 1)

    def test_stale_route_evidence_blocks_dispatch(self):
        cursor = Cursor(crews={
            "SWPS-UNIT-TRAFFIC": [
                (uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")
            ],
        })
        service, _, creation = make_service(cursor)

        class StaleRoute:
            last_route_evidence = {}

            def __call__(self, origin_ref, checkpoint_refs, *, world_tick, unit_type_code):
                self.last_route_evidence = {
                    "feasible": True,
                    "world_tick": world_tick - 1,
                    "total_ticks": 1,
                    "origin_node_ref": origin_ref,
                    "destination_node_ref": checkpoint_refs[-1],
                }
                return True

        service._route_feasibility = StaleRoute()
        with self.assertRaisesRegex(
            DispatchAssignmentError, "No available, staffed, supervised and equipped unit"
        ):
            service.assign("trusted-session", 5)
        self.assertEqual(creation.calls, [])


    def test_stale_unit_location_is_excluded_at_source_query(self):
        cursor = Cursor(crews={
            "SWPS-UNIT-TRAFFIC": [
                (uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")
            ],
        })
        service, _, creation = make_service(cursor)
        service.assign("trusted-session", 5)
        unit_query = next(
            query for query, _ in cursor.calls
            if "FROM sw_police.unit_profile u" in query
        )
        self.assertIn("e.effective_tick=runtime.world_tick", unit_query)
        self.assertNotIn("e.effective_tick<=runtime.world_tick", unit_query)
        self.assertEqual(len(creation.calls), 1)



    def test_candidate_query_preserves_active_deployment_and_bp10_coverage_commitments(self):
        cursor = Cursor(crews={
            "SWPS-UNIT-TRAFFIC": [
                (uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")
            ],
        })
        service, _, creation = make_service(cursor)

        service.assign("trusted-session", 5)

        candidate_query = next(
            query for query, _ in cursor.calls if "FROM sw_police.unit_profile u" in query
        )
        self.assertIn("NOT EXISTS", candidate_query)
        self.assertIn("FROM sw_police.unit_deployment active_deployment", candidate_query)
        self.assertIn("active_deployment.status IN", candidate_query)
        self.assertIn("FROM sw_police.patrol_coverage_plan active_coverage", candidate_query)
        self.assertIn("active_coverage.plan_state='active'", candidate_query)
        self.assertIn("effective_from_tick<=runtime.world_tick", candidate_query)
        self.assertTrue(creation.calls)

    def test_multi_unit_dispatch_creates_distinct_idempotent_deployments(self):
        cursor = Cursor(coverage_plans=5)
        supervisor_a, officer_a = uuid4(), uuid4()
        supervisor_b, officer_b = uuid4(), uuid4()
        cursor.units = [
            ("SWPS-UNIT-TRAFFIC", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-TRAFFIC"),
            ("SWPS-UNIT-PATROL", "general_patrol", "general_patrol", ["traffic"], 2, 4, "LOC-PATROL"),
        ]
        cursor.crews = {
            "SWPS-UNIT-TRAFFIC": [(supervisor_a, 3, "supervisory"), (officer_a, 1, "operational")],
            "SWPS-UNIT-PATROL": [(supervisor_b, 3, "supervisory"), (officer_b, 1, "operational")],
        }
        service, _, creation = make_service(cursor)

        result = service.assign_multiple("trusted-session", 5, unit_count=2)

        self.assertEqual(result["status"], "assigned")
        self.assertEqual(result["assigned_units"], 2)
        self.assertEqual(result["coverage_impact"], {
            "active_coverage_plans_at_dispatch_tick": 5,
            "active_coverage_plans_disrupted": 0,
            "active_coverage_plans_preserved": 5,
            "selected_unit_has_active_coverage_plan": False,
        })
        self.assertEqual(
            {item["unit_id"] for item in result["assignments"]},
            {"SWPS-UNIT-TRAFFIC", "SWPS-UNIT-PATROL"},
        )
        self.assertEqual(
            [call[1]["idempotency_key"] for call in creation.calls],
            ["dispatch:SWI-0000005", "dispatch:SWI-0000005:additional:2"],
        )

    def test_multi_unit_dispatch_reports_shortfall_without_inventing_units(self):
        cursor = Cursor(units=[
            ("SWPS-UNIT-TRAFFIC", "traffic_road_policing", "traffic", ["traffic"], 2, 3, "LOC-TRAFFIC"),
        ], crews={
            "SWPS-UNIT-TRAFFIC": [(uuid4(), 3, "supervisory"), (uuid4(), 1, "operational")],
        })
        service, _, _ = make_service(cursor)

        result = service.assign_multiple("trusted-session", 5, unit_count=2)

        self.assertEqual(result["status"], "partially_assigned")
        self.assertEqual(result["assigned_units"], 1)
        self.assertIsNotNone(result["resource_shortfall"])


if __name__ == "__main__":
    unittest.main()
