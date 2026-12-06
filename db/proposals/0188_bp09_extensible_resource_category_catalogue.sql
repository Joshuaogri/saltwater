-- BP09 extensible resource category catalogue.
-- Replaces the closed seven-value model CHECK with a governed category registry.
-- Category creation/retirement remains subject to BP44 change control.
-- Proposal only; never applied to production Neon by this file.
BEGIN;

CREATE TABLE sw_police.resource_category (
 category_code text PRIMARY KEY
  CHECK(category_code ~ '^[a-z][a-z0-9_]{1,63}$'),
 category_name text NOT NULL UNIQUE,
 description text NOT NULL CHECK(length(btrim(description)) BETWEEN 10 AND 1000),
 active boolean NOT NULL DEFAULT true,
 source_ref text NOT NULL UNIQUE,
 created_at timestamptz NOT NULL DEFAULT transaction_timestamp()
);

INSERT INTO sw_police.resource_category
 (category_code,category_name,description,source_ref)
VALUES
 ('vehicle','Vehicles','Road, port and specialist police vehicles.','BP09-CATEGORY-CATALOGUE-V1'),
 ('vehicle_accessory','Vehicle accessories','Fitted or detachable vehicle accessories and support equipment.','BP09-CATEGORY-CATALOGUE-V1'),
 ('communications','Communications','Radios, telephones, communications devices and infrastructure.','BP09-CATEGORY-CATALOGUE-V1'),
 ('computing','Computing','Computers, mobile terminals, printers, storage and network devices.','BP09-CATEGORY-CATALOGUE-V1'),
 ('personal_safety','Personal safety','Personal protective and officer safety resources.','BP09-CATEGORY-CATALOGUE-V1'),
 ('medical','Medical','First-aid, medical response and health-support equipment.','BP09-CATEGORY-CATALOGUE-V1'),
 ('traffic','Traffic','Traffic management, measurement and road-policing equipment.','BP09-CATEGORY-CATALOGUE-V1'),
 ('scene_support','Scene support','Scene protection, lighting, barriers and documentation equipment.','BP09-CATEGORY-CATALOGUE-V1'),
 ('protective_clothing','Protective clothing','Uniform, protective clothing and specialist wearable equipment.','BP09-CATEGORY-CATALOGUE-V1'),
 ('office_equipment','Office equipment','Office furniture, printers and administrative physical equipment.','BP09-CATEGORY-CATALOGUE-V1'),
 ('administrative_equipment','Administrative equipment','General administrative and records-handling equipment.','BP09-CATEGORY-CATALOGUE-V1'),
 ('evidence_handling','Evidence handling','Equipment used to package, secure and transport evidential material.','BP09-CATEGORY-CATALOGUE-V1'),
 ('forensic','Forensic equipment','Specialist examination and forensic instrumentation.','BP09-CATEGORY-CATALOGUE-V1'),
 ('custody','Custody equipment','Equipment supporting custody facilities and detainee operations.','BP09-CATEGORY-CATALOGUE-V1'),
 ('facility','Facilities','Police-used rooms, spaces, fixtures and facility resources.','BP09-CATEGORY-CATALOGUE-V1'),
 ('infrastructure','Infrastructure','Police-controlled infrastructure and essential operational systems.','BP09-CATEGORY-CATALOGUE-V1'),
 ('consumable','Consumables','Quantity-managed consumables and expendable operational supplies.','BP09-CATEGORY-CATALOGUE-V1'),
 ('stores','Stores','Bulk stores, replenishment stock and lot-managed supplies.','BP09-CATEGORY-CATALOGUE-V1'),
 ('training','Training equipment','Training aids, practical equipment and simulation resources.','BP09-CATEGORY-CATALOGUE-V1'),
 ('software','Software','Software products and controlled software licences.','BP09-CATEGORY-CATALOGUE-V1'),
 ('data_service','Data services','Data subscriptions, information services and external data feeds.','BP09-CATEGORY-CATALOGUE-V1'),
 ('digital_entitlement','Digital entitlements','Non-physical licences, seats, channels and access entitlements.','BP09-CATEGORY-CATALOGUE-V1'),
 ('specialist_equipment','Specialist equipment','Specialist operational equipment subject to defined task controls.','BP09-CATEGORY-CATALOGUE-V1'),
 ('restricted_equipment','Restricted equipment','Equipment requiring additional authorisation or restricted handling.','BP09-CATEGORY-CATALOGUE-V1'),
 ('service_contract','Service contracts','Maintenance, repair, calibration and outsourced service contracts.','BP09-CATEGORY-CATALOGUE-V1'),
 ('support_service','Support services','Approved support, warranty and service-provider entitlements.','BP09-CATEGORY-CATALOGUE-V1');

ALTER TABLE sw_police.resource_model
 DROP CONSTRAINT resource_model_category_code_check;

ALTER TABLE sw_police.resource_model
 ADD CONSTRAINT resource_model_category_code_fk
 FOREIGN KEY(category_code) REFERENCES sw_police.resource_category(category_code);

CREATE INDEX resource_category_active_idx
 ON sw_police.resource_category(category_code) WHERE active;

REVOKE ALL ON sw_police.resource_category FROM PUBLIC,sw_game_readonly,sw_game_command;
GRANT SELECT ON sw_police.resource_category TO sw_game_readonly,sw_game_command;

COMMENT ON TABLE sw_police.resource_category IS
 'BP09 governed resource taxonomy. Additions and retirement are controlled through BP44; historical model categories remain resolvable.';

COMMIT;
