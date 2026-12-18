-- BP03 native sourced knowledge and attribute-claim writers.
BEGIN;
INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('PERSON_KNOWLEDGE_ACQUIRED','A person acquired sourced information within their knowledge boundary'),
 ('PERSON_ATTRIBUTE_CLAIM_RECORDED','A sourced person attribute claim was recorded')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_bp03.record_person_knowledge(
 p_person_id integer,p_knowledge_kind text,p_information_ref text,p_source_event_id bigint,
 p_source_person_id integer,p_acquired_tick bigint,p_confidence numeric,p_source_ref text,
 p_actor_ref text,p_reason text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE v_tick bigint; v_source_tick bigint; v_event bigint; v_id bigint;
 v_life smallint; x sw_bp03.person_knowledge%ROWTYPE;
BEGIN
 IF p_person_id IS NULL OR p_knowledge_kind NOT IN ('observed','received','inferred')
  OR p_information_ref IS NULL OR length(btrim(p_information_ref)) NOT BETWEEN 1 AND 240
  OR p_source_event_id IS NULL OR p_acquired_tick IS NULL OR p_acquired_tick<0
  OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'knowledge, source event, acquisition tick and provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:KNOWLEDGE:'||p_source_ref,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'knowledge recipient does not exist'; END IF;
 SELECT life_status INTO v_life FROM sw_bp03.person_lifecycle WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND OR v_life<>1 THEN RAISE EXCEPTION 'knowledge recipient must be living'; END IF;
 IF p_source_person_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM sw_bp03.person WHERE person_id=p_source_person_id)
  THEN RAISE EXCEPTION 'knowledge source person does not exist'; END IF;
 SELECT * INTO x FROM sw_bp03.person_knowledge WHERE source_ref=p_source_ref;
 IF FOUND THEN
  IF ROW(x.person_id,x.knowledge_kind,x.information_ref,x.source_event_id,x.source_person_id,
   x.acquired_tick,x.confidence,x.actor_ref,x.reason) IS DISTINCT FROM
   ROW(p_person_id,p_knowledge_kind,p_information_ref,p_source_event_id,p_source_person_id,
   p_acquired_tick,p_confidence,p_actor_ref,p_reason) THEN RAISE EXCEPTION 'knowledge replay conflicts'; END IF;
  RETURN x.knowledge_id;
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 SELECT world_tick INTO v_source_tick FROM sw_core.simulation_event WHERE event_id=p_source_event_id;
 IF NOT FOUND OR v_source_tick>p_acquired_tick THEN
  RAISE EXCEPTION 'knowledge source event must exist no later than acquisition';
 END IF;
 IF p_acquired_tick>v_tick THEN RAISE EXCEPTION 'knowledge cannot be acquired in the future'; END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('knowledge_kind',p_knowledge_kind,'information_ref',p_information_ref,
   'source_event_id',p_source_event_id,'source_person_id',p_source_person_id,
   'acquired_tick',p_acquired_tick,'confidence',p_confidence,'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:KNOWLEDGE:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='PERSON_KNOWLEDGE_ACQUIRED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'knowledge event type missing'; END IF;
 INSERT INTO sw_bp03.person_knowledge(person_id,knowledge_kind,information_ref,source_event_id,
  source_person_id,acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id)
 VALUES(p_person_id,p_knowledge_kind,p_information_ref,p_source_event_id,p_source_person_id,
  p_acquired_tick,v_tick,p_confidence,p_source_ref,p_actor_ref,p_reason,v_event)
 RETURNING knowledge_id INTO v_id;
 RETURN v_id;
END
$fn$;

CREATE FUNCTION sw_bp03.record_person_attribute_claim(
 p_person_id integer,p_attribute_code text,p_attribute_value jsonb,p_claim_status text,
 p_confidence numeric,p_effective_tick bigint,p_source_event_id bigint,
 p_supersedes_claim_id bigint,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE v_tick bigint; v_source_tick bigint; v_event bigint; v_id bigint;
 x sw_bp03.person_attribute_claim%ROWTYPE; prior sw_bp03.person_attribute_claim%ROWTYPE;
BEGIN
 IF p_person_id IS NULL OR p_attribute_code NOT IN (
  'preferred_name','language','nationality_descriptor','birth_date','birth_place_ref','age_range',
  'occupation_ref','education_ref','skill_ref','routine_preference','residency_descriptor')
  OR p_attribute_value IS NULL OR p_attribute_value='null'::jsonb
  OR p_claim_status NOT IN ('confirmed','estimated','reported','disputed')
  OR p_confidence IS NULL OR p_confidence NOT BETWEEN 0 AND 1
  OR p_effective_tick IS NULL OR p_effective_tick<0 OR p_source_event_id IS NULL
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'attribute claim, effective tick and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:ATTRIBUTE-SOURCE:'||p_source_ref,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO x FROM sw_bp03.person_attribute_claim WHERE source_ref=p_source_ref;
 IF FOUND THEN
  IF ROW(x.person_id,x.attribute_code,x.attribute_value,x.claim_status,x.confidence,
   x.effective_tick,x.source_event_id,x.supersedes_claim_id,x.actor_ref,x.reason) IS DISTINCT FROM
   ROW(p_person_id,p_attribute_code,p_attribute_value,p_claim_status,p_confidence,
   p_effective_tick,p_source_event_id,p_supersedes_claim_id,p_actor_ref,p_reason)
   THEN RAISE EXCEPTION 'attribute claim replay conflicts'; END IF;
  RETURN x.claim_id;
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 IF p_effective_tick>v_tick THEN RAISE EXCEPTION 'attribute cannot be effective in the future'; END IF;
 SELECT world_tick INTO v_source_tick FROM sw_core.simulation_event WHERE event_id=p_source_event_id;
 IF NOT FOUND OR v_source_tick>p_effective_tick THEN
  RAISE EXCEPTION 'attribute source event must occur no later than effective tick';
 END IF;
 IF p_supersedes_claim_id IS NOT NULL THEN
  PERFORM pg_advisory_xact_lock(hashtextextended(
   'SW-BP03:ATTRIBUTE-CHAIN:'||p_person_id||':'||p_attribute_code,0));
  SELECT * INTO prior FROM sw_bp03.person_attribute_claim
   WHERE claim_id=p_supersedes_claim_id FOR UPDATE;
  IF NOT FOUND OR prior.person_id<>p_person_id OR prior.attribute_code<>p_attribute_code
   THEN RAISE EXCEPTION 'superseded claim must belong to same person and attribute'; END IF;
  IF p_effective_tick<prior.effective_tick THEN
   RAISE EXCEPTION 'replacement cannot predate superseded claim'; END IF;
  IF EXISTS(SELECT 1 FROM sw_bp03.person_attribute_claim WHERE supersedes_claim_id=p_supersedes_claim_id)
   THEN RAISE EXCEPTION 'claim already has a successor'; END IF;
 END IF;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('attribute_code',p_attribute_code,'attribute_value',p_attribute_value,
   'claim_status',p_claim_status,'confidence',p_confidence,'effective_tick',p_effective_tick,
   'source_event_id',p_source_event_id,'supersedes_claim_id',p_supersedes_claim_id,
   'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:ATTRIBUTE:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='PERSON_ATTRIBUTE_CLAIM_RECORDED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'attribute event type missing'; END IF;
 INSERT INTO sw_bp03.person_attribute_claim(person_id,attribute_code,attribute_value,
  claim_status,confidence,effective_tick,recorded_tick,source_event_id,supersedes_claim_id,
  source_ref,actor_ref,reason,event_id)
 VALUES(p_person_id,p_attribute_code,p_attribute_value,p_claim_status,p_confidence,p_effective_tick,
  v_tick,p_source_event_id,p_supersedes_claim_id,p_source_ref,p_actor_ref,p_reason,v_event)
 RETURNING claim_id INTO v_id;
 RETURN v_id;
END
$fn$;

CREATE VIEW sw_bp03.person_knowledge_summary AS
SELECT person_id,count(*)::bigint AS knowledge_item_count,max(acquired_tick) AS latest_acquisition_tick
FROM sw_bp03.person_knowledge GROUP BY person_id;
CREATE VIEW sw_bp03.person_attribute_claim_current AS
SELECT c.* FROM sw_bp03.person_attribute_claim c
JOIN sw_runtime.state rs ON rs.singleton=1 AND c.effective_tick<=rs.world_tick
WHERE NOT EXISTS(SELECT 1 FROM sw_bp03.person_attribute_claim n
 WHERE n.supersedes_claim_id=c.claim_id AND n.effective_tick<=rs.world_tick);
CREATE VIEW sw_bp03.person_attribute_claim_summary AS
SELECT person_id,attribute_code,count(*)::bigint AS claim_count,
 count(*) FILTER(WHERE claim_status='disputed')::bigint AS disputed_claim_count,
 max(effective_tick) AS latest_effective_tick
FROM sw_bp03.person_attribute_claim GROUP BY person_id,attribute_code;

CREATE TRIGGER person_knowledge_immutable BEFORE UPDATE OR DELETE ON sw_bp03.person_knowledge
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();
CREATE TRIGGER person_attribute_claim_immutable BEFORE UPDATE OR DELETE ON sw_bp03.person_attribute_claim
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_append_only_mutation();

REVOKE ALL ON FUNCTION sw_bp03.record_person_knowledge(integer,text,text,bigint,integer,bigint,numeric,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.record_person_attribute_claim(integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text)
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_bp03.record_person_knowledge(integer,text,text,bigint,integer,bigint,numeric,text,text,text)
 TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.record_person_attribute_claim(integer,text,jsonb,text,numeric,bigint,bigint,bigint,text,text,text)
 TO sw_game_command;
COMMIT;