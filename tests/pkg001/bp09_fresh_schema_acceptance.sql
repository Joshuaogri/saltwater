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

INSERT INTO sw_police.unit_profile(unit_id) VALUES ('TEST-UNIT');
INSERT INTO sw_police.resource_category(category_code,category_name,description,source_ref)
VALUES ('EQUIPMENT','Test equipment','Disposable acceptance fixture category','BP09-TEST-CATEGORY');
INSERT INTO sw_police.resource_model(resource_model_id,category_code,model_name,description,serialized,source_ref)
VALUES ('TEST-RADIO','EQUIPMENT','Test radio','Disposable acceptance fixture model',true,'BP09-TEST-MODEL');
INSERT INTO sw_police.unit_resource_requirement(unit_id,resource_model_id,minimum_quantity,required_for_dispatch,source_ref)
VALUES ('TEST-UNIT','TEST-RADIO',1,true,'BP09-TEST-REQUIREMENT');
INSERT INTO sw_police.resource_asset(asset_id,resource_model_id,lifecycle_state,serviceability_state,location_ref,source_ref,created_tick)
VALUES ('TEST-ASSET-01','TEST-RADIO','allocated','serviceable','BP02:TEST-LOCATION','BP09-TEST-ASSET',0);
INSERT INTO sw_police.resource_allocation(resource_allocation_id,asset_id,unit_id,status,effective_from_tick,source_ref,idempotency_key)
VALUES ('00000000-0000-4000-8000-000000000901','TEST-ASSET-01','TEST-UNIT','active',0,'BP09-TEST-ALLOCATION','BP09-TEST-ALLOCATION-KEY');

DO $readiness$
DECLARE
  ready record;
  inventory record;
BEGIN
  SELECT * INTO STRICT ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-UNIT';
  IF NOT ready.resources_ready OR ready.requirement_count<>1 OR ready.satisfied_requirements<>1 THEN
    RAISE EXCEPTION 'BP09 resource readiness projection did not recognise the serviceable allocated asset';
  END IF;
  SELECT * INTO STRICT inventory FROM sw_police.unit_resource_inventory
  WHERE unit_id='TEST-UNIT' AND resource_model_id='TEST-RADIO';
  IF inventory.allocated_quantity<>1 OR inventory.serviceable_quantity<>1 THEN
    RAISE EXCEPTION 'BP09 unit inventory counts are incorrect';
  END IF;
END
$readiness$;

UPDATE sw_police.resource_asset SET serviceability_state='unserviceable' WHERE asset_id='TEST-ASSET-01';

DO $degradation$
DECLARE
  ready record;
  inventory record;
BEGIN
  SELECT * INTO STRICT ready FROM sw_police.unit_resource_readiness_projection WHERE unit_id='TEST-UNIT';
  IF ready.resources_ready OR ready.satisfied_requirements<>0 THEN
    RAISE EXCEPTION 'BP09 readiness did not degrade when the only required asset became unserviceable';
  END IF;
  SELECT * INTO STRICT inventory FROM sw_police.unit_resource_inventory
  WHERE unit_id='TEST-UNIT' AND resource_model_id='TEST-RADIO';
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
END
$acl$;

DO $done$
BEGIN
  RAISE NOTICE 'BP09 fresh-schema catalogue/readiness acceptance passed';
END
$done$;
