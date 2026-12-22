-- BP07 controlled NPC transfer between authorised posts, with BP08 membership continuity.
-- Transfer is one transaction: old post vacated and destination appointed at same next tick.
-- Transfer event, source vacancy and destination appointment commit atomically.
-- Disposable/source proposal only; never deploy to production Neon without approval.
BEGIN;

INSERT INTO sw_core.event_type(event_code,description)
VALUES ('CAREER_POST_TRANSFERRED','NPC career post transferred between authorised posts at an effective simulation tick')
ON CONFLICT(event_code) DO NOTHING;

-- Expose the immutable appointment identity for transfer-source validation.
CREATE OR REPLACE VIEW sw_police.career_current_post AS
SELECT DISTINCT ON (cpa.career_id)
       cpa.career_id,cpa.personnel_id,cpa.post_id,cpa.position_id,
       cpa.appointment_type,cpa.effective_from_tick,cpa.source_event_id,
       cpa.authority_ref,cpa.position_appointment_id
FROM sw_police.career_post_appointment cpa
CROSS JOIN sw_runtime.state runtime
WHERE runtime.singleton=1
  AND cpa.effective_from_tick<=runtime.world_tick
  AND (cpa.effective_to_tick IS NULL OR cpa.effective_to_tick>=runtime.world_tick)
  AND NOT EXISTS (
    SELECT 1 FROM sw_police.career_event ended
    WHERE ended.career_id=cpa.career_id AND ended.event_kind='career_ended'
      AND ended.effective_tick<=runtime.world_tick
  )
  AND NOT EXISTS (
    SELECT 1 FROM sw_police.career_event vacated
    WHERE vacated.event_kind='post_vacated'
      AND vacated.source_ref='BP07:post-vacated:'||cpa.position_appointment_id::text
      AND vacated.effective_tick<=runtime.world_tick
  )
ORDER BY cpa.career_id,cpa.effective_from_tick DESC,cpa.position_appointment_id;

-- A vacated appointment remains immutable and open-ended in the history table.
-- Replace the static partial unique index with a lock-backed effective-time guard,
-- so a successor can occupy a post after its append-only vacancy event.
DROP INDEX IF EXISTS sw_police.career_one_active_occupant_per_post;

CREATE OR REPLACE FUNCTION sw_police.guard_career_post_occupancy()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
DECLARE v_post sw_police.authorised_post%ROWTYPE;
BEGIN
  SELECT * INTO v_post FROM sw_police.authorised_post
  WHERE post_id=NEW.post_id FOR UPDATE;
  IF NOT FOUND OR v_post.position_id<>NEW.position_id THEN
    RAISE EXCEPTION 'career post appointment requires a matching authorised post';
  END IF;
  IF sw_police.authorised_post_occupancy_at_tick(
       NEW.post_id,NEW.effective_from_tick,NULL
     ) IS DISTINCT FROM 'vacant' THEN
    RAISE EXCEPTION 'career post appointment requires an effectively vacant authorised post';
  END IF;
  RETURN NEW;
END
$bp07$;
CREATE TRIGGER career_post_effective_occupancy_guard
BEFORE INSERT ON sw_police.career_post_appointment
FOR EACH ROW EXECUTE FUNCTION sw_police.guard_career_post_occupancy();

CREATE OR REPLACE FUNCTION sw_police.record_career_post_appointment()
RETURNS trigger LANGUAGE plpgsql AS $bp07$
DECLARE
  v_career sw_police.career_episode%ROWTYPE;
  v_post sw_police.authorised_post%ROWTYPE;
BEGIN
  SELECT * INTO v_career FROM sw_police.career_episode
  WHERE career_id=NEW.career_id FOR SHARE;
  IF NOT FOUND OR v_career.personnel_id<>NEW.personnel_id OR v_career.career_status<>'active' THEN
    RAISE EXCEPTION 'post appointment requires the matching active career episode';
  END IF;
  SELECT * INTO v_post FROM sw_police.authorised_post
  WHERE post_id=NEW.post_id FOR UPDATE;
  IF NOT FOUND OR v_post.position_id<>NEW.position_id
     OR sw_police.authorised_post_occupancy_at_tick(
          NEW.post_id,NEW.effective_from_tick,NULL
        ) IS DISTINCT FROM 'filled' THEN
    RAISE EXCEPTION 'post appointment history requires the matching effectively occupied authorised post';
  END IF;
  UPDATE sw_police.authorised_post SET post_status='filled' WHERE post_id=NEW.post_id;
  INSERT INTO sw_police.authorised_post_event(
    post_id,event_code,prior_status,new_status,effective_tick,
    source_ref,actor_ref,reason
  ) VALUES (
    NEW.post_id,'filled','vacant','filled',NEW.effective_from_tick,
    'BP07:post-appointment:'||NEW.position_appointment_id::text,
    'domain:career-service','Authorised post occupied by recorded career appointment'
  );
  INSERT INTO sw_police.career_event(
    event_id,career_id,personnel_id,event_kind,resulting_stage,resulting_status,
    effective_tick,actor_ref,authority_ref,source_ref,reason
  ) VALUES (
    NEW.source_event_id,NEW.career_id,NEW.personnel_id,'post_appointed',
    v_career.career_stage,v_career.career_status,NEW.effective_from_tick,
    'domain:career-service',NEW.authority_ref,
    'BP07:post-appointment:'||NEW.position_appointment_id::text,
    'Authorised post appointment recorded'
  );
  RETURN NEW;
END
$bp07$;

