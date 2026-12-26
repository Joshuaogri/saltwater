-- BP09-owned communications console, channel, recipient and fallback configuration.
-- Configuration only: actual assets, devices and entitlements remain BP09-owned.
-- No consoles, channels, recipients or devices are pre-seeded.
BEGIN;
SET LOCAL ROLE sw_police_owner;

CREATE TABLE sw_police.bp09_communications_console (
  console_ref text PRIMARY KEY CHECK(length(btrim(console_ref)) BETWEEN 3 AND 200),
  asset_id text NOT NULL UNIQUE REFERENCES sw_police.resource_asset(asset_id),
  digital_resource_code text NOT NULL REFERENCES sw_police.digital_resource_catalog(resource_code),
  entitlement_subject_ref text NOT NULL,
  operational_state text NOT NULL CHECK(operational_state IN ('operational','restricted','maintenance','unavailable')),
  source_ref text NOT NULL UNIQUE,
  updated_tick bigint NOT NULL CHECK(updated_tick>=0)
);

CREATE TABLE sw_police.bp09_communications_channel (
  channel_ref text PRIMARY KEY CHECK(length(btrim(channel_ref)) BETWEEN 1 AND 200),
  digital_resource_code text NOT NULL REFERENCES sw_police.digital_resource_catalog(resource_code),
  entitlement_subject_ref text NOT NULL,
  operational_state text NOT NULL CHECK(operational_state IN ('operational','restricted','maintenance','unavailable')),
  source_ref text NOT NULL UNIQUE,
  updated_tick bigint NOT NULL CHECK(updated_tick>=0)
);

CREATE TABLE sw_police.bp09_communications_recipient (
  recipient_ref text PRIMARY KEY CHECK(length(btrim(recipient_ref)) BETWEEN 1 AND 200),
  recipient_kind text NOT NULL CHECK(recipient_kind IN ('unit','service','role','person')),
  operational_state text NOT NULL CHECK(operational_state IN ('enabled','disabled')),
  valid_from_tick bigint NOT NULL CHECK(valid_from_tick>=0),
  valid_until_tick bigint,
  source_ref text NOT NULL UNIQUE,
  CHECK(valid_until_tick IS NULL OR valid_until_tick>valid_from_tick)
);

CREATE TABLE sw_police.bp09_communications_fallback (
  primary_console_ref text NOT NULL REFERENCES sw_police.bp09_communications_console(console_ref),
  fallback_console_ref text NOT NULL REFERENCES sw_police.bp09_communications_console(console_ref),
  operational_state text NOT NULL CHECK(operational_state IN ('enabled','disabled')),
  valid_from_tick bigint NOT NULL CHECK(valid_from_tick>=0),
  valid_until_tick bigint,
  source_ref text NOT NULL UNIQUE,
  PRIMARY KEY(primary_console_ref,fallback_console_ref),
  CHECK(primary_console_ref<>fallback_console_ref),
  CHECK(valid_until_tick IS NULL OR valid_until_tick>valid_from_tick)
);

CREATE INDEX bp09_communications_channel_state_idx
 ON sw_police.bp09_communications_channel(operational_state,updated_tick);
CREATE INDEX bp09_communications_recipient_state_idx
 ON sw_police.bp09_communications_recipient(operational_state,valid_from_tick,valid_until_tick);
CREATE INDEX bp09_communications_fallback_state_idx
 ON sw_police.bp09_communications_fallback(operational_state,valid_from_tick,valid_until_tick);

REVOKE ALL ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp09_communications_fallback FROM PUBLIC;
GRANT SELECT ON sw_police.bp09_communications_console,
 sw_police.bp09_communications_channel,sw_police.bp09_communications_recipient,
 sw_police.bp09_communications_fallback TO sw_game_readonly,sw_game_command,sw_comms_owner;

COMMENT ON TABLE sw_police.bp09_communications_console IS
 'BP09-owned mapping from a configured console reference to an actual registered BP09 asset; readiness still requires allocated and serviceable asset state.';
COMMENT ON TABLE sw_police.bp09_communications_channel IS
 'BP09-owned channel configuration; readiness requires an active digital resource and matching BP09 entitlement.';
COMMENT ON TABLE sw_police.bp09_communications_recipient IS
 'BP09-owned recipient routing configuration. An absent or disabled recipient is not routable.';
COMMENT ON TABLE sw_police.bp09_communications_fallback IS
 'BP09-owned logical fallback-console mapping inside the single Saltwater communications centre; it does not create a second physical centre or imply readiness without a live fallback console asset and entitlement.';

RESET ROLE;
COMMIT;
