# BP33-owned employment and HR migrations

BP33 owns employment episodes, employment event history, leave decisions/cancellations, actual attendance, work/rest policy, civilian requisitions, candidate evidence and recurring employee shifts. BP03 owns people; BP04 owns employers/establishments; BP35 owns the shared event log; BP37 owns the canonical simulation tick; BP08 owns police duty rosters; BP34 consumes verified attendance as a payroll input.

## Current owner chain

1. `0001` — owner-clean port of the recovered historical BP33 employment foundation. The BP04 staff-role section is intentionally excluded. Employment and employment-event history are protected against row mutation and truncation; game roles receive read-only access.
2. `0002` — minimum HR leave, cancellation, actual-attendance and availability interfaces (proposal 0111).
3. `0003` — versioned work/rest policy registry (proposal 0132).
4. `0004` — controlled work/rest policy writer and append-only event history (proposal 0134).
5. `0005` — BP33-owned read-only employment/leave/attendance/work-rest contracts for BP08.
6. `0006` — controlled, idempotent tick-zero materialiser for the existing 500 active NPC police employment episodes. It creates no people, personnel, careers, posts or ranks and requires the canonical BP05 Chief term.
7. `0007` — Chief-approved tick-zero opening work/rest policy (eight-hour shift, eleven-hour minimum rest and 96 hours per fourteen-day rolling window). It creates no attendance history.
8. `0008` — BP08 exact work/rest policy reference grant; REFERENCES only, no write privileges.
9. `0009` — canonical Chief appointment and opening cohort scope refinement.
10. `0010` — offline opening HR materialisation for the existing police cohort; no people or personnel are created.
11. `0011` — offline opening Chief work/rest policy materialisation.
12. `0012` — civilian assignment attributes on existing BP33 employment rows: occupation, specialisation, career level, skills, qualifications, schedule template and contracted weekly hours.
13. `0013` — controlled civilian employment-start writer with BP03 person checks, event provenance and idempotent creation; BP04 employer identity checks are moved to the trusted archive-backed application contract by `0017`.
14. `0014` — one-seat civilian requisition register with controlled open/fill/withdraw lifecycle.
15. `0015` — append-only civilian candidate experience/qualification evidence with NPC Director verification decisions.
16. `0016` — explicit recurring weekly employee shifts with effective ticks, overlap checks and contracted-hours enforcement.
17. `0017` — archive-backed BP04 employer/establishment references; removes stale typed-table foreign keys and trigger/function lookups while preserving BP03 person integrity and typed organisation references.

The original 0285–0289 source proposals remain preserved for traceability; their reviewed owner-clean versions are now executable migrations 0012–0016.

## Provider-owned prerequisites

- BP03 `0003`: BP03 person read/reference grant to `sw_hr_owner`.
- BP04 `0038`: BP04 business, organisation and establishment read/reference grant to `sw_hr_owner`.
- BP35 `0002`: append-only event-log privileges to `sw_hr_owner` and `sw_police_owner`.
- BP37 `0006`: canonical runtime state read/lock-column grants to `sw_hr_owner` and `sw_police_owner`.
- BP05 `0014`: read-only Chief-term/event access to `sw_hr_owner`.
- BP06 `0012`: BP06-owned personnel and effective-service reader access to `sw_hr_owner`.
- BP42 `0006`: execute-only player-binding predicate for `sw_hr_owner` and `sw_police_owner`; no principal/session table access.

Apply those provider migrations first, then run `scripts/migrate_bp33.py`. BP33 `0005` grants BP08 read-only access to HR projections and execute-only access to the availability reader. BP33 does not create people, employers, police personnel, career records, rosters or player bindings. The opening materialisers only create HR employment and policy facts for the existing cohort; they are controlled runtime operations and are not executed by migrations or CI.

The `sw_hr_owner` role must be pre-provisioned as NOLOGIN, NOINHERIT and non-privileged. The runner is read-only by default; disposable apply requires `--apply --allow-disposable`. Production requires separate explicit authorisation, exact `neondb` targeting and a measured storage-growth ceiling.


