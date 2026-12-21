-- BP06 personnel dossier and durable service-history foundation.
-- Extracted from the original BP06 specification and historical proposals.
-- Deliberately does not create schemas, people, appointments, or population changes.
BEGIN;

CREATE TABLE sw_police.personnel (
  personnel_id uuid PRIMARY KEY,
  person_id integer NOT NULL UNIQUE REFERENCES sw_people.person(person_id),
  personnel_category text NOT NULL CHECK (personnel_category IN
    ('sworn_officer','recruit','civilian_employee','technical_professional',
     'administrative_staff','records_staff','temporary_staff','contractor',
     'seconded_personnel','auxiliary','reserve')),
  service_classification text NOT NULL CHECK (service_classification IN
    ('sworn','civilian','auxiliary','contractor','seconded')),
  service_number text CHECK (service_number IS NULL OR length(btrim(service_number)) BETWEEN 1 AND 40),
  CHECK (
    (personnel_category IN ('sworn_officer','recruit','reserve') AND service_classification='sworn')
    OR (personnel_category IN ('civilian_employee','technical_professional','administrative_staff','records_staff')
        AND service_classification='civilian')
    OR (personnel_category='auxiliary' AND service_classification='auxiliary')
    OR (personnel_category='contractor' AND service_classification='contractor')
    OR (personnel_category='seconded_personnel' AND service_classification='seconded')
    OR (personnel_category='temporary_staff'
        AND service_classification IN ('sworn','civilian','auxiliary','contractor','seconded'))
  ),
  dossier_state text NOT NULL DEFAULT 'serving' CHECK (dossier_state IN
    ('serving','former','retired','deceased','rescinded')),
  identity_link_state text NOT NULL DEFAULT 'verified' CHECK (identity_link_state IN
    ('verified','disputed','under_review')),
  created_tick bigint NOT NULL CHECK (created_tick >= 0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_by_ref text NOT NULL CHECK (length(btrim(created_by_ref)) BETWEEN 1 AND 120),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX personnel_category_state_idx
  ON sw_police.personnel(personnel_category,dossier_state);
CREATE UNIQUE INDEX personnel_current_service_number_uq
  ON sw_police.personnel(service_number) WHERE service_number IS NOT NULL;

CREATE TABLE sw_police.personnel_service_engagement (
  appointment_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  personnel_category text NOT NULL CHECK (personnel_category IN
    ('sworn_officer','recruit','civilian_employee','technical_professional',
     'administrative_staff','records_staff','temporary_staff','contractor',
     'seconded_personnel','auxiliary','reserve')),
  appointment_type text NOT NULL CHECK (appointment_type IN
    ('recruit_entry','direct_entry','civilian_appointment','fixed_term',
     'secondment_in','rehire','contract')),
  service_state text NOT NULL CHECK (service_state IN
    ('pending_start','probationary','active','leave','suspended','secondment_out',
     'secondment_in','notice','separated','retired','deceased','rescinded')),
  is_primary boolean NOT NULL DEFAULT true,
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick >= 0),
  effective_to_tick bigint,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  authority_ref text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (effective_to_tick IS NULL OR effective_to_tick >= effective_from_tick)
);
CREATE UNIQUE INDEX personnel_one_active_primary_appointment
  ON sw_police.personnel_service_engagement(personnel_id)
  WHERE is_primary AND service_state IN
    ('pending_start','probationary','active','leave','suspended','secondment_out',
     'secondment_in','notice');
CREATE INDEX personnel_engagement_history_idx
  ON sw_police.personnel_service_engagement(personnel_id,effective_from_tick DESC);

CREATE TABLE sw_police.personnel_service_event (
  service_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  appointment_id uuid NOT NULL REFERENCES sw_police.personnel_service_engagement(appointment_id),
  event_kind text NOT NULL CHECK (event_kind IN
    ('appointed','service_state_changed','category_changed','appointment_amended',
     'appointment_rescinded','record_corrected','service_number_issued',
     'service_number_changed','supervision_assigned','supervision_ended')),
  prior_state text,
  new_state text,
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  actor_ref text NOT NULL CHECK (length(btrim(actor_ref)) BETWEEN 1 AND 120),
  authority_ref text,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 500),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX personnel_service_event_history_idx
  ON sw_police.personnel_service_event(personnel_id,service_event_id);

CREATE TABLE sw_police.service_number_history (
  service_number_event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  service_number text NOT NULL UNIQUE CHECK (length(btrim(service_number)) BETWEEN 1 AND 40),
  event_kind text NOT NULL CHECK (event_kind IN ('issued','changed','retired')),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX service_number_person_history_idx
  ON sw_police.service_number_history(personnel_id,service_number_event_id);

-- Current service number is a projection of the immutable service-number history.
CREATE FUNCTION sw_police.apply_service_number_projection()
RETURNS trigger LANGUAGE plpgsql AS $bp06$
BEGIN
  IF NEW.event_kind IN ('issued','changed') THEN
    UPDATE sw_police.personnel
       SET service_number=NEW.service_number
     WHERE personnel_id=NEW.personnel_id;
  ELSIF NEW.event_kind='retired' THEN
    UPDATE sw_police.personnel
       SET service_number=NULL
     WHERE personnel_id=NEW.personnel_id
       AND service_number=NEW.service_number;
  END IF;
  RETURN NEW;
END
$bp06$;

CREATE TRIGGER service_number_history_projection
AFTER INSERT ON sw_police.service_number_history
FOR EACH ROW EXECUTE FUNCTION sw_police.apply_service_number_projection();

CREATE TABLE sw_police.personnel_supervision_link (
  supervision_link_id uuid PRIMARY KEY,
  supervisor_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  supervisee_personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  relationship_type text NOT NULL CHECK (relationship_type IN
    ('line_supervisor','acting_supervisor','recruit_supervisor','mentor','assessor')),
  effective_from_tick bigint NOT NULL CHECK (effective_from_tick >= 0),
  effective_to_tick bigint,
  authority_source text NOT NULL CHECK (length(btrim(authority_source)) BETWEEN 1 AND 200),
  authorised_by_ref text,
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  CHECK (supervisor_personnel_id <> supervisee_personnel_id),
  CHECK (effective_to_tick IS NULL OR effective_to_tick >= effective_from_tick)
);
CREATE UNIQUE INDEX personnel_one_active_recruit_supervisor
  ON sw_police.personnel_supervision_link(supervisee_personnel_id)
  WHERE relationship_type='recruit_supervisor' AND effective_to_tick IS NULL;
CREATE INDEX personnel_supervision_supervisor_history_idx
  ON sw_police.personnel_supervision_link(supervisor_personnel_id,effective_from_tick DESC);

CREATE TABLE sw_police.personnel_file_reference (
  file_reference_id uuid PRIMARY KEY,
  personnel_id uuid NOT NULL REFERENCES sw_police.personnel(personnel_id),
  section_code text NOT NULL CHECK (length(btrim(section_code)) BETWEEN 1 AND 60),
  record_owner text NOT NULL CHECK (length(btrim(record_owner)) BETWEEN 1 AND 80),
  record_ref text NOT NULL CHECK (length(btrim(record_ref)) BETWEEN 1 AND 240),
  classification text NOT NULL CHECK (classification IN
    ('personnel','restricted_personnel','disciplinary_outcome','qualification',
     'employment','appointment','identity_correction')),
  effective_tick bigint NOT NULL CHECK (effective_tick >= 0),
  source_ref text NOT NULL UNIQUE CHECK (length(btrim(source_ref)) BETWEEN 1 AND 200),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(personnel_id,section_code,record_owner,record_ref)
);
CREATE INDEX personnel_file_reference_person_idx
  ON sw_police.personnel_file_reference(personnel_id,section_code);

CREATE FUNCTION sw_police.reject_personnel_history_mutation()
RETURNS trigger LANGUAGE plpgsql AS $bp06$
BEGIN
  RAISE EXCEPTION '% is append-only; record a superseding event instead',TG_TABLE_NAME;
END
$bp06$;

CREATE TRIGGER personnel_service_event_immutable
BEFORE UPDATE OR DELETE ON sw_police.personnel_service_event
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();
CREATE TRIGGER service_number_history_immutable
BEFORE UPDATE OR DELETE ON sw_police.service_number_history
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();
CREATE TRIGGER personnel_file_reference_immutable
BEFORE UPDATE OR DELETE ON sw_police.personnel_file_reference
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_history_mutation();

CREATE FUNCTION sw_police.reject_personnel_identity_delete()
RETURNS trigger LANGUAGE plpgsql AS $bp06$
BEGIN
  RAISE EXCEPTION 'personnel identity cannot be deleted; close or correct the dossier';
END
$bp06$;
CREATE TRIGGER personnel_identity_no_delete
BEFORE DELETE ON sw_police.personnel
FOR EACH ROW EXECUTE FUNCTION sw_police.reject_personnel_identity_delete();

COMMIT;
