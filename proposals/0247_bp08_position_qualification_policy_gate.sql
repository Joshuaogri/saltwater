-- BP08/BP06 fail-closed position qualification policy.
-- A missing requirement row is not proof that no qualification is required.
-- Civilian entry job families use the approved BP08 classification gate instead of
-- an additional BP32 qualification. Investigator posts retain their explicit BP32
-- requirement. Other sworn positions remain not_configured until an approved policy
-- is recorded; they cannot be appointed by relying on an empty requirement table.
BEGIN;

CREATE TABLE sw_police.position_qualification_policy (
  policy_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  position_id text NOT NULL REFERENCES sw_police.position_definition(position_id),
  policy_status text NOT NULL CHECK(policy_status IN ('required','not_required')),
  effective_from_tick bigint NOT NULL CHECK(effective_from_tick>=0),
  effective_to_tick bigint,
  authority_ref text NOT NULL CHECK(length(btrim(authority_ref)) BETWEEN 1 AND 200),
  source_ref text NOT NULL UNIQUE CHECK(length(btrim(source_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 3 AND 1000),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK(effective_to_tick IS NULL OR effective_to_tick>effective_from_tick)
);
CREATE UNIQUE INDEX position_qualification_policy_one_current
  ON sw_police.position_qualification_policy(position_id)
  WHERE effective_to_tick IS NULL;

INSERT INTO sw_police.position_qualification_policy
(position_id,policy_status,effective_from_tick,authority_ref,source_ref,reason)
VALUES
 ('SWPS-POS-CALLHANDLER','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:CALLHANDLER',
  'Approved call-handler entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-DISPATCHER','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:DISPATCHER',
  'Approved dispatcher entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-ANALYST','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:ANALYST',
  'Approved intelligence-analyst entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-RECRUIT','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:RECRUIT',
  'Approved recruitment-officer entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-RESOURCE','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:RESOURCE',
  'Approved resource-officer entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-RECORDS','not_required',0,'BP08:APPROVED-CIVILIAN-ENTRY-CLASSIFICATIONS',
  'BP08:QUAL-POLICY:CIVILIAN:RECORDS',
  'Approved records-officer entry classification is the position-specific suitability gate; no additional BP32 qualification is required at opening.'),
 ('SWPS-POS-PATROL','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:PATROL',
  'Initial substantive Constable rank is sufficient for Patrol post appointment; operational capability and deployment authority remain separately controlled.'),
 ('SWPS-POS-TRAFFIC','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:TRAFFIC',
  'Initial substantive Constable rank is sufficient for Traffic post appointment; vehicle/operator capability and deployment authority remain separately controlled.'),
 ('SWPS-POS-PORT','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:PORT',
  'Initial substantive Constable rank is sufficient for Port post appointment; maritime capability and deployment authority remain separately controlled.'),
 ('SWPS-POS-PUBLICORDER','not_required',0,'BP08:OPENING-CONSTABLE-ENTRY-POSITIONS',
  'BP08:QUAL-POLICY:SWORN:PUBLICORDER',
  'Initial substantive Constable rank is sufficient for Public Order post appointment; specialist deployment authority and capability remain separately controlled.'),
 ('SWPS-POS-INVESTIGATOR','required',0,'BP06:POSITION-QUALIFICATION-REQUIREMENT',
  'BP08:QUAL-POLICY:INVESTIGATOR',
  'Investigator posts require the existing verified BP32 investigative-practice qualification.');

CREATE FUNCTION sw_police.reject_position_qualification_policy_mutation()
RETURNS trigger LANGUAGE plpgsql AS $guard$
BEGIN
  RAISE EXCEPTION 'position qualification policy is immutable; supersede it through a separately approved policy migration';
END
$guard$;
CREATE TRIGGER position_qualification_policy_immutable
BEFORE UPDATE OR DELETE ON sw_police.position_qualification_policy
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_position_qualification_policy_mutation();
CREATE TRIGGER position_qualification_policy_no_truncate
BEFORE TRUNCATE ON sw_police.position_qualification_policy
FOR EACH STATEMENT EXECUTE FUNCTION sw_police.reject_position_qualification_policy_mutation();

CREATE OR REPLACE FUNCTION sw_police.enforce_personnel_qualification_for_post()
RETURNS trigger LANGUAGE plpgsql AS $bp06$
DECLARE
  v_policy sw_police.position_qualification_policy%ROWTYPE;
  v_requirement sw_police.position_qualification_requirement%ROWTYPE;
  v_qualification sw_police.personnel_qualification_reference%ROWTYPE;
BEGIN
  SELECT * INTO v_policy
  FROM sw_police.position_qualification_policy
  WHERE position_id=NEW.position_id
    AND effective_from_tick<=NEW.effective_from_tick
    AND (effective_to_tick IS NULL OR effective_to_tick>=NEW.effective_from_tick)
  ORDER BY effective_from_tick DESC,policy_id DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'qualification policy is not configured for position %',NEW.position_id;
  END IF;

  IF v_policy.policy_status='not_required' THEN
    IF EXISTS (
      SELECT 1 FROM sw_police.position_qualification_requirement requirement
      WHERE requirement.position_id=NEW.position_id
        AND requirement.effective_from_tick<=NEW.effective_from_tick
        AND (requirement.effective_to_tick IS NULL
             OR requirement.effective_to_tick>=NEW.effective_from_tick)
    ) THEN
      RAISE EXCEPTION 'not_required qualification policy conflicts with active qualification requirements for position %',NEW.position_id;
    END IF;
    RETURN NEW;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM sw_police.position_qualification_requirement requirement
    WHERE requirement.position_id=NEW.position_id
      AND requirement.effective_from_tick<=NEW.effective_from_tick
      AND (requirement.effective_to_tick IS NULL
           OR requirement.effective_to_tick>=NEW.effective_from_tick)
  ) THEN
    RAISE EXCEPTION 'required qualification policy has no effective requirements for position %',NEW.position_id;
  END IF;

  FOR v_requirement IN
    SELECT requirement.* FROM sw_police.position_qualification_requirement requirement
    WHERE requirement.position_id=NEW.position_id
      AND requirement.effective_from_tick<=NEW.effective_from_tick
      AND (requirement.effective_to_tick IS NULL
           OR requirement.effective_to_tick>=NEW.effective_from_tick)
  LOOP
    SELECT qualification.* INTO v_qualification
    FROM sw_police.personnel_qualification_reference qualification
    WHERE qualification.personnel_id=NEW.personnel_id
      AND qualification.qualification_ref=v_requirement.qualification_ref
      AND qualification.effective_from_tick<=NEW.effective_from_tick
    ORDER BY qualification.effective_from_tick DESC,qualification.qualification_record_id DESC
    LIMIT 1;

    IF NOT FOUND
       OR v_qualification.verification_status<>'verified'
       OR (v_qualification.valid_to_tick IS NOT NULL
           AND v_qualification.valid_to_tick<NEW.effective_from_tick) THEN
      RAISE EXCEPTION 'personnel lacks a current verified qualification % required for position %',
        v_requirement.qualification_ref,NEW.position_id;
    END IF;
  END LOOP;
  RETURN NEW;
END
$bp06$;

REVOKE ALL ON sw_police.position_qualification_policy
  FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.position_qualification_policy
  TO sw_game_readonly,sw_game_command;

COMMIT;
