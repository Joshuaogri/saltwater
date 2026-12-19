"""Disposable acceptance for SW-UNS registry routines; never connect this test to production."""
import hashlib
import os
import unittest

import psycopg


DSN = os.environ.get("SALTWATER_NORMALIZER_PG_DSN")


@unittest.skipUnless(DSN, "set SALTWATER_NORMALIZER_PG_DSN for disposable SW-UNS routine acceptance")
class SwUnsRegistryRoutineTests(unittest.TestCase):
    def connect(self):
        return psycopg.connect(DSN)

    def batch(self, conn, domain, names, suffix):
        digest = hashlib.sha256(("SW-UNS-ROUTINE-TEST-" + suffix).encode()).digest()
        return conn.execute(
            """
            SELECT sw_names.record_generation_batch(
              %s::text,1::smallint,1::smallint,'routine-test-v1',
              %s::bigint,%s::bytea,%s::integer,
              'SW-UNS-ROUTINE-TEST','ci-sw-uns','disposable routine acceptance'
            )
            """,
            (domain, 9000 + len(suffix), digest, len(names)),
        ).fetchone()[0]

    def assert_sqlstate(self, conn, sql, params, expected):
        with conn.transaction():
            with self.assertRaises(psycopg.Error) as caught:
                with conn.transaction():
                    conn.execute(sql, params)
            self.assertEqual(caught.exception.sqlstate, expected)

    def test_business_lock_order_and_public_routine_contract(self):
        with self.connect() as conn:
            definition = conn.execute(
                """
                SELECT pg_get_functiondef(
                  'sw_names.reserve_business_name(text,text,text,text,text,text,bigint,bigint)'::regprocedure
                )
                """
            ).fetchone()[0]
            self.assertLess(
                definition.find("pg_advisory_xact_lock"),
                definition.find("FOR UPDATE"),
            )
            self.assertNotIn("LOCK TABLE sw_names.name_reservation", definition)

            expected = {
                "reserve_name", "reserve_business_name", "reserve_text_entity_name",
                "record_generation_batch", "preflight_generation_batch",
                "add_alias", "change_status", "search_name",
                "search_business_name", "search_text_entity_name", "latest_status",
            }
            actual = {
                row[0] for row in conn.execute(
                    """
                    SELECT p.proname
                    FROM pg_proc p
                    JOIN pg_namespace n ON n.oid=p.pronamespace
                    WHERE n.nspname='sw_names'
                    """
                ).fetchall()
            }
            self.assertTrue(expected.issubset(actual))

    def test_domain_reservations_fail_closed_until_owner_schemas_are_connected(self):
        with self.connect() as conn:
            self.assert_sqlstate(
                conn,
                "SELECT sw_names.reserve_name('GEOGRAPHY',1,'canonical','Test Geography Road','fixture','ci','not connected',0,NULL)",
                (),
                "55000",
            )
            self.assert_sqlstate(
                conn,
                "SELECT sw_names.reserve_business_name('SWBIZ-TEST-0001','trading','Test Business Name','fixture','ci','not connected',0,NULL)",
                (),
                "55000",
            )
            self.assert_sqlstate(
                conn,
                "SELECT sw_names.reserve_text_entity_name('PROPERTY','SWPROP-TEST-0001','canonical','Test Property Name','fixture','ci','not connected',0,NULL)",
                (),
                "55000",
            )

    def test_generation_batch_preflight_is_idempotent_and_transaction_bound(self):
        with self.connect() as conn:
            with conn.transaction():
                batch_id = self.batch(conn, "BUSINESS", ["Amber Meridian Trading", "Cobalt Harbour Logistics"], "business-preflight")
                names = ["Amber Meridian Trading", "Cobalt Harbour Logistics"]
                self.assertEqual(
                    conn.execute(
                        "SELECT sw_names.preflight_generation_batch(%s,%s::text[])",
                        (batch_id, names),
                    ).fetchone()[0],
                    2,
                )
                self.assertEqual(
                    conn.execute(
                        "SELECT sw_names.preflight_generation_batch(%s,%s::text[])",
                        (batch_id, names),
                    ).fetchone()[0],
                    2,
                )
                self.assertEqual(
                    conn.execute(
                        "SELECT preflight_xid=pg_current_xact_id() FROM sw_names.generation_batch_preflight WHERE generation_batch_id=%s",
                        (batch_id,),
                    ).fetchone()[0],
                    True,
                )
            self.assert_sqlstate(
                conn,
                "SELECT sw_names.preflight_generation_batch(%s,%s::text[])",
                (batch_id, names),
                "P0001",
            )

    def test_only_two_geography_saltwater_candidates_are_allowed(self):
        with self.connect() as conn:
            with conn.transaction():
                batch_id = self.batch(conn, "GEOGRAPHY", ["Saltwater", "Saltwater"], "geography-roots")
                count = conn.execute(
                    "SELECT sw_names.preflight_generation_batch(%s,%s::text[])",
                    (batch_id, ["Saltwater", "Saltwater"]),
                ).fetchone()[0]
                self.assertEqual(count, 2)
                self.assertEqual(
                    conn.execute(
                        "SELECT count(*) FROM sw_names.generation_batch_candidate WHERE generation_batch_id=%s AND normalized_key='saltwater'",
                        (batch_id,),
                    ).fetchone()[0],
                    2,
                )

    def test_non_geography_batch_cannot_claim_saltwater(self):
        with self.connect() as conn:
            with conn.transaction():
                batch_id = self.batch(conn, "BUSINESS", ["Saltwater"], "business-saltwater")
                self.assert_sqlstate(
                    conn,
                    "SELECT sw_names.preflight_generation_batch(%s,%s::text[])",
                    (batch_id, ["Saltwater"]),
                    "P0001",
                )

    def test_direct_registry_insert_is_rejected(self):
        with self.connect() as conn:
            self.assert_sqlstate(
                conn,
                """
                INSERT INTO sw_names.name_reservation(
                  entity_type,entity_id,name_form,display_name,normalized_key,
                  namespace_slot,source_ref,actor_ref,reason
                )
                VALUES(
                  'GEOGRAPHY',1,'canonical','Bypass Registry Test Road',
                  sw_names.normalize_name('Bypass Registry Test Road'),
                  'GLOBAL','fixture','ci','must use controlled routine'
                )
                """,
                (),
                "P0001",
            )

    def test_search_and_latest_status_are_safe_on_empty_registry(self):
        with self.connect() as conn:
            self.assertEqual(
                conn.execute("SELECT count(*) FROM sw_names.search_name('Saltwater')").fetchone()[0],
                0,
            )
            self.assertIsNone(
                conn.execute("SELECT sw_names.latest_status(9223372036854770000)").fetchone()[0]
            )

    def test_public_functions_are_security_definer_with_fixed_search_path(self):
        with self.connect() as conn:
            rows = conn.execute(
                """
                SELECT p.proname,p.prosecdef,COALESCE(array_to_string(p.proconfig,','),'')
                FROM pg_proc p
                JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='sw_names'
                  AND p.proname IN (
                    'reserve_name','reserve_business_name','reserve_text_entity_name',
                    'record_generation_batch','preflight_generation_batch',
                    'add_alias','change_status','search_name',
                    'search_business_name','search_text_entity_name','latest_status'
                  )
                """
            ).fetchall()
            self.assertEqual(len(rows), 11)
            for name, security_definer, config in rows:
                with self.subTest(function=name):
                    self.assertTrue(security_definer)
                    self.assertIn("search_path=pg_catalog,sw_names", config.replace(" ", ""))


if __name__ == "__main__":
    unittest.main()
