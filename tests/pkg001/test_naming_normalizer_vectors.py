"""Shared SW-UNS normalizer v1 vectors for Python and PostgreSQL parity."""
from __future__ import annotations

import json
import os
import unittest
from pathlib import Path

from runtime.naming import NamingError, normalize_name


VECTORS = json.loads(
    (Path(__file__).with_name("naming_normalizer_v1_vectors.json")).read_text(encoding="utf-8")
)
CASES = VECTORS["cases"]


class PythonNormalizerVectorTests(unittest.TestCase):
    def test_vector_corpus_matches_python_normalizer_v1(self):
        self.assertEqual(VECTORS["normalizer_version"], 1)
        for case in CASES:
            with self.subTest(category=case["category"], input=case["input"]):
                if case["expected"] is None:
                    with self.assertRaises(NamingError):
                        normalize_name(case["input"])
                else:
                    self.assertEqual(normalize_name(case["input"]), case["expected"])


@unittest.skipUnless(
    os.environ.get("SALTWATER_NORMALIZER_PG_DSN"),
    "set SALTWATER_NORMALIZER_PG_DSN to a disposable PostgreSQL 18 database after the fresh naming migration",
)
class PostgreSQLNormalizerVectorTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import psycopg

        cls.connection = psycopg.connect(os.environ["SALTWATER_NORMALIZER_PG_DSN"])
        cls.connection.execute("SET TRANSACTION READ ONLY")

    @classmethod
    def tearDownClass(cls):
        if hasattr(cls, "connection"):
            cls.connection.close()

    def test_vector_corpus_matches_postgresql_normalizer_v1_byte_for_byte(self):
        import psycopg

        with self.connection.cursor() as cursor:
            for case in CASES:
                with self.subTest(category=case["category"], input=case["input"]):
                    if case["expected"] is None:
                        try:
                            # Expected SQL errors are isolated by a savepoint so
                            # one rejected vector cannot poison later test cases.
                            with self.connection.transaction():
                                cursor.execute("SELECT sw_names.normalize_name(%s)", (case["input"],))
                        except (UnicodeError, ValueError, psycopg.DataError):
                            # PostgreSQL UTF-8 text cannot represent NUL or lone surrogates;
                            # the client encoding boundary must reject those before SQL.
                            if case["category"] not in {"control-nul", "surrogate"}:
                                raise
                        except Exception as error:
                            self.assertEqual(
                                getattr(error, "sqlstate", None), "22023",
                                f"wrong SQLSTATE for rejected vector {case['category']}: {error!r}",
                            )
                        else:
                            self.fail(f"PostgreSQL accepted invalid vector {case['category']}")
                    else:
                        cursor.execute("SELECT sw_names.normalize_name(%s)", (case["input"],))
                        actual = cursor.fetchone()[0]
                        self.assertEqual(actual.encode("utf-8"), case["expected"].encode("utf-8"))


if __name__ == "__main__":
    unittest.main()
