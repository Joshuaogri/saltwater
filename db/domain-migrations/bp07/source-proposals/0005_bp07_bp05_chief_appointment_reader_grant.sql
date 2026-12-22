-- BP07-owned source proposal: scoped BP05 career episode/appointment reader grant.
BEGIN;
GRANT SELECT,REFERENCES ON TABLE sw_police.career_episode,sw_police.career_post_appointment TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_police.career_episode','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_police.career_episode','REFERENCES')
     OR NOT has_table_privilege('sw_police_owner','sw_police.career_post_appointment','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_police.career_post_appointment','REFERENCES')
     OR has_table_privilege('sw_police_owner','sw_police.career_post_appointment','INSERT')
     OR has_table_privilege('sw_police_owner','sw_police.career_post_appointment','UPDATE') THEN
    RAISE EXCEPTION 'BP05 career access must remain SELECT/REFERENCES only';
  END IF;
END
$verify$;
COMMIT;