import os
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor
import psycopg

class UncappedPopulationConcurrencyTests(unittest.TestCase):
    def test_two_simultaneous_admissions_above_10000_are_both_counted(self):
        def connect():
            return psycopg.connect(host=os.environ["PGHOST"],port=os.environ["PGPORT"],
                user=os.environ["PGUSER"],password=os.environ["PGPASSWORD"],dbname=os.environ["PGDATABASE"])
        barrier=threading.Barrier(2)
        def attempt(number):
            conn=connect()
            try:
                with conn:
                    barrier.wait(timeout=30)
                    with conn.cursor() as cur:
                        cur.execute("SELECT world_tick FROM sw_runtime.state WHERE singleton=1 AND state=2 AND player_present=true")
                        current_tick=cur.fetchone()[0]
                        cur.execute("INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,source_ref) "
                            "SELECT event_type_id,now(),%s,'SW-DB-001:cap-race-person-created:'||%s FROM sw_core.event_type "
                            "WHERE event_code='PERSON_CREATED' RETURNING event_id",(current_tick,number))
                        created_event=cur.fetchone()[0]
                        cur.execute("INSERT INTO sw_people.person(given_name,family_name,created_tick,source_ref,last_event_id) "
                            "VALUES ('Concurrent','Attempt-'||substr(md5(%s::text),1,12),%s,'SW-BP03:cap-race-person:'||%s,%s) RETURNING person_id",
                            (number,current_tick,number,created_event))
                        person_id=cur.fetchone()[0]
                        cur.execute("INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,source_ref) "
                            "SELECT event_type_id,now(),%s,'SW-DB-001:cap-race-population-state:'||%s FROM sw_core.event_type "
                            "WHERE event_code='POPULATION_STATE_CHANGED' RETURNING event_id",(current_tick,number))
                        population_event=cur.fetchone()[0]
                        cur.execute("INSERT INTO sw_people.population_state "
                            "(person_id,life_status,scope_status,effective_tick,last_event_id,usual_resident) "
                            "VALUES (%s,1,1,%s,%s,true)",(person_id,current_tick,population_event))
                return "admitted"
            except psycopg.Error as exc:
                return f"rejected:{exc.sqlstate}"
            finally: conn.close()
        with ThreadPoolExecutor(max_workers=2) as pool: outcomes=list(pool.map(attempt,(1,2)))
        self.assertEqual(outcomes.count("admitted"),2,outcomes)
        self.assertEqual(sum(x.startswith("rejected:") for x in outcomes),0,outcomes)
        conn=connect()
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT living_included FROM sw_people.population_counter WHERE singleton=1")
                self.assertEqual(cur.fetchone()[0],10002)
                cur.execute("SELECT count(*) FROM sw_people.population_state WHERE life_status=1 AND "
                    "(usual_resident OR physically_present OR active_police_service)")
                self.assertEqual(cur.fetchone()[0],10000)
                cur.execute("SELECT count(*) FROM sw_people.person")
                self.assertEqual(cur.fetchone()[0],10000)
        finally: conn.close()

if __name__=="__main__": unittest.main()