## 0006/0007 opening police baselines

- `0006` is the BP33-owned 500-person police employment materialiser. It references the BP04-owned canonical employer `SWPS-DEP-001`; it does not insert or mutate BP04 organisation data. It uses BP06's temporal service reader and BP42's player-binding reader, and excludes player-bound people in the actual candidate filter.
- `0007` materialises the Chief-approved opening eight-hour work/rest policy through the existing BP33 policy writer.
- Both migrations are gated on the BP05 initial Chief term, BP07 career/appointment readers, BP06 service reader, BP42 player-binding reader, BP04 employer reference, BP35 event log, and BP37 runtime lock grants.
- The disposable integration uses a synthetic NPC Chief only. No production Chief identity or employment rows are seeded by CI.


## 0008 — BP08 exact work/rest policy reference

BP33 grants BP08 REFERENCES only on the versioned work/rest policy registry so BP08 can enforce an exact policy-version foreign key. BP08 already receives SELECT from `0005`; this migration adds no INSERT, UPDATE or DELETE privilege. It also grants schema USAGE to `sw_game_command` so the approved policy writer is callable without granting table access.

## 0017 — archive-backed BP04 employer references

BP04 static business and establishment identities are authoritative in the compressed BP04 source archives. The empty typed BP04 business/establishment tables are not populated as a duplicate identity database.

- The BP04 application lookup resolves business IDs, primary establishments, business status, employee bands and operating staff patterns from the pinned business registry and business operations archives.
- BP33 vacancy generation and employment resolution require that archive-backed lookup. The vacancy generator no longer has a typed-table fallback.
- BP33 weekly roster reads now resolve business status, establishment ownership, current opening hours and staff-shift patterns through the same BP04 archive lookup. The current roster planner accepts only single_or_split_day and weekday patterns; rotating, on-call and scheduled patterns fail closed until their own roster rules are implemented.
- The trusted application composition shares one lazily loaded BP04Lookup across civilian hiring and weekly roster planning, and automatically wires the BP33 roster provider whenever the restricted read and command connections are configured.
- BP33 opens a vacancy only when a current BP04 employer profile has a staffing need and at least one living BP03 current resident meets the occupation, minimum skills, experience and qualification requirements. This prevents empty requisition accumulation.
- Regulated occupation requisitions carry canonical BP33 qualification references; the same references are used by the fictional-canon profile generator and checked by BP33's append-only evidence verifier.
- `runtime/bp33_fictional_canon_profile_source.py` is a deterministic source generator only. It is disabled until an explicit user-approved workforce policy reference and separate eligible-worker source are supplied. It does not infer work eligibility from the names-only resident seed, and it has not generated or persisted any profiles.
- BP33 migration 0017 removes the business/establishment foreign keys from civilian requisitions and employment records, removes direct typed BP04 SQL lookups from the requisition/employment writers, and updates the employment trigger to retain the BP03 person guard only. Typed organisation foreign keys remain.
- This is a deliberate owner boundary: the trusted NPC Director application validates the employer and establishment through BP04Lookup and BP42 authorisation before calling the restricted BP33 writer. It does not create or materialise duplicate BP04 business/property rows.

The disposable owner validation [run 52797864377](https://github.com/Joshuaogri/saltwater/actions/runs/52797864377) passed migrations 0001–0017, archive-reference acceptance, BP33 lifecycle/roster/application tests, migration checksums and the end-to-end civilian hiring integration. Its BP04 employer lookup is fixture-backed, so it proves the application no longer requires typed BP04 business rows but is not a full production-archive runtime test. The focused [run 52798179839](https://github.com/Joshuaogri/saltwater/actions/runs/52798179839) also passed the 70,000-row business-operations source contract and profile-generator tests. Production installation remains separately authorised; the production ledger currently remains at 0016.
