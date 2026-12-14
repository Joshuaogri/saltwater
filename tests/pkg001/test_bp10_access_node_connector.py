import unittest
from unittest.mock import MagicMock

from runtime.bp10_access_node_connector import (
    PostgresPatrolAccessNodeResolver, PatrolAccessConnectorError,
)


class PatrolAccessNodeResolverTests(unittest.TestCase):
    def _connect(self, rows):
        cur = MagicMock()
        cur.fetchall.return_value = rows
        conn = MagicMock()
        conn.__enter__.return_value = conn
        conn.cursor.return_value.__enter__.return_value = cur
        factory = MagicMock(return_value=conn)
        return factory, cur

    def test_resolves_only_exact_canonical_approved_connector(self):
        from uuid import uuid4
        connector_id = uuid4()
        factory, cur = self._connect([(
            "AP-001", "NODE-014", "SW-BP02-OPERATIONAL-GEOGRAPHY-V1",
            connector_id, "BP04-ACCESS-REVIEW-001",
        )])
        result = PostgresPatrolAccessNodeResolver(factory).resolve(
            "AP-001", effective_tick=12
        )
        self.assertEqual(result["road_node_source_id"], "NODE-014")
        cur.execute.assert_called_once()
        self.assertEqual(cur.execute.call_args.args[1], ("AP-001", 12))

    def test_missing_or_ambiguous_connector_fails_closed(self):
        for rows in ([], [("AP-001", "NODE-A", "SW-BP02-OPERATIONAL-GEOGRAPHY-V1", "id", "e"),
                          ("AP-001", "NODE-B", "SW-BP02-OPERATIONAL-GEOGRAPHY-V1", "id2", "e2")]):
            factory, _ = self._connect(rows)
            with self.assertRaises(PatrolAccessConnectorError):
                PostgresPatrolAccessNodeResolver(factory).resolve(
                    "AP-001", effective_tick=12
                )

    def test_wrong_release_or_incomplete_evidence_fails_closed(self):
        factory, _ = self._connect([(
            "AP-001", "NODE-014", "OTHER-RELEASE", "connector", "evidence"
        )])
        with self.assertRaises(PatrolAccessConnectorError):
            PostgresPatrolAccessNodeResolver(factory).resolve(
                "AP-001", effective_tick=12
            )

    def test_canonical_road_node_resolves_without_property_connector(self):
        factory, cur = self._connect([("NODE-014",)])
        result = PostgresPatrolAccessNodeResolver(factory).resolve_location_node(
            "NODE-014", effective_tick=12
        )
        self.assertEqual(result, "NODE-014")
        cur.execute.assert_called_once_with(
            "SELECT source_id FROM sw_geo.bp02_node WHERE source_id=%s",
            ("NODE-014",),
        )

    def test_invalid_inputs_rejected(self):
        resolver = PostgresPatrolAccessNodeResolver(lambda: None)
        with self.assertRaises(ValueError):
            resolver.resolve("", effective_tick=1)
        with self.assertRaises(ValueError):
            resolver.resolve("AP-001", effective_tick=-1)


if __name__ == "__main__":
    unittest.main()
