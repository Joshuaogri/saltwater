import unittest

from runtime.bp33_civilian_employment_postgres import (
    BP33ReferenceResolutionError,
    PostgresBP33CanonicalResolver,
    create_postgres_bp33_civilian_employment_service,
)


class FakeCursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.calls = []

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def execute(self, sql, params):
        self.calls.append((sql, params))

    def fetchone(self):
        return self.rows.pop(0)


class FakeConnection:
    def __init__(self, cursor):
        self._cursor = cursor

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, tb):
        return False

    def cursor(self):
        return self._cursor


class FakeBP04Lookup:
    def __init__(self, records):
        self.records = records

    def get(self, kind, identity):
        return self.records.get((kind, identity))

class BP33PostgresResolverTests(unittest.TestCase):
    def test_resolves_existing_bp03_person_by_integer_identity(self):
        cursor = FakeCursor([(101,)])
        resolver = PostgresBP33CanonicalResolver(
            lambda: FakeConnection(cursor)
        )
        result = resolver.resolve_person("101")
        self.assertEqual(result.person_id, 101)
        self.assertEqual(result.person_ref, "101")
        self.assertEqual(cursor.calls[0][1], (101,))
        self.assertIn("sw_people.person", cursor.calls[0][0])
        self.assertTrue(cursor.calls[0][0].lstrip().upper().startswith("SELECT"))

    def test_rejects_noncanonical_or_nonpositive_person_reference_without_query(self):
        cursor = FakeCursor([])
        resolver = PostgresBP33CanonicalResolver(lambda: FakeConnection(cursor))
        self.assertIsNone(resolver.resolve_person("BP03-PERSON-101"))
        self.assertIsNone(resolver.resolve_person("0"))
        self.assertEqual(cursor.calls, [])

    def test_employer_resolution_fails_closed_without_bp04_archive_lookup(self):
        cursor = FakeCursor([None])
        resolver = PostgresBP33CanonicalResolver(lambda: FakeConnection(cursor))
        with self.assertRaises(BP33ReferenceResolutionError):
            resolver.resolve_employer("BUS-1")
        self.assertEqual(cursor.calls, [])
    def test_resolves_business_and_primary_establishment(self):
        cursor = FakeCursor([None])
        lookup = FakeBP04Lookup({
            ("business", "BUS-1"): {"business_id": "BUS-1", "primary_establishment_id": "EST-1"},
            ("establishment", "EST-1"): {"establishment_id": "EST-1", "business_id": "BUS-1"},
        })
        resolver = PostgresBP33CanonicalResolver(lambda: FakeConnection(cursor), bp04_lookup=lookup)
        result = resolver.resolve_employer("BUS-1")
        self.assertEqual(result.business_id, "BUS-1")
        self.assertEqual(result.establishment_id, "EST-1")
        self.assertEqual(result.employer_type, "business")
        self.assertEqual(len(cursor.calls), 1)
        self.assertIn("sw_property.organisation", cursor.calls[0][0])
        self.assertNotIn("sw_property.business", cursor.calls[0][0])

    def test_resolves_business_and_establishment_from_bp04_archive_without_typed_tables(self):
        class ArchiveLookup:
            def get(self, kind, identity):
                records = {
                    ("business", "SWBIZ-000001"): {
                        "business_id": "SWBIZ-000001",
                        "primary_establishment_id": "SWEST-000001",
                    },
                    ("establishment", "SWEST-000001"): {
                        "establishment_id": "SWEST-000001",
                        "business_id": "SWBIZ-000001",
                    },
                }
                return records.get((kind, identity))
        cursor = FakeCursor([None])
        resolver = PostgresBP33CanonicalResolver(
            lambda: FakeConnection(cursor), bp04_lookup=ArchiveLookup()
        )
        result = resolver.resolve_employer("SWBIZ-000001")
        self.assertEqual(result.business_id, "SWBIZ-000001")
        self.assertEqual(result.establishment_id, "SWEST-000001")
        self.assertEqual(len(cursor.calls), 1)
        self.assertIn("sw_property.organisation", cursor.calls[0][0])
        self.assertNotIn("sw_property.business", cursor.calls[0][0])

    def test_rejects_archive_business_with_dangling_establishment(self):
        class ArchiveLookup:
            def get(self, kind, identity):
                if kind == "business":
                    return {"business_id": identity, "primary_establishment_id": "SWEST-MISSING"}
                return None
        resolver = PostgresBP33CanonicalResolver(
            lambda: FakeConnection(FakeCursor([None])), bp04_lookup=ArchiveLookup()
        )
        with self.assertRaises(BP33ReferenceResolutionError):
            resolver.resolve_employer("SWBIZ-000001")
    def test_resolves_supported_public_organisation_type(self):
        cursor = FakeCursor([("ORG-1", "government_agency")])
        resolver = PostgresBP33CanonicalResolver(lambda: FakeConnection(cursor), bp04_lookup=FakeBP04Lookup({}))
        result = resolver.resolve_employer("ORG-1")
        self.assertEqual(result.organisation_id, "ORG-1")
        self.assertEqual(result.employer_type, "public_institution")

    def test_unknown_organisation_type_fails_closed(self):
        cursor = FakeCursor([("ORG-2", "unclassified_association")])
        resolver = PostgresBP33CanonicalResolver(lambda: FakeConnection(cursor), bp04_lookup=FakeBP04Lookup({}))
        self.assertIsNone(resolver.resolve_employer("ORG-2"))

    def test_ambiguous_cross_register_employer_id_is_rejected(self):
        cursor = FakeCursor([("SAME-1", "government")])
        lookup = FakeBP04Lookup({("business", "SAME-1"): {"business_id": "SAME-1", "primary_establishment_id": None}})
        resolver = PostgresBP33CanonicalResolver(lambda: FakeConnection(cursor), bp04_lookup=lookup)
        with self.assertRaises(BP33ReferenceResolutionError):
            resolver.resolve_employer("SAME-1")

    def test_composition_factory_uses_supplied_trusted_controls(self):
        connection_factory = lambda: FakeConnection(FakeCursor([]))
        authorizer = lambda action, resource, purpose: True
        verifier = lambda person_id, occupation_id, refs: True
        service = create_postgres_bp33_civilian_employment_service(
            connection_factory,
            authorize=authorizer,
            verify_qualifications=verifier,
        )
        self.assertIsNotNone(service)
        self.assertTrue(callable(service.assign_npc))

    def test_database_errors_are_wrapped(self):
        class BrokenConnection:
            def __enter__(self):
                raise RuntimeError("private connection detail")
            def __exit__(self, exc_type, exc, tb):
                return False

        resolver = PostgresBP33CanonicalResolver(lambda: BrokenConnection())
        with self.assertRaises(BP33ReferenceResolutionError) as raised:
            resolver.resolve_person("101")
        self.assertNotIn("private connection detail", str(raised.exception))


if __name__ == "__main__":
    unittest.main()
