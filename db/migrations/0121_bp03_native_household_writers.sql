-- Saltwater migration 0121: BP03-native household, membership and address crosswalk writers.
-- Clean-schema implementation; all domain records live in sw_bp03.
BEGIN;

DO $preflight$
BEGIN
 IF to_regclass('sw_bp03.household') IS NULL OR to_regclass('sw_bp03.household_membership') IS NULL
  OR to_regclass('sw_bp03.household_event') IS NULL
  OR to_regclass('sw_property.unit_space') IS NULL
  OR to_regclass('sw_property.property_site') IS NULL
  OR to_regclass('sw_property.street_address') IS NULL
  OR to_regclass('sw_geo.bp02_address') IS NULL
  OR to_regclass('sw_geo.bp02_parcel') IS NULL THEN
  RAISE EXCEPTION 'BP03 household requires clean schema, BP04 property and BP02 geography';
 END IF;
END
$preflight$;

CREATE TABLE sw_bp03.bp04_bp02_address_link (
 bp04_address_id text PRIMARY KEY REFERENCES sw_property.street_address(address_id),
 bp02_address_source_id text NOT NULL UNIQUE REFERENCES sw_geo.bp02_address(source_id),
 parcel_source_id text NOT NULL REFERENCES sw_geo.bp02_parcel(source_id),
 source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
 evidence_ref text NOT NULL CHECK(length(btrim(evidence_ref)) BETWEEN 1 AND 240),
 actor_ref text NOT NULL CHECK(length(btrim(actor_ref)) BETWEEN 1 AND 120),
 linked_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

CREATE FUNCTION sw_bp03.link_bp04_bp02_address(
 p_bp04_address_id text,p_bp02_address_source_id text,p_parcel_source_id text,
 p_source_ref text,p_evidence_ref text,p_actor_ref text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_geo,sw_property
AS $fn$
DECLARE v_property_address text; v_parcel text; v_existing sw_bp03.bp04_bp02_address_link%ROWTYPE;
BEGIN
 IF p_bp04_address_id IS NULL OR p_bp02_address_source_id IS NULL OR p_parcel_source_id IS NULL
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_evidence_ref IS NULL OR length(btrim(p_evidence_ref)) NOT BETWEEN 1 AND 240
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120 THEN
  RAISE EXCEPTION 'canonical addresses, parcel and bounded evidence provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:ADDRESS-LINK:'||p_source_ref,0));
 SELECT p.address_id INTO v_property_address FROM sw_property.street_address a
 JOIN sw_property.property_site p ON p.property_id=a.property_id
 WHERE a.address_id=p_bp04_address_id;
 IF NOT FOUND OR v_property_address IS DISTINCT FROM p_bp04_address_id THEN
  RAISE EXCEPTION 'BP04 address is missing or inconsistent with its property';
 END IF;
 SELECT parcel_source_id INTO v_parcel FROM sw_geo.bp02_address
 WHERE source_id=p_bp02_address_source_id AND operational_status='ACTIVE_IN_GAME';
 IF NOT FOUND OR v_parcel IS DISTINCT FROM p_parcel_source_id
  OR NOT EXISTS(SELECT 1 FROM sw_geo.bp02_parcel WHERE source_id=p_parcel_source_id
    AND operational_status='ACTIVE_IN_GAME') THEN
  RAISE EXCEPTION 'BP02 address and parcel must be active and mutually consistent';
 END IF;
 SELECT * INTO v_existing FROM sw_bp03.bp04_bp02_address_link
 WHERE source_ref=p_source_ref OR bp04_address_id=p_bp04_address_id
  OR bp02_address_source_id=p_bp02_address_source_id;
 IF FOUND THEN
  IF ROW(v_existing.bp04_address_id,v_existing.bp02_address_source_id,v_existing.parcel_source_id,
    v_existing.source_ref,v_existing.evidence_ref,v_existing.actor_ref)
   IS NOT DISTINCT FROM ROW(p_bp04_address_id,p_bp02_address_source_id,p_parcel_source_id,
    p_source_ref,p_evidence_ref,p_actor_ref) THEN RETURN true; END IF;
  RAISE EXCEPTION 'address crosswalk conflicts with an existing canonical mapping';
 END IF;
 INSERT INTO sw_bp03.bp04_bp02_address_link(bp04_address_id,bp02_address_source_id,
  parcel_source_id,source_ref,evidence_ref,actor_ref)
 VALUES(p_bp04_address_id,p_bp02_address_source_id,p_parcel_source_id,
  p_source_ref,p_evidence_ref,p_actor_ref);
 RETURN true;
