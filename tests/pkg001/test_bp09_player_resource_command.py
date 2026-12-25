import unittest

from runtime.bp09_resource_service import PostgresPlayerResourceReadService
from runtime.kernel import InMemoryRuntimeStore, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class FakeCursor:
    def __init__(self, one=None, rows=()):
        self.one = one
        self.rows = list(rows)
        self.sql = None
        self.params = None

    def execute(self, sql, params=()):
        self.sql, self.params = sql, params

    def fetchone(self):
        return self.one

    def fetchall(self):
        return self.rows

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class FakeConnection:
    def __init__(self, cursor):
        self.value = cursor

    def cursor(self):
        return self.value

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False


class StubResourceService:
    def __init__(self):
        self.calls = []

    def unit_readiness(self, unit_id):
        self.calls.append(("readiness", unit_id))
        return {
            "unit_id": unit_id,
            "resources_ready": False,
            "requirement_count": 4,
            "satisfied_requirements": 2,
        }

    def unit_inventory(self, unit_id):
        self.calls.append(("inventory", unit_id))
        return [{
            "resource_model_id": "SWPS-RM-RADIO",
            "model_name": "Operational radio",
            "minimum_quantity": 2,
            "allocated_quantity": 2,
            "serviceable_quantity": 1,
        }]


def make_interface(service):
    interface = PlayerCommandInterface(
        RuntimeKernel(InMemoryRuntimeStore()),
        PlayerProfile("player-test", "Test Player", 3, "career-test", "recruit"),
        bp09_resource_read_service=service,
    )
    return interface


class BP09PlayerResourceCommandTests(unittest.TestCase):
    def test_parser_accepts_exact_read_only_commands(self):
        for command in (
            "resources readiness SWPS-UNIT-PATROL",
            "resources inventory SWPS-UNIT-PATROL",
        ):
            with self.subTest(command=command):
                self.assertTrue(parse_player_command(command).ok)

    def test_parser_rejects_unknown_operation_and_noncanonical_unit(self):
        self.assertFalse(parse_player_command("resources issue SWPS-UNIT-PATROL").ok)
        self.assertFalse(parse_player_command("resources readiness swps-unit-patrol").ok)
        self.assertFalse(parse_player_command("resources readiness SWPS-UNIT-PATROL extra").ok)

    def test_readiness_requires_unit_and_field_scoped_authorization(self):
        service = StubResourceService()
        interface = make_interface(service)
        checks = []
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: checks.append((action, resource, purpose)) or True
        )
        result = interface.execute("resources readiness SWPS-UNIT-PATROL")
        self.assertTrue(result.ok)
        self.assertIn("Requirements: 4", result.message)
        self.assertEqual(service.calls, [("readiness", "SWPS-UNIT-PATROL")])
        self.assertIn(("bp09.resources.unit.read",
                       "police-resources:unit:SWPS-UNIT-PATROL", "police_workflow"), checks)
        self.assertTrue(any(item[0] == "bp09.resources.read_field" for item in checks))

    def test_denied_unit_scope_prevents_database_read(self):
        service = StubResourceService()
        interface = make_interface(service)
        interface.set_bp42_authorizer(lambda *_args: False)
        result = interface.execute("resources readiness SWPS-UNIT-PATROL")
        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        self.assertEqual(service.calls, [])

    def test_inventory_fields_are_independently_filtered(self):
        service = StubResourceService()
        interface = make_interface(service)
        def authorize(action, resource, purpose):
            if action == "bp09.resources.unit.read":
                return True
            return not resource.endswith("/field/serviceable_quantity")
        interface.set_bp42_authorizer(authorize)
        result = interface.execute("resources inventory SWPS-UNIT-PATROL")
        self.assertTrue(result.ok)
        self.assertIn("Operational radio", result.message)
        self.assertIn("Allocated: 2", result.message)
        self.assertNotIn("Serviceable:", result.message)

    def test_postgres_read_adapter_uses_only_authoritative_projections(self):
        cursor = FakeCursor(one=("SWPS-UNIT-PATROL", False, 4, 2))
        service = PostgresPlayerResourceReadService(lambda: FakeConnection(cursor))
        result = service.unit_readiness("SWPS-UNIT-PATROL")
        self.assertEqual(result["requirement_count"], 4)
        self.assertIn("unit_resource_readiness_projection", cursor.sql)
        self.assertEqual(cursor.params, ("SWPS-UNIT-PATROL",))
        self.assertNotIn("INSERT", cursor.sql.upper())
        self.assertNotIn("UPDATE", cursor.sql.upper())

    def test_postgres_read_adapter_rejects_noncanonical_unit_before_query(self):
        cursor = FakeCursor()
        service = PostgresPlayerResourceReadService(lambda: FakeConnection(cursor))
        with self.assertRaises(ValueError):
            service.unit_inventory("swps-unit-patrol")
        self.assertIsNone(cursor.sql)


if __name__ == "__main__":
    unittest.main()
