-- BP04 compact business identity/schedule bridge acceptance.
BEGIN;
SET LOCAL ROLE sw_game_command;
DO $bridge$
DECLARE
  v_identity bigint; v_weekly bigint; v_daily bigint; v_bad bigint;
  v_typed_business bigint; v_typed_establishment bigint;
  v_pair record; v_first uuid; v_second uuid; v_replayed boolean;
BEGIN
  SELECT count(*) INTO v_identity FROM sw_property.business_operational_identity;
  SELECT count(*) INTO v_weekly FROM sw_property.business_weekly_profile;
  SELECT count(*) INTO v_daily FROM sw_property.business_daily_schedule;
  SELECT count(*) INTO v_typed_business FROM sw_property.business;
  SELECT count(*) INTO v_typed_establishment FROM sw_property.establishment;
  IF v_identity<>10000 OR v_weekly<>10000 OR v_daily<>70000 THEN
    RAISE EXCEPTION 'Unexpected bridge counts: identities %, weekly %, daily %',v_identity,v_weekly,v_daily;
  END IF;
  IF v_typed_business<>0 OR v_typed_establishment<>0 THEN
    RAISE EXCEPTION 'Bridge must not materialise typed business/establishment rows';
  END IF;
  SELECT count(*) INTO v_bad FROM (
    SELECT p.business_id,p.establishment_id FROM sw_property.business_weekly_profile p
    LEFT JOIN sw_property.business_operational_identity i USING(business_id,establishment_id)
    WHERE i.business_id IS NULL
    UNION ALL
    SELECT s.business_id,s.establishment_id FROM sw_property.business_daily_schedule s
    LEFT JOIN sw_property.business_operational_identity i USING(business_id,establishment_id)
    WHERE i.business_id IS NULL
  ) x;
  IF v_bad<>0 THEN RAISE EXCEPTION 'Bridge has % orphan schedule identities',v_bad; END IF;
  IF EXISTS (SELECT 1 FROM sw_property.business_daily_schedule WHERE source_archive_sha256 IS NULL OR source_release_id IS NULL)
     OR EXISTS (SELECT 1 FROM sw_property.business_weekly_profile WHERE source_archive_sha256 IS NULL OR source_release_id IS NULL) THEN
    RAISE EXCEPTION 'Schedule source provenance is incomplete';
  END IF;
  SELECT business_id,establishment_id INTO v_pair FROM sw_property.business_operational_identity ORDER BY business_id LIMIT 1;
  SELECT event_id,replayed INTO v_first,v_replayed
  FROM sw_property.record_business_operational_event(
    v_pair.business_id,v_pair.establishment_id,'business_temporarily_closed',0,0,
    'npc-director:bridge-acceptance','bp04:bridge-acceptance','bridge-acceptance:close:1',
    '{"actual_status":"temporarily_closed","temporary_closure":true,"reason":"disposable acceptance"}'::jsonb
  );
  IF v_replayed THEN RAISE EXCEPTION 'First event unexpectedly replayed'; END IF;
  SELECT event_id,replayed INTO v_second,v_replayed
  FROM sw_property.record_business_operational_event(
    v_pair.business_id,v_pair.establishment_id,'business_temporarily_closed',0,0,
    'npc-director:bridge-acceptance','bp04:bridge-acceptance','bridge-acceptance:close:1',
    '{"actual_status":"temporarily_closed","temporary_closure":true,"reason":"disposable acceptance"}'::jsonb
  );
  IF NOT v_replayed OR v_first<>v_second THEN RAISE EXCEPTION 'Lifecycle event idempotent replay failed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM sw_property.business_operational_state
                 WHERE business_id=v_pair.business_id AND actual_operating_status='temporarily_closed') THEN
    RAISE EXCEPTION 'Business operational state view did not reflect event';
  END IF;
  RAISE NOTICE 'BP04 bridge acceptance passed: identities %, weekly %, daily %, typed rows 0, lifecycle writer idempotent',v_identity,v_weekly,v_daily;
END
$bridge$;
ROLLBACK;
