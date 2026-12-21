# BP05 Chief-term authority interface — implementation record

Date: 21 December 2026

## Work prepared

The BP05 Chief-term source proposal is split into:

- `0055_bp05_chief_term_ledger.sql`: immutable appointment-linked term records, append-only lifecycle events, interval and renewal-chain guards, and a current-world-tick projection. The canon is a five-year initial term plus **one five-year renewal maximum**; each incumbent may have at most two terms, and the second term requires an accepted renewal of the first.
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

## Canon update and corrective review — 21 December 2026

The Chief-term canon was changed from unlimited renewals to **one renewal only**. Maximum ordinary tenure is therefore two consecutive five-year terms (10 years). A second renewal is prohibited. The 35-year police-service compulsory-retirement rule remains an overriding limit and can terminate a Chief term before its scheduled end.

The proposal was corrected to number terms per incumbent rather than globally per Chief post, so a new Chief can begin a fresh first term. The trusted lifecycle writer is executable by `sw_runtime_owner` only, not `sw_game_command`; player commands cannot forge scheduler/retirement events. A second term must be the same incumbent's immediate continuation, must reference the first term, and must have a recorded `renewal_accepted` event. The insert guard rejects any third term for that incumbent and renewal offers on a second term. Compulsory retirement is permitted to terminate a term before its scheduled boundary.

A source review also repaired a duplicate PL/pgSQL variable declaration, removed a duplicated idempotency lookup, and aligned the acceptance contract with the actual `record_chief_term_event(...)` function name. These are source-level corrections only; no production database install or executable migration validation has occurred.


## BP42 permission-reader dependency proposal — 21 December 2026

A BP42-owned source proposal now exists at `db/domain-migrations/bp42/source-proposals/chief-term-permission-reader-grant.sql`. It grants `sw_police_owner` only `USAGE` on `sw_auth` and `EXECUTE` on the exact `sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)` reader. It explicitly verifies that the police owner receives no direct `SELECT` on `sw_auth.permission_grant`. The BP05 acceptance contract now checks this least-privilege integration. This is still proposal-only: BP42 must review and promote the grant through its own migration/release path before the BP05 player renewal writer can pass full-stack acceptance. Production Neon currently lacks both privileges for `sw_police_owner`.


## Corrected BP37 calendar status — 21 December 2026

The earlier statement that the Saltwater calendar had not been selected was incorrect. BP37-04 is approved by the user (2026-12-04) and defines the Gregorian/UTC calendar above. The remaining blocker is deployment/activation of that approved configuration in production Neon, not a missing calendar decision. The runtime temporal module exposes `TemporalConfiguration.anniversary_tick(start_tick, years)`, which must be used for five-year term boundaries so leap days are handled correctly. The Chief-term SQL currently validates that the BP07 appointment interval matches the term interval; full-stack acceptance must additionally prove that interval end was calculated as the five-calendar-year anniversary under the active BP37 configuration.


## BP37-backed five-year term calculator — 21 December 2026

Added `runtime/bp05_chief_term.py` with a minimal `chief_term_end_tick(...)` helper. It uses the approved BP37 `TemporalConfiguration.anniversary_tick(...)` for each five-calendar-year term and rejects any term number other than 1 or 2. Added `tests/pkg001/test_bp05_chief_term.py` for leap-year duration, the second consecutive five-year term, third-term rejection, and fail-closed handling of a non-existent leap-day anniversary. Added `.github/workflows/bp05-chief-term-calendar.yml` to compile and run these tests. The workflow has not yet produced a run on this draft branch, so these checks are committed but not yet CI-verified.


## Owner-grant and lifecycle hardening — 2026-12-21

The Chief-term interface is no longer only a source proposal. Executable BP05 migrations 0011–0012 and the BP42-owned active-session reader migration 0004 have been added on the BP07 release branch. Separate BP06, BP07 and BP37 owner migrations plus BP35 global migration 0012 provide the minimum cross-domain privileges required for the FKs, runtime pointer and canonical event writer.

The live production appointment table was inspected: it contains both personnel_id and career_episode_id. BP05 now joins the appointment to its career episode and verifies that both stored personnel identities agree, rather than trusting either field alone. Renewal and scheduler event replay now returns the original event even after the world tick advances, while rejecting a reused source reference with different event content or idempotency key.

BP42's active session identity is read through a BP42-owned SECURITY DEFINER reader; BP05 receives no direct SELECT on sw_auth.session or sw_auth.principal. All owner grants remain least-privilege and are tested in disposable PostgreSQL. The Chief-term schema installation creates no Chief, career appointment, active calendar, session, player identity or term data.
