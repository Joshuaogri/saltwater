"""Disposable PostgreSQL integration for BP03 unit-level residence references."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
    from psycopg.types.json import Jsonb
except ImportError:
    psycopg = None
    Jsonb = None

from runtime.opening_resident_dwelling_allocation import build_opening_resident_dwelling_allocation


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP03ResidenceUnitReferenceTests(unittest.TestCase):
    def test_permanent_residence_persists_exact_bp04_unit_and_bp02_crosswalk(self):
        dsn=os.environ["DATABASE_URL"]
        allocation=build_opening_resident_dwelling_allocation()
        row=allocation["records"][0]
        property_hash=allocation["source_datasets"]["property_world"]["compressed_sha256"]
        allocation_hash=allocation["manifest_sha256"]
        with psycopg.connect(dsn) as conn:
            conn.execute(
                "INSERT INTO sw_geo.bp02_parcel(source_id,operational_status,record) VALUES(%s,'ACTIVE_IN_GAME',%s)",
                (row["bp02_parcel_source_id"],Jsonb({"source_candidate_parcel_id":row["source_candidate_parcel_id"]})),
            )
            conn.execute(
                "INSERT INTO sw_geo.bp02_address(source_id,parcel_source_id,operational_status,record) VALUES(%s,%s,'ACTIVE_IN_GAME',%s)",
                (row["bp02_address_source_id"],row["bp02_parcel_source_id"],
                 Jsonb({"source_address_id":row["bp04_address_id"],
                        "source_candidate_parcel_id":row["source_candidate_parcel_id"],
                        "source_address_attributes":{"source_ref":row["bp04_address_source_ref"]}})),
            )
            source=f"bp03-residence-test:{uuid4().hex}"
            person_id=conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s,%s)",
                ("Chidi","Nwosu",source,"test:bp03-residence","Unit-level residence integration test",None),
            ).fetchone()[0]
            residence_id=conn.execute(
                "SELECT sw_people.set_person_residence(%s,%s,'permanent',%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (person_id,row["bp02_address_source_id"],"SW-BP03:OPENING-RESIDENCE:"+row["allocation_ref"],
                 "test:bp03-residence","Unit-level residence integration test",
                 row["unit_id"],row["property_id"],row["building_id"],row["premises_id"],
                 row["bp04_address_id"],row["source_candidate_parcel_id"],row["bp04_address_source_ref"],
                 row["bp02_parcel_source_id"],property_hash,allocation_hash),
            ).fetchone()[0]
            replay_id=conn.execute(
                "SELECT sw_people.set_person_residence(%s,%s,'permanent',%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                (person_id,row["bp02_address_source_id"],"SW-BP03:OPENING-RESIDENCE:"+row["allocation_ref"],
                 "test:bp03-residence","Unit-level residence integration replay",
                 row["unit_id"],row["property_id"],row["building_id"],row["premises_id"],
                 row["bp04_address_id"],row["source_candidate_parcel_id"],row["bp04_address_source_ref"],
                 row["bp02_parcel_source_id"],property_hash,allocation_hash),
            ).fetchone()[0]
            self.assertEqual(residence_id,replay_id)
            saved=conn.execute(
                "SELECT residence_kind,residence_status,bp04_unit_source_id,bp04_property_source_id,"
                "bp04_building_source_id,bp04_premises_source_id,bp04_property_world_sha256,"
                "bp03_allocation_manifest_sha256 FROM sw_people.person_residence WHERE residence_id=%s",
                (residence_id,),
            ).fetchone()
            self.assertEqual(saved,("permanent","current",row["unit_id"],row["property_id"],
                row["building_id"],row["premises_id"],property_hash,allocation_hash))
            count=conn.execute("SELECT living_included FROM sw_people.population_counter WHERE singleton=1").fetchone()[0]
            self.assertEqual(count,1)


if __name__ == "__main__":
    unittest.main()
