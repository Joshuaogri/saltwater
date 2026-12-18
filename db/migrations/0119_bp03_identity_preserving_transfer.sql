-- Saltwater migration 0119: identity-preserving BP03 data transfer.
-- Requires the clean schema from 0118. Does not create or import new residents.
-- Run on a disposable production copy first; production cutover is separately authorized.
BEGIN;

DO $preflight$
BEGIN
  IF to_regclass('sw_bp03.person') IS NULL
     OR to_regclass('sw_bp03.person_lifecycle') IS NULL
     OR to_regclass('sw_bp03.person_qualification') IS NULL
     OR to_regclass('sw_people.person') IS NULL
     OR to_regclass('sw_people.population_state') IS NULL
     OR to_regclass('sw_people.person_residence') IS NULL
     OR to_regclass('sw_people.person_residence_history') IS NULL THEN
    RAISE EXCEPTION 'BP03 transfer requires clean target and legacy identity/population/residence sources';
  END IF;
  IF EXISTS (SELECT 1 FROM sw_bp03.person)
     OR EXISTS (SELECT 1 FROM sw_bp03.person_lifecycle)
     OR EXISTS (SELECT 1 FROM sw_bp03.person_qualification)
     OR EXISTS (SELECT 1 FROM sw_bp03.person_residence)
     OR EXISTS (SELECT 1 FROM sw_bp03.residence_event) THEN
    RAISE EXCEPTION 'BP03 target is not empty; transfer is a one-time clean copy and will not merge silently';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_people.person_residence r
    LEFT JOIN sw_geo.bp02_address a ON a.source_id=r.address_source_id
    WHERE a.source_id IS NULL
  ) THEN
    RAISE EXCEPTION 'legacy residence rows reference missing BP02 addresses';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_people.person_residence r
    JOIN sw_geo.bp02_address a ON a.source_id=r.address_source_id
    WHERE r.residence_status='current' AND a.operational_status<>'ACTIVE_IN_GAME'
  ) THEN
    RAISE EXCEPTION 'a current residence references a non-active BP02 address';
  END IF;
END
$preflight$;

INSERT INTO sw_bp03.person
 (person_id,given_name,middle_name,family_name,created_tick,source_ref,last_event_id,created_at)
SELECT person_id,given_name,middle_name,family_name,created_tick,source_ref,last_event_id,created_at
FROM sw_people.person ORDER BY person_id;

INSERT INTO sw_bp03.person_lifecycle
 (person_id,life_status,effective_tick,last_event_id)
SELECT person_id,life_status,effective_tick,last_event_id
FROM sw_people.population_state ORDER BY person_id;

INSERT INTO sw_bp03.person_qualification
 (person_id,usual_resident,physically_present,active_police_service,effective_tick,last_event_id)
SELECT person_id,usual_resident,physically_present,active_police_service,effective_tick,last_event_id
FROM sw_people.population_state ORDER BY person_id;

