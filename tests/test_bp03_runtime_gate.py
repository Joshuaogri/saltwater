"""Focused unit tests for BP03's stopped-bootstrap runtime gate."""
import unittest

from runtime.bp03_resident_importer import validate_runtime_and_population


class FakeResult:
    def __init__(self, row):
        self.row = row

    def fetchone(self):
        return self.row


class FakeConnection:
    def __init__(self, runtime, population=500):
        self.runtime = runtime
        self.population = population

    def execute(self, sql, params=None):
        if "FROM sw_runtime.state" in sql:
            return FakeResult(self.runtime)
        if "FROM sw_people.population_counter" in sql:
            return FakeResult((self.population,) if self.population is not None else None)
        raise AssertionError("Unexpected SQL in runtime-gate unit test")


class BP03RuntimeGateTests(unittest.TestCase):
    def test_pristine_stopped_tick_zero_bootstrap_is_allowed(self):
        before, after, tick = validate_runtime_and_population(
            FakeConnection((0, False, 0, True)), 9000
        )
        self.assertEqual((before, after, tick), (500, 9500, 0))

    def test_ready_player_absent_tick_zero_bootstrap_is_allowed(self):
        before, after, tick = validate_runtime_and_population(
            FakeConnection((1, False, 0, True)), 9000
        )
        self.assertEqual((before, after, tick), (500, 9500, 0))

    def test_running_player_present_world_remains_allowed(self):
        before, after, tick = validate_runtime_and_population(
            FakeConnection((2, True, 17, False)), 9000
        )
        self.assertEqual((before, after, tick), (500, 9500, 17))

    def test_non_pristine_stopped_world_is_rejected(self):
        for runtime in (
            (0, False, 1, True),
            (0, True, 0, True),
            (0, False, 0, False),
        ):
            with self.subTest(runtime=runtime):
                with self.assertRaises(RuntimeError):
                    validate_runtime_and_population(FakeConnection(runtime), 9000)

    def test_missing_population_counter_is_rejected(self):
        with self.assertRaisesRegex(RuntimeError, "population counter"):
            validate_runtime_and_population(
                FakeConnection((0, False, 0, True), population=None), 9000
            )


if __name__ == "__main__":
    unittest.main()
