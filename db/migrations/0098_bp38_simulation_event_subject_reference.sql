-- BP38 generic event subject reference for non-person simulation entities.
-- subject_id remains the integer person reference used by existing personnel events.
-- subject_ref carries stable text identifiers for assets, stock, facilities,
-- deployments and other non-person subjects without coercion or lossy hashes.
BEGIN;

ALTER TABLE sw_core.simulation_event
  ADD COLUMN subject_ref text;

ALTER TABLE sw_core.simulation_event
  ADD CONSTRAINT simulation_event_subject_ref_check
  CHECK (
    subject_ref IS NULL
    OR (
      subject_kind IS NOT NULL
      AND length(btrim(subject_ref)) BETWEEN 1 AND 240
    )
  );

CREATE INDEX simulation_event_subject_ref_idx
  ON sw_core.simulation_event(subject_kind,subject_ref,occurred_at DESC,event_id DESC)
  WHERE subject_ref IS NOT NULL;

COMMENT ON COLUMN sw_core.simulation_event.subject_ref IS
  'Stable text identifier for a non-person event subject. Integer subject_id remains reserved for existing person references; populate one or the other according to subject kind.';

COMMIT;