DO $optional_transfer$
BEGIN
  IF to_regclass('sw_people.population_qualification_history') IS NOT NULL THEN
    INSERT INTO sw_bp03.population_qualification_event
     (event_id,person_id,old_usual_resident,new_usual_resident,
      old_physically_present,new_physically_present,
      old_active_police_service,new_active_police_service,effective_tick,recorded_at)
    SELECT event_id,person_id,old_usual_resident,new_usual_resident,
      old_physically_present,new_physically_present,
      old_active_police_service,new_active_police_service,effective_tick,recorded_at
    FROM sw_people.population_qualification_history ORDER BY event_id;
  END IF;

  INSERT INTO sw_bp03.person_residence
   (residence_id,person_id,address_source_id,residence_kind,residence_status,
    effective_from_tick,effective_to_tick,source_ref,last_event_id,created_at)
  SELECT residence_id,person_id,address_source_id,residence_kind,residence_status,
    effective_from_tick,effective_to_tick,source_ref,last_event_id,created_at
  FROM sw_people.person_residence ORDER BY residence_id;

  INSERT INTO sw_bp03.residence_event
   (event_id,person_id,event_kind,prior_address_source_id,new_address_source_id,
    prior_residence_kind,new_residence_kind,effective_tick,actor_ref,reason,recorded_at)
  SELECT event_id,person_id,event_kind,prior_address_source_id,new_address_source_id,
    prior_residence_kind,new_residence_kind,effective_tick,actor_ref,reason,recorded_at
  FROM sw_people.person_residence_history ORDER BY event_id;

  IF to_regclass('sw_people.household') IS NOT NULL THEN
    INSERT INTO sw_bp03.household
     (household_id,household_ref,unit_id,bp04_address_id,address_source_id,
      household_status,effective_from_tick,effective_to_tick,source_ref,last_event_id)
    SELECT household_id,household_ref,unit_id,bp04_address_id,address_source_id,
      household_status,effective_from_tick,effective_to_tick,source_ref,last_event_id
    FROM sw_people.household ORDER BY household_id;
  END IF;
  IF to_regclass('sw_people.household_member') IS NOT NULL THEN
    INSERT INTO sw_bp03.household_membership
     (household_member_id,household_id,person_id,member_role,membership_status,
      effective_from_tick,effective_to_tick,source_ref,last_event_id)
    SELECT household_member_id,household_id,person_id,member_role,membership_status,
      effective_from_tick,effective_to_tick,source_ref,last_event_id
    FROM sw_people.household_member ORDER BY household_member_id;
  END IF;
  IF to_regclass('sw_people.household_history') IS NOT NULL THEN
    INSERT INTO sw_bp03.household_event
     (event_id,household_id,person_id,event_kind,prior_role,new_role,
      effective_tick,source_ref,actor_ref,reason,recorded_at)
    SELECT event_id,household_id,person_id,event_kind,prior_role,new_role,
      effective_tick,source_ref,actor_ref,reason,recorded_at
    FROM sw_people.household_history ORDER BY event_id;
  END IF;

  IF to_regclass('sw_people.person_simulation_state') IS NOT NULL THEN
    INSERT INTO sw_bp03.person_simulation_profile
     (person_id,detail_tier,tier_reason,effective_tick,last_event_id,updated_at)
    SELECT person_id,detail_tier,tier_reason,effective_tick,last_event_id,updated_at
    FROM sw_people.person_simulation_state ORDER BY person_id;
  END IF;
  IF to_regclass('sw_people.person_simulation_history') IS NOT NULL THEN
    INSERT INTO sw_bp03.person_simulation_event
     (event_id,person_id,prior_tier,new_tier,trigger_kind,trigger_ref,
      reason,actor_ref,effective_tick,recorded_at)
    SELECT event_id,person_id,prior_tier,new_tier,trigger_kind,trigger_ref,
      reason,actor_ref,effective_tick,recorded_at
    FROM sw_people.person_simulation_history ORDER BY event_id;
  END IF;
  IF to_regclass('sw_people.person_relevance_promotion') IS NOT NULL THEN
    INSERT INTO sw_bp03.person_relevance_promotion
     (person_id,promoted_tick,trigger_kind,trigger_ref,reason,actor_ref,event_id,permanent,recorded_at)
    SELECT person_id,promoted_tick,trigger_kind,trigger_ref,reason,actor_ref,event_id,permanent,recorded_at
    FROM sw_people.person_relevance_promotion ORDER BY person_id;
  END IF;

  IF to_regclass('sw_people.person_routine') IS NOT NULL THEN
    INSERT INTO sw_bp03.person_routine
     (routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,
      valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick,recorded_at)
    SELECT routine_id,person_id,routine_code,location_ref,schedule_spec,valid_from_tick,
      valid_to_tick,supersedes_routine_id,source_ref,actor_ref,reason,event_id,recorded_tick,recorded_at
    FROM sw_people.person_routine ORDER BY routine_id;
  END IF;
  IF to_regclass('sw_people.person_movement_event') IS NOT NULL THEN
    INSERT INTO sw_bp03.person_movement
     (movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,
      confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id,recorded_at)
    SELECT movement_id,person_id,from_location_ref,to_location_ref,movement_kind,travel_mode,
      confidence,occurred_tick,recorded_tick,source_ref,actor_ref,reason,event_id,recorded_at
    FROM sw_people.person_movement_event ORDER BY movement_id;
  END IF;
  IF to_regclass('sw_people.person_knowledge_item') IS NOT NULL THEN
    INSERT INTO sw_bp03.person_knowledge
     (knowledge_id,person_id,knowledge_kind,information_ref,source_event_id,source_person_id,
      acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id,recorded_at)
    SELECT knowledge_id,person_id,knowledge_kind,information_ref,source_event_id,source_person_id,
      acquired_tick,recorded_tick,confidence,source_ref,actor_ref,reason,event_id,recorded_at
    FROM sw_people.person_knowledge_item ORDER BY knowledge_id;
  END IF;
  IF to_regclass('sw_people.person_attribute_claim') IS NOT NULL THEN
    INSERT INTO sw_bp03.person_attribute_claim
     (claim_id,person_id,attribute_code,attribute_value,claim_status,confidence,
      effective_tick,recorded_tick,source_event_id,supersedes_claim_id,source_ref,
      actor_ref,reason,event_id,recorded_at)
    SELECT claim_id,person_id,attribute_code,attribute_value,claim_status,confidence,
      effective_tick,recorded_tick,source_event_id,supersedes_claim_id,source_ref,
      actor_ref,reason,event_id,recorded_at
    FROM sw_people.person_attribute_claim ORDER BY claim_id;
  END IF;
END
$optional_transfer$;

INSERT INTO sw_bp03.population_counter(singleton,living_included)
SELECT true,count(*)::integer
FROM sw_bp03.person_lifecycle l
JOIN sw_bp03.person_qualification q USING(person_id)
WHERE l.life_status=1
 AND (q.usual_resident OR q.physically_present OR q.active_police_service)
