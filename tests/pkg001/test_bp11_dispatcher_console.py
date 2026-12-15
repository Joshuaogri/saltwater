import unittest
from uuid import uuid4

from runtime.bp11_dispatcher_console import PostgresDispatcherConsole


class Board:
    def snapshot(self, credential, *, incident_limit=25):
        return {
            "incidents": [{"incident_ref": "SWINC-1", "priority": 1,
                           "severity_code": "high", "status": "OPEN"}],
            "dispatchable_unit_profiles": [{"unit_id": "SWPS-UNIT-PATROL",
                "official_name": "Patrol", "dispatch_eligible": True,
                "readiness_reason": "ready"}],
            "eligible_unit_count": 1,
            "field_activities": [{"unit_id": "SWPS-UNIT-PATROL", "status": "on_scene", "activity_type": "incident_response"}],
        }


class Lifecycle:
    def __init__(self):
        self.args = None
    def transition(self, credential, deployment_id, **kwargs):
        self.args = (credential, deployment_id, kwargs)
        return {"status": "acknowledged"}


class FieldActivityService:
    def __init__(self):
        self.calls = []
    def start(self, credential, **command):
        self.calls.append(("start", credential, command))
        return {"status": "en_route"}
    def arrive(self, credential, **command):
        self.calls.append(("arrive", credential, command))
        return {"status": "on_scene"}
    def complete(self, credential, **command):
        self.calls.append(("complete", credential, command))
        return {"status": "completed"}
    def record_movement(self, credential, **command):
        self.calls.append(("movement", credential, command))
        return {"sequence_no": 1}
    def record_observation(self, credential, **command):
        self.calls.append(("observation", credential, command))
        return {"observation_type": command["observation_type"]}
    def record_attendance(self, credential, **command):
        self.calls.append(("attendance", credential, command))
        return {"attendance_status": command["attendance_status"]}


