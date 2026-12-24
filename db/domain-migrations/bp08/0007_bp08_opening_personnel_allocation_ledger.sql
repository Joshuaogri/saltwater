-- BP08 immutable opening-personnel allocation ledger.
-- One row accounts for each existing BP06 opening cohort member; this migration
-- creates no personnel, posts, appointments, qualifications or allocations.
BEGIN;

CREATE TABLE sw_police.opening_personnel_allocation (
  allocation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cohort_code text NOT NULL CHECK(cohort_code='OPENING-POLICE-500'),
  candidate_ref text NOT NULL UNIQUE CHECK(candidate_ref ~ '^SWPSEED-[0-9]{6}$'),
  personnel_id uuid NOT NULL UNIQUE REFERENCES sw_police.personnel(personnel_id),
  personnel_category text NOT NULL CHECK(personnel_category IN ('sworn_officer','civilian_employee')),
  allocation_role text NOT NULL CHECK(allocation_role IN ('unit_post','reserve','progression_pool')),
  position_id text REFERENCES sw_police.position_definition(position_id),
  unit_id text REFERENCES sw_police.unit_profile(unit_id),
  post_id text REFERENCES sw_police.authorised_post(post_id),
  classification_code text REFERENCES sw_police.civilian_classification_definition(classification_code),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  allocation_method text NOT NULL CHECK(allocation_method='SHA256_DETERMINISTIC_LOTTERY_V1'),
  allocation_hash text NOT NULL CHECK(allocation_hash ~ '^[0-9a-f]{64}$'),
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  idempotency_key text NOT NULL UNIQUE CHECK(length(btrim(idempotency_key)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (allocation_role='unit_post' AND position_id IS NOT NULL AND unit_id IS NOT NULL AND post_id IS NOT NULL)
    OR
    (allocation_role IN ('reserve','progression_pool') AND position_id IS NULL AND unit_id IS NULL AND post_id IS NULL)
  ),
  CHECK (
    (personnel_category='civilian_employee' AND allocation_role='unit_post' AND classification_code IS NOT NULL)
    OR
    (personnel_category='sworn_officer' AND classification_code IS NULL)
  )
);

CREATE UNIQUE INDEX opening_personnel_allocation_post_once
  ON sw_police.opening_personnel_allocation(post_id)
  WHERE post_id IS NOT NULL;
CREATE INDEX opening_personnel_allocation_role_idx
  ON sw_police.opening_personnel_allocation(allocation_role,personnel_category);

CREATE FUNCTION sw_police.reject_opening_personnel_allocation_mutation()
RETURNS trigger LANGUAGE plpgsql
SET search_path=pg_catalog
AS $bp08$
BEGIN
  RAISE EXCEPTION 'opening personnel allocation is immutable; correct it only through a separately approved superseding allocation';
END
$bp08$;

CREATE TRIGGER opening_personnel_allocation_immutable
BEFORE UPDATE OR DELETE ON sw_police.opening_personnel_allocation
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_opening_personnel_allocation_mutation();
CREATE TRIGGER opening_personnel_allocation_no_truncate
BEFORE TRUNCATE ON sw_police.opening_personnel_allocation
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_opening_personnel_allocation_mutation();

REVOKE ALL ON sw_police.opening_personnel_allocation
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.opening_personnel_allocation
  TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.opening_personnel_allocation IS
 'Immutable BP08 record of the one-time 500-person opening police staffing allocation. The NPC Director writes the allocation through the guarded opening allocation workflow; game roles receive read-only access.';

COMMIT;
