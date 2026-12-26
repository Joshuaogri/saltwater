import unittest
from unittest.mock import Mock

from runtime.bp16_npc_readiness import (
    BP16NPCReadinessError,
    PostgresBP16NPCReadinessReader,
    require_bp06_bp08_npc_readiness,
)


class Cursor:
    def __init__(self, row, interfaces=(True, True, True, True, True, True, True, True)):
        self.row = row
        self.interfaces = interfaces
        self.query = None
        self.params = None
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def execute(self, query, params):
        self.query, self.params = query, params
    def fetchone(self):
        if self.query and "pg_proc" in self.query:
            return self.interfaces
        return self.row


class Connection:
    def __init__(self, cursor): self._cursor = cursor
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def cursor(self): return self._cursor


class BP16NPCReadinessTests(unittest.TestCase):
    def reader(self, row, interfaces=(True, True, True, True, True, True, True, True)):
        cursor = Cursor(row, interfaces=interfaces)
        return PostgresBP16NPCReadinessReader(lambda: Connection(cursor)), cursor

    def test_requires_active_bp06_npc_and_verified_bp08_assigned_roster(self):
        reader, cursor = self.reader(("active", True, False, "SWPS-UNIT-PATROL"))
        result = require_bp06_bp08_npc_readiness(reader, "PERSONNEL-1", world_tick=44)
        self.assertTrue(result.eligible)
        self.assertEqual(result.personnel_id, "PERSONNEL-1")
        self.assertEqual(result.roster_state, "eligible_for_controlled_assignment_only")
        self.assertEqual(result.unit_id, "SWPS-UNIT-PATROL")
        self.assertEqual(cursor.params, (44, 44, 44, 44, 44, "PERSONNEL-1", 44))
        # Guard every authoritative predicate used by the SQL readiness decision.
        self.assertIn("p.dossier_state", cursor.query)
        self.assertIn("p.identity_link_state<>'verified'", cursor.query)
        self.assertIn("sw_police.personnel_service_current", cursor.query)
        self.assertNotIn("personnel_service_engagement", cursor.query)
        self.assertIn("p.current_tick=%s", cursor.query)
        self.assertIn("sw_auth.is_player_person_bound(p.person_id)", cursor.query)
        self.assertIn("ce.career_state='active'", cursor.query)
        self.assertIn("ce.effective_from_tick<=%s", cursor.query)
        self.assertIn("ce.effective_to_tick IS NULL", cursor.query)
        self.assertNotIn("sw_player.identity_binding", cursor.query)
        self.assertIn("ce.player_id IS NULL", cursor.query)
        self.assertIn("roster_slot_eligibility_at_tick", cursor.query)
        self.assertIn("a.assignment_state='assigned'", cursor.query)
        self.assertIn("a.effective_from_tick<=%s", cursor.query)
        self.assertIn("a.effective_to_tick>%s", cursor.query)
        self.assertIn("e.eligibility_state='eligible_for_controlled_assignment_only'", cursor.query)


    def test_missing_bp08_or_bp42_owner_interfaces_fail_closed_before_assignment(self):
        reader, cursor = self.reader(
            ("active", True, False, "SWPS-UNIT-PATROL"),
            interfaces=(False, False, False, False, False, False, False, False),
        )
        with self.assertRaisesRegex(
            BP16NPCReadinessError,
            "missing owner interfaces: BP08 roster eligibility reader, BP42 player-person binding reader, sw_hr.employment, sw_hr.work_rest_policy_version, sw_hr.actual_attendance_reference, sw_hr.leave_decision, sw_hr.leave_cancellation_event, BP06 personnel service reader",
        ):
            reader.read("PERSONNEL-1", world_tick=44)
        self.assertIn("pg_proc", cursor.query)


    def test_missing_bp33_hr_tables_fail_closed_even_when_bp08_and_bp42_readers_exist(self):
        reader, cursor = self.reader(
            ("active", True, False, "SWPS-UNIT-PATROL"),
            interfaces=(True, True, False, False, False, False, False, True),
        )
        with self.assertRaisesRegex(
            BP16NPCReadinessError,
            "missing owner interfaces: sw_hr.employment, sw_hr.work_rest_policy_version, sw_hr.actual_attendance_reference, sw_hr.leave_decision, sw_hr.leave_cancellation_event",
        ):
            reader.read("PERSONNEL-1", world_tick=44)
        self.assertIn("to_regclass", cursor.query)

    def test_rejects_inactive_or_unverified_personnel_and_roster(self):
        for row in (
            ("suspended", True, False, "SWPS-UNIT-PATROL"),
            ("active", False, False, "SWPS-UNIT-PATROL"),
            ("active", True, True, "SWPS-UNIT-PATROL"),
            ("active", True, False, None),
        ):
            with self.subTest(row=row):
                reader, _ = self.reader(row)
                with self.assertRaises(PermissionError):
                    require_bp06_bp08_npc_readiness(reader, "PERSONNEL-1", world_tick=44)

    def test_missing_personnel_and_database_failure_fail_closed(self):
        reader, _ = self.reader(None)
        with self.assertRaises(BP16NPCReadinessError):
            reader.read("PERSONNEL-1", world_tick=44)
        broken = PostgresBP16NPCReadinessReader(lambda: (_ for _ in ()).throw(RuntimeError("offline")))
        with self.assertRaises(BP16NPCReadinessError):
            require_bp06_bp08_npc_readiness(broken, "PERSONNEL-1", world_tick=44)

    def test_invalid_tick_or_personnel_reference_rejected_before_query(self):
        reader, _ = self.reader(("active", True, False, "SWPS-UNIT-PATROL"))
        with self.assertRaises(ValueError):
            reader.read("PERSONNEL-1", world_tick=-1)
        with self.assertRaises(ValueError):
            reader.read("", world_tick=1)


if __name__ == "__main__":
    unittest.main()
