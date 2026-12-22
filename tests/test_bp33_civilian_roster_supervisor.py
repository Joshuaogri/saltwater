import unittest

from runtime.bp33_civilian_employment import EmploymentAssignment
from runtime.bp33_civilian_roster import WeeklyShift
from runtime.bp33_civilian_roster_supervisor import (
    BP33CivilianRosterSupervisor,
    BP33CivilianRosterSupervisorError,
)


class FakeRosterStore:
    def __init__(self):
        self.calls = []

    def record_roster(self, shifts, **kwargs):
        self.calls.append((shifts, kwargs))
        return tuple(type("Result", (), {"replayed": False})() for _ in shifts)


def assignment():
    return EmploymentAssignment(
        assignment_id="EMP-101", person_ref="101", employer_ref="BIZ-1",
        occupation_id="OCC-RET-001", specialisation="customer service",
        career_level="entry",
        skill_ids=("communication", "customer_service", "teamwork"),
        qualification_refs=(), schedule_template_id="standard_day",
        weekly_hours=40, start_tick=10,
    )


def plan():
    item = assignment()
    shifts = tuple(
        WeeklyShift(
            shift_id=f"SHIFT-{day}", assignment_id=item.assignment_id,
            person_ref=item.person_ref, employer_ref=item.employer_ref,
            day_of_week=day, start_minute=540, end_minute=1020,
            effective_from_tick=20,
        )
        for day in range(1, 6)
    )
    return {
        "assignment": item, "shifts": shifts,
        "source_ref": "BP33:approved-roster:EMP-101",
        "evidence_class": "generated_fictional_canon",
        "idempotency_key_prefix": "bp33:roster:EMP-101",
    }


class BP33CivilianRosterSupervisorTests(unittest.TestCase):
    def test_idle_cycle_does_not_write(self):
        store = FakeRosterStore()
        supervisor = BP33CivilianRosterSupervisor(
            roster_store=store, next_roster=lambda **kwargs: None,
            authorize=lambda *args: True,
        )
        self.assertEqual(
            supervisor.run_cycle(world_tick=10),
            {"world_tick": 10, "status": "idle", "rosters_recorded": 0},
        )
        self.assertEqual(store.calls, [])

    def test_records_one_explicit_plan_as_npc_director(self):
        store = FakeRosterStore()
        authorizations = []
        supervisor = BP33CivilianRosterSupervisor(
            roster_store=store, next_roster=lambda **kwargs: plan(),
            authorize=lambda *args: (authorizations.append(args) or True),
        )
        result = supervisor.run_cycle(world_tick=20)
        self.assertEqual(result["status"], "recorded")
        self.assertEqual(result["shifts_recorded"], 5)
        self.assertEqual(authorizations, [
            ("npc.employment.roster", "employment:EMP-101", "bp33_civilian_roster")
        ])
        shifts, metadata = store.calls[0]
        self.assertEqual(len(shifts), 5)
        self.assertEqual(metadata["actor_ref"], "npc-director:main")
        self.assertEqual(metadata["recorded_tick"], 20)

    def test_plan_cannot_spoof_director_identity_or_time(self):
        store = FakeRosterStore()
        payload = plan()
        payload["actor_ref"] = "player:1"
        supervisor = BP33CivilianRosterSupervisor(
            roster_store=store, next_roster=lambda **kwargs: payload,
            authorize=lambda *args: True,
        )
        with self.assertRaisesRegex(BP33CivilianRosterSupervisorError, "override Director"):
            supervisor.run_cycle(world_tick=20)
        self.assertEqual(store.calls, [])

    def test_rejects_backdated_or_invalid_weekly_roster(self):
        store = FakeRosterStore()
        payload = plan()
        old = payload["shifts"][0]
        payload["shifts"] = (
            WeeklyShift(
                shift_id=old.shift_id, assignment_id=old.assignment_id,
                person_ref=old.person_ref, employer_ref=old.employer_ref,
                day_of_week=old.day_of_week, start_minute=old.start_minute,
                end_minute=old.end_minute, effective_from_tick=19,
            ),
        )
        supervisor = BP33CivilianRosterSupervisor(
            roster_store=store, next_roster=lambda **kwargs: payload,
            authorize=lambda *args: True,
        )
        with self.assertRaisesRegex(BP33CivilianRosterSupervisorError, "backdated"):
            supervisor.run_cycle(world_tick=20)
        self.assertEqual(store.calls, [])

    def test_bp42_denial_prevents_persistence(self):
        store = FakeRosterStore()
        supervisor = BP33CivilianRosterSupervisor(
            roster_store=store, next_roster=lambda **kwargs: plan(),
            authorize=lambda *args: False,
        )
        with self.assertRaises(BP33CivilianRosterSupervisorError):
            supervisor.run_cycle(world_tick=20)
        self.assertEqual(store.calls, [])

    def test_provider_error_fails_closed(self):
        def broken(**kwargs):
            raise RuntimeError("private provider detail")
        supervisor = BP33CivilianRosterSupervisor(
            roster_store=FakeRosterStore(), next_roster=broken,
            authorize=lambda *args: True,
        )
        with self.assertRaisesRegex(BP33CivilianRosterSupervisorError, "queue is unavailable"):
            supervisor.run_cycle(world_tick=20)


if __name__ == "__main__":
    unittest.main()
