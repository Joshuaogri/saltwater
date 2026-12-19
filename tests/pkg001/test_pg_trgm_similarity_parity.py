"""Parity checks between the Python SW-UNS trigram scorer and PostgreSQL pg_trgm.

The high-similarity typo case also exercises the in-memory review threshold.
Run against the disposable PostgreSQL 18 naming baseline, never production.
"""
import os
import unittest

import psycopg

from runtime.naming import pg_trgm_similarity


DSN = os.environ.get("SALTWATER_NORMALIZER_PG_DSN")
CASES = (
    ("North River Road", "North River Rd"),
    ("Central Police Station", "Central Police Station North"),
    ("Harbour Logistics", "Harbor Logistics"),
    ("Old Town Market", "Old Town Markets"),
    ("Saltwater", "Saltwater City"),
    ("St John's Road", "Saint Johns Road"),
    ("Mason Works", "Masons Works"),
    ("Unrelated", "Coastal Freight"),
    ("A_B", "A B"),
    ("Port Harcourt", "Port-Harcourt"),
    ("München Road", "Munchen Rd"),
    ("River Park", "Riverside Park"),
    ("Foundry Street", "Foundry Streeet"),
)


@unittest.skipUnless(DSN, "set SALTWATER_NORMALIZER_PG_DSN for PostgreSQL pg_trgm parity")
class PgTrgmSimilarityParityTests(unittest.TestCase):
    def test_python_jaccard_matches_pg_trgm_similarity(self):
        with psycopg.connect(DSN) as conn:
            for left, right in CASES:
                with self.subTest(left=left, right=right):
                    actual = conn.execute(
                        """
                        SELECT sw_names.similarity(
                            sw_names.normalize_name(%s),
                            sw_names.normalize_name(%s)
                        )
                        """,
                        (left, right),
                    ).fetchone()[0]
                    expected = pg_trgm_similarity(left, right)
                    self.assertAlmostEqual(float(actual), expected, places=6)

    def test_schema_qualified_trigram_operator_respects_threshold(self):
        with psycopg.connect(DSN) as conn:
            conn.execute("SET LOCAL pg_trgm.similarity_threshold = '0.90'")
            same = conn.execute(
                """
                SELECT sw_names.normalize_name(%s)
                       OPERATOR(sw_names.%%)
                       sw_names.normalize_name(%s)
                """,
                ("Port Harcourt", "Port-Harcourt"),
            ).fetchone()[0]
            typo = conn.execute(
                """
                SELECT sw_names.normalize_name(%s)
                       OPERATOR(sw_names.%%)
                       sw_names.normalize_name(%s)
                """,
                ("Foundry Street", "Foundry Streeet"),
            ).fetchone()[0]
            different = conn.execute(
                """
                SELECT sw_names.normalize_name(%s)
                       OPERATOR(sw_names.%%)
                       sw_names.normalize_name(%s)
                """,
                ("Port Harcourt", "Coastal Freight"),
            ).fetchone()[0]
            self.assertTrue(same)
            self.assertTrue(typo)
            self.assertFalse(different)


if __name__ == "__main__":
    unittest.main()
