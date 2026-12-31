\set ON_ERROR_STOP on
BEGIN;
INSERT INTO sw_property.property_site(property_id,display_name,use_class,lifecycle_status,source_dataset)
VALUES('SWE06-PROP','E06 Lifecycle Attribution Property','commercial','active','bp04_e06_acceptance');
DO $bp04$
DECLARE a record; b record; v_count integer;
BEGIN
 SELECT * INTO a FROM sw_property.append_property_lifecycle_event(
  'SWE06-PROP','premises_refurbishment_completed',100,105,'npc:property-manager',
  'NPC property manager completed refurbishment','work-order:e06:001',
  'e06:property:001','gameplay_action','{"works":"interior refurbishment"}'::jsonb);
 SELECT * INTO b FROM sw_property.append_property_lifecycle_event(
  'SWE06-PROP','premises_refurbishment_completed',100,105,'npc:property-manager',
  'NPC property manager completed refurbishment','work-order:e06:001',
  'e06:property:001','gameplay_action','{"works":"interior refurbishment"}'::jsonb);
 IF a.lifecycle_event_id<>b.lifecycle_event_id THEN RAISE EXCEPTION 'property lifecycle replay did not return original event'; END IF;
 IF NOT EXISTS(SELECT 1 FROM sw_property.property_lifecycle_event
  WHERE lifecycle_event_id=a.lifecycle_event_id AND actor_ref='npc:property-manager'
  AND narrative='NPC property manager completed refurbishment'
  AND source_ref='work-order:e06:001' AND effective_tick=100 AND recorded_tick=105
  AND evidence_class='gameplay_action') THEN RAISE EXCEPTION 'property lifecycle attribution incomplete'; END IF;
 INSERT INTO sw_property.organisation(organisation_id,display_name,organisation_type,registered_city,status,source_dataset)
 VALUES('SWE06-ORG','E06 Operating Organisation','company','Saltwater','active','bp04_e06_acceptance');
 INSERT INTO sw_property.premises(premises_id,property_id,display_name,premises_use,lifecycle_status,source_dataset)
 VALUES('SWE06-PREM','SWE06-PROP','E06 Premises','commercial','active','bp04_e06_acceptance');
 INSERT INTO sw_property.unit_space(unit_id,property_id,premises_id,display_name,unit_class,use_class,lifecycle_status,source_dataset)
 VALUES('SWE06-UNIT','SWE06-PROP','SWE06-PREM','E06 Unit','commercial','commercial','active','bp04_e06_acceptance');
 INSERT INTO sw_property.business(business_id,display_name,sector,status,source_dataset)
 VALUES('SWE06-BUS','E06 Business','professional_services','active','bp04_e06_acceptance');
 INSERT INTO sw_property.establishment(establishment_id,business_id,property_id,premises_id,unit_id,display_name,establishment_type,status,source_dataset)
 VALUES('SWE06-EST','SWE06-BUS','SWE06-PROP','SWE06-PREM','SWE06-UNIT','E06 Establishment','primary','active','bp04_e06_acceptance');
 INSERT INTO sw_property.business_operational_identity(
  business_id,establishment_id,source_release_id,registry_source_sha256,operations_source_sha256
 )
 SELECT 'SWE06-BUS','SWE06-EST',src.release_id,src.registry_sha256,src.operations_sha256
 FROM (
  SELECT reg.release_id,reg.source_sha256 AS registry_sha256,ops.source_sha256 AS operations_sha256
  FROM (
   SELECT d.release_id,d.source_sha256 FROM sw_property.import_dataset d
   JOIN sw_property.import_release r USING(release_id)
   WHERE d.dataset_id='SW-BUSINESS-REGISTRY-V1'
   ORDER BY r.imported_at DESC,d.release_id DESC LIMIT 1
  ) reg
  JOIN (
   SELECT d.release_id,d.source_sha256 FROM sw_property.import_dataset d
   JOIN sw_property.import_release r USING(release_id)
   WHERE d.dataset_id='SW-BUSINESS-OPERATIONS-V1'
   ORDER BY r.imported_at DESC,d.release_id DESC LIMIT 1
  ) ops USING(release_id)
 ) src;
 INSERT INTO sw_property.business_operational_event(
 business_id,establishment_id,event_type,effective_tick,recorded_tick,actor_ref,source_ref,idempotency_key,event_payload,reason,evidence_class)
 VALUES('SWE06-BUS','SWE06-EST','business_temporarily_closed',110,112,'npc:business-manager',
 'incident:e06:closure','e06:business:001',
 '{"actual_status":"temporarily_closed","temporary_closure":true,"reason":"water supply interruption"}'::jsonb,
 'Temporary closure due to water supply interruption','generated_fictional_canon');
 IF NOT EXISTS(SELECT 1 FROM sw_property.business_operational_event WHERE idempotency_key='e06:business:001'
 AND actor_ref='npc:business-manager' AND source_ref='incident:e06:closure'
 AND effective_tick=110 AND recorded_tick=112 AND length(trim(reason))>0
 AND evidence_class='generated_fictional_canon') THEN RAISE EXCEPTION 'business operational attribution incomplete'; END IF;
 BEGIN
  PERFORM * FROM sw_property.append_property_lifecycle_event('SWE06-PROP','bad',111,111,'npc:test',' ','source:test','e06:bad:01','gameplay_action','{}'::jsonb);
  RAISE EXCEPTION 'blank lifecycle reason accepted';
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM='blank lifecycle reason accepted' THEN RAISE; END IF;
  IF SQLERRM NOT LIKE '%invalid property lifecycle event request%' THEN RAISE; END IF;
 END;
END $bp04$;
ROLLBACK;
SELECT 'BP04 business and property lifecycle attribution acceptance passed' AS result;
