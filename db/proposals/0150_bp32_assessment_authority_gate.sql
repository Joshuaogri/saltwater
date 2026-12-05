-- BP32 routine NPC assessments are executed by the simulation Director.
-- Qualification definitions remain governed; individual assessment decisions do not need BP30 approval.
-- Preserve the controlled writer, append-only outcomes and passing-assessment award gate from proposal 0149.
BEGIN;

DROP FUNCTION IF EXISTS sw_training.record_qualification_assessment_outcome(
 text,uuid,text,text,text,bigint,text,text,text,text,text,text,text
);

ALTER TABLE sw_training.qualification_assessment_outcome
  DROP COLUMN IF EXISTS assessment_authority_decision_ref;

COMMIT;
