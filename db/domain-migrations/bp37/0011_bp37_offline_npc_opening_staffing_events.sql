-- Extend the stopped-world exception only to the approved BP08 tick-zero
-- NPC appointment, unit-status and deployment lifecycle events. All other
-- simulation-event inserts remain blocked while stopped or player-absent.
BEGIN;
CREATE OR REPLACE FUNCTION sw_runtime.guard_event_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_runtime', 'sw_core'
AS $function$
DECLARE runtime_state smallint; present boolean; current_tick bigint; event_code text; bootstrap boolean;
BEGIN
  SELECT state,player_present,world_tick,bootstrap_open
  INTO runtime_state,present,current_tick,bootstrap
  FROM sw_runtime.state WHERE singleton=1 FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'runtime state singleton is missing'; END IF;
  SELECT et.event_code INTO event_code FROM sw_core.event_type et WHERE et.event_type_id=NEW.event_type_id;
  IF event_code IS NULL THEN RAISE EXCEPTION 'unknown event type'; END IF;
  IF NEW.world_tick<>current_tick THEN RAISE EXCEPTION 'event world_tick must equal committed runtime tick'; END IF;
  IF event_code IN ('RUNTIME_READY','RUNTIME_START','RUNTIME_PAUSE','RUNTIME_RESUME','RUNTIME_STOP','RUNTIME_RECOVERY') THEN
    RETURN NEW;
  END IF;
  IF runtime_state IN (0,1) AND current_tick=0 AND bootstrap
     AND event_code IN ('GEO_CREATED','GEO_VERSIONED','PERSON_CREATED','POPULATION_STATE_CHANGED','RESIDENCE_CHANGED') THEN
    RETURN NEW;
  END IF;
  IF runtime_state=0 AND NOT present AND NOT bootstrap AND current_tick=0
     AND (
       (
         event_code='PERSONNEL_QUALIFICATION_REFERENCE_RECORDED'
         AND NEW.subject_kind='person'
         AND NEW.source_ref LIKE 'BP32:OPENING-BASELINE:SWPSEED-%:SWPS-QUAL-%'
         AND NEW.attributes->>'operation'='personnel_qualification_reference_recorded'
         AND NEW.attributes->>'actor_ref'='domain:opening-establishment'
         AND NEW.attributes->>'authority_ref' LIKE 'BP30:OPENING:DECISION:QUALIFICATION_AWARD:SWPS-QUAL-%'
         AND NEW.attributes->>'effective_from_tick'='0'
         AND NEW.attributes->>'qualification_ref' LIKE 'SWPS-QUAL-%'
         AND NEW.attributes->>'personnel_id' IS NOT NULL
         AND NEW.attributes->>'source_ref'=NEW.source_ref
       )
       OR (
         event_code='CAREER_POST_APPOINTED'
         AND NEW.subject_kind='police_personnel'
         AND NEW.source_ref LIKE 'BP08:OPENING-POST-APPOINTMENT-V1:%'
         AND NEW.attributes->>'actor_ref'='domain:opening-establishment'
         AND NEW.attributes->>'authority_ref'='BP06:OPENING-STAFFING-ALLOCATION-V1'
         AND NEW.attributes->>'effective_from_tick'='0'
         AND NEW.attributes->>'personnel_id' IS NOT NULL
         AND NEW.attributes->>'post_id' IS NOT NULL
       )
       OR (
         event_code='CAREER_POST_APPOINTED'
         AND NEW.subject_kind='police_personnel'
         AND (
           NEW.source_ref LIKE 'BP07:OPENING:EXECUTIVE-APPOINTMENT:%'
           OR NEW.source_ref LIKE 'BP07:OPENING:UNIT-SUPERVISOR:%'
         )
         AND NEW.attributes->>'actor_ref'='domain:opening-establishment'
         AND NEW.attributes->>'authority_ref' LIKE 'BP30:OPENING:DECISION:RANK_PROGRESSION:%'
         AND NEW.attributes->>'effective_from_tick'='0'
         AND NEW.attributes->>'personnel_id' IS NOT NULL
         AND NEW.attributes->>'post_id' IS NOT NULL
       )
       OR (
         event_code='UNIT_STATUS_CHANGED'
         AND NEW.subject_kind='unit'
         AND NEW.source_ref LIKE 'BP08:OPENING:UNIT-STATUS:%:AVAILABLE'
         AND NEW.attributes->>'status'='available'
         AND NEW.attributes->>'actor_ref' ~ '^officer-person:[1-9][0-9]*
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$function$

         AND NEW.attributes->>'authority_ref' ~ '^[0-9a-fA-F-]{36}
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$function$

         AND NEW.attributes->>'effective_tick'='0'
       )
       OR (
         event_code='UNIT_DEPLOYMENT_PROPOSED'
         AND NEW.subject_kind='police_unit'
         AND NEW.source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%'
         AND NEW.attributes->>'operation'='bp08_unit_deployment_proposed'
         AND NEW.attributes->>'actor_ref' ~ '^officer-person:[1-9][0-9]*
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$function$

         AND NEW.attributes->>'authority_ref' ~ '^[0-9a-fA-F-]{36}
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$function$

         AND NEW.attributes->>'start_tick'='0'
       )
       OR (
         event_code IN ('UNIT_DEPLOYMENT_AUTHORISED','UNIT_DEPLOYMENT_ISSUED',
                        'UNIT_DEPLOYMENT_ACKNOWLEDGED','UNIT_DEPLOYMENT_STARTED',
                        'UNIT_DEPLOYMENT_CHANGED')
         AND NEW.subject_kind='police_unit'
         AND NEW.source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%:TRANSITION:%'
         AND NEW.attributes->>'operation'='bp08_unit_deployment_transition'
         AND NEW.attributes->>'actor_ref' ~ '^officer-person:[1-9][0-9]*
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$function$

         AND NEW.attributes->>'authority_ref' ~ '^[0-9a-fA-F-]{36}
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$function$

         AND NEW.attributes->>'effective_tick'='0'
         AND NEW.attributes->>'resulting_status' IN
           ('awaiting_approval','authorised','issued','acknowledged','mobilising','active')
       )
     ) THEN
    RETURN NEW;
  END IF;
  IF NOT (runtime_state=2 AND present) THEN
    RAISE EXCEPTION 'simulation events are blocked while stopped, paused, recovering or player-absent';
  END IF;
  RETURN NEW;
END
$function$
;
COMMIT;