CREATE OR REPLACE FUNCTION sw_police.appoint_npc_to_authorised_post(
  p_personnel_id uuid,
  p_post_id text,
  p_appointment_type text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_personnel sw_police.personnel%ROWTYPE;
  v_career sw_police.career_episode%ROWTYPE;
  v_post sw_police.authorised_post%ROWTYPE;
  v_position sw_police.position_definition%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_existing sw_police.career_post_appointment%ROWTYPE;
  v_existing_event sw_core.simulation_event%ROWTYPE;
  v_service_count integer;
  v_person_id integer;
  v_event_type smallint;
  v_event_id bigint;
  v_appointment_id uuid;
  v_occupancy text;
BEGIN
  IF p_personnel_id IS NULL OR p_post_id IS NULL
     OR length(btrim(p_post_id)) NOT BETWEEN 1 AND 160
     OR p_appointment_type IS DISTINCT FROM 'substantive'
     OR p_effective_tick IS NULL OR p_effective_tick<0
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 200 THEN
    RAISE EXCEPTION 'NPC appointment requires a personnel identity, substantive post, effective tick and complete bounded provenance';
  END IF;

  -- Serialize identical requests globally, then serialize competing occupancy
  -- requests for the same personnel and authorised post.
  PERFORM pg_advisory_xact_lock(
    hashtextextended('sw:bp07:npc-post-idempotency:'||p_idempotency_key,0)
  );

  SELECT * INTO v_existing
  FROM sw_police.career_post_appointment
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    IF v_existing.personnel_id<>p_personnel_id
       OR v_existing.post_id<>p_post_id
       OR v_existing.appointment_type<>p_appointment_type
       OR v_existing.effective_from_tick<>p_effective_tick
       OR v_existing.authority_ref<>p_authority_ref THEN
      RAISE EXCEPTION 'NPC post appointment idempotency key conflicts with a different request';
    END IF;
    SELECT * INTO v_existing_event
    FROM sw_core.simulation_event
    WHERE event_id=v_existing.source_event_id;
    IF NOT FOUND
       OR v_existing_event.source_ref<>p_source_ref
       OR v_existing_event.attributes->>'actor_ref'<>p_actor_ref
       OR v_existing_event.attributes->>'reason'<>p_reason THEN
      RAISE EXCEPTION 'NPC post appointment replay provenance differs from the original request';
    END IF;
    RETURN v_existing.position_appointment_id;
  END IF;

  SELECT * INTO v_personnel
  FROM sw_police.personnel
  WHERE personnel_id=p_personnel_id
  FOR UPDATE;
  IF NOT FOUND OR v_personnel.service_status<>'active'
     OR v_personnel.service_standing<>'established' THEN
    RAISE EXCEPTION 'NPC post appointment requires active established BP06 personnel';
  END IF;
  v_person_id:=v_personnel.person_id;

  IF EXISTS (
    SELECT 1 FROM sw_player.identity_binding b
    WHERE b.person_id=v_person_id
  ) THEN
    RAISE EXCEPTION 'player-bound identities cannot use the NPC appointment pathway';
  END IF;

  SELECT * INTO v_career
  FROM sw_police.career_episode
  WHERE personnel_id=p_personnel_id
    AND player_id IS NULL
    AND career_status='active'
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'NPC appointment requires one active non-player career episode';
  END IF;

  SELECT count(*) INTO v_service_count
  FROM sw_police.personnel_service_engagement e
  WHERE e.personnel_id=p_personnel_id
    AND e.is_primary
    AND e.personnel_category=v_personnel.personnel_category
    AND e.service_state='active'
    AND e.effective_from_tick<=p_effective_tick
    AND (e.effective_to_tick IS NULL OR e.effective_to_tick>=p_effective_tick);
  IF v_service_count<>1 THEN
    RAISE EXCEPTION 'NPC appointment requires exactly one active primary BP06 service engagement at the effective tick';
  END IF;
  IF v_personnel.personnel_category NOT IN
     ('sworn_officer','civilian_employee','technical_professional','auxiliary') THEN
    RAISE EXCEPTION 'contractor and unsupported personnel categories cannot occupy authorised police posts';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.career_post_appointment prior
    WHERE prior.personnel_id=p_personnel_id
      AND prior.appointment_type='substantive'
      AND prior.effective_from_tick<=p_effective_tick
      AND (prior.effective_to_tick IS NULL OR prior.effective_to_tick>=p_effective_tick)
      AND NOT EXISTS (
        SELECT 1 FROM sw_police.career_event vacated
        WHERE vacated.event_kind='post_vacated'
          AND vacated.source_ref='BP07:post-vacated:'||prior.position_appointment_id::text
          AND vacated.effective_tick<=p_effective_tick
      )
  ) THEN
    RAISE EXCEPTION 'NPC already holds a substantive authorised post at the requested effective tick';
  END IF;

  SELECT * INTO v_runtime
  FROM sw_runtime.state
  WHERE singleton=1
  FOR SHARE;
  IF NOT FOUND OR v_runtime.state<>2 OR NOT v_runtime.player_present THEN
    RAISE EXCEPTION 'NPC appointments require the simulation to be running with the player present';
  END IF;
  IF p_effective_tick<v_runtime.world_tick THEN
    RAISE EXCEPTION 'NPC appointment cannot be backdated before the current simulation tick';
  END IF;

  SELECT * INTO v_post
  FROM sw_police.authorised_post
  WHERE post_id=p_post_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'unknown authorised post'; END IF;

  SELECT * INTO v_position
  FROM sw_police.position_definition
  WHERE position_id=v_post.position_id
  FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'authorised post has no valid position definition'; END IF;

  IF p_effective_tick<v_post.authorised_tick THEN
    RAISE EXCEPTION 'NPC appointment cannot predate the authorised post';
  END IF;

  IF (v_position.position_type='sworn'
      AND v_personnel.personnel_category<>'sworn_officer')
     OR (v_position.position_type='civilian'
      AND v_personnel.personnel_category='sworn_officer') THEN
    RAISE EXCEPTION 'personnel category is incompatible with the authorised position type';
  END IF;

  v_occupancy:=sw_police.authorised_post_occupancy_at_tick(
    p_post_id,p_effective_tick,NULL
  );
  IF v_occupancy IS DISTINCT FROM 'vacant' THEN
    RAISE EXCEPTION 'NPC appointment requires a vacant authorised post at its effective tick';
  END IF;

  -- The rank eligibility trigger on career_post_appointment is the single
  -- authoritative substantive-rank range guard for sworn and mixed positions.
  SELECT event_type_id INTO STRICT v_event_type
  FROM sw_core.event_type
  WHERE event_code='CAREER_POST_APPOINTED';

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  ) VALUES (
    v_event_type,clock_timestamp(),v_runtime.world_tick,'person',v_person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_authorised_post_appointment',
      'personnel_id',p_personnel_id,
      'career_id',v_career.career_id,
      'post_id',p_post_id,
      'position_id',v_post.position_id,
      'appointment_type',p_appointment_type,
      'effective_tick',p_effective_tick,
      'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'player_controlled',false
    ),
    p_idempotency_key
  ) RETURNING event_id INTO v_event_id;

  v_appointment_id:=gen_random_uuid();
  INSERT INTO sw_police.career_post_appointment(
    position_appointment_id,career_id,personnel_id,post_id,position_id,
    appointment_type,effective_from_tick,source_event_id,authority_ref,idempotency_key
  ) VALUES (
    v_appointment_id,v_career.career_id,p_personnel_id,p_post_id,
    v_post.position_id,p_appointment_type,p_effective_tick,
    v_event_id,p_authority_ref,p_idempotency_key
  );

  -- Existing BP07 trigger records the career/post history and BP08's trigger
  -- creates the effective unit membership in this same transaction.
  RETURN v_appointment_id;
