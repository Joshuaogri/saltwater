-- BP07 grants the BP06 personnel owner the narrow rank/event writer interface.
-- BP06 remains the sole owner of its personnel lifecycle command.
BEGIN;

RESET ROLE;
SET ROLE sw_police_owner;
GRANT USAGE ON SCHEMA sw_police TO sw_police_personnel_owner;
GRANT SELECT ON sw_police.rank_definition TO sw_police_personnel_owner;
RESET ROLE;

SET ROLE sw_police_career_owner;
GRANT SELECT ON sw_police.career_episode TO sw_police_personnel_owner;
GRANT SELECT,INSERT ON sw_police.career_rank_assignment,sw_police.career_event
  TO sw_police_personnel_owner;
GRANT USAGE,SELECT ON SEQUENCE sw_police.career_event_career_event_id_seq
  TO sw_police_personnel_owner;
RESET ROLE;
SET ROLE sw_police_career_owner;

COMMIT;
