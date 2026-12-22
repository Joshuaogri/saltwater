-- BP06-owned, least-privilege personnel reader/FK grant for BP05 Chief terms.
BEGIN;
GRANT SELECT,REFERENCES ON TABLE sw_police.personnel TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_table_privilege('sw_police_owner','sw_police.personnel','SELECT')
     OR NOT has_table_privilege('sw_police_owner','sw_police.personnel','REFERENCES')
     OR has_table_privilege('sw_police_owner','sw_police.personnel','INSERT')
     OR has_table_privilege('sw_police_owner','sw_police.personnel','UPDATE') THEN
    RAISE EXCEPTION 'BP05 personnel access must remain SELECT/REFERENCES only';
  END IF;
END
$verify$;
COMMIT;