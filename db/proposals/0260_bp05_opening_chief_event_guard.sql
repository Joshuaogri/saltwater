-- Permit exactly the approved tick-zero BP05 opening Chief appointment event
-- before player entry. All other non-runtime events remain player-present only.
BEGIN;

CREATE OR REPLACE FUNCTION sw_runtime.guard_event_insert() RETURNS trigger
LANGUAGE plpgsql AS $bp05_opening$
DECLARE
  runtime_state smallint;
  present boolean;
  current_tick bigint;
  v_bootstrap_open boolean;
  event_code text;
  v_personnel_id uuid;
  v_temporal_id text;
  v_temporal_version integer;
  v_term_end bigint;
  v_retirement_tick bigint;
BEGIN
  SELECT r.state,r.player_present,r.world_tick,r.bootstrap_open
    INTO runtime_state,present,current_tick,v_bootstrap_open
  FROM sw_runtime.state r
  WHERE r.singleton=1
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'runtime state singleton is missing';
  END IF;

  SELECT et.event_code INTO event_code
  FROM sw_core.event_type et
  WHERE et.event_type_id=NEW.event_type_id;

  IF event_code IS NULL THEN
    RAISE EXCEPTION 'unknown event type';
  END IF;

  IF NEW.world_tick<>current_tick THEN
    RAISE EXCEPTION 'event world_tick must equal the committed runtime tick';
  END IF;

  IF event_code IN ('RUNTIME_READY','RUNTIME_START','RUNTIME_PAUSE','RUNTIME_RESUME','RUNTIME_STOP','RUNTIME_RECOVERY') THEN
    RETURN NEW;
  END IF;

  IF runtime_state=1 AND current_tick=0 AND v_bootstrap_open
     AND event_code IN ('GEO_CREATED','GEO_VERSIONED','PERSON_CREATED',
                        'POPULATION_STATE_CHANGED','RESIDENCE_CHANGED',
                        'PERSONNEL_APPOINTED','CAREER_EPISODE_OPENED') THEN
    RETURN NEW;
  END IF;

  -- One exception only: the approved initial Chief appointment, at tick zero,
  -- after bootstrap closes and before a player enters. This does not open a
  -- general-purpose event-writing window.
  IF runtime_state IN (1,3) AND current_tick=0 AND NOT present
     AND NOT v_bootstrap_open
     AND event_code='CAREER_POST_APPOINTED'
     AND NEW.source_ref='BP05:chief-opening-initialisation:v1'
     AND NEW.idempotency_key='BP05:chief-opening-initialisation:v1'
     AND NEW.attributes->>'opening_initialisation'='true'
     AND NEW.attributes->>'selection_route' IN
       ('highest_rank_below_30_years','service_year_interview')
     AND NEW.attributes->>'post_id' IS NOT NULL
     AND NEW.attributes->>'selected_personnel_id' IS NOT NULL
     AND NEW.attributes->>'temporal_configuration_id' IS NOT NULL
     AND NEW.attributes->>'temporal_configuration_version' IS NOT NULL
     AND NEW.attributes->>'chief_term_end_exclusive' IS NOT NULL
     AND NEW.attributes->>'retirement_tick' IS NOT NULL
  THEN
    v_personnel_id:=(NEW.attributes->>'selected_personnel_id')::uuid;
    v_temporal_id:=NEW.attributes->>'temporal_configuration_id';
    v_temporal_version:=(NEW.attributes->>'temporal_configuration_version')::integer;
    v_term_end:=(NEW.attributes->>'chief_term_end_exclusive')::bigint;
    v_retirement_tick:=(NEW.attributes->>'retirement_tick')::bigint;

    IF v_term_end<=0 OR v_retirement_tick<=0 OR v_term_end>v_retirement_tick THEN
      RAISE EXCEPTION 'opening Chief event has invalid five-year/retirement term boundaries';
    END IF;

    IF NOT EXISTS(
      SELECT 1
      FROM sw_runtime.active_temporal_configuration active
      WHERE active.singleton=1
        AND active.configuration_id=v_temporal_id
        AND active.configuration_version=v_temporal_version
        AND active.activated_tick=0
    ) THEN
      RAISE EXCEPTION 'opening Chief event must use the active BP37 configuration at tick zero';
    END IF;

    IF NOT EXISTS(
      SELECT 1
      FROM sw_police.personnel p
      JOIN sw_police.career_episode ce
        ON ce.personnel_id=p.personnel_id
       AND ce.player_id IS NULL
       AND ce.career_status='active'
       AND ce.started_tick<=0
      JOIN LATERAL sw_police.personnel_service_at_tick(p.personnel_id,0::bigint) service
        ON service.personnel_category='sworn_officer'
       AND service.service_state IN ('active','probationary','leave','notice')
      JOIN sw_police.authorised_post post
        ON post.post_id=NEW.attributes->>'post_id'
       AND post.position_id='SWPS-POS-CHIEF'
       AND post.component_id='SWPS-DIV-EXEC'
      JOIN sw_police.position_definition chief_position
        ON chief_position.position_id=post.position_id
      JOIN LATERAL (
        SELECT count(*) AS rank_count,max(rank.rank_order) AS rank_order
        FROM sw_police.career_rank_assignment assignment
        JOIN sw_police.rank_definition rank
          ON rank.rank_code=assignment.rank_code
        WHERE assignment.career_id=ce.career_id
          AND assignment.personnel_id=p.personnel_id
          AND assignment.assignment_type='substantive'
          AND assignment.effective_from_tick<=0
          AND (assignment.effective_to_tick IS NULL OR assignment.effective_to_tick>0)
      ) substantive ON substantive.rank_count=1
        AND substantive.rank_order BETWEEN chief_position.minimum_rank_order AND chief_position.maximum_rank_order
      WHERE p.personnel_id=v_personnel_id
        AND p.service_status='active'
        AND NOT EXISTS(
          SELECT 1 FROM sw_player.identity_binding binding
          WHERE binding.person_id=p.person_id
        )
        AND sw_police.authorised_post_occupancy_at_tick(post.post_id,0::bigint,NULL)='vacant'
        AND NOT EXISTS(
          SELECT 1 FROM sw_police.chief_term prior
          WHERE prior.post_id=post.post_id
        )
    ) THEN
      RAISE EXCEPTION 'opening Chief event candidate is not an eligible active NPC sworn officer for the vacant canonical Chief post';
    END IF;

    RETURN NEW;
  END IF;

  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;

  RETURN NEW;
END
$bp05_opening$;

COMMENT ON FUNCTION sw_runtime.guard_event_insert() IS
 'Enforces committed-tick event writes; permits only canonical bootstrap events during bootstrap and one BP05-approved tick-zero initial Chief appointment before player entry. All other domain events require a running player-present runtime.';

COMMIT;
