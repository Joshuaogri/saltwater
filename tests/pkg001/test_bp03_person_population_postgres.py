"""Disposable PostgreSQL integration for BP03 person and population foundation."""
import os
import unittest
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP03PersonPopulationFoundationTests(unittest.TestCase):
    def test_canonical_person_name_population_union_and_death(self):
        dsn=os.environ["DATABASE_URL"]
        source=f"bp03-test:{uuid4().hex}"
        with psycopg.connect(dsn) as conn:
            person_id=conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s,%s)",
                ("Amina","Okafor",source,"test:bp03","Disposable BP03 foundation test",None),
            ).fetchone()[0]
            replay=conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s,%s)",
                ("Amina","Okafor",source,"test:bp03","Disposable BP03 foundation replay",None),
            ).fetchone()[0]
            self.assertEqual(person_id,replay)
            count=conn.execute(
                "SELECT sw_people.set_population_qualifications(%s,true,false,false,%s,%s,%s)",
                (person_id,source+":resident","test:bp03","Usual resident qualification"),
            ).fetchone()[0]
            self.assertEqual(count,1)
            count=conn.execute(
                "SELECT sw_people.set_population_qualifications(%s,true,true,false,%s,%s,%s)",
                (person_id,source+":present","test:bp03","Overlapping physical presence"),
            ).fetchone()[0]
            self.assertEqual(count,1)
            reservation=conn.execute(
                "SELECT count(*) FROM sw_names.name_reservation WHERE entity_type='PERSON' AND entity_id=%s AND status='active'",
                (person_id,),
            ).fetchone()[0]
            self.assertEqual(reservation,1)
            summary=conn.execute(
                "SELECT total_living_countable,usual_residents,physically_present FROM sw_people.population_summary"
            ).fetchone()
            self.assertEqual(summary,(1,1,1))
            count=conn.execute(
                "SELECT sw_people.record_person_death(%s,%s,%s,%s)",
                (person_id,source+":death","test:bp03","Disposable death lifecycle test"),
            ).fetchone()[0]
            self.assertEqual(count,0)
            state=conn.execute(
                "SELECT life_status,scope_status,usual_resident,physically_present,active_police_service "
                "FROM sw_people.population_state WHERE person_id=%s",(person_id,),
            ).fetchone()
            self.assertEqual(state,(2,0,False,False,False))
            history=conn.execute(
                "SELECT count(*) FROM sw_people.population_history WHERE person_id=%s",(person_id,),
            ).fetchone()[0]
            self.assertEqual(history,3)


if __name__ == "__main__":
    unittest.main()
