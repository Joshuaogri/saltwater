-- BP05-owned read-only post-definition contract for the BP07 career writer.
BEGIN;
SET LOCAL ROLE sw_police_owner;
DO $preflight$
BEGIN
  IF to_regrole('sw_police_career_owner') IS NULL
     OR to_regclass('sw_police.authorised_post') IS NULL
     OR to_regclass('sw_police.position_definition') IS NULL THEN
    RAISE EXCEPTION 'BP07 career owner and canonical BP05 post/position relations must exist first';
  END IF;
END
$preflight$;
GRANT USAGE ON SCHEMA sw_police TO sw_police_career_owner;
GRANT SELECT ON TABLE sw_police.authorised_post,sw_police.position_definition,sw_police.rank_definition
  TO sw_police_career_owner;
RESET ROLE;
COMMIT;