END
$fn$;

CREATE FUNCTION sw_bp03.create_household(
 p_household_ref text,p_unit_id text,p_bp04_address_id text,
 p_address_source_id text,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_geo,sw_property,sw_runtime,sw_core
AS $fn$
DECLARE v_tick bigint; v_event bigint; v_id integer; v_existing sw_bp03.household%ROWTYPE;
BEGIN
 IF p_household_ref IS NULL OR length(btrim(p_household_ref)) NOT BETWEEN 1 AND 120
  OR p_unit_id IS NULL OR p_bp04_address_id IS NULL OR p_address_source_id IS NULL
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'household, dwelling, address and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:HOUSEHOLD:'||p_source_ref,0));
 PERFORM 1 FROM sw_property.unit_space u
 JOIN sw_property.property_site p ON p.property_id=u.property_id
 WHERE u.unit_id=p_unit_id AND u.unit_class='dwelling' AND u.lifecycle_status='active'
  AND p.use_class IN ('dwelling','mixed_use') AND p.lifecycle_status='active'
  AND p.address_id=p_bp04_address_id FOR UPDATE OF u,p;
 IF NOT FOUND THEN RAISE EXCEPTION 'household must occupy an active residential BP04 dwelling'; END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_bp03.bp04_bp02_address_link
  WHERE bp04_address_id=p_bp04_address_id AND bp02_address_source_id=p_address_source_id) THEN
  RAISE EXCEPTION 'dwelling has no evidence-backed BP04/BP02 address crosswalk';
 END IF;
 SELECT * INTO v_existing FROM sw_bp03.household WHERE source_ref=p_source_ref;
 IF FOUND THEN
  IF ROW(v_existing.household_ref,v_existing.unit_id,v_existing.bp04_address_id,v_existing.address_source_id)
   IS NOT DISTINCT FROM ROW(p_household_ref,p_unit_id,p_bp04_address_id,p_address_source_id)
   THEN RETURN v_existing.household_id; END IF;
  RAISE EXCEPTION 'household source replay conflicts with original identity';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,source_ref,
  attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'household',p_source_ref,
  jsonb_build_object('household_ref',p_household_ref,'unit_id',p_unit_id,
   'bp04_address_id',p_bp04_address_id,'address_source_id',p_address_source_id,
   'actor_ref',p_actor_ref,'reason',p_reason),'SW-BP03:HOUSEHOLD:'||p_source_ref
 FROM sw_core.event_type WHERE event_code='HOUSEHOLD_CREATED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'HOUSEHOLD_CREATED event type missing'; END IF;
 INSERT INTO sw_bp03.household(household_ref,unit_id,bp04_address_id,address_source_id,
  household_status,effective_from_tick,source_ref,last_event_id)
 VALUES(p_household_ref,p_unit_id,p_bp04_address_id,p_address_source_id,'current',v_tick,p_source_ref,v_event)
 RETURNING household_id INTO v_id;
 INSERT INTO sw_bp03.household_event(event_id,household_id,event_kind,effective_tick,
  source_ref,actor_ref,reason)
 VALUES(v_event,v_id,'household_created',v_tick,p_source_ref,p_actor_ref,p_reason);
 RETURN v_id;
END
$fn$;

