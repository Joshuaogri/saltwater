-- BP03 native simulation, routine and movement writers for the clean schema.
BEGIN;
INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PERSON_DETAIL_TIER_CHANGED','A person simulation detail tier changed'),
 ('PERSON_PERSISTENTLY_PROMOTED','A person was permanently promoted for simulation relevance'),
 ('PERSON_ROUTINE_RECORDED','A sourced person routine or schedule was recorded'),
 ('PERSON_MOVEMENT_RECORDED','A sourced person movement observation or estimate was recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_bp03.set_person_detail_tier(
 p_person_id integer,p_detail_tier smallint,p_trigger_kind text,p_trigger_ref text,
 p_reason text,p_actor_ref text,p_source_ref text
) RETURNS smallint LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE s sw_bp03.person_simulation_profile%ROWTYPE; v_tick bigint; v_event bigint; v_key text;
BEGIN
 IF p_person_id IS NULL OR p_detail_tier NOT BETWEEN 0 AND 3
  OR p_trigger_kind IS NULL OR length(btrim(p_trigger_kind)) NOT BETWEEN 1 AND 80
  OR p_trigger_ref IS NULL OR length(btrim(p_trigger_ref)) NOT BETWEEN 1 AND 200
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200 THEN
  RAISE EXCEPTION 'person, valid tier and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:TIER:'||p_person_id||':'||p_source_ref,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO s FROM sw_bp03.person_simulation_profile WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN
  SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
  INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
   source_ref,attributes,idempotency_key)
  SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
   jsonb_build_object('prior_tier',NULL,'new_tier',p_detail_tier,'trigger_kind',p_trigger_kind,
    'trigger_ref',p_trigger_ref,'reason',p_reason,'actor_ref',p_actor_ref),
   'SW-BP03:DETAIL-TIER:'||p_person_id||':'||p_source_ref
  FROM sw_core.event_type WHERE event_code='PERSON_DETAIL_TIER_CHANGED'
  RETURNING event_id INTO v_event;
  IF v_event IS NULL THEN RAISE EXCEPTION 'detail-tier event type missing'; END IF;
  INSERT INTO sw_bp03.person_simulation_profile(person_id,detail_tier,tier_reason,effective_tick,last_event_id)
  VALUES(p_person_id,p_detail_tier,p_reason,v_tick,v_event);
  INSERT INTO sw_bp03.person_simulation_event(event_id,person_id,prior_tier,new_tier,
   trigger_kind,trigger_ref,reason,actor_ref,effective_tick)
  VALUES(v_event,p_person_id,NULL,p_detail_tier,p_trigger_kind,p_trigger_ref,p_reason,p_actor_ref,v_tick);
  RETURN p_detail_tier;
 END IF;
 IF s.detail_tier=3 AND p_detail_tier<3 THEN RAISE EXCEPTION 'tier 3 is permanent'; END IF;
 v_key:='SW-BP03:DETAIL-TIER:'||p_person_id||':'||p_source_ref;
 IF s.detail_tier=p_detail_tier THEN RETURN s.detail_tier; END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('prior_tier',s.detail_tier,'new_tier',p_detail_tier,
   'trigger_kind',p_trigger_kind,'trigger_ref',p_trigger_ref,'reason',p_reason,'actor_ref',p_actor_ref),v_key
 FROM sw_core.event_type WHERE event_code='PERSON_DETAIL_TIER_CHANGED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'detail-tier event type missing'; END IF;
 UPDATE sw_bp03.person_simulation_profile SET detail_tier=p_detail_tier,tier_reason=p_reason,
  effective_tick=v_tick,last_event_id=v_event,updated_at=transaction_timestamp()
 WHERE person_id=p_person_id;
 INSERT INTO sw_bp03.person_simulation_event(event_id,person_id,prior_tier,new_tier,
  trigger_kind,trigger_ref,reason,actor_ref,effective_tick)
 VALUES(v_event,p_person_id,s.detail_tier,p_detail_tier,p_trigger_kind,p_trigger_ref,p_reason,p_actor_ref,v_tick);
 RETURN p_detail_tier;
END
$fn$;

