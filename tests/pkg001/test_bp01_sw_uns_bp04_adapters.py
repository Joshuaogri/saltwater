"""Disposable acceptance for the BP01 SW-UNS to BP04 owner adapters."""
import os
import unittest

import psycopg

DSN = os.environ.get("SALTWATER_NORMALIZER_PG_DSN") or os.environ.get("DATABASE_URL")
EXPECTED = {
    "BUSINESS": ("business", "business_id"),
    "PROPERTY": ("property_site", "property_id"),
    "BUILDING": ("building", "building_id"),
    "PREMISES": ("premises", "premises_id"),
    "ORGANISATION": ("organisation", "organisation_id"),
}


@unittest.skipUnless(DSN, "set SALTWATER_NORMALIZER_PG_DSN or DATABASE_URL for disposable acceptance")
class SwUnsBp04AdapterTests(unittest.TestCase):
    def test_all_five_bp04_contracts_point_to_real_primary_keys_and_are_connected(self):
        with psycopg.connect(DSN) as conn:
            rows = conn.execute(
                """
                SELECT entity_type,owner_schema,owner_relation,identity_column,
                       identity_kind,connected,disabled_reason
                FROM sw_names.entity_type_contract
                WHERE entity_type IN ('BUSINESS','PROPERTY','BUILDING','PREMISES','ORGANISATION')
                ORDER BY entity_type
                """
            ).fetchall()
            self.assertEqual(len(rows), 5)
            actual = {row[0]: row[1:] for row in rows}
            for entity_type, (relation, column) in EXPECTED.items():
                with self.subTest(entity_type=entity_type):
                    schema, owner_relation, identity_column, kind, connected, reason = actual[entity_type]
                    self.assertEqual(schema, "sw_property")
                    self.assertEqual(owner_relation, relation)
                    self.assertEqual(identity_column, column)
                    self.assertEqual(kind, "text")
                    self.assertTrue(connected)
                    self.assertIsNone(reason)
                    self.assertTrue(conn.execute(
                        "SELECT to_regclass(%s) IS NOT NULL",
                        (f"sw_property.{relation}",),
                    ).fetchone()[0])

    def test_bp04_owned_security_definer_is_execute_only_for_sw_uns(self):
        with psycopg.connect(DSN) as conn:
            helper = conn.execute(
                """
                SELECT pg_get_userbyid(p.proowner),p.prosecdef,
                       has_function_privilege('sw_names_owner',p.oid,'EXECUTE')
                FROM pg_proc p
                WHERE p.oid='sw_property.assert_sw_uns_bp04_entity_exists(text,text)'::regprocedure
                """
            ).fetchone()
            self.assertEqual(helper, ("sw_property_owner", True, True))
            self.assertTrue(conn.execute(
                "SELECT has_schema_privilege('sw_names_owner','sw_property','USAGE')"
            ).fetchone()[0])
            for entity_type, (relation, column) in EXPECTED.items():
                with self.subTest(entity_type=entity_type):
                    self.assertFalse(conn.execute(
                        "SELECT has_table_privilege('sw_names_owner',%s,'SELECT')",
                        (f"sw_property.{relation}",),
                    ).fetchone()[0])
                    self.assertFalse(conn.execute(
                        "SELECT has_column_privilege('sw_names_owner',%s,%s,'SELECT')",
                        (f"sw_property.{relation}", column),
                    ).fetchone()[0])

    def test_all_five_owner_checks_reach_the_table_and_fail_as_missing_entity(self):
        with psycopg.connect(DSN) as conn:
            for entity_type in EXPECTED:
                with self.subTest(entity_type=entity_type):
                    with conn.transaction():
                        with self.assertRaises(psycopg.errors.ForeignKeyViolation):
                            with conn.transaction():
                                conn.execute(
                                    "SELECT sw_names.assert_entity_exists(%s,NULL,%s)",
                                    (entity_type, "SW-UNS-DOES-NOT-EXIST"),
                                )

    def test_property_adapter_uses_bp04_property_site_not_legacy_property_name(self):
        with psycopg.connect(DSN) as conn:
            row = conn.execute(
                """
                SELECT owner_relation,connected
                FROM sw_names.entity_type_contract WHERE entity_type='PROPERTY'
                """
            ).fetchone()
            self.assertEqual(row, ("property_site", True))


    def test_bp02_and_bp03_helpers_preserve_owner_row_locks_without_direct_table_updates(self):
        helpers = (
            ("sw_geo.assert_sw_uns_geography_exists(bigint)", "sw_geo_owner", "sw_geo.entity"),
            ("sw_people.assert_sw_uns_person_exists(bigint)", "sw_people_owner", "sw_people.person"),
        )
        with psycopg.connect(DSN) as conn:
            for signature, owner, relation in helpers:
                with self.subTest(signature=signature):
                    row = conn.execute(
                        """
                        SELECT pg_get_userbyid(p.proowner),p.prosecdef,
                               has_function_privilege('sw_names_owner',p.oid,'EXECUTE')
                        FROM pg_proc p WHERE p.oid=%s::regprocedure
                        """,
                        (signature,),
                    ).fetchone()
                    self.assertEqual(row, (owner, True, True))
                    self.assertFalse(conn.execute(
                        "SELECT has_table_privilege('sw_names_owner',%s,'UPDATE')",
                        (relation,),
                    ).fetchone()[0])

    def test_geography_and_person_owner_checks_use_their_domain_verifiers(self):
        with psycopg.connect(DSN) as conn:
            for entity_type, numeric_id in (("GEOGRAPHY", 9223372036854775000), ("PERSON", 9223372036854775000)):
                with self.subTest(entity_type=entity_type):
                    with conn.transaction():
                        with self.assertRaises(psycopg.errors.ForeignKeyViolation):
                            with conn.transaction():
                                conn.execute(
                                    "SELECT sw_names.assert_entity_exists(%s,%s,NULL)",
                                    (entity_type, numeric_id),
                                )


if __name__ == "__main__":
    unittest.main()
