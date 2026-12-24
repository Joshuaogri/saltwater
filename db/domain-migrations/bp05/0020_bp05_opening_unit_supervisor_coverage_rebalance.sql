BEGIN;
SET LOCAL ROLE sw_police_owner;

DO $bp05_opening_unit_supervisor_coverage$
DECLARE
  v_before integer;
  v_after integer;
  v_rows integer:=0;
  v_changed integer;
BEGIN
  IF (SELECT count(*) FROM sw_police.authorised_post
      WHERE post_id IN (
        'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-UNITSUP-008',
        'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-003',
        'SWPS-POST-SWPS-UNIT-PORT-SWPS-POS-UNITSUP-003'
      )
      AND component_id IN ('SWPS-UNIT-PATROL','SWPS-UNIT-TRAFFIC','SWPS-UNIT-PORT')
      AND position_id='SWPS-POS-UNITSUP'
      AND post_status='vacant'
      AND authorised_tick=0
      AND source_ref='SWPS-ORG-V1')<>3 THEN
    RAISE EXCEPTION 'BP05 supervisor coverage rebalance requires the three exact vacant source posts';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_police.career_post_appointment appointment
    WHERE appointment.post_id IN (
      'SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-UNITSUP-008',
      'SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-003',
      'SWPS-POST-SWPS-UNIT-PORT-SWPS-POS-UNITSUP-003'
    )
  ) THEN
    RAISE EXCEPTION 'BP05 supervisor coverage rebalance cannot move an appointed command post';
  END IF;

  IF EXISTS(
    SELECT 1 FROM sw_police.authorised_post post
    WHERE post.component_id IN ('SWPS-UNIT-CUSTODY','SWPS-UNIT-RECRUIT','SWPS-UNIT-RECORDS')
      AND post.position_id='SWPS-POS-UNITSUP'
  ) THEN
    RAISE EXCEPTION 'BP05 supervisor coverage target units must not already have a Unit Supervisor post';
  END IF;

  SELECT count(*) INTO v_before
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit';

  UPDATE sw_police.authorised_post
  SET component_id='SWPS-UNIT-CUSTODY',
      post_code='POST-SWPS-UNIT-CUSTODY-SWPS-POS-UNITSUP-001',
      slot_no=1
  WHERE post_id='SWPS-POST-SWPS-UNIT-PATROL-SWPS-POS-UNITSUP-008'
    AND component_id='SWPS-UNIT-PATROL';
  GET DIAGNOSTICS v_changed=ROW_COUNT;
  v_rows:=v_rows+v_changed;

  UPDATE sw_police.authorised_post
  SET component_id='SWPS-UNIT-RECRUIT',
      post_code='POST-SWPS-UNIT-RECRUIT-SWPS-POS-UNITSUP-001',
      slot_no=1
  WHERE post_id='SWPS-POST-SWPS-UNIT-TRAFFIC-SWPS-POS-UNITSUP-003'
    AND component_id='SWPS-UNIT-TRAFFIC';
  GET DIAGNOSTICS v_changed=ROW_COUNT;
  v_rows:=v_rows+v_changed;

  UPDATE sw_police.authorised_post
  SET component_id='SWPS-UNIT-RECORDS',
      post_code='POST-SWPS-UNIT-RECORDS-SWPS-POS-UNITSUP-001',
      slot_no=1
  WHERE post_id='SWPS-POST-SWPS-UNIT-PORT-SWPS-POS-UNITSUP-003'
    AND component_id='SWPS-UNIT-PORT';
  GET DIAGNOSTICS v_changed=ROW_COUNT;
  v_rows:=v_rows+v_changed;
  IF v_rows<>1 THEN
    RAISE EXCEPTION 'BP05 supervisor post reallocation changed an unexpected final row count: %',v_rows;
  END IF;

  SELECT count(*) INTO v_after
  FROM sw_police.authorised_post post
  JOIN sw_police.organisation_component component
    ON component.component_id=post.component_id AND component.component_type='unit';
  IF v_after<>v_before OR v_after<>504 THEN
    RAISE EXCEPTION 'BP05 supervisor coverage rebalance changed the 504-unit-post establishment: before %, after %',v_before,v_after;
  END IF;

  IF (SELECT count(*) FROM sw_police.authorised_post post
      WHERE post.component_id IN (
        'SWPS-UNIT-CUSTODY','SWPS-UNIT-RECRUIT','SWPS-UNIT-RECORDS'
      ) AND post.position_id='SWPS-POS-UNITSUP')<>3 THEN
    RAISE EXCEPTION 'BP05 supervisor coverage rebalance failed to provide one command post to Custody, Recruitment and Records';
  END IF;
  IF (SELECT count(*) FROM sw_police.authorised_post post
      JOIN sw_police.position_definition position USING(position_id)
      JOIN sw_police.organisation_component component
        ON component.component_id=post.component_id AND component.component_type='unit'
      WHERE position.position_code='UNIT_SUPERVISOR')<>45 THEN
    RAISE EXCEPTION 'BP05 supervisor coverage rebalance must preserve all 45 authorised Unit Supervisor posts';
  END IF;
END
$bp05_opening_unit_supervisor_coverage$;

COMMIT;