CREATE FUNCTION sw_bp03.promote_person_persistently(
 p_person_id integer,p_trigger_kind text,p_trigger_ref text,p_reason text,
 p_actor_ref text,p_source_ref text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE v_tick bigint; v_event bigint;
BEGIN
 IF p_person_id IS NULL OR p_trigger_kind IS NULL OR length(btrim(p_trigger_kind)) NOT BETWEEN 1 AND 80
  OR p_trigger_ref IS NULL OR length(btrim(p_trigger_ref)) NOT BETWEEN 1 AND 200
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200 THEN
  RAISE EXCEPTION 'person and bounded promotion provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:PROMOTION:'||p_person_id,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 IF EXISTS(SELECT 1 FROM sw_bp03.person_relevance_promotion WHERE person_id=p_person_id) THEN RETURN false; END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('trigger_kind',p_trigger_kind,'trigger_ref',p_trigger_ref,
   'reason',p_reason,'actor_ref',p_actor_ref,'permanent',true),'SW-BP03:PROMOTION:'||p_person_id
 FROM sw_core.event_type WHERE event_code='PERSON_PERSISTENTLY_PROMOTED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'promotion event type missing'; END IF;
 INSERT INTO sw_bp03.person_relevance_promotion(person_id,promoted_tick,trigger_kind,
  trigger_ref,reason,actor_ref,event_id)
 VALUES(p_person_id,v_tick,p_trigger_kind,p_trigger_ref,p_reason,p_actor_ref,v_event);
 PERFORM sw_bp03.set_person_detail_tier(p_person_id,3::smallint,p_trigger_kind,p_trigger_ref,
  'Permanent police-relevance promotion: '||p_reason,p_actor_ref,p_source_ref||':tier3');
 RETURN true;
END
$fn$;

CREATE FUNCTION sw_bp03.record_person_routine(
 p_person_id integer,p_routine_code text,p_location_ref text,p_schedule_spec jsonb,
 p_valid_from_tick bigint,p_valid_to_tick bigint,p_supersedes_routine_id bigint,
 p_source_ref text,p_actor_ref text,p_reason text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE v_tick bigint; v_event bigint; v_id bigint; x sw_bp03.person_routine%ROWTYPE;
 y sw_bp03.person_routine%ROWTYPE;
BEGIN
 IF p_person_id IS NULL OR p_routine_code IS NULL OR length(btrim(p_routine_code)) NOT BETWEEN 1 AND 80
  OR p_location_ref IS NULL OR length(btrim(p_location_ref)) NOT BETWEEN 1 AND 200
  OR p_schedule_spec IS NULL OR jsonb_typeof(p_schedule_spec)<>'object'
  OR p_valid_from_tick IS NULL OR p_valid_from_tick<0
  OR (p_valid_to_tick IS NOT NULL AND p_valid_to_tick<=p_valid_from_tick)
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'routine, schedule, validity and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:ROUTINE:'||p_person_id||':'||p_routine_code,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO x FROM sw_bp03.person_routine WHERE source_ref=p_source_ref;
 IF FOUND THEN
  IF ROW(x.person_id,x.routine_code,x.location_ref,x.schedule_spec,x.valid_from_tick,x.valid_to_tick,
    x.supersedes_routine_id,x.actor_ref,x.reason) IS DISTINCT FROM
   ROW(p_person_id,p_routine_code,p_location_ref,p_schedule_spec,p_valid_from_tick,p_valid_to_tick,
    p_supersedes_routine_id,p_actor_ref,p_reason) THEN RAISE EXCEPTION 'routine replay conflicts'; END IF;
  RETURN x.routine_id;
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF p_valid_from_tick<v_tick THEN RAISE EXCEPTION 'routine cannot begin before current tick'; END IF;
 IF p_supersedes_routine_id IS NOT NULL THEN
  SELECT * INTO y FROM sw_bp03.person_routine WHERE routine_id=p_supersedes_routine_id
   AND person_id=p_person_id AND routine_code=p_routine_code FOR UPDATE;
  IF NOT FOUND OR p_valid_from_tick<y.valid_from_tick THEN RAISE EXCEPTION 'invalid routine predecessor'; END IF;
  IF EXISTS(SELECT 1 FROM sw_bp03.person_routine WHERE supersedes_routine_id=p_supersedes_routine_id)
   THEN RAISE EXCEPTION 'routine already has a successor'; END IF;
 ELSIF EXISTS(SELECT 1 FROM sw_bp03.person_routine r WHERE r.person_id=p_person_id
  AND r.routine_code=p_routine_code AND (r.valid_to_tick IS NULL OR r.valid_to_tick>p_valid_from_tick)
  AND r.valid_from_tick<COALESCE(p_valid_to_tick,9223372036854775807)
  AND NOT EXISTS(SELECT 1 FROM sw_bp03.person_routine n WHERE n.supersedes_routine_id=r.routine_id)) THEN
  RAISE EXCEPTION 'overlapping routine requires explicit supersession';
 END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('routine_code',p_routine_code,'location_ref',p_location_ref,
   'schedule_spec',p_schedule_spec,'valid_from_tick',p_valid_from_tick,'valid_to_tick',p_valid_to_tick,
   'supersedes_routine_id',p_supersedes_routine_id,'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:ROUTINE:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='PERSON_ROUTINE_RECORDED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'routine event type missing'; END IF;
 INSERT INTO sw_bp03.person_routine(person_id,routine_code,location_ref,schedule_spec,
  valid_from_tick,valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick)
 VALUES(p_person_id,p_routine_code,p_location_ref,p_schedule_spec,p_valid_from_tick,p_valid_to_tick,
  p_supersedes_routine_id,p_source_ref,p_actor_ref,p_reason,v_event,v_tick)
 RETURNING routine_id INTO v_id;
 RETURN v_id;
END
$fn$;

CREATE FUNCTION sw_bp03.record_person_movement(
 p_person_id integer,p_from_location_ref text,p_to_location_ref text,p_movement_kind text,
 p_travel_mode text,p_confidence numeric,p_occurred_tick bigint,p_source_ref text,
 p_actor_ref text,p_reason text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE v_tick bigint; v_event bigint; v_id bigint; x sw_bp03.person_movement%ROWTYPE;
BEGIN
 IF p_person_id IS NULL OR p_from_location_ref IS NULL OR length(btrim(p_from_location_ref)) NOT BETWEEN 1 AND 200
  OR p_to_location_ref IS NULL OR length(btrim(p_to_location_ref)) NOT BETWEEN 1 AND 200
  OR p_from_location_ref=p_to_location_ref
  OR p_movement_kind NOT IN ('observed','estimated','verified')
  OR p_travel_mode NOT IN ('walking','cycling','driving','public_transport','other','unknown')
  OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1 OR p_occurred_tick IS NULL OR p_occurred_tick<0
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'movement, time, confidence and bounded provenance are required';
 END IF;
 IF p_movement_kind='verified' AND p_confidence<>1 THEN RAISE EXCEPTION 'verified movement requires confidence 1'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:MOVEMENT:'||p_person_id,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO x FROM sw_bp03.person_movement WHERE source_ref=p_source_ref;
 IF FOUND THEN
  IF ROW(x.person_id,x.from_location_ref,x.to_location_ref,x.movement_kind,x.travel_mode,
    x.confidence,x.occurred_tick,x.actor_ref,x.reason) IS DISTINCT FROM
   ROW(p_person_id,p_from_location_ref,p_to_location_ref,p_movement_kind,p_travel_mode,
    p_confidence,p_occurred_tick,p_actor_ref,p_reason) THEN RAISE EXCEPTION 'movement replay conflicts'; END IF;
  RETURN x.movement_id;
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF p_occurred_tick>v_tick THEN RAISE EXCEPTION 'movement cannot be in future'; END IF;
 IF EXISTS(SELECT 1 FROM sw_bp03.person_movement WHERE person_id=p_person_id AND occurred_tick>p_occurred_tick)
  THEN RAISE EXCEPTION 'movement chronology cannot move backwards'; END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('from_location_ref',p_from_location_ref,'to_location_ref',p_to_location_ref,
   'movement_kind',p_movement_kind,'travel_mode',p_travel_mode,'confidence',p_confidence,
   'occurred_tick',p_occurred_tick,'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:MOVEMENT:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='PERSON_MOVEMENT_RECORDED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'movement event type missing'; END IF;
 INSERT INTO sw_bp03.person_movement(person_id,from_location_ref,to_location_ref,movement_kind,
  travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id)
 VALUES(p_person_id,p_from_location_ref,p_to_location_ref,p_movement_kind,p_travel_mode,
  p_confidence,p_occurred_tick,v_tick,p_source_ref,p_actor_ref,p_reason,v_event)
 RETURNING movement_id INTO v_id;
 RETURN v_id;
END
$fn$;

CREATE VIEW sw_bp03.person_routine_current AS
SELECT r.* FROM sw_bp03.person_routine r
WHERE r.valid_from_tick<=(SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
 AND (r.valid_to_tick IS NULL OR r.valid_to_tick>(SELECT world_tick FROM sw_runtime.state WHERE singleton=1))
 AND NOT EXISTS(SELECT 1 FROM sw_bp03.person_routine n WHERE n.supersedes_routine_id=r.routine_id
  AND n.valid_from_tick<=(SELECT world_tick FROM sw_runtime.state WHERE singleton=1));
CREATE VIEW sw_bp03.person_movement_summary AS
SELECT person_id,count(*)::bigint AS movement_event_count,max(occurred_tick) AS latest_movement_tick
FROM sw_bp03.person_movement GROUP BY person_id;

REVOKE ALL ON FUNCTION sw_bp03.set_person_detail_tier(integer,smallint,text,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.promote_person_persistently(integer,text,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.record_person_routine(integer,text,text,jsonb,bigint,bigint,bigint,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.record_person_movement(integer,text,text,text,text,numeric,bigint,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_bp03.set_person_detail_tier(integer,smallint,text,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.promote_person_persistently(integer,text,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.record_person_routine(integer,text,text,jsonb,bigint,bigint,bigint,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.record_person_movement(integer,text,text,text,text,numeric,bigint,text,text,text) TO sw_game_command;
COMMIT;