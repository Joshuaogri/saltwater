-- BP06 forward repair: reassert the controlled rank writer's row-lock permission.
-- The career owner owns career_rank_assignment and must grant this privilege.
BEGIN;
GRANT UPDATE ON TABLE sw_police.career_rank_assignment TO sw_police_personnel_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_personnel_owner','sw_police.career_rank_assignment','SELECT')
     OR NOT has_table_privilege('sw_police_personnel_owner','sw_police.career_rank_assignment','UPDATE')
     OR has_table_privilege('sw_game_command','sw_police.career_rank_assignment','UPDATE')
     OR has_table_privilege('sw_game_readonly','sw_police.career_rank_assignment','UPDATE') THEN
    RAISE EXCEPTION 'BP06 rank-assignment lock ACL must be limited to the controlled personnel writer';
  END IF;
END
$verify$;
COMMIT;
