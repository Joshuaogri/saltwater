import unittest
from types import SimpleNamespace

from runtime.bp14_crime_generation_supervisor import (
    BP14CrimeGenerationSupervisor, BP14CrimeGenerationSupervisorError,
)


class Persistence:
    def __init__(self):
        self.calls = []

    def persist(self, occurrence, **kwargs):
        self.calls.append((occurrence, kwargs))
        return SimpleNamespace(occurrence_id=occurrence)


def candidate(value):
    return {
        "occurrence": value,
        "person_id_map": {"npc-a": 10},
        "location_identity": {"location_ref": "SWN-1", "spatial_id": 1},
    }


class BP14CrimeGenerationSupervisorTests(unittest.TestCase):
    def test_supervisor_persists_candidate_at_current_tick(self):
        persistence = Persistence()
        result = BP14CrimeGenerationSupervisor(
            candidate_provider=lambda tick: [candidate("expanded-1")],
            persistence=persistence,
        ).run_cycle(world_tick=8)
        self.assertEqual(result.world_tick, 8)
        self.assertEqual(len(result.occurrences_persisted), 1)
        self.assertEqual(persistence.calls[0][1]["as_of_tick"], 8)

    def test_supervisor_limits_occurrences_per_cycle(self):
        persistence = Persistence()
        result = BP14CrimeGenerationSupervisor(
            candidate_provider=lambda tick: [candidate("a"), candidate("b")],
            persistence=persistence,
        ).run_cycle(world_tick=2)
        self.assertEqual(len(result.occurrences_persisted), 1)
        self.assertEqual(len(persistence.calls), 1)

    def test_supervisor_rejects_incomplete_candidate(self):
        supervisor = BP14CrimeGenerationSupervisor(
            candidate_provider=lambda tick: [{"occurrence": "incomplete"}],
            persistence=Persistence(),
        )
        with self.assertRaises(BP14CrimeGenerationSupervisorError):
            supervisor.run_cycle(world_tick=1)


if __name__ == "__main__":
    unittest.main()
