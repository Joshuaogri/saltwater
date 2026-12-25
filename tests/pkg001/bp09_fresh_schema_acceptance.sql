-- BP09 fresh-schema owner acceptance. Disposable PostgreSQL only.
DO $accept$
BEGIN
  IF (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness'::regclass)<>'r' THEN
    RAISE EXCEPTION 'BP08 unit_resource_readiness attestation table was replaced';
  END IF;
  IF (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness_projection'::regclass)<>'v' THEN
    RAISE EXCEPTION 'BP09 readiness projection is missing';
  END IF;
  IF to_regnamespace('sw_resource') IS NOT NULL THEN
    RAISE EXCEPTION 'BP09 created a second resource namespace';
  END IF;
  IF (SELECT count(*) FROM sw_police.resource_category)<>0
     OR (SELECT count(*) FROM sw_police.resource_model)<>0
     OR (SELECT count(*) FROM sw_police.resource_asset)<>0
     OR (SELECT count(*) FROM sw_police.resource_allocation)<>0 THEN
    RAISE EXCEPTION 'BP09 schema migration unexpectedly seeded gameplay resource records';
  END IF;
END
$accept$;

INSERT INTO sw_police.organisation_component(component_id) VALUES ('TEST-OWNER-COMPONENT');
INSERT INTO sw_police.unit_profile(unit_id) VALUES ('TEST-UNIT');
INSERT INTO sw_police.resource_category(category_code,category_name,description,source_ref)
VALUES ('EQUIPMENT','Test equipment','Disposable acceptance fixture category','BP09-TEST-CATEGORY');
INSERT INTO sw_police.resource_model(resource_model_id,model_code,category_code,model_name,description,unit_of_measure,serialized,maintenance_required,restricted_use,source_ref)
VALUES ('TEST-RADIO','TEST_RADIO','EQUIPMENT','Test radio','Disposable acceptance fixture model','device',true,true,false,'BP09-TEST-MODEL');
INSERT INTO sw_police.unit_resource_requirement(unit_id,resource_model_id,minimum_quantity,required_for_dispatch,source_ref)
VALUES ('TEST-UNIT','TEST-RADIO',1,true,'BP09-TEST-REQUIREMENT');
INSERT INTO sw_police.resource_asset(asset_id,resource_model_id,asset_tag,lifecycle_state,serviceability_state,condition_code,owner_component_id,location_ref,acquired_tick,source_ref)
VALUES ('TEST-ASSET-01','TEST-RADIO','TEST-ASSET-TAG-01','allocated','serviceable','good','TEST-OWNER-COMPONENT','BP02:TEST-LOCATION',0,'BP09-TEST-ASSET');
INSERT INTO sw_police.resource_allocation(allocation_id,asset_id,unit_id,allocation_type,status,effective_from_tick,source_ref,idempotency_key)
VALUES ('TEST-ALLOCATION-01','TEST-ASSET-01','TEST-UNIT','unit_pool','active',0,'BP09-TEST-ALLOCATION','BP09-TEST-ALLOCATION-KEY');
INSERT INTO sw_police.resource_asset_event(asset_id,event_kind,resulting_lifecycle_state,resulting_serviceability_state,effective_tick,actor_ref,reason,source_ref)
VALUES ('TEST-ASSET-01','registered','allocated','serviceable',0,'test:bp09','Disposable immutable-history fixture','BP09-TEST-ASSET-EVENT');
INSERT INTO sw_police.resource_allocation_event(allocation_id,event_kind,effective_tick,actor_ref,reason,source_ref)
VALUES ('TEST-ALLOCATION-01','allocated',0,'test:bp09','Disposable immutable-history fixture','BP09-TEST-ALLOCATION-EVENT');

DO $readiness$
DECLARE ready record; inventory record;
BEGIN
  SELECT * INTO STRICT ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-UNIT';
  IF NOT ready.resources_ready OR ready.requirement_count<>1 OR ready.satisfied_requirements<>1 THEN
    RAISE EXCEPTION 'BP09 resource readiness projection did not recognise the serviceable allocated asset';
  END IF;
  SELECT * INTO STRICT inventory FROM sw_police.unit_resource_inventory WHERE unit_id='TEST-UNIT' AND resource_model_id='TEST-RADIO';
  IF inventory.allocated_quantity<>1 OR inventory.serviceable_quantity<>1 THEN
    RAISE EXCEPTION 'BP09 unit inventory counts are incorrect';
  END IF;
END
$readiness$;

BEGIN;
SET ROLE sw_police_owner;
SET LOCAL sw_police.bp09_writer='on';
UPDATE sw_police.resource_asset SET serviceability_state='unserviceable' WHERE asset_id='TEST-ASSET-01';
COMMIT;
RESET ROLE;

DO $degradation$
DECLARE ready record; inventory record;
BEGIN
  SELECT * INTO STRICT ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-UNIT';
  IF ready.resources_ready OR ready.satisfied_requirements<>0 THEN
    RAISE EXCEPTION 'BP09 readiness did not degrade when the only required asset became unserviceable';
  END IF;
  SELECT * INTO STRICT inventory FROM sw_police.unit_resource_inventory WHERE unit_id='TEST-UNIT' AND resource_model_id='TEST-RADIO';
  IF inventory.allocated_quantity<>1 OR inventory.serviceable_quantity<>0 THEN
    RAISE EXCEPTION 'BP09 inventory did not distinguish allocated from serviceable quantity';
  END IF;
END
$degradation$;

DO $acl$
BEGIN
  IF NOT has_table_privilege('sw_game_command','sw_police.unit_resource_inventory','SELECT')
     OR NOT has_table_privilege('sw_game_readonly','sw_police.unit_resource_readiness_projection','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset','SELECT')
     OR has_table_privilege('sw_game_command','sw_police.resource_asset','INSERT')
     OR has_table_privilege('sw_game_command','sw_police.resource_allocation','UPDATE') THEN
    RAISE EXCEPTION 'BP09 least-privilege read-view ACLs are incorrect';
  END IF;
  IF (SELECT count(*) FROM sw_police.unit_resource_readiness)<>0 THEN
    RAISE EXCEPTION 'BP09 mutated the BP08-owned attestation table';
  END IF;
  IF (SELECT count(*) FROM sw_police.resource_asset_event)<>1
     OR (SELECT count(*) FROM sw_police.resource_allocation_event)<>1 THEN
    RAISE EXCEPTION 'BP09 append-only history fixture rows are missing';
  END IF;
  BEGIN
    UPDATE sw_police.resource_asset_event SET reason='tampered' WHERE source_ref='BP09-TEST-ASSET-EVENT';
    RAISE EXCEPTION 'expected asset-event update rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM sw_police.resource_allocation_event WHERE source_ref='BP09-TEST-ALLOCATION-EVENT';
    RAISE EXCEPTION 'expected allocation-event delete rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
  BEGIN
    EXECUTE 'TRUNCATE TABLE sw_police.resource_asset_event';
    RAISE EXCEPTION 'expected asset-event truncate rejection';
  EXCEPTION WHEN raise_exception THEN
    IF position('append-only' IN SQLERRM)=0 THEN RAISE; END IF;
  END;
END
$acl$;

DO $done$
BEGIN
  RAISE NOTICE 'BP09 fresh-schema catalogue/readiness acceptance passed';
END
$done$;
