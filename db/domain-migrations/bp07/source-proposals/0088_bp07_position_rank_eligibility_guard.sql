-- BP07 substantive-rank eligibility at authorised-post appointment.
-- Position rank ranges are enforced at the effective appointment tick.
-- Specialist qualifications remain owned by the training/qualification domain;
-- this guard does not invent or substitute for qualification evidence.
BEGIN;

CREATE FUNCTION sw_police.validate_career_post_rank_eligibility()
RETURNS trigger
LANGUAGE plpgsql
AS $bp07$
DECLARE
  v_position sw_police.position_definition%ROWTYPE;
  v_rank_count integer;
  v_rank_order smallint;
BEGIN
  SELECT * INTO v_position
  FROM sw_police.position_definition
  WHERE position_id=NEW.position_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'post appointment requires a defined position';
  END IF;

  IF v_position.position_type='sworn' THEN
    SELECT count(*),min(rd.rank_order)
    INTO v_rank_count,v_rank_order
    FROM sw_police.career_rank_assignment cra
    JOIN sw_police.rank_definition rd ON rd.rank_code=cra.rank_code
    WHERE cra.career_id=NEW.career_id
      AND cra.personnel_id=NEW.personnel_id
      AND cra.assignment_type='substantive'
      AND cra.effective_from_tick<=NEW.effective_from_tick
      AND (cra.effective_to_tick IS NULL
           OR cra.effective_to_tick>=NEW.effective_from_tick);

    IF v_rank_count<>1 THEN
      RAISE EXCEPTION 'sworn post appointment requires exactly one effective substantive rank';
    END IF;

    IF v_rank_order NOT BETWEEN v_position.minimum_rank_order
                            AND v_position.maximum_rank_order THEN
      RAISE EXCEPTION 'substantive rank is outside the authorised position range';
    END IF;
  ELSIF v_position.position_type='mixed' THEN
    SELECT count(*),min(rd.rank_order)
    INTO v_rank_count,v_rank_order
    FROM sw_police.career_rank_assignment cra
    JOIN sw_police.rank_definition rd ON rd.rank_code=cra.rank_code
    WHERE cra.career_id=NEW.career_id
      AND cra.personnel_id=NEW.personnel_id
      AND cra.assignment_type='substantive'
      AND cra.effective_from_tick<=NEW.effective_from_tick
      AND (cra.effective_to_tick IS NULL
           OR cra.effective_to_tick>=NEW.effective_from_tick);

    IF v_rank_count>1 THEN
      RAISE EXCEPTION 'mixed post appointment has ambiguous substantive rank at appointment tick';
    END IF;

    IF v_rank_count=1
       AND v_rank_order NOT BETWEEN v_position.minimum_rank_order
                                AND v_position.maximum_rank_order THEN
      RAISE EXCEPTION 'substantive rank is outside the authorised position range';
    END IF;
  END IF;

  RETURN NEW;
END
$bp07$;

CREATE TRIGGER career_post_rank_eligibility_guard
BEFORE INSERT ON sw_police.career_post_appointment
FOR EACH ROW
EXECUTE FUNCTION sw_police.validate_career_post_rank_eligibility();

COMMIT;