class BP11DispatcherConsoleTests(unittest.TestCase):
    def test_snapshot_adds_simulation_tick_status_age_for_dispatcher(self):
        activity_id = uuid4()
        class FreshBoard(Board):
            def snapshot(self, credential, *, incident_limit=25):
                result = super().snapshot(credential, incident_limit=incident_limit)
                result["field_activities"] = [{
                    "field_activity_id": activity_id, "unit_id": "UNIT-01",
                    "activity_type": "incident_response", "status": "on_scene",
                    "started_tick": 20, "arrived_tick": 27,
                }]
                return result
        console = PostgresDispatcherConsole(
            FreshBoard(), Lifecycle(), "trusted-session", tick_reader=lambda: 35,
        )
        snapshot = console.snapshot()
        activity = snapshot["field_activities"][0]
        self.assertEqual(snapshot["simulation_tick"], 35)
        self.assertEqual(activity["status_effective_tick"], 27)
        self.assertEqual(activity["status_age_ticks"], 8)
        rendered = console.render(snapshot)
        self.assertIn("age 8 simulation ticks", rendered)
        self.assertIn("last update tick 27", rendered)

    def test_snapshot_uses_pause_tick_for_paused_activity_age(self):
        class PausedBoard(Board):
            def snapshot(self, credential, *, incident_limit=25):
                result = super().snapshot(credential, incident_limit=incident_limit)
                result["field_activities"] = [{
                    "field_activity_id": uuid4(), "unit_id": "UNIT-01",
                    "activity_type": "general_patrol", "status": "paused",
                    "started_tick": 20, "arrived_tick": None, "paused_tick": 31,
                }]
                return result
        console = PostgresDispatcherConsole(
            PausedBoard(), Lifecycle(), "trusted-session", tick_reader=lambda: 35,
        )
        activity = console.snapshot()["field_activities"][0]
        self.assertEqual(activity["status_effective_tick"], 31)
        self.assertEqual(activity["status_age_ticks"], 4)

    def test_snapshot_rejects_future_field_activity_status_tick(self):
        class FutureBoard(Board):
            def snapshot(self, credential, *, incident_limit=25):
                result = super().snapshot(credential, incident_limit=incident_limit)
                result["field_activities"] = [{
                    "field_activity_id": uuid4(), "unit_id": "UNIT-01",
                    "activity_type": "incident_response", "status": "en_route",
                    "started_tick": 36, "arrived_tick": None,
                }]
                return result
        console = PostgresDispatcherConsole(
            FutureBoard(), Lifecycle(), "trusted-session", tick_reader=lambda: 35,
        )
        with self.assertRaises(Exception):
            console.snapshot()

    def test_snapshot_uses_trusted_credential_and_renders_queue(self):
        console = PostgresDispatcherConsole(Board(), Lifecycle(), "trusted-session")
        snapshot = console.snapshot()
        rendered = console.render(snapshot)
        self.assertIn("SWINC-1", rendered)
        self.assertIn("SWPS-UNIT-PATROL", rendered)
        self.assertIn("ELIGIBLE", rendered)
        self.assertIn("commitment unknown", rendered)
        self.assertIn("CURRENT FIELD ACTIVITIES", rendered)
        self.assertIn("on_scene", rendered)

    def test_render_shows_unit_commitment_state(self):
        rendered = PostgresDispatcherConsole.render({
            "incidents": [],
            "dispatchable_unit_profiles": [{
                "unit_id": "UNIT-01", "official_name": "Patrol",
                "dispatch_eligible": False, "commitment_state": "committed",
                "active_deployment_count": 1,
                "active_deployment_refs": ["DEPLOYMENT-1"],
                "readiness_reason": "already assigned",
            }],
            "field_activities": [],
        })
        self.assertIn("commitment committed", rendered)
        self.assertIn("open deployments 1", rendered)
        self.assertIn("deployment refs DEPLOYMENT-1", rendered)

    def test_transition_delegates_without_exposing_credential_to_command(self):
        lifecycle = Lifecycle()
        console = PostgresDispatcherConsole(Board(), lifecycle, "trusted-session")
        deployment_id = uuid4()
        result = console.transition(
            deployment_id, command="acknowledge", expected_status="issued",
            reason="Radio acknowledgement", source_ref="CAD:1",
            idempotency_key="ack:1", effective_tick=4,
        )
        self.assertEqual(result["status"], "acknowledged")
        self.assertEqual(lifecycle.args[0], "trusted-session")
        self.assertEqual(lifecycle.args[1], deployment_id)

    def test_player_assignment_command_uses_authorised_automatic_dispatch_service(self):
        class AssignmentService:
            def __init__(self): self.calls = []
            def assign(self, credential, incident_id):
                self.calls.append((credential, incident_id))
                return {
                    "incident_ref": "SWI-0000005", "unit_id": "SWPS-UNIT-PATROL",
                    "deployment_id": uuid4(), "status": "authorised",
                }
        assignment = AssignmentService()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            assignment_service=assignment,
        )
        result = console.execute(("assign", "5"))
        self.assertIn("SWI-0000005", result)
        self.assertIn("SWPS-UNIT-PATROL", result)
        self.assertEqual(assignment.calls, [("trusted-session", 5)])

    def test_multi_unit_assignment_command_reports_distinct_units_and_shortfall(self):
        class AssignmentService:
            def assign(self, credential, incident_id):
                raise AssertionError("single-unit path must not be used")
            def assign_multiple(self, credential, incident_id, *, unit_count):
                self.call = (credential, incident_id, unit_count)
                return {
                    "status": "partially_assigned",
                    "requested_units": 3,
                    "assigned_units": 2,
                    "assignments": [{"unit_id": "UNIT-A"}, {"unit_id": "UNIT-B"}],
                    "resource_shortfall": "No third eligible unit is available.",
                }
        assignment = AssignmentService()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session", assignment_service=assignment,
        )

        result = console.execute(("assign_multiple", "5", "3"))

        self.assertIn("2/3 distinct units", result)
        self.assertIn("UNIT-A, UNIT-B", result)
        self.assertIn("No third eligible unit", result)
        self.assertEqual(assignment.call, ("trusted-session", 5, 3))

    def test_durable_lifecycle_command_uses_database_tick_and_expected_state(self):
        class DeploymentPort:
            def get_deployment(self, deployment_id):
                return {"deployment_id": deployment_id, "status": "authorised"}
        lifecycle = Lifecycle()
        console = PostgresDispatcherConsole(
            Board(), lifecycle, "trusted-session",
            deployment_port=DeploymentPort(), tick_reader=lambda: 77,
        )
        deployment_id = uuid4()
        result = console.execute(("issue", str(deployment_id)))
        self.assertIn("acknowledged", result)
        self.assertEqual(lifecycle.args[0], "trusted-session")
        self.assertEqual(lifecycle.args[1], deployment_id)
        self.assertEqual(lifecycle.args[2]["command"], "issue")
        self.assertEqual(lifecycle.args[2]["expected_status"], "authorised")
        self.assertEqual(lifecycle.args[2]["effective_tick"], 77)

    def test_field_activity_commands_use_trusted_credential_and_service(self):
        service = FieldActivityService()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_service=service,
        )
        activity_id = uuid4()
        start = console.start_field_activity(field_activity_id=activity_id)
        arrival = console.record_field_activity_arrival(field_activity_id=activity_id)
        completion = console.complete_field_activity(field_activity_id=activity_id)
        self.assertEqual(start["status"], "en_route")
        self.assertEqual(arrival["status"], "on_scene")
        self.assertEqual(completion["status"], "completed")
        self.assertEqual([call[0] for call in service.calls],
                         ["start", "arrive", "complete"])
        self.assertTrue(all(call[1] == "trusted-session" for call in service.calls))

    def test_movement_command_uses_trusted_credential(self):
        service = FieldActivityService()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_service=service,
        )
        result = console.record_field_activity_movement(
            field_activity_id=uuid4(), from_location_ref="SWGEO:STATION",
            to_location_ref="SWGEO:CHECKPOINT-1", reason="Movement",
            source_ref="CAD:1", idempotency_key="movement:1", effective_tick=5,
        )
        self.assertEqual(result["sequence_no"], 1)
        self.assertEqual(service.calls[-1][0], "movement")
        self.assertEqual(service.calls[-1][1], "trusted-session")

    def test_observation_command_uses_trusted_credential(self):
        service = FieldActivityService()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_service=service,
        )
        result = console.record_field_activity_observation(
            observation_id=uuid4(), field_activity_id=uuid4(),
            observation_type="road_hazard",
            description="Damaged traffic signal",
            reason="Record road safety hazard", source_ref="patrol:1",
            idempotency_key="observation:1", effective_tick=5,
        )
        self.assertEqual(result["observation_type"], "road_hazard")
        self.assertEqual(service.calls[-1][0], "observation")
        self.assertEqual(service.calls[-1][1], "trusted-session")

    def test_attendance_command_uses_trusted_credential(self):
        service = FieldActivityService()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_service=service,
        )
        result = console.record_field_activity_attendance(
            field_activity_id=uuid4(), membership_id=uuid4(),
            attendance_status="present", reason="Crew check-in",
            source_ref="CAD:1", idempotency_key="attendance:1",
            effective_tick=5,
        )
        self.assertEqual(result["attendance_status"], "present")
        self.assertEqual(service.calls[-1][0], "attendance")
        self.assertEqual(service.calls[-1][1], "trusted-session")

    def test_field_activity_commands_fail_closed_when_not_composed(self):
        console = PostgresDispatcherConsole(Board(), Lifecycle(), "trusted-session")
        with self.assertRaises(Exception):
            console.start_field_activity(field_activity_id=uuid4())

    def test_render_rejects_incomplete_snapshot(self):
        with self.assertRaises(Exception):
            PostgresDispatcherConsole.render({"incidents": []})



    def test_observation_history_uses_trusted_credential_and_activity_identity(self):
        class ObservationReader:
            def __init__(self): self.calls = []
            def read_history(self, credential, activity_id, *, limit=50):
                self.calls.append((credential, activity_id, limit))
                return [{"observation_type": "road_hazard"}]
        reader = ObservationReader()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_observation_reader=reader,
        )
        activity_id = uuid4()
        result = console.read_field_activity_observations(activity_id, limit=12)
        self.assertEqual(result[0]["observation_type"], "road_hazard")
        self.assertEqual(reader.calls, [("trusted-session", activity_id, 12)])


    def test_patrol_review_combines_authorised_current_state_and_histories(self):
        activity_id = uuid4()
        class CurrentReader:
            def read_current(self, credential, *, limit=50):
                self.call = (credential, limit)
                return [{"field_activity_id": activity_id, "status": "on_scene"}]
            def read_one(self, credential, requested_id):
                self.call_one = (credential, requested_id)
                return {"field_activity_id": requested_id, "status": "on_scene"}
            def read_one(self, credential, requested_id):
                self.call_one = (credential, requested_id)
                return {"field_activity_id": requested_id, "status": "on_scene"}
        class HistoryReader:
            def __init__(self, row): self.row = row; self.calls = []
            def read_history(self, credential, requested_id, *, limit=50):
                self.calls.append((credential, requested_id, limit))
                return [dict(self.row, field_activity_id=requested_id)]
        current = CurrentReader()
        movement = HistoryReader({"sequence_no": 1})
        observations = HistoryReader({"observation_type": "road_hazard"})
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_reader=current,
            field_activity_movement_reader=movement,
            field_activity_observation_reader=observations,
        )
        review = console.review_field_activity(activity_id, history_limit=15)
        self.assertEqual(review["review_state"], "active")
        self.assertEqual(review["activity"]["status"], "on_scene")
        self.assertEqual(review["movement_history"][0]["sequence_no"], 1)
        self.assertEqual(review["observations"][0]["observation_type"], "road_hazard")
        self.assertEqual(current.call_one, ("trusted-session", activity_id))
        self.assertEqual(movement.calls, [("trusted-session", activity_id, 15)])
        self.assertEqual(observations.calls, [("trusted-session", activity_id, 15)])

    def test_patrol_review_rejects_activity_not_on_authorised_active_board(self):
        activity_id = uuid4()
        class CurrentReader:
            def read_current(self, credential, *, limit=50): return []
            def read_one(self, credential, requested_id): return None
            def read_one(self, credential, requested_id): return None
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_reader=CurrentReader(),
        )
        with self.assertRaises(Exception):
            console.review_field_activity(activity_id)


    def test_field_activity_review_renderer_displays_redacted_patrol_timeline(self):
        activity_id = uuid4()
        rendered = PostgresDispatcherConsole.render_field_activity_review({
            "review_state": "completed",
            "activity": {
                "field_activity_id": activity_id, "unit_id": "UNIT-01",
                "activity_type": "directed_patrol", "status": "completed",
                "started_tick": 10, "arrived_tick": 14, "completed_tick": 18,
            },
            "movement_history": [{
                "sequence_no": 1, "from_location_ref": "SWGEO:STATION",
                "to_location_ref": "SWGEO:MARKET", "effective_tick": 12,
            }],
            "observations": [{
                "observation_type": "road_hazard",
                "description": "Damaged traffic signal",
                "location_ref": "SWGEO:MARKET", "observed_tick": 13,
            }],
        })
        self.assertIn(str(activity_id), rendered)
        self.assertIn("SWGEO:STATION -> SWGEO:MARKET", rendered)
        self.assertIn("Damaged traffic signal", rendered)
        self.assertIn("SALTWATER FIELD ACTIVITY REVIEW", rendered)
        self.assertIn("Completion tick: 18", rendered)
        self.assertIn("Completion tick: 18", rendered)

    def test_field_activity_review_renderer_rejects_incomplete_review(self):
        with self.assertRaises(Exception):
            PostgresDispatcherConsole.render_field_activity_review({"review_state": "completed"})

    def test_patrol_review_can_retrieve_completed_activity(self):
        activity_id = uuid4()
        class ActivityReader:
            def read_current(self, credential, *, limit=50): return []
            def read_one(self, credential, requested_id):
                return {"field_activity_id": requested_id, "status": "completed"}
        class HistoryReader:
            def read_history(self, credential, requested_id, *, limit=50):
                return [{"field_activity_id": requested_id}]
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_reader=ActivityReader(),
            field_activity_movement_reader=HistoryReader(),
            field_activity_observation_reader=HistoryReader(),
        )
        review = console.review_field_activity(activity_id)
        self.assertEqual(review["review_state"], "completed")
        self.assertEqual(review["activity"]["status"], "completed")

    def test_patrol_review_can_retrieve_completed_activity(self):
        activity_id = uuid4()
        class ActivityReader:
            def read_current(self, credential, *, limit=50): return []
            def read_one(self, credential, requested_id):
                return {"field_activity_id": requested_id, "status": "completed"}
        class HistoryReader:
            def read_history(self, credential, requested_id, *, limit=50):
                return [{"field_activity_id": requested_id}]
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            field_activity_reader=ActivityReader(),
            field_activity_movement_reader=HistoryReader(),
            field_activity_observation_reader=HistoryReader(),
        )
        review = console.review_field_activity(activity_id)
        self.assertEqual(review["review_state"], "completed")
        self.assertEqual(review["activity"]["status"], "completed")


    def test_patrol_route_advance_delegates_to_executor_and_returns_recorded_leg(self):
        class RouteExecutor:
            def __init__(self): self.calls = []
            def advance(self, **command):
                self.calls.append(command)
                return {"completed_edge_count": 1, "route_complete": False,
                        "movement": {"sequence_no": 1}}
        executor = RouteExecutor()
        console = PostgresDispatcherConsole(
            Board(), Lifecycle(), "trusted-session",
            patrol_route_executor=executor,
        )
        activity_id = uuid4()
        command = {
            "route": "canonical-route-snapshot",
            "route_execution_ref": "route-17",
            "field_activity_id": activity_id,
            "completed_edge_count": 0,
            "current_location_ref": "SWGEO:NODE-A",
            "current_tick": 12,
            "reason": "Continue directed patrol",
        }
        result = console.advance_patrol_route(**command)
        self.assertEqual(result["completed_edge_count"], 1)
        self.assertEqual(executor.calls, [command])

    def test_patrol_route_advance_fails_closed_when_executor_missing(self):
        console = PostgresDispatcherConsole(Board(), Lifecycle(), "trusted-session")
        with self.assertRaises(Exception):
            console.advance_patrol_route(route_execution_ref="route-17")


if __name__ == "__main__":
    unittest.main()
