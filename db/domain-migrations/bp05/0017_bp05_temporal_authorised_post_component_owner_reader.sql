-- BP05-owned temporal authorised-post component-owner reader consumed by BP08.
-- Post ownership is the BP05 authorised component; it is returned only when
-- both the post and its organisation component exist at the requested tick.
BEGIN;
SET LOCAL ROLE sw_police_owner;
DO $preflight$
BEGIN
  IF to_regclass('sw_police.authorised_post') IS NULL
     OR to_regclass('sw_police.organisation_component') IS NULL
     OR to_regprocedure('sw_police.organisation_component_at_tick(bigint)') IS NULL THEN
    RAISE EXCEPTION 'BP05 post-owner reader requires the authorised-post and temporal organisation component contracts';
  END IF;
END
$preflight$;
CREATE FUNCTION sw_police.authorised_post_component_owner_at(
  p_post_id text,p_tick bigint
) RETURNS text
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path=pg_catalog,sw_police
AS $bp05_post_owner$
DECLARE v_component_id text;
BEGIN
  IF p_post_id IS NULL OR length(btrim(p_post_id))=0
     OR p_tick IS NULL OR p_tick<0 THEN
    RAISE EXCEPTION 'authorised-post component lookup requires a post and non-negative tick';
  END IF;
  SELECT p.component_id INTO v_component_id
  FROM sw_police.authorised_post p
  JOIN sw_police.organisation_component_at_tick(p_tick) component
    ON component.component_id=p.component_id
  WHERE p.post_id=p_post_id AND p.authorised_tick<=p_tick;
  IF v_component_id IS NULL THEN
    RAISE EXCEPTION 'authorised post % has no effective BP05 component at tick %',p_post_id,p_tick;
  END IF;
  RETURN v_component_id;
END
$bp05_post_owner$;
REVOKE ALL ON FUNCTION sw_police.authorised_post_component_owner_at(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sw_police.authorised_post_component_owner_at(text,bigint)
  TO sw_police_owner;
DO $verify$
BEGIN
  IF NOT has_function_privilege('sw_police_owner','sw_police.authorised_post_component_owner_at(text,bigint)','EXECUTE') THEN
    RAISE EXCEPTION 'BP05 post-owner reader is not executable by the BP08 owner';
  END IF;
END
$verify$;
RESET ROLE;
COMMIT;
