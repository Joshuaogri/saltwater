-- Permit only the 14 opening BP08 NPC roster lifecycle and assignment
-- events at stopped, player-absent tick zero. BP08 writer functions continue
-- to enforce command authority, Chief approval, coverage and BP33 eligibility.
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
         AND NEW.attributes->>'actor_ref' ~ '^officer-person:[1-9][0-9]*$'
         AND NEW.attributes->>'authority_ref' ~ '^[0-9a-fA-F-]{36}$'
         AND NEW.attributes->>'effective_tick'='0'
       )
       OR (
         event_code='UNIT_DEPLOYMENT_PROPOSED'
         AND NEW.subject_kind='police_unit'
         AND NEW.source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%'
         AND NEW.attributes->>'operation'='bp08_unit_deployment_proposed'
         AND NEW.attributes->>'actor_ref' ~ '^officer-person:[1-9][0-9]*$'
         AND NEW.attributes->>'authority_ref' ~ '^[0-9a-fA-F-]{36}$'
         AND NEW.attributes->>'start_tick'='0'
       )
       OR (
         event_code IN ('UNIT_DEPLOYMENT_AUTHORISED','UNIT_DEPLOYMENT_ISSUED',
                        'UNIT_DEPLOYMENT_ACKNOWLEDGED','UNIT_DEPLOYMENT_STARTED',
                        'UNIT_DEPLOYMENT_CHANGED')
         AND NEW.subject_kind='police_unit'
         AND NEW.source_ref LIKE 'BP08:OPENING:DEPLOYMENT:%:TRANSITION:%'
         AND NEW.attributes->>'operation'='bp08_unit_deployment_transition'
         AND NEW.attributes->>'actor_ref' ~ '^officer-person:[1-9][0-9]*$'
         AND NEW.attributes->>'authority_ref' ~ '^[0-9a-fA-F-]{36}$'
         AND NEW.attributes->>'effective_tick'='0'
         AND NEW.attributes->>'resulting_status' IN
           ('awaiting_approval','authorised','issued','acknowledged','mobilising','active')
       )
       OR (
         event_code='CIVILIAN_CLASSIFICATION_ASSIGNED'
         AND NEW.subject_kind='person'
         AND NEW.source_ref LIKE 'BP08:OPENING-CIVILIAN-CLASSIFICATION-V1:SWPSEED-%'
         AND NEW.attributes->>'operation'='npc_civilian_classification_assigned'
         AND NEW.attributes->>'actor_ref'='domain:opening-establishment'
         AND NEW.attributes->>'authority_ref'='BP06:OPENING-CIVILIAN-ENTRY-CLASSIFICATION-V1'
         AND NEW.attributes->>'effective_from_tick'='0'
         AND NEW.attributes->>'player_controlled'='false'
         AND NEW.attributes->>'personnel_id' IS NOT NULL
         AND NEW.attributes->>'classification_code' IS NOT NULL
       )
     ) THEN
    RETURN NEW;
  END IF;
  IF runtime_state=0 AND NOT present AND NOT bootstrap AND current_tick=0
     AND event_code='TEMPORAL_CONFIGURATION_ACTIVATED'
     AND NEW.source_ref='bp37.temporal-configuration'
     AND NEW.idempotency_key='temporal-config:BP37-04:ACTIVATION:SALTWATER-GREGORIAN-V1'
     AND NEW.attributes->>'configuration_id'='saltwater-gregorian'
     AND NEW.attributes->>'configuration_version'='1'
     AND NEW.world_tick=0 THEN
    RETURN NEW;
  END IF;
  IF runtime_state=0 AND NOT present AND NOT bootstrap AND current_tick=0
     AND event_code='CHIEF_TERM_LIFECYCLE_RECORDED'
     AND NEW.subject_kind='personnel'
     AND NEW.source_ref='BP05:OPENING:CHIEF-TERM:MAYA-PRIYA-BENNETT'
     AND NEW.idempotency_key='SW-BP05:CHIEF-TERM:INITIAL:BP05:OPENING:CHIEF-TERM:MAYA-PRIYA-BENNETT'
     AND NEW.attributes->>'event_kind'='term_started'
     AND NEW.attributes->>'actor_ref'='SWPS:BP05:CHIEF-TERM-SYSTEM'
     AND NEW.attributes->>'authority_ref'='BP05:OPENING-CHIEF-TERM-POLICY-V1'
     AND NEW.attributes->>'starts_at_tick'='0'
     AND NEW.attributes->>'ends_at_tick_exclusive'='2629440'
     AND NEW.attributes->>'temporal_configuration_id'='saltwater-gregorian'
     AND NEW.attributes->>'temporal_configuration_version'='1'
     AND NEW.attributes->>'personnel_id' IS NOT NULL
     AND NEW.attributes->>'career_post_appointment_id' IS NOT NULL
     AND NEW.attributes->>'post_id'='SWPS-POST-SWPS-DIV-EXEC-SWPS-POS-CHIEF-001' THEN
    RETURN NEW;
  END IF;
  IF runtime_state=0 AND NOT present AND NOT bootstrap AND current_tick=0
     AND event_code='HR_WORK_REST_POLICY_VERSION_RECORDED'
     AND NEW.source_ref LIKE 'BP08:OPENING:WORK-REST:%'
     AND NEW.attributes->>'policy_ref'='SWPS-POLICE-OPENING-8H'
     AND NEW.attributes->>'policy_version'='1'
     AND NEW.attributes->>'lifecycle_state'='approved'
     AND NEW.attributes->>'effective_from_tick'='0'
     AND NEW.attributes->>'actor_person_id' IS NOT NULL
     AND NEW.attributes->>'authority_ref' LIKE 'BP05:CHIEF:OPENING:WORK-REST:%'
     AND NEW.attributes->>'approval_ref'=NEW.attributes->>'authority_ref'
     AND NEW.world_tick=0 THEN
    RETURN NEW;
  END IF;
  IF runtime_state=0 AND NOT present AND NOT bootstrap AND current_tick=0
     AND event_code IN ('POLICE_ROSTER_PLAN_SUBMITTED',
                        'POLICE_ROSTER_PLAN_AUTHORISED',
                        'POLICE_ROSTER_PLAN_PUBLISHED')
     AND NEW.subject_kind='person'
     AND NEW.source_ref LIKE 'BP08:OPENING:ROSTER:SWPS-UNIT-%:%'
     AND NEW.idempotency_key LIKE 'BP08:PLAN:BP08:OPENING:ROSTER:SWPS-UNIT-%:%'
     AND NEW.attributes->>'operation' IN
       ('bp08_roster_plan_submit','bp08_roster_plan_authorise','bp08_roster_plan_publish')
     AND NEW.attributes->>'player_controlled'='false'
     AND NEW.attributes->>'roster_plan_id' IS NOT NULL
     AND NEW.attributes->>'unit_id' IS NOT NULL
     AND NEW.attributes->>'actor_personnel_id' IS NOT NULL
     AND length(NEW.attributes->>'authority_ref')=36
     AND NEW.world_tick=0
     AND (
       (event_code='POLICE_ROSTER_PLAN_SUBMITTED'
        AND NEW.attributes->>'operation'='bp08_roster_plan_submit'
        AND NEW.attributes->>'approval_ref' IS NULL)
       OR
       (event_code='POLICE_ROSTER_PLAN_AUTHORISED'
        AND NEW.attributes->>'operation'='bp08_roster_plan_authorise'
        AND NEW.attributes->>'approval_ref' LIKE 'BP08:OPENING:ROSTER:APPROVAL:SWPS-UNIT-%')
       OR
       (event_code='POLICE_ROSTER_PLAN_PUBLISHED'
        AND NEW.attributes->>'operation'='bp08_roster_plan_publish'
        AND NEW.attributes->>'approval_ref' IS NULL)
     ) THEN
    RETURN NEW;
  END IF;
  IF runtime_state=0 AND NOT present AND NOT bootstrap AND current_tick=0
     AND event_code='POLICE_ROSTER_NPC_ASSIGNED'
     AND NEW.subject_kind='person'
     AND NEW.source_ref LIKE 'BP08:OPENING:ROSTER-ASSIGNMENT:%'
     AND NEW.idempotency_key LIKE 'BP08:ROSTER:BP08:OPENING:ROSTER-ASSIGNMENT:%'
     AND NEW.attributes->>'operation'='bp08_npc_roster_assignment'
     AND NEW.attributes->>'player_controlled'='false'
     AND NEW.attributes->>'roster_plan_id' IS NOT NULL
     AND NEW.attributes->>'shift_instance_id' IS NOT NULL
     AND NEW.attributes->>'coverage_slot_id' IS NOT NULL
     AND NEW.attributes->>'personnel_id' IS NOT NULL
     AND NEW.attributes->>'unit_id' IS NOT NULL
     AND NEW.attributes->>'effective_from_tick'='0'
     AND NEW.attributes->>'effective_to_tick'='480'
     AND NEW.attributes->>'actor_personnel_id' IS NOT NULL
     AND length(NEW.attributes->>'authority_ref')=36
     AND NEW.world_tick=0 THEN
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
