# BP05 Chief-term authority interface — implementation record

Date: 21 December 2026

## Work prepared

The BP05 Chief-term source proposal is split into:

- `0055_bp05_chief_term_ledger.sql`: immutable appointment-linked term records, append-only lifecycle events, interval and renewal-chain guards, and a current-world-tick projection.
- `0056_bp05_chief_term_lifecycle_writer.sql`: trusted system lifecycle writer and session-bound player renewal response.
- `tests/pkg001/bp05_chief_term_authority_interface_acceptance.sql`: schema, privilege, and authenticated-character contract.

The appointment FK uses the production BP07 primary key `career_post_appointment.career_post_appointment_id`. The earlier proposal's `sw_player.identity_binding` assumption has been removed. Player decisions now bind to the real `sw_auth.session.active_person_id`, an active `sw_auth.principal`, and the BP42 permission reader.

## Production facts verified read-only

- BP05 structural stream: 10/10 migrations installed.
- `sw_police.chief_term`: absent.
- Canonical Chief post: present and vacant; no substantive Chief appointment exists.
- BP37 `temporal_configuration`: present but contains no registered configuration.
- `sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)`: exists, owned by `sw_auth_owner`.
- `sw_police_owner` currently has neither USAGE on `sw_auth` nor EXECUTE on the BP42 permission reader.
- Production BP07 `career_post_appointment` primary key is `career_post_appointment_id`; the relation is owned by the BP07/career stream.

## Explicit blockers before executable migration / install

1. **BP42 owner grant:** BP42 must grant `sw_police_owner` only schema USAGE and EXECUTE on `sw_auth.matching_permission_grants(...)`. Current production ACL denies both. BP05 must not read session or permission tables directly.
2. **BP07 appointment integration:** the term record must be created from a real, immutable Chief substantive appointment. No Chief appointment exists today, so no term or incumbent is seeded.
3. **BP37 calendar:** a registered and activated temporal configuration is required before a five-calendar-year term can be calculated. The production registry currently has zero rows. No tick/year ratio is assumed.
4. **Full-stack disposable validation:** the current BP05 disposable workflow intentionally installs only the BP05 structural stream; it does not install BP06 personnel, BP07 career appointments, or BP42 authentication dependencies. The new interface must be tested in a full-stack disposable fixture before these proposals are promoted into executable BP05 migration versions.

## Safety

These files remain under `source-proposals/`; the BP05 migration runner does not execute them. No Neon production writes, migration dispatches, player/session records, appointments, or Chief-term records were created. No Vercel or Render operation was performed.

The change is not complete or production-ready until the four blockers above are resolved and the executable migration stream passes disposable end-to-end validation.
