\set ON_ERROR_STOP on
DO $bp08_staffing$
DECLARE
  v_rows integer;
  v_vacant integer;
  v_verified_npc integer;
  v_unverified_occupied integer;
BEGIN
  IF to_regprocedure('sw_police.unit_post_staffing_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP08 unit post staffing reconciliation reader is missing';
  END IF;

  SELECT count(*),
         count(*) FILTER(WHERE staffing_reconciliation_state='vacant'),
         count(*) FILTER(WHERE staffing_reconciliation_state='occupied_by_active_npc'),
         count(*) FILTER(WHERE staffing_reconciliation_state='occupied_without_verified_active_npc_holder')
    INTO v_rows,v_vacant,v_verified_npc,v_unverified_occupied
  FROM sw_police.unit_post_staffing_at_tick(
    (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
  );

  IF v_rows=0 THEN
    RAISE EXCEPTION 'BP08 staffing reconciliation returned no authorised unit posts';
  END IF;
  IF v_vacant+v_verified_npc+v_unverified_occupied<>v_rows THEN
    RAISE EXCEPTION 'BP08 staffing reconciliation states do not account for every unit post';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.unit_post_staffing_at_tick(
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    )
    WHERE (staffing_reconciliation_state='vacant' AND occupancy_state<>'vacant')
       OR (staffing_reconciliation_state='occupied_by_active_npc'
           AND (substantive_npc_personnel_id IS NULL
                OR substantive_position_appointment_id IS NULL))
       OR (staffing_reconciliation_state='occupied_without_verified_active_npc_holder'
           AND substantive_npc_personnel_id IS NOT NULL)
  ) THEN
    RAISE EXCEPTION 'BP08 staffing reconciliation classification contradicts its source records';
  END IF;
  IF EXISTS (
    SELECT 1 FROM sw_police.unit_post_staffing_at_tick(
      (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)
    ) s
    JOIN sw_player.identity_binding b
      ON b.person_id=(SELECT p.person_id FROM sw_police.personnel p
                      WHERE p.personnel_id=s.substantive_npc_personnel_id)
  ) THEN
    RAISE EXCEPTION 'BP08 staffing reconciliation returned a player-bound person as an NPC holder';
  END IF;

  BEGIN
    PERFORM * FROM sw_police.unit_post_staffing_at_tick(-1);
    RAISE EXCEPTION 'negative simulation tick was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM<>'BP08 post staffing projection requires a non-negative simulation tick' THEN
      RAISE;
    END IF;
  END;
END
$bp08_staffing$;
SELECT 'BP08 unit post staffing reconciliation acceptance passed' AS result;