ON CONFLICT(singleton) DO UPDATE SET
 living_included=EXCLUDED.living_included,updated_at=transaction_timestamp();

DO $verify$
DECLARE
  v_people bigint;
  v_source_people bigint;
  v_residences bigint;
  v_source_residences bigint;
  v_history bigint;
  v_source_history bigint;
  v_counter integer;
  v_expected_counter integer;
BEGIN
  SELECT count(*) INTO v_people FROM sw_bp03.person;
  SELECT count(*) INTO v_source_people FROM sw_people.person;
  SELECT count(*) INTO v_residences FROM sw_bp03.person_residence;
  SELECT count(*) INTO v_source_residences FROM sw_people.person_residence;
  SELECT count(*) INTO v_history FROM sw_bp03.residence_event;
  SELECT count(*) INTO v_source_history FROM sw_people.person_residence_history;
  SELECT living_included INTO v_counter FROM sw_bp03.population_counter WHERE singleton=true;
  SELECT living_included INTO v_expected_counter FROM sw_people.population_counter WHERE singleton=1;
  IF v_people<>v_source_people OR v_residences<>v_source_residences
     OR v_history<>v_source_history OR v_counter<>v_expected_counter THEN
    RAISE EXCEPTION 'BP03 transfer count mismatch: people %/%, residences %/%, history %/%, population %/%',
      v_people,v_source_people,v_residences,v_source_residences,v_history,v_source_history,
      v_counter,v_expected_counter;
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_bp03.person_residence n
    JOIN sw_people.person_residence o USING(residence_id)
    WHERE ROW(n.person_id,n.address_source_id,n.residence_kind,n.residence_status,
      n.effective_from_tick,n.effective_to_tick,n.source_ref,n.last_event_id,n.created_at)
      IS DISTINCT FROM
      ROW(o.person_id,o.address_source_id,o.residence_kind,o.residence_status,
      o.effective_from_tick,o.effective_to_tick,o.source_ref,o.last_event_id,o.created_at)
  ) THEN RAISE EXCEPTION 'BP03 residence row-by-row comparison failed'; END IF;
  IF EXISTS (
    SELECT 1 FROM sw_bp03.residence_event n
    JOIN sw_people.person_residence_history o USING(event_id)
    WHERE ROW(n.person_id,n.event_kind,n.prior_address_source_id,n.new_address_source_id,
      n.prior_residence_kind,n.new_residence_kind,n.effective_tick,n.actor_ref,n.reason,n.recorded_at)
      IS DISTINCT FROM
      ROW(o.person_id,o.event_kind,o.prior_address_source_id,o.new_address_source_id,
      o.prior_residence_kind,o.new_residence_kind,o.effective_tick,o.actor_ref,o.reason,o.recorded_at)
  ) THEN RAISE EXCEPTION 'BP03 residence history row-by-row comparison failed'; END IF;
END
$verify$;

-- Advance every BY DEFAULT identity sequence beyond its preserved IDs.
SELECT setval(pg_get_serial_sequence('sw_bp03.person','person_id'),
 GREATEST(COALESCE((SELECT max(person_id) FROM sw_bp03.person),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.person));
SELECT setval(pg_get_serial_sequence('sw_bp03.household','household_id'),
 GREATEST(COALESCE((SELECT max(household_id) FROM sw_bp03.household),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.household));
SELECT setval(pg_get_serial_sequence('sw_bp03.household_membership','household_member_id'),
 GREATEST(COALESCE((SELECT max(household_member_id) FROM sw_bp03.household_membership),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.household_membership));
SELECT setval(pg_get_serial_sequence('sw_bp03.person_residence','residence_id'),
 GREATEST(COALESCE((SELECT max(residence_id) FROM sw_bp03.person_residence),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.person_residence));
SELECT setval(pg_get_serial_sequence('sw_bp03.person_routine','routine_id'),
 GREATEST(COALESCE((SELECT max(routine_id) FROM sw_bp03.person_routine),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.person_routine));
SELECT setval(pg_get_serial_sequence('sw_bp03.person_movement','movement_id'),
 GREATEST(COALESCE((SELECT max(movement_id) FROM sw_bp03.person_movement),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.person_movement));
SELECT setval(pg_get_serial_sequence('sw_bp03.person_knowledge','knowledge_id'),
 GREATEST(COALESCE((SELECT max(knowledge_id) FROM sw_bp03.person_knowledge),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.person_knowledge));
SELECT setval(pg_get_serial_sequence('sw_bp03.person_attribute_claim','claim_id'),
 GREATEST(COALESCE((SELECT max(claim_id) FROM sw_bp03.person_attribute_claim),1),1),
 EXISTS(SELECT 1 FROM sw_bp03.person_attribute_claim));

COMMIT;
