import os
import re
import unittest
from pathlib import Path

import psycopg

from scripts.fresh_schema_fingerprint import BP01_BASELINE_ASSERT_ENTITY_EXISTS_DEFINITION


class BP01BaselineFunctionDefinitionTests(unittest.TestCase):
    def test_v11_assert_entity_exists_definition_matches_postgres_catalogue_output(self):
        database_url = os.environ["DATABASE_URL"]
        root = Path(__file__).resolve().parents[2]
        migration = (root / "db/migrations/0009_bp03_person_population_foundation.sql").read_text()
        match = re.search(
            r"CREATE OR REPLACE FUNCTION sw_names\.assert_entity_exists\(.*?\$fn\$;",
            migration,
            re.DOTALL,
        )
        self.assertIsNotNone(match, "BP03 migration 0009 must contain the baseline SW-UNS function")
        with psycopg.connect(database_url, autocommit=True) as conn:
            conn.execute("CREATE ROLE sw_names_owner NOLOGIN")
            conn.execute("CREATE SCHEMA sw_names AUTHORIZATION sw_names_owner")
            conn.execute("SET ROLE sw_names_owner")
            conn.execute(match.group(0))
            conn.execute("RESET ROLE")
            actual = conn.execute(
                "SELECT pg_get_functiondef('sw_names.assert_entity_exists(text,bigint,text)'::regprocedure)"
            ).fetchone()[0]
        self.assertEqual(actual, BP01_BASELINE_ASSERT_ENTITY_EXISTS_DEFINITION)


if __name__ == "__main__":
    unittest.main()
