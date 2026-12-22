"""BP02 fresh-schema acceptance. All inserted data is rolled back or disposable-only; no production data is touched."""
from __future__ import annotations

import gzip
import hashlib
import io
import json
import os
import tarfile
import unittest
from pathlib import Path

import psycopg

from runtime.naming import GeneratedNameBatch
from runtime.postgres_naming import PostgresNameRegistry


DSN = os.environ.get("SALTWATER_NORMALIZER_PG_DSN")
ROOT = Path(__file__).resolve().parents[2]


class _RollbackTest(Exception):
    pass


@unittest.skipUnless(DSN, "set SALTWATER_NORMALIZER_PG_DSN for disposable BP02 schema acceptance")
class Bp02FreshSchemaTests(unittest.TestCase):
    def connect(self):
        return psycopg.connect(DSN)

    def rollback_test(self, conn, callback):
        with conn.transaction():
            try:
                with conn.transaction():
                    callback()
                    raise _RollbackTest()
            except _RollbackTest:
                pass

    def assert_sqlstate(self, conn, sql, params, expected):
        with conn.transaction():
            with self.assertRaises(psycopg.Error) as caught:
                with conn.transaction():
                    conn.execute(sql, params)
            self.assertEqual(caught.exception.sqlstate, expected)

    def set_name_context(self, conn, suffix):
        conn.execute(
            """
            SELECT set_config('sw_names.actor_ref',%s,true),
                   set_config('sw_names.reason',%s,true),
                   set_config('sw_names.source_ref',%s,true)
            """,
            ("BP02-SCHEMA-TESTER", "disposable BP02 schema acceptance", "BP02-SCHEMA-TEST:" + suffix),
        )

    def insert_version(self, conn, spatial_id, version_no, tick, name, parent_id=None, source_ref="BP02-SCHEMA-TEST"):
        conn.execute(
            """
            INSERT INTO sw_geo.version(
              spatial_id,version_no,effective_from_tick,parent_id,name,active,
              source_ref,reason_code
            ) VALUES(%s,%s,%s,%s,%s,true,%s,1)
            """,
            (spatial_id, version_no, tick, parent_id, name, source_ref),
        )

    def test_required_bp02_storage_relations_exist(self):
        required = {
            "entity", "version", "coordinate_reference", "source_archive",
            "road_profile", "network_node", "network_segment", "network_route",
            "network_route_node", "network_route_segment", "terrain_zone",
            "physical_feature", "bp02_parcel", "bp02_address", "parcel_profile",
            "address_profile", "parcel_dossier", "parcel_frontage_candidate",
            "parcel_access_location_candidate", "parcel_water_adjacency_candidate",
            "parcel_adjacency_candidate",
        }
        with self.connect() as conn:
            actual = {
                row[0] for row in conn.execute(
                    """
                    SELECT tablename FROM pg_tables
                    WHERE schemaname='sw_geo'
                    """
                ).fetchall()
            }
            self.assertTrue(required.issubset(actual), sorted(required-actual))

    def test_owner_contract_and_privilege_boundary(self):
        with self.connect() as conn:
            connected = conn.execute(
                """
                SELECT connected,owner_schema,owner_relation,identity_column,identity_kind
                FROM sw_names.entity_type_contract WHERE entity_type='GEOGRAPHY'
                """
            ).fetchone()
            self.assertEqual(connected, (True, "sw_geo", "entity", "spatial_id", "numeric"))
            self.assertFalse(conn.execute(
                "SELECT has_table_privilege('sw_game_command','sw_geo.entity','INSERT')"
            ).fetchone()[0])
            self.assertTrue(conn.execute(
                "SELECT has_table_privilege('sw_game_readonly','sw_geo.entity','SELECT')"
            ).fetchone()[0])
            self.assertTrue(conn.execute(
                "SELECT has_column_privilege('sw_names_owner','sw_geo.entity','spatial_id','SELECT')"
            ).fetchone()[0])
            self.assertTrue(conn.execute(
                "SELECT has_column_privilege('sw_names_owner','sw_geo.entity','name_lock_version','UPDATE')"
            ).fetchone()[0])
            self.assertTrue(conn.execute(
                "SELECT has_function_privilege('sw_geo_owner',"
                "'sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)','EXECUTE')"
            ).fetchone()[0])
            self.assertTrue(conn.execute(
                "SELECT has_table_privilege('sw_schema_verifier','sw_geo.source_archive','SELECT')"
            ).fetchone()[0])

    def test_version_insert_reserves_name_and_saltwater_is_two_roots_only(self):
        with self.connect() as conn:
            def run():
                self.set_name_context(conn, "roots")
                rows = []
                for code, kind in (("saltwater-state", 1), ("saltwater-city", 2)):
                    rows.append(conn.execute(
                        "INSERT INTO sw_geo.entity(entity_code,kind) VALUES(%s,%s) RETURNING spatial_id",
                        (code, kind),
                    ).fetchone()[0])
                for spatial_id in rows:
                    self.insert_version(conn, spatial_id, 1, 0, "Saltwater")
                matches = conn.execute(
                    "SELECT ambiguous FROM sw_names.search_name('Saltwater') ORDER BY reservation_id"
                ).fetchall()
                self.assertEqual(matches, [(True,), (True,)])

                third = conn.execute(
                    "INSERT INTO sw_geo.entity(entity_code,kind) VALUES('SW-TEST-THIRD-ROOT',3) RETURNING spatial_id"
                ).fetchone()[0]
                self.assert_sqlstate(
                    conn,
                    """
                    INSERT INTO sw_geo.version(
                      spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
                    ) VALUES(%s,1,0,NULL,'Saltwater',true,'BP02-SCHEMA-TEST:third',1)
                    """,
                    (third,),
                    "P0001",
                )
                self.assert_sqlstate(
                    conn,
                    """
                    SELECT sw_names.add_alias(
                      'GEOGRAPHY',%s,'Saltwater','BP02-SCHEMA-TEST:alias',
                      'BP02-SCHEMA-TESTER','alias rejection',0
                    )
                    """,
                    (rows[0],),
                    "P0001",
                )
            self.rollback_test(conn, run)

    def test_version_sequence_tick_and_parent_cycle_guards(self):
        with self.connect() as conn:
            def run():
                self.set_name_context(conn, "version-guards")
                a = conn.execute(
                    "INSERT INTO sw_geo.entity(entity_code,kind) VALUES('SW-TEST-PARENT-A',3) RETURNING spatial_id"
                ).fetchone()[0]
                b = conn.execute(
                    "INSERT INTO sw_geo.entity(entity_code,kind) VALUES('SW-TEST-PARENT-B',3) RETURNING spatial_id"
                ).fetchone()[0]
                self.insert_version(conn, a, 1, 10, "Test Parent A", b)
                self.assert_sqlstate(
                    conn,
                    """
                    INSERT INTO sw_geo.version(
                      spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
                    ) VALUES(%s,1,10,%s,'Test Parent B',true,'BP02-SCHEMA-TEST:cycle',1)
                    """,
                    (b, a),
                    "P0001",
                )

                c = conn.execute(
                    "INSERT INTO sw_geo.entity(entity_code,kind) VALUES('SW-TEST-SEQUENCE-C',3) RETURNING spatial_id"
                ).fetchone()[0]
                self.insert_version(conn, c, 1, 10, "Test Sequence C")
                self.assert_sqlstate(
                    conn,
                    """
                    INSERT INTO sw_geo.version(
                      spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
                    ) VALUES(%s,3,11,NULL,'Skipped Version',true,'BP02-SCHEMA-TEST:skip',1)
                    """,
                    (c,),
                    "P0001",
                )
                self.assert_sqlstate(
                    conn,
                    """
                    INSERT INTO sw_geo.version(
                      spatial_id,version_no,effective_from_tick,parent_id,name,active,source_ref,reason_code
                    ) VALUES(%s,2,9,NULL,'Backdated Version',true,'BP02-SCHEMA-TEST:backdate',1)
                    """,
                    (c,),
                    "P0001",
                )
            self.rollback_test(conn, run)

    def test_geography_identity_and_version_rows_are_append_only(self):
        with self.connect() as conn:
            def run():
                self.set_name_context(conn, "append-only")
                spatial_id = conn.execute(
                    "INSERT INTO sw_geo.entity(entity_code,kind) VALUES('SW-TEST-IMMUTABLE',3) RETURNING spatial_id"
                ).fetchone()[0]
                self.insert_version(conn, spatial_id, 1, 0, "Immutable Test Entity")
                self.assert_sqlstate(
                    conn,
                    "UPDATE sw_geo.entity SET kind=4 WHERE spatial_id=%s",
                    (spatial_id,),
                    "55000",
                )
                self.assert_sqlstate(
                    conn,
                    "UPDATE sw_geo.version SET name='Changed' WHERE spatial_id=%s AND version_no=1",
                    (spatial_id,),
                    "55000",
                )
                self.assert_sqlstate(
                    conn,
                    "DELETE FROM sw_geo.entity WHERE spatial_id=%s",
                    (spatial_id,),
                    "55000",
                )
                self.assert_sqlstate(conn, "TRUNCATE sw_geo.source_archive", (), "55000")
            self.rollback_test(conn, run)

    def test_postgres_naming_adapter_round_trips_geography_and_keeps_transaction_ownership(self):
        entity_code = "SW-TEST-POSTGRES-NAMING-ADAPTER"
        with self.connect() as conn:
            registry = PostgresNameRegistry(conn)

            def run():
                batch = GeneratedNameBatch(
                    domain="geography",
                    generator_version=1,
                    normalizer_version=1,
                    config_version="1",
                    seed=81273,
                    candidates=("Bluewater Quays", "Harbourlight Park"),
                    manifest_sha256=hashlib.sha256(b"bp02-postgres-adapter-fixture").hexdigest(),
                )
                batch_id = registry.record_generation_batch(
                    batch,
                    source_ref="BP02-POSTGRES-ADAPTER-TEST",
                    actor_ref="BP02-SCHEMA-TESTER",
                    reason="disposable PostgreSQL adapter integration",
                )
                self.assertEqual(
                    registry.preflight_generation_batch(batch_id, batch.candidates), 2
                )
                spatial_id = conn.execute(
                    "INSERT INTO sw_geo.entity(entity_code,kind) VALUES(%s,3) RETURNING spatial_id",
                    (entity_code,),
                ).fetchone()[0]
                reservation_id = registry.reserve(
                    "GEOGRAPHY",
                    spatial_id,
                    batch.candidates[0],
                    source_ref="BP02-POSTGRES-ADAPTER-TEST",
                    actor_ref="BP02-SCHEMA-TESTER",
                    reason="adapter round-trip acceptance",
                    effective_tick=0,
                    generation_batch_id=batch_id,
                )
                results = registry.search(batch.candidates[0])
                self.assertEqual(len(results), 1)
                self.assertEqual(results[0].reservation_id, reservation_id)
                self.assertEqual(results[0].entity_id, spatial_id)
                self.assertEqual(results[0].display_name, batch.candidates[0])

                with self.assertRaises(psycopg.Error) as business_error:
                    with conn.transaction():
                        registry.reserve_business(
                            "SWBIZ-TEST-0001",
                            "Adapter Test Business",
                            name_form="trading",
                            source_ref="BP02-POSTGRES-ADAPTER-TEST",
                            actor_ref="BP02-SCHEMA-TESTER",
                            reason="owner must remain disconnected",
                            effective_tick=0,
                        )
                self.assertEqual(business_error.exception.sqlstate, "55000")

                with self.assertRaises(psycopg.Error) as property_error:
                    with conn.transaction():
                        registry.reserve_text_entity(
                            "PROPERTY",
                            "SWPROP-TEST-0001",
                            "Adapter Test Property",
                            source_ref="BP02-POSTGRES-ADAPTER-TEST",
                            actor_ref="BP02-SCHEMA-TESTER",
                            reason="owner must remain disconnected",
                            effective_tick=0,
                        )
                self.assertEqual(property_error.exception.sqlstate, "55000")

            self.rollback_test(conn, run)
            self.assertEqual(
                conn.execute(
                    "SELECT count(*) FROM sw_geo.entity WHERE entity_code=%s",
                    (entity_code,),
                ).fetchone()[0],
                0,
            )

    def test_portable_parcel_address_bridge_enforces_parent(self):
        with self.connect() as conn:
            def run():
                conn.execute(
                    "INSERT INTO sw_geo.bp02_parcel(source_id,operational_status,record) "
                    "VALUES('SWP-TEST-0001','ACTIVE_IN_GAME','{}'::jsonb)"
                )
                conn.execute(
                    "INSERT INTO sw_geo.bp02_address(source_id,parcel_source_id,operational_status,record) "
                    "VALUES('SWA-TEST-0001','SWP-TEST-0001','ACTIVE_IN_GAME','{}'::jsonb)"
                )
                self.assert_sqlstate(
                    conn,
                    """
                    INSERT INTO sw_geo.bp02_address(source_id,parcel_source_id,operational_status,record)
                    VALUES('SWA-TEST-0002','SWP-NOT-FOUND','CANDIDATE','{}'::jsonb)
                    """,
                    (),
                    "23503",
                )
            self.rollback_test(conn, run)

    def test_source_archive_acceptance_uses_actual_repository_sources(self):
        files = [
            ROOT / "data/geography/saltwater-geography-v1.json",
            ROOT / "data/geography/saltwater-geography-v1-identity-map.json",
        ]
        buffer = io.BytesIO()
        with tarfile.open(fileobj=buffer, mode="w:gz") as archive:
            for path in files:
                data = path.read_bytes()
                info = tarfile.TarInfo(path.name)
                info.size = len(data)
                archive.addfile(info, io.BytesIO(data))
        payload = buffer.getvalue()
        digest = hashlib.sha256(payload).hexdigest()
        manifest = {
            "release_code": "SW-GEO-V1",
            "release_scope": "SOURCE_ARCHIVE_ONLY",
            "operational_geography_promoted": False,
            "identity_validation": {"resolved": 100, "unresolved": 0},
            "source_files": [p.name for p in files],
            "archive_sha256": digest,
        }
        with self.connect() as conn:
            def run():
                conn.execute(
                    """
                    INSERT INTO sw_geo.source_archive(
                      release_code,archive_format,compressed_bytes,compressed_payload,
                      uncompressed_bytes,source_file_count,release_scope,archive_sha256,source_manifest
                    ) VALUES(%s,'tar.gz',%s,%s,%s,%s,'SOURCE_ARCHIVE_ONLY',%s,%s::jsonb)
                    """,
                    (
                        manifest["release_code"], len(payload), payload,
                        len(gzip.decompress(payload)), len(files), digest,
                        json.dumps(manifest),
                    ),
                )
                sql = (ROOT / "tests/pkg001/bp02_geography_archive_acceptance.sql").read_text()
                acceptance_block = sql.partition("\nSELECT release_code")[0]
                conn.execute(acceptance_block)
            self.rollback_test(conn, run)


if __name__ == "__main__":
    unittest.main()
