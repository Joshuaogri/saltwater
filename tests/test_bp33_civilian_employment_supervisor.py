import unittest
from types import SimpleNamespace

from runtime.bp33_civilian_employment_supervisor import (
    BP33CivilianEmploymentSupervisor,
    BP33CivilianEmploymentSupervisorError,
)


class FakeEmploymentService:
    def __init__(self):
        self.calls = []

    def assign_npc(self, **kwargs):
        self.calls.append(kwargs)
        return SimpleNamespace(employment_id=kwargs["assignment_id"], replayed=False)


def candidate():
    return dict(
        requisition_id="REQ-QUEUE-1",
        assignment_id="EMP-QUEUE-1",
        person_ref="101",
        employer_ref="BUS-1",
        role_title="Retail assistant",
        occupation_id="OCC-RET-001",
        specialisation="customer service",
        career_level="entry",
        skill_ids=("communication", "customer_service", "teamwork", "food_safety"),
        qualification_refs=(),
        schedule_template_id="standard_day",
        weekly_hours=40,
        start_tick=12,
        recorded_tick=12,
        source_ref="BP33:queue:1",
        evidence_class="generated_fictional_canon",
        idempotency_key="bp33:queue:1",
    )


class BP33CivilianEmploymentSupervisorTests(unittest.TestCase):
    def test_idle_cycle_does_not_create_an_assignment(self):
        service = FakeEmploymentService()
        supervisor = BP33CivilianEmploymentSupervisor(
            employment_service=service,
            next_assignment=lambda **kwargs: None,
            director_actor_ref="npc-director:main",
        )
        result = supervisor.run_cycle(world_tick=5)
        self.assertEqual(result, {"world_tick": 5, "status": "idle", "assigned": 0})
        self.assertEqual(service.calls, [])

    def test_processes_one_queue_candidate_as_npc_director(self):
        service = FakeEmploymentService()
        ticks = []
        supervisor = BP33CivilianEmploymentSupervisor(
            employment_service=service,
            next_assignment=lambda **kwargs: (ticks.append(kwargs["world_tick"]) or candidate()),
            director_actor_ref="npc-director:main",
        )
        result = supervisor.run_cycle(world_tick=12)
        self.assertEqual(result["status"], "assigned")
        self.assertEqual(result["assigned"], 1)
        self.assertEqual(ticks, [12])
        self.assertEqual(len(service.calls), 1)
        self.assertEqual(service.calls[0]["actor_kind"], "npc_director")
        self.assertEqual(service.calls[0]["actor_ref"], "npc-director:main")

    def test_requisition_metadata_stays_with_supervisor_and_completion_callback(self):
        service = FakeEmploymentService()
        completed = []
        supervisor = BP33CivilianEmploymentSupervisor(
            employment_service=service,
            next_assignment=lambda **kwargs: candidate(),
            director_actor_ref="npc-director:main",
            complete_assignment=lambda **kwargs: completed.append(kwargs),
        )
        supervisor.run_cycle(world_tick=12)
        self.assertNotIn("requisition_id", service.calls[0])
        self.assertEqual(completed[0]["candidate"]["requisition_id"], "REQ-QUEUE-1")

    def test_completes_vacancy_only_after_employment_persistence(self):
        service = FakeEmploymentService()
        completed = []
        supervisor = BP33CivilianEmploymentSupervisor(
            employment_service=service,
            next_assignment=lambda **kwargs: candidate(),
            director_actor_ref="npc-director:main",
            complete_assignment=lambda **kwargs: completed.append(kwargs),
        )
        result = supervisor.run_cycle(world_tick=12)
        self.assertEqual(result["status"], "assigned")
        self.assertEqual(len(completed), 1)
        self.assertEqual(completed[0]["candidate"]["assignment_id"], "EMP-QUEUE-1")
        self.assertEqual(completed[0]["result"].employment_id, "EMP-QUEUE-1")
        self.assertEqual(completed[0]["world_tick"], 12)

    def test_reports_persisted_employment_when_vacancy_close_fails_for_safe_retry(self):
        service = FakeEmploymentService()
        supervisor = BP33CivilianEmploymentSupervisor(
            employment_service=service,
            next_assignment=lambda **kwargs: candidate(),
            director_actor_ref="npc-director:main",
            complete_assignment=lambda **kwargs: (_ for _ in ()).throw(RuntimeError("offline")),
        )
        with self.assertRaisesRegex(BP33CivilianEmploymentSupervisorError, "retry is safe"):
            supervisor.run_cycle(world_tick=12)
        self.assertEqual(len(service.calls), 1)

    def test_queue_cannot_spoof_director_identity(self):
        service = FakeEmploymentService()
        payload = candidate()
        payload["actor_ref"] = "player:primary"
        supervisor = BP33CivilianEmploymentSupervisor(
            employment_service=service,
            next_assignment=lambda **kwargs: payload,
            director_actor_ref="npc-director:main",
        )
        with self.assertRaises(BP33CivilianEmploymentSupervisorError):
            supervisor.run_cycle(world_tick=12)
        self.assertEqual(service.calls, [])

    def test_invalid_actor_reference_is_rejected_at_configuration(self):
        with self.assertRaises(ValueError):
            BP33CivilianEmploymentSupervisor(
                employment_service=FakeEmploymentService(),
                next_assignment=lambda **kwargs: None,
                director_actor_ref="player:primary",
            )

    def test_queue_errors_fail_closed(self):
        def broken(**kwargs):
            raise RuntimeError("private detail")
        supervisor = BP33CivilianEmploymentSupervisor(
            employment_service=FakeEmploymentService(),
            next_assignment=broken,
            director_actor_ref="npc-director:main",
        )
        with self.assertRaisesRegex(BP33CivilianEmploymentSupervisorError, "queue is unavailable"):
            supervisor.run_cycle(world_tick=12)


if __name__ == "__main__":
    unittest.main()
