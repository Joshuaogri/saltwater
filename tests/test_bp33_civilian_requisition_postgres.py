import unittest
from decimal import Decimal
from contextlib import contextmanager

from runtime.bp33_civilian_requisition_postgres import (
    BP33RequisitionProviderError,
    PostgresBP33CivilianQualificationVerifier,
    PostgresBP33CivilianRequisitionProvider,
    PostgresBP33CivilianRequisitionLifecycleWriter,
)


class Cursor:
    def __init__(self, row=None, count=0):
        self.row, self.count = row, count
        self.query = None
        self.params = None

    def execute(self, query, params):
        self.query, self.params = query, params

    def fetchone(self):
        return (self.count,) if "count(DISTINCT evidence.qualification_ref)" in self.query else self.row


class Connection:
    def __init__(self, row=None, count=0):
        self.value = Cursor(row, count)

    @contextmanager
    def cursor(self):
        yield self.value

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class BP33CivilianPostgresProviderTests(unittest.TestCase):
    def test_reads_one_open_requisition_in_tick_order(self):
        conn = Connection((
            "REQ-1", "BUS-1", None, "Shop assistant", "OCC-RET-001",
            "Customer service", "entry", ["communication"], ["CERT-1"],
            "standard_day", Decimal("37.5"), "open",
        ))
        result = PostgresBP33CivilianRequisitionProvider(lambda: conn).next_open_requisition(world_tick=25)
        self.assertEqual(result["requisition_id"], "REQ-1")
        self.assertEqual(result["employer_ref"], "BUS-1")
        self.assertEqual(result["weekly_hours"], 37.5)
        self.assertEqual(result["skill_ids"], ("communication",))
        self.assertEqual(conn.value.params, (25,))
        self.assertIn("requisition_status = 'open'", conn.value.query)
        self.assertIn("ORDER BY opened_tick, requisition_id", conn.value.query)

    def test_returns_none_when_no_open_requisition(self):
        self.assertIsNone(PostgresBP33CivilianRequisitionProvider(
            lambda: Connection(None)
        ).next_open_requisition(world_tick=1))

    def test_rejects_ambiguous_employer(self):
        conn = Connection((
            "REQ-1", "BUS-1", "ORG-1", "Shop assistant", "OCC-RET-001",
            "Customer service", "entry", [], [], "standard_day", 37.5, "open",
        ))
        with self.assertRaises(BP33RequisitionProviderError):
            PostgresBP33CivilianRequisitionProvider(lambda: conn).next_open_requisition(world_tick=1)

    def test_fails_closed_on_database_error(self):
        def fail():
            raise RuntimeError("offline")
        with self.assertRaises(BP33RequisitionProviderError):
            PostgresBP33CivilianRequisitionProvider(fail).next_open_requisition(world_tick=1)

    def test_fills_vacancy_through_controlled_lifecycle_function(self):
        conn = Connection(("REQ-1", "filled", False))
        replayed = PostgresBP33CivilianRequisitionLifecycleWriter(lambda: conn).fill(
            requisition_id="REQ-1", employment_id="EMP-1", world_tick=30,
            actor_ref="npc-director:main", idempotency_key="bp33:fill:REQ-1:EMP-1",
        )
        self.assertFalse(replayed)
        self.assertIn("sw_hr.fill_civilian_requisition", conn.value.query)
        self.assertIn("%s::bigint", conn.value.query)
        self.assertEqual(conn.value.params[0:3], ("REQ-1", "EMP-1", 30))

    def test_verifies_all_requested_bp33_civilian_credentials(self):
        conn = Connection(count=2)
        verifier = PostgresBP33CivilianQualificationVerifier(lambda: conn)
        self.assertTrue(verifier(12, "OCC-RET-001", ("CERT-1", "CERT-2")))
        self.assertEqual(conn.value.params, (12, "OCC-RET-001", ["CERT-1", "CERT-2"]))
        self.assertIn("verification_status = 'verified'", conn.value.query)
        self.assertIn("successor.supersedes_evidence_id = evidence.evidence_id", conn.value.query)
        self.assertIn("successor.recorded_tick <= runtime.world_tick", conn.value.query)

    def test_does_not_use_bp32_police_awards_for_civilian_credential_check(self):
        conn = Connection(count=0)
        verifier = PostgresBP33CivilianQualificationVerifier(lambda: conn)
        self.assertFalse(verifier(12, "OCC-RET-001", ("CERT-1",)))
        self.assertIn("sw_hr.civilian_candidate_evidence", conn.value.query)
        self.assertNotIn("sw_training", conn.value.query)

    def test_empty_qualification_requirement_needs_no_external_credential(self):
        self.assertTrue(PostgresBP33CivilianQualificationVerifier(
            lambda: (_ for _ in ()).throw(AssertionError("should not connect"))
        )(12, "OCC-RET-001", ()))

    def test_rejects_invalid_identity(self):
        verifier = PostgresBP33CivilianQualificationVerifier(lambda: Connection(count=1))
        self.assertFalse(verifier(0, "OCC-RET-001", ("CERT-1",)))


if __name__ == "__main__":
    unittest.main()