CREATE FUNCTION sw_bp03.add_household_member(
 p_household_id integer,p_person_id integer,p_member_role text,
 p_source_ref text,p_actor_ref text,p_reason text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_geo,sw_runtime,sw_core
AS $fn$
DECLARE h sw_bp03.household%ROWTYPE; q sw_bp03.person_qualification%ROWTYPE;
 l sw_bp03.person_lifecycle%ROWTYPE; r sw_bp03.person_residence%ROWTYPE;
 v_tick bigint; v_event bigint; v_id bigint; v_existing sw_bp03.household_membership%ROWTYPE;
BEGIN
 IF p_household_id IS NULL OR p_person_id IS NULL
  OR p_member_role NOT IN ('member','household_contact','other')
  OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'household, person, role and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:HOUSEHOLD-MEMBER:'||p_source_ref,0));
 SELECT * INTO h FROM sw_bp03.household WHERE household_id=p_household_id FOR UPDATE;
 IF NOT FOUND OR h.household_status<>'current' THEN RAISE EXCEPTION 'current household does not exist'; END IF;
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO l FROM sw_bp03.person_lifecycle WHERE person_id=p_person_id FOR UPDATE;
 SELECT * INTO q FROM sw_bp03.person_qualification WHERE person_id=p_person_id FOR UPDATE;
 IF l.life_status<>1 OR NOT q.usual_resident THEN
  RAISE EXCEPTION 'household members must be living usual residents';
 END IF;
 SELECT * INTO r FROM sw_bp03.person_residence
 WHERE person_id=p_person_id AND residence_status='current' FOR UPDATE;
 IF NOT FOUND OR r.address_source_id<>h.address_source_id
  OR NOT EXISTS(SELECT 1 FROM sw_bp03.bp04_bp02_address_link x
    WHERE x.bp04_address_id=h.bp04_address_id
     AND x.bp02_address_source_id=r.address_source_id) THEN
  RAISE EXCEPTION 'person current residence must match household BP04/BP02 crosswalk';
 END IF;
 SELECT * INTO v_existing FROM sw_bp03.household_membership WHERE source_ref=p_source_ref;
 IF FOUND THEN
  IF ROW(v_existing.household_id,v_existing.person_id,v_existing.member_role)
   IS NOT DISTINCT FROM ROW(p_household_id,p_person_id,p_member_role)
   THEN RETURN v_existing.household_member_id; END IF;
  RAISE EXCEPTION 'membership source replay conflicts with original assignment';
 END IF;
 IF EXISTS(SELECT 1 FROM sw_bp03.household_membership
  WHERE person_id=p_person_id AND membership_status='current') THEN
  RAISE EXCEPTION 'person already belongs to a current household';
 END IF;
 IF p_member_role='household_contact' AND EXISTS(SELECT 1 FROM sw_bp03.household_membership
  WHERE household_id=p_household_id AND membership_status='current' AND member_role='household_contact') THEN
  RAISE EXCEPTION 'household already has a current contact';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('household_id',p_household_id,'member_role',p_member_role,
   'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:HOUSEHOLD-MEMBER:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='HOUSEHOLD_MEMBER_ADDED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'HOUSEHOLD_MEMBER_ADDED event type missing'; END IF;
 INSERT INTO sw_bp03.household_membership(household_id,person_id,member_role,
  membership_status,effective_from_tick,source_ref,last_event_id)
 VALUES(p_household_id,p_person_id,p_member_role,'current',v_tick,p_source_ref,v_event)
 RETURNING household_member_id INTO v_id;
 INSERT INTO sw_bp03.household_event(event_id,household_id,person_id,event_kind,new_role,
  effective_tick,source_ref,actor_ref,reason)
 VALUES(v_event,p_household_id,p_person_id,'member_added',p_member_role,v_tick,p_source_ref,p_actor_ref,p_reason);
 RETURN v_id;
END
$fn$;

CREATE FUNCTION sw_bp03.end_household_membership(
 p_person_id integer,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE m sw_bp03.household_membership%ROWTYPE; v_tick bigint; v_event bigint;
BEGIN
 IF p_person_id IS NULL OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'person and bounded provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:HOUSEHOLD-MEMBER-END:'||p_person_id||':'||p_source_ref,0));
 PERFORM 1 FROM sw_bp03.person WHERE person_id=p_person_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'canonical person does not exist'; END IF;
 SELECT * INTO m FROM sw_bp03.household_membership
 WHERE person_id=p_person_id AND membership_status='current' FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'person',p_person_id,p_source_ref,
  jsonb_build_object('household_id',m.household_id,'prior_role',m.member_role,
   'actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:HOUSEHOLD-MEMBER-END:'||p_person_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='HOUSEHOLD_MEMBER_ENDED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'HOUSEHOLD_MEMBER_ENDED event type missing'; END IF;
 UPDATE sw_bp03.household_membership SET membership_status='ended',
  effective_to_tick=GREATEST(v_tick,effective_from_tick)
 WHERE household_member_id=m.household_member_id;
 INSERT INTO sw_bp03.household_event(event_id,household_id,person_id,event_kind,prior_role,
  effective_tick,source_ref,actor_ref,reason)
 VALUES(v_event,m.household_id,p_person_id,'member_ended',m.member_role,v_tick,p_source_ref,p_actor_ref,p_reason);
 RETURN true;
END
$fn$;

CREATE FUNCTION sw_bp03.close_household(
 p_household_id integer,p_source_ref text,p_actor_ref text,p_reason text
) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03,sw_runtime,sw_core
AS $fn$
DECLARE h sw_bp03.household%ROWTYPE; v_tick bigint; v_event bigint;
BEGIN
 IF p_household_id IS NULL OR p_source_ref IS NULL OR length(btrim(p_source_ref)) NOT BETWEEN 1 AND 200
  OR p_actor_ref IS NULL OR length(btrim(p_actor_ref)) NOT BETWEEN 1 AND 120
  OR p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 240 THEN
  RAISE EXCEPTION 'household and bounded closure provenance are required';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('SW-BP03:HOUSEHOLD-CLOSE:'||p_household_id||':'||p_source_ref,0));
 SELECT * INTO h FROM sw_bp03.household WHERE household_id=p_household_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'household does not exist'; END IF;
 IF h.household_status='closed' THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM sw_bp03.household_membership
  WHERE household_id=p_household_id AND membership_status='current') THEN
  RAISE EXCEPTION 'all current memberships must end before household closure';
 END IF;
 SELECT world_tick INTO STRICT v_tick FROM sw_runtime.state WHERE singleton=1;
 INSERT INTO sw_core.simulation_event(event_type_id,occurred_at,world_tick,subject_kind,subject_id,
  source_ref,attributes,idempotency_key)
 SELECT event_type_id,clock_timestamp(),v_tick,'household',p_household_id,p_source_ref,
  jsonb_build_object('actor_ref',p_actor_ref,'reason',p_reason),
  'SW-BP03:HOUSEHOLD-CLOSE:'||p_household_id||':'||p_source_ref
 FROM sw_core.event_type WHERE event_code='HOUSEHOLD_CLOSED'
 RETURNING event_id INTO v_event;
 IF v_event IS NULL THEN RAISE EXCEPTION 'HOUSEHOLD_CLOSED event type missing'; END IF;
 UPDATE sw_bp03.household SET household_status='closed',
  effective_to_tick=GREATEST(v_tick,effective_from_tick),last_event_id=v_event
 WHERE household_id=p_household_id;
 INSERT INTO sw_bp03.household_event(event_id,household_id,event_kind,effective_tick,
  source_ref,actor_ref,reason)
 VALUES(v_event,p_household_id,'household_closed',v_tick,p_source_ref,p_actor_ref,p_reason);
 RETURN true;
