-- BP03 live-transfer parity audit.
-- Run read-only after migrations 0119, 0129 and 0130, before 0131.
-- Every comparison is bidirectional EXCEPT ALL, so missing, extra, duplicate,
-- and field-level differences fail. This script never writes application data.
BEGIN TRANSACTION READ ONLY;

DO $parity$
DECLARE
  v_name text;
BEGIN
  IF to_regclass('sw_people.person') IS NULL OR to_regclass('sw_bp03.person') IS NULL THEN
    RAISE EXCEPTION 'BP03 parity audit requires both legacy and canonical person schemas';
  END IF;

  -- These relations are confirmed in the live production source inventory.
  -- Treat their absence as an incomplete rehearsal, never as an optional skip.
  IF to_regclass('sw_people.population_qualification_history') IS NULL
     OR to_regclass('sw_people.person_simulation_state') IS NULL
     OR to_regclass('sw_people.person_simulation_history') IS NULL
     OR to_regclass('sw_people.person_movement_event') IS NULL
     OR to_regclass('sw_people.person_routine') IS NULL
     OR to_regclass('sw_people.person_relevance_promotion') IS NULL
     OR to_regclass('sw_people.population_history') IS NULL
     OR to_regclass('sw_people.profile_history') IS NULL
     OR to_regclass('sw_people.person_residence_history') IS NULL THEN
    RAISE EXCEPTION 'BP03 parity audit is missing a required live legacy source relation';
  END IF;

  IF EXISTS (
    (SELECT person_id,given_name,middle_name,family_name,created_tick,source_ref,last_event_id,created_at FROM sw_people.person
     EXCEPT ALL
     SELECT person_id,given_name,middle_name,family_name,created_tick,source_ref,last_event_id,created_at FROM sw_bp03.person)
    UNION ALL
    (SELECT person_id,given_name,middle_name,family_name,created_tick,source_ref,last_event_id,created_at FROM sw_bp03.person
     EXCEPT ALL
     SELECT person_id,given_name,middle_name,family_name,created_tick,source_ref,last_event_id,created_at FROM sw_people.person)
  ) THEN RAISE EXCEPTION 'person field parity failed'; END IF;

  -- The legacy scope_status is intentionally represented by the three
  -- canonical qualification flags. Prove the source invariant before
  -- accepting that projection, and require complete lifecycle/qualification
  -- coverage for every person on both sides.
  IF EXISTS (
    SELECT 1 FROM sw_people.population_state
    WHERE (scope_status=1) IS DISTINCT FROM
          (usual_resident OR physically_present OR active_police_service)
       OR (life_status<>1 AND scope_status=1)
  ) THEN RAISE EXCEPTION 'legacy population scope cannot be represented by canonical qualification flags'; END IF;

  IF (SELECT count(*) FROM sw_people.population_state)<>(SELECT count(*) FROM sw_people.person)
     OR (SELECT count(*) FROM sw_people.person_simulation_state)<>(SELECT count(*) FROM sw_people.person)
     OR (SELECT count(*) FROM sw_bp03.person_lifecycle)<>(SELECT count(*) FROM sw_bp03.person)
     OR (SELECT count(*) FROM sw_bp03.person_qualification)<>(SELECT count(*) FROM sw_bp03.person) THEN
    RAISE EXCEPTION 'person lifecycle, qualification, or simulation-state coverage is incomplete';
  END IF;

  IF (SELECT count(*) FROM sw_people.population_counter)<>1
     OR (SELECT count(*) FROM sw_bp03.population_counter)<>1
     OR NOT EXISTS (SELECT 1 FROM sw_people.population_counter WHERE singleton=1)
     OR NOT EXISTS (SELECT 1 FROM sw_bp03.population_counter WHERE singleton=true) THEN
    RAISE EXCEPTION 'legacy or canonical population counter singleton is missing or duplicated';
  END IF;

  IF EXISTS (
    (SELECT person_id,life_status,effective_tick,last_event_id FROM sw_people.population_state
     EXCEPT ALL
     SELECT person_id,life_status,effective_tick,last_event_id FROM sw_bp03.person_lifecycle)
    UNION ALL
    (SELECT person_id,life_status,effective_tick,last_event_id FROM sw_bp03.person_lifecycle
     EXCEPT ALL
     SELECT person_id,life_status,effective_tick,last_event_id FROM sw_people.population_state)
  ) THEN RAISE EXCEPTION 'person_lifecycle field parity failed'; END IF;

  IF EXISTS (
    (SELECT person_id,usual_resident,physically_present,active_police_service,effective_tick,last_event_id FROM sw_people.population_state
     EXCEPT ALL
     SELECT person_id,usual_resident,physically_present,active_police_service,effective_tick,last_event_id FROM sw_bp03.person_qualification)
    UNION ALL
    (SELECT person_id,usual_resident,physically_present,active_police_service,effective_tick,last_event_id FROM sw_bp03.person_qualification
     EXCEPT ALL
     SELECT person_id,usual_resident,physically_present,active_police_service,effective_tick,last_event_id FROM sw_people.population_state)
  ) THEN RAISE EXCEPTION 'person_qualification field parity failed'; END IF;

  IF to_regclass('sw_people.population_qualification_history') IS NOT NULL AND EXISTS (
    (SELECT event_id,person_id,old_usual_resident,new_usual_resident,old_physically_present,new_physically_present,old_active_police_service,new_active_police_service,effective_tick,recorded_at FROM sw_people.population_qualification_history
     EXCEPT ALL
     SELECT event_id,person_id,old_usual_resident,new_usual_resident,old_physically_present,new_physically_present,old_active_police_service,new_active_police_service,effective_tick,recorded_at FROM sw_bp03.population_qualification_event)
    UNION ALL
    (SELECT event_id,person_id,old_usual_resident,new_usual_resident,old_physically_present,new_physically_present,old_active_police_service,new_active_police_service,effective_tick,recorded_at FROM sw_bp03.population_qualification_event
     EXCEPT ALL
     SELECT event_id,person_id,old_usual_resident,new_usual_resident,old_physically_present,new_physically_present,old_active_police_service,new_active_police_service,effective_tick,recorded_at FROM sw_people.population_qualification_history)
  ) THEN RAISE EXCEPTION 'population qualification history field parity failed'; END IF;

  IF EXISTS (
    (SELECT residence_id,person_id,address_source_id,residence_kind,residence_status,effective_from_tick,effective_to_tick,source_ref,last_event_id,created_at FROM sw_people.person_residence
     EXCEPT ALL
     SELECT residence_id,person_id,address_source_id,residence_kind,residence_status,effective_from_tick,effective_to_tick,source_ref,last_event_id,created_at FROM sw_bp03.person_residence)
    UNION ALL
    (SELECT residence_id,person_id,address_source_id,residence_kind,residence_status,effective_from_tick,effective_to_tick,source_ref,last_event_id,created_at FROM sw_bp03.person_residence
     EXCEPT ALL
     SELECT residence_id,person_id,address_source_id,residence_kind,residence_status,effective_from_tick,effective_to_tick,source_ref,last_event_id,created_at FROM sw_people.person_residence)
  ) THEN RAISE EXCEPTION 'person_residence field parity failed'; END IF;

  IF EXISTS (
    (SELECT event_id,person_id,event_kind,prior_address_source_id,new_address_source_id,prior_residence_kind,new_residence_kind,effective_tick,actor_ref,reason,recorded_at FROM sw_people.person_residence_history
     EXCEPT ALL
     SELECT event_id,person_id,event_kind,prior_address_source_id,new_address_source_id,prior_residence_kind,new_residence_kind,effective_tick,actor_ref,reason,recorded_at FROM sw_bp03.residence_event)
    UNION ALL
    (SELECT event_id,person_id,event_kind,prior_address_source_id,new_address_source_id,prior_residence_kind,new_residence_kind,effective_tick,actor_ref,reason,recorded_at FROM sw_bp03.residence_event
     EXCEPT ALL
     SELECT event_id,person_id,event_kind,prior_address_source_id,new_address_source_id,prior_residence_kind,new_residence_kind,effective_tick,actor_ref,reason,recorded_at FROM sw_people.person_residence_history)
  ) THEN RAISE EXCEPTION 'residence_event field parity failed'; END IF;

  IF to_regclass('sw_people.person_simulation_state') IS NOT NULL AND EXISTS (
    (SELECT person_id,detail_tier,tier_reason,effective_tick,last_event_id,updated_at FROM sw_people.person_simulation_state
     EXCEPT ALL
     SELECT person_id,detail_tier,tier_reason,effective_tick,last_event_id,updated_at FROM sw_bp03.person_simulation_profile)
    UNION ALL
    (SELECT person_id,detail_tier,tier_reason,effective_tick,last_event_id,updated_at FROM sw_bp03.person_simulation_profile
     EXCEPT ALL
     SELECT person_id,detail_tier,tier_reason,effective_tick,last_event_id,updated_at FROM sw_people.person_simulation_state)
  ) THEN RAISE EXCEPTION 'person_simulation_profile field parity failed'; END IF;

  IF to_regclass('sw_people.person_simulation_history') IS NOT NULL AND EXISTS (
    (SELECT event_id,person_id,prior_tier,new_tier,trigger_kind,trigger_ref,reason,actor_ref,effective_tick,recorded_at FROM sw_people.person_simulation_history
     EXCEPT ALL
     SELECT event_id,person_id,prior_tier,new_tier,trigger_kind,trigger_ref,reason,actor_ref,effective_tick,recorded_at FROM sw_bp03.person_simulation_event)
    UNION ALL
    (SELECT event_id,person_id,prior_tier,new_tier,trigger_kind,trigger_ref,reason,actor_ref,effective_tick,recorded_at FROM sw_bp03.person_simulation_event
     EXCEPT ALL
     SELECT event_id,person_id,prior_tier,new_tier,trigger_kind,trigger_ref,reason,actor_ref,effective_tick,recorded_at FROM sw_people.person_simulation_history)
  ) THEN RAISE EXCEPTION 'person_simulation_event field parity failed'; END IF;

  IF to_regclass('sw_people.person_movement_event') IS NOT NULL AND EXISTS (
    (SELECT movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_people.person_movement_event
     EXCEPT ALL
     SELECT movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_bp03.person_movement)
    UNION ALL
    (SELECT movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_bp03.person_movement
     EXCEPT ALL
     SELECT movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_people.person_movement_event)
  ) THEN RAISE EXCEPTION 'person_movement field parity failed'; END IF;

  IF EXISTS (
    (SELECT event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick,recorded_at FROM sw_people.population_history
     EXCEPT ALL
     SELECT event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick,recorded_at FROM sw_bp03.person_lifecycle_event)
    UNION ALL
    (SELECT event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick,recorded_at FROM sw_bp03.person_lifecycle_event
     EXCEPT ALL
     SELECT event_id,person_id,old_life_status,new_life_status,old_scope_status,new_scope_status,effective_tick,recorded_at FROM sw_people.population_history)
  ) THEN RAISE EXCEPTION 'person_lifecycle_event field parity failed'; END IF;

  IF EXISTS (
    (SELECT event_id,person_id,old_given_name,new_given_name,old_middle_name,new_middle_name,old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick,recorded_at FROM sw_people.profile_history
     EXCEPT ALL
     SELECT event_id,person_id,old_given_name,new_given_name,old_middle_name,new_middle_name,old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick,recorded_at FROM sw_bp03.person_profile_event)
    UNION ALL
    (SELECT event_id,person_id,old_given_name,new_given_name,old_middle_name,new_middle_name,old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick,recorded_at FROM sw_bp03.person_profile_event
     EXCEPT ALL
     SELECT event_id,person_id,old_given_name,new_given_name,old_middle_name,new_middle_name,old_family_name,new_family_name,old_source_ref,new_source_ref,effective_tick,recorded_at FROM sw_people.profile_history)
  ) THEN RAISE EXCEPTION 'person_profile_event field parity failed'; END IF;

  -- Optional legacy relations must be copied exactly when present; absent
  -- legacy relations must not leave unexpected canonical rows.
  IF to_regclass('sw_people.household') IS NOT NULL THEN
    IF EXISTS (
      (SELECT household_id,household_ref,unit_id,bp04_address_id,address_source_id,household_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_people.household
       EXCEPT ALL
       SELECT household_id,household_ref,unit_id,bp04_address_id,address_source_id,household_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_bp03.household)
      UNION ALL
      (SELECT household_id,household_ref,unit_id,bp04_address_id,address_source_id,household_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_bp03.household
       EXCEPT ALL
       SELECT household_id,household_ref,unit_id,bp04_address_id,address_source_id,household_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_people.household)
    ) THEN RAISE EXCEPTION 'household field parity failed'; END IF;
  ELSIF EXISTS (SELECT 1 FROM sw_bp03.household) THEN
    RAISE EXCEPTION 'canonical household rows exist without a legacy source';
  END IF;

  IF to_regclass('sw_people.household_member') IS NOT NULL THEN
    IF EXISTS (
      (SELECT household_member_id,household_id,person_id,member_role,membership_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_people.household_member
       EXCEPT ALL
       SELECT household_member_id,household_id,person_id,member_role,membership_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_bp03.household_membership)
      UNION ALL
      (SELECT household_member_id,household_id,person_id,member_role,membership_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_bp03.household_membership
       EXCEPT ALL
       SELECT household_member_id,household_id,person_id,member_role,membership_status,effective_from_tick,effective_to_tick,source_ref,last_event_id FROM sw_people.household_member)
    ) THEN RAISE EXCEPTION 'household_membership field parity failed'; END IF;
  ELSIF EXISTS (SELECT 1 FROM sw_bp03.household_membership) THEN
    RAISE EXCEPTION 'canonical household membership rows exist without a legacy source';
  END IF;

  IF to_regclass('sw_people.household_history') IS NOT NULL THEN
    IF EXISTS (
      (SELECT event_id,household_id,person_id,event_kind,prior_role,new_role,effective_tick,source_ref,actor_ref,reason,recorded_at FROM sw_people.household_history
       EXCEPT ALL
       SELECT event_id,household_id,person_id,event_kind,prior_role,new_role,effective_tick,source_ref,actor_ref,reason,recorded_at FROM sw_bp03.household_event)
      UNION ALL
      (SELECT event_id,household_id,person_id,event_kind,prior_role,new_role,effective_tick,source_ref,actor_ref,reason,recorded_at FROM sw_bp03.household_event
       EXCEPT ALL
       SELECT event_id,household_id,person_id,event_kind,prior_role,new_role,effective_tick,source_ref,actor_ref,reason,recorded_at FROM sw_people.household_history)
    ) THEN RAISE EXCEPTION 'household_event field parity failed'; END IF;
  ELSIF EXISTS (SELECT 1 FROM sw_bp03.household_event) THEN
    RAISE EXCEPTION 'canonical household events exist without a legacy source';
  END IF;

  IF to_regclass('sw_people.person_relevance_promotion') IS NOT NULL THEN
    IF EXISTS (
      (SELECT person_id,promoted_tick,trigger_kind,trigger_ref,reason,actor_ref,event_id,permanent,recorded_at FROM sw_people.person_relevance_promotion
       EXCEPT ALL
       SELECT person_id,promoted_tick,trigger_kind,trigger_ref,reason,actor_ref,event_id,permanent,recorded_at FROM sw_bp03.person_relevance_promotion)
      UNION ALL
      (SELECT person_id,promoted_tick,trigger_kind,trigger_ref,reason,actor_ref,event_id,permanent,recorded_at FROM sw_bp03.person_relevance_promotion
       EXCEPT ALL
       SELECT person_id,promoted_tick,trigger_kind,trigger_ref,reason,actor_ref,event_id,permanent,recorded_at FROM sw_people.person_relevance_promotion)
    ) THEN RAISE EXCEPTION 'person_relevance_promotion field parity failed'; END IF;
  ELSIF EXISTS (SELECT 1 FROM sw_bp03.person_relevance_promotion) THEN
    RAISE EXCEPTION 'canonical relevance promotions exist without a legacy source';
  END IF;

  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    IF EXISTS (
      (SELECT routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick,recorded_at FROM sw_people.person_routine
       EXCEPT ALL
       SELECT routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick,recorded_at FROM sw_bp03.person_routine)
      UNION ALL
      (SELECT routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick,recorded_at FROM sw_bp03.person_routine
       EXCEPT ALL
       SELECT routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick,recorded_at FROM sw_people.person_routine)
    ) THEN RAISE EXCEPTION 'person_routine field parity failed'; END IF;
  ELSIF EXISTS (SELECT 1 FROM sw_bp03.person_routine) THEN
    RAISE EXCEPTION 'canonical routines exist without a legacy source';
  END IF;

  IF to_regclass('sw_people.person_knowledge_item') IS NOT NULL THEN
    IF EXISTS (
      (SELECT knowledge_id,person_id,knowledge_kind,information_ref,source_event_id,source_person_id,acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_people.person_knowledge_item
       EXCEPT ALL
       SELECT knowledge_id,person_id,knowledge_kind,information_ref,source_event_id,source_person_id,acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_bp03.person_knowledge)
      UNION ALL
      (SELECT knowledge_id,person_id,knowledge_kind,information_ref,source_event_id,source_person_id,acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_bp03.person_knowledge
       EXCEPT ALL
       SELECT knowledge_id,person_id,knowledge_kind,information_ref,source_event_id,source_person_id,acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_people.person_knowledge_item)
    ) THEN RAISE EXCEPTION 'person_knowledge field parity failed'; END IF;
  ELSIF EXISTS (SELECT 1 FROM sw_bp03.person_knowledge) THEN
    RAISE EXCEPTION 'canonical knowledge rows exist without a legacy source';
  END IF;

  IF to_regclass('sw_people.person_attribute_claim') IS NOT NULL THEN
    IF EXISTS (
      (SELECT claim_id,person_id,attribute_code,attribute_value,claim_status,confidence,effective_tick,recorded_tick,source_event_id,supersedes_claim_id,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_people.person_attribute_claim
       EXCEPT ALL
       SELECT claim_id,person_id,attribute_code,attribute_value,claim_status,confidence,effective_tick,recorded_tick,source_event_id,supersedes_claim_id,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_bp03.person_attribute_claim)
      UNION ALL
      (SELECT claim_id,person_id,attribute_code,attribute_value,claim_status,confidence,effective_tick,recorded_tick,source_event_id,supersedes_claim_id,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_bp03.person_attribute_claim
       EXCEPT ALL
       SELECT claim_id,person_id,attribute_code,attribute_value,claim_status,confidence,effective_tick,recorded_tick,source_event_id,supersedes_claim_id,source_ref,actor_ref,reason,event_id,recorded_at FROM sw_people.person_attribute_claim)
    ) THEN RAISE EXCEPTION 'person_attribute_claim field parity failed'; END IF;
  ELSIF EXISTS (SELECT 1 FROM sw_bp03.person_attribute_claim) THEN
    RAISE EXCEPTION 'canonical attribute claims exist without a legacy source';
  END IF;

  IF EXISTS (
    SELECT 1 FROM sw_bp03.person_residence r
    LEFT JOIN sw_geo.bp02_address a ON a.source_id=r.address_source_id
    WHERE r.residence_status='current'
      AND (a.source_id IS NULL OR a.operational_status<>'ACTIVE_IN_GAME')
  ) THEN RAISE EXCEPTION 'canonical current residence does not resolve to an active BP02 address'; END IF;

  -- Counts are compared to the exact source snapshot. The production opening
  -- baseline (9,003 people, 9,000 residences) is separately asserted by the
  -- production preflight; this audit can therefore also run on older rehearsals.
  IF (SELECT count(*) FROM sw_bp03.person) <> (SELECT count(*) FROM sw_people.person)
     OR (SELECT count(*) FROM sw_bp03.person_simulation_profile) <> (SELECT count(*) FROM sw_people.person_simulation_state)
     OR (SELECT count(*) FROM sw_bp03.person_simulation_event) <> (SELECT count(*) FROM sw_people.person_simulation_history)
     OR (SELECT count(*) FROM sw_bp03.person_movement) <> (SELECT count(*) FROM sw_people.person_movement_event)
     OR (SELECT count(*) FROM sw_bp03.person_lifecycle_event) <> (SELECT count(*) FROM sw_people.population_history)
     OR (SELECT count(*) FROM sw_bp03.person_profile_event) <> (SELECT count(*) FROM sw_people.profile_history)
     OR (SELECT count(*) FROM sw_bp03.person_residence) <> (SELECT count(*) FROM sw_people.person_residence)
     OR (SELECT count(*) FROM sw_bp03.residence_event) <> (SELECT count(*) FROM sw_people.person_residence_history)
     OR (SELECT count(*) FROM sw_bp03.population_qualification_event) <> (SELECT count(*) FROM sw_people.population_qualification_history) THEN
    RAISE EXCEPTION 'one or more canonical row counts differ from the exact legacy source snapshot';
  END IF;
  IF (SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true)
     <> (SELECT living_included FROM sw_people.population_counter WHERE singleton=1) THEN
    RAISE EXCEPTION 'canonical population counter differs from the legacy source';
  END IF;
END
$parity$;

ROLLBACK;
