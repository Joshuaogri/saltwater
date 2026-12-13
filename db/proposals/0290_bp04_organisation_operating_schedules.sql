-- BP04 organisation-level operating hours for BP33 civilian roster planning.
-- Proposal only: apply to disposable PostgreSQL for acceptance before any production rollout.
BEGIN;

CREATE TABLE sw_property.organisation_daily_schedule (
  organisation_schedule_id text PRIMARY KEY,
  organisation_id text NOT NULL
    REFERENCES sw_property.organisation(organisation_id)
    DEFERRABLE INITIALLY DEFERRED,
  day_of_week text NOT NULL CHECK (day_of_week IN (
    'monday','tuesday','wednesday','thursday','friday','saturday','sunday'
  )),
  day_number smallint NOT NULL CHECK (day_number BETWEEN 0 AND 6),
  operating_status text NOT NULL,
  is_open boolean NOT NULL,
  open_time time,
  close_time time,
  service_window text NOT NULL,
  staff_shift_pattern text NOT NULL,
  valid_from_tick bigint NOT NULL CHECK (valid_from_tick >= 0),
  valid_to_tick bigint,
  source_generator text NOT NULL,
  source_dataset text NOT NULL,
  UNIQUE (organisation_id, day_number, valid_from_tick),
  CHECK (valid_to_tick IS NULL OR valid_to_tick > valid_from_tick),
  CHECK (
    (is_open AND open_time IS NOT NULL AND close_time IS NOT NULL)
    OR (NOT is_open AND open_time IS NULL AND close_time IS NULL)
  ),
  CHECK (
    NOT is_open OR (
      extract(second FROM open_time) = 0
      AND extract(second FROM close_time) = 0
      AND open_time < close_time
    )
  )
);

CREATE INDEX organisation_daily_schedule_effective_idx
  ON sw_property.organisation_daily_schedule(
    organisation_id, valid_from_tick, valid_to_tick, day_number
  );

COMMENT ON TABLE sw_property.organisation_daily_schedule IS
  'Published organisation-level weekly operating hours. These constrain possible civilian work shifts; they do not constitute approved staffing demand or actual employee rosters.';

COMMIT;