END
$fn$;

INSERT INTO sw_core.event_type(event_code,description) VALUES
 ('HOUSEHOLD_CREATED','A dwelling household was established'),
 ('HOUSEHOLD_MEMBER_ADDED','A canonical person joined a dwelling household'),
 ('HOUSEHOLD_MEMBER_ENDED','A canonical person left a dwelling household'),
 ('HOUSEHOLD_CLOSED','A dwelling household was closed after its membership ended')
ON CONFLICT(event_code) DO NOTHING;

CREATE FUNCTION sw_bp03.reject_address_link_mutation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=pg_catalog,sw_bp03
AS $fn$
BEGIN RAISE EXCEPTION 'BP04/BP02 address crosswalk is immutable; create a governed correction'; END
$fn$;
CREATE TRIGGER bp04_bp02_address_link_immutable
 BEFORE UPDATE OR DELETE ON sw_bp03.bp04_bp02_address_link
 FOR EACH ROW EXECUTE FUNCTION sw_bp03.reject_address_link_mutation();

REVOKE ALL ON sw_bp03.bp04_bp02_address_link,sw_bp03.household,sw_bp03.household_membership,sw_bp03.household_event
 FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT SELECT ON sw_bp03.bp04_bp02_address_link,sw_bp03.household,sw_bp03.household_membership,
 sw_bp03.household_event TO sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.link_bp04_bp02_address(text,text,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.create_household(text,text,text,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.add_household_member(integer,integer,text,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.end_household_membership(integer,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
REVOKE ALL ON FUNCTION sw_bp03.close_household(integer,text,text,text) FROM PUBLIC,sw_game_command,sw_game_readonly;
GRANT EXECUTE ON FUNCTION sw_bp03.link_bp04_bp02_address(text,text,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.create_household(text,text,text,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.add_household_member(integer,integer,text,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.end_household_membership(integer,text,text,text) TO sw_game_command;
GRANT EXECUTE ON FUNCTION sw_bp03.close_household(integer,text,text,text) TO sw_game_command;

COMMIT;