END
$bp07$;


CREATE FUNCTION sw_police.transfer_npc_between_authorised_posts(
  p_position_appointment_id uuid,
  p_destination_post_id text,
  p_effective_tick bigint,
  p_actor_ref text,
  p_authority_ref text,
  p_reason text,
  p_source_ref text,
  p_idempotency_key text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path=pg_catalog,sw_police,sw_people,sw_player,sw_runtime,sw_core
AS $bp07$
DECLARE
  v_old sw_police.career_post_appointment%ROWTYPE;
  v_new sw_police.career_post_appointment%ROWTYPE;
  v_runtime sw_runtime.state%ROWTYPE;
  v_vacate_event bigint;
  v_existing_event sw_core.simulation_event%ROWTYPE;
  v_existing_appointment sw_police.career_post_appointment%ROWTYPE;
  v_new_id uuid;
BEGIN
  IF p_position_appointment_id IS NULL
     OR length(btrim(coalesce(p_destination_post_id,''))) NOT BETWEEN 1 AND 160
     OR p_effective_tick IS NULL OR p_effective_tick<1
     OR length(btrim(coalesce(p_actor_ref,''))) NOT BETWEEN 1 AND 120
     OR length(btrim(coalesce(p_authority_ref,''))) NOT BETWEEN 1 AND 200
     OR length(btrim(coalesce(p_reason,''))) NOT BETWEEN 1 AND 500
     OR length(btrim(coalesce(p_source_ref,''))) NOT BETWEEN 1 AND 180
     OR length(btrim(coalesce(p_idempotency_key,''))) NOT BETWEEN 1 AND 170 THEN
    RAISE EXCEPTION 'NPC transfer requires source appointment, destination post, next-tick date and complete bounded provenance';
  END IF;
  IF p_destination_post_id IS NULL THEN RAISE EXCEPTION 'NPC transfer destination is required'; END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('sw:bp07:npc-transfer:'||p_idempotency_key,0));

  SELECT * INTO v_old FROM sw_police.career_post_appointment
  WHERE position_appointment_id=p_position_appointment_id FOR UPDATE;
  IF NOT FOUND OR v_old.post_id=p_destination_post_id THEN
    RAISE EXCEPTION 'NPC transfer requires a different destination and a valid source appointment';
  END IF;

  SELECT * INTO STRICT v_runtime FROM sw_runtime.state WHERE singleton=1 FOR UPDATE;
  IF v_runtime.state<>2 OR NOT v_runtime.player_present
     OR p_effective_tick<>v_runtime.world_tick+1 THEN
    RAISE EXCEPTION 'NPC transfer requires a running player-present simulation and the next simulation tick';
  END IF;

  SELECT * INTO v_existing_event FROM sw_core.simulation_event
  WHERE idempotency_key=p_idempotency_key;
  IF FOUND THEN
    SELECT * INTO v_existing_appointment FROM sw_police.career_post_appointment
    WHERE idempotency_key=p_idempotency_key||':APPOINT';
    IF v_existing_event.event_type_id<>(SELECT event_type_id FROM sw_core.event_type WHERE event_code='CAREER_POST_TRANSFERRED')
       OR v_existing_event.source_ref<>p_source_ref
       OR v_existing_event.attributes->>'source_appointment_id'<>p_position_appointment_id::text
       OR v_existing_event.attributes->>'destination_post_id'<>p_destination_post_id
       OR v_existing_event.attributes->>'effective_tick'<>p_effective_tick::text
       OR v_existing_event.attributes->>'actor_ref'<>p_actor_ref
       OR v_existing_event.attributes->>'authority_ref'<>p_authority_ref
       OR v_existing_event.attributes->>'reason'<>p_reason
       OR v_existing_appointment.position_appointment_id IS NULL THEN
      RAISE EXCEPTION 'NPC transfer idempotency key conflicts with a different or incomplete transfer';
    END IF;
    RETURN v_existing_appointment.position_appointment_id;
  END IF;

  IF v_old.effective_from_tick>v_runtime.world_tick
     OR v_old.effective_to_tick IS NOT NULL
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.career_current_post cp
       WHERE cp.career_id=v_old.career_id
         AND cp.position_appointment_id=v_old.position_appointment_id
     ) THEN
    RAISE EXCEPTION 'NPC transfer source must be the currently effective post appointment';
  END IF;

  -- Lock both posts in stable identifier order before either lifecycle write.
  -- This prevents opposing A-to-B and B-to-A transfers from deadlocking.
  IF (SELECT count(*) FROM sw_police.authorised_post
      WHERE post_id IN (v_old.post_id,p_destination_post_id))<>2 THEN
    RAISE EXCEPTION 'NPC transfer source or destination authorised post does not exist';
  END IF;
  PERFORM 1 FROM sw_police.authorised_post
  WHERE post_id IN (v_old.post_id,p_destination_post_id)
  ORDER BY post_id FOR UPDATE;

  v_vacate_event:=sw_police.vacate_npc_authorised_post(
    p_position_appointment_id,p_effective_tick,p_actor_ref,p_authority_ref,
    p_reason,p_source_ref||':VACATE',p_idempotency_key||':VACATE'
  );

  v_new_id:=sw_police.appoint_npc_to_authorised_post(
    v_old.personnel_id,p_destination_post_id,'substantive',p_effective_tick,
    p_actor_ref,p_authority_ref,p_reason,p_source_ref||':APPOINT',
    p_idempotency_key||':APPOINT'
  );

  INSERT INTO sw_core.simulation_event(
    event_type_id,occurred_at,world_tick,subject_kind,subject_id,
    source_ref,attributes,idempotency_key
  )
  SELECT et.event_type_id,clock_timestamp(),v_runtime.world_tick,'person',p.person_id,
    p_source_ref,
    jsonb_build_object(
      'operation','npc_authorised_post_transfer',
      'source_appointment_id',p_position_appointment_id,
      'destination_appointment_id',v_new_id,
      'source_post_id',v_old.post_id,
      'destination_post_id',p_destination_post_id,
      'effective_tick',p_effective_tick,
      'vacate_event_id',v_vacate_event,
      'actor_ref',p_actor_ref,
      'authority_ref',p_authority_ref,
      'reason',p_reason,
      'player_controlled',false
    ),
    p_idempotency_key
  FROM sw_core.event_type et
  JOIN sw_police.personnel pe ON pe.personnel_id=v_old.personnel_id
  JOIN sw_people.person p ON p.person_id=pe.person_id
  WHERE et.event_code='CAREER_POST_TRANSFERRED'
  RETURNING event_id INTO v_vacate_event;

  RETURN v_new_id;
END
$bp07$;

REVOKE ALL ON FUNCTION sw_police.transfer_npc_between_authorised_posts(
  uuid,text,bigint,text,text,text,text,text
) FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT EXECUTE ON FUNCTION sw_police.transfer_npc_between_authorised_posts(
  uuid,text,bigint,text,text,text,text,text
) TO sw_game_command;

COMMIT;
