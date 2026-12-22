DO $$
DECLARE v_total integer; v_civilian integer; v_mixed integer; v_training integer;
BEGIN
 SELECT count(*) INTO v_total FROM sw_police.authorised_post
 WHERE component_id='SWPS-UNIT-ACADEMY' AND post_status<>'abolished';
 SELECT count(*) INTO v_civilian FROM sw_police.position_definition
 WHERE component_id='SWPS-UNIT-ACADEMY' AND position_type='civilian'
 AND position_id LIKE 'SWPS-POS-ACADEMY-%';
 SELECT count(*) INTO v_mixed FROM sw_police.position_definition
 WHERE component_id='SWPS-UNIT-ACADEMY' AND position_type='mixed'
 AND position_id LIKE 'SWPS-POS-ACADEMY-%';
 SELECT count(*) INTO v_training FROM sw_police.authorised_post
 WHERE component_id='SWPS-UNIT-ACADEMY' AND position_id='SWPS-POS-TRAINING'
 AND post_status<>'abolished';
 IF v_total<>36 OR v_civilian<>18 OR v_mixed<>6 OR v_training<>10 THEN
  RAISE EXCEPTION 'Expected 36 authorised posts (34 APF posts plus 2 reserved sworn command posts); got total %, civilian new positions %, mixed new positions %, existing training posts %',
   v_total,v_civilian,v_mixed,v_training;
 END IF;
 IF EXISTS (SELECT 1 FROM sw_police.position_definition
  WHERE component_id='SWPS-UNIT-ACADEMY'
  AND position_id IN ('SWPS-POS-BRANCHHEAD','SWPS-POS-UNITSUP')
  AND position_type<>'sworn') THEN
  RAISE EXCEPTION 'Existing sworn Academy command posts must remain sworn';
 END IF;
END $$;
