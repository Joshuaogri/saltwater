-- BP02 migration 0006: grant the trusted game-command role read access
-- to the accepted operational graph required for player route planning.
BEGIN;

REVOKE SELECT ON sw_geo.bp02_release,sw_geo.bp02_segment,
                 sw_geo.bp02_road,sw_geo.bp02_node
FROM sw_game_readonly;

GRANT SELECT ON sw_geo.bp02_release,sw_geo.bp02_segment,
                sw_geo.bp02_road,sw_geo.bp02_node
TO sw_game_command;

DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_game_command','sw_geo.bp02_release','SELECT')
     OR NOT has_table_privilege('sw_game_command','sw_geo.bp02_segment','SELECT')
     OR NOT has_table_privilege('sw_game_command','sw_geo.bp02_road','SELECT')
     OR NOT has_table_privilege('sw_game_command','sw_geo.bp02_node','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_geo.bp02_release','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_geo.bp02_segment','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_geo.bp02_road','SELECT')
     OR has_table_privilege('sw_game_readonly','sw_geo.bp02_node','SELECT') THEN
    RAISE EXCEPTION 'BP02 player graph reader ACL is missing or too broad';
  END IF;
END
$verify$;

COMMIT;
