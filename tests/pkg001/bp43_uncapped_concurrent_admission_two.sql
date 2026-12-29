-- Second concurrent uncapped resident admission; run in its own psql session.
\set ON_ERROR_STOP on
DO $concurrent_two$
DECLARE v_person integer; v_after integer;
BEGIN
  v_person:=sw_people.create_person('BP43','ConcurrentTwo','BP43-UNCAPPED:CONCURRENT:TWO','test:bp43','Concurrent valid resident admission two above 10,000');
  v_after:=sw_people.set_population_qualifications(v_person,true,false,false,'BP43-UNCAPPED:CONCURRENT:TWO:QUALIFICATION','test:bp43','Concurrent valid resident admission above 10,000');
  IF v_after<10001 THEN RAISE EXCEPTION 'second concurrent admission did not exceed 10,000: %',v_after; END IF;
END
$concurrent_two$;
