-- BP06 category / appointment / service-state / authority contract.
-- The opening-cohort lifecycle test exercises the two currently approved
-- categories and their direct-entry/civilian appointment mapping. This test
-- protects the schema vocabulary, temporal primary-appointment rule and
-- sworn-only supervision boundary without inventing category-derived powers.
\set ON_ERROR_STOP on
BEGIN;
DO $bp06_category$
DECLARE
  v_checks text;
  v_primary_index text;
  v_recruit_writer text;
  v_line_supervisor text;
  v_acting_supervisor text;
BEGIN
  SELECT string_agg(pg_get_constraintdef(c.oid),' ' ORDER BY c.conname)
    INTO v_checks
  FROM pg_constraint c
  WHERE c.conrelid='sw_police.personnel_service_engagement'::regclass
    AND c.contype='c';

  IF v_checks IS NULL
     OR position('sworn_officer' IN v_checks)=0
     OR position('civilian_employee' IN v_checks)=0
     OR position('recruit_entry' IN v_checks)=0
     OR position('direct_entry' IN v_checks)=0
     OR position('civilian_appointment' IN v_checks)=0
     OR position('pending_start' IN v_checks)=0
     OR position('probationary' IN v_checks)=0
     OR position('active' IN v_checks)=0
     OR position('leave' IN v_checks)=0
     OR position('suspended' IN v_checks)=0
     OR position('secondment_out' IN v_checks)=0
     OR position('secondment_in' IN v_checks)=0
     OR position('notice' IN v_checks)=0
     OR position('separated' IN v_checks)=0
     OR position('retired' IN v_checks)=0
     OR position('deceased' IN v_checks)=0
     OR position('rescinded' IN v_checks)=0 THEN
    RAISE EXCEPTION 'BP06 personnel category, appointment type or service-state vocabulary is incomplete';
  END IF;

  SELECT pg_get_indexdef('sw_police.personnel_one_active_primary_appointment'::regclass)
    INTO v_primary_index;
  IF position('UNIQUE' IN upper(v_primary_index))=0
     OR position('personnel_id' IN v_primary_index)=0
     OR position('is_primary' IN v_primary_index)=0
     OR position('active' IN v_primary_index)=0
     OR position('leave' IN v_primary_index)=0
     OR position('suspended' IN v_primary_index)=0
     OR position('notice' IN v_primary_index)=0 THEN
    RAISE EXCEPTION 'BP06 primary appointment overlap boundary is incomplete';
  END IF;

  SELECT pg_get_functiondef('sw_police.create_personnel_service_dossier()'::regprocedure)
    INTO v_recruit_writer;
  IF position('sworn_officer' IN v_recruit_writer)=0
     OR position('recruit_entry' IN v_recruit_writer)=0 THEN
    RAISE EXCEPTION 'BP06 recruit entry must create a sworn-officer recruit engagement, not infer category from another label';
  END IF;

  SELECT pg_get_functiondef('sw_police.change_personnel_supervisor(uuid,uuid,text,bigint,text,uuid,text)'::regprocedure)
    INTO v_line_supervisor;
  SELECT pg_get_functiondef('sw_police.appoint_temporary_acting_supervisor(uuid,uuid,bigint,bigint,text,uuid,text)'::regprocedure)
    INTO v_acting_supervisor;

  IF position('service_status<>'||quote_literal('active') IN v_line_supervisor)=0
     OR position('service_standing<>'||quote_literal('established') IN v_line_supervisor)=0
     OR position('personnel_category<>'||quote_literal('sworn_officer') IN v_line_supervisor)=0
     OR position('service_status<>'||quote_literal('active') IN v_acting_supervisor)=0
     OR position('service_standing<>'||quote_literal('established') IN v_acting_supervisor)=0
     OR position('personnel_category<>'||quote_literal('sworn_officer') IN v_acting_supervisor)=0 THEN
    RAISE EXCEPTION 'BP06 line and acting supervision must require an active established sworn NPC; civilian category must not confer supervisory authority';
  END IF;
END
$bp06_category$;
ROLLBACK;
SELECT 'BP06 personnel category and authority boundary acceptance passed' AS result;
