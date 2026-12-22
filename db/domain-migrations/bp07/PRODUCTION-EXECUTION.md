# BP07 production execution record

## Scope and approval

Production installation of BP07 migration 0001 and opening-career materialisation for the verified BP06 cohort. This operation does not create promotions, rank assignments, post appointments, transfers, retirements, or command-succession decisions.

## Exact target and preflight

- Project: Saltwater Neon production.
- Database: `neondb`, PostgreSQL 18.7.
- Migration principal: `neondb_owner`.
- Production baseline size: 128,753,664 bytes (123 MiB).
- BP05 migration ledger: 10/10.
- BP06 migration ledger: 4/4.
- BP06 personnel: 500; active primary engagements: 500.
- Personnel composition: 398 sworn, 20 reserve, 82 civilian.
- BP05 authorised posts: 524.
- Runtime state remained `state=0, player_present=false, bootstrap_open=true, world_tick=0`.
- BP07 owner role, ledger and career tables were absent before apply.

## Package and storage report

- Migration source: `0001_bp07_career_foundation.sql`.
- Source bytes: 7,866 (0.0075 MiB).
- SHA-256: `501d23c4fd194113225677ef5e8cf7fd08dc73880c2961190ca01eb346b48ead`.
- Growth ceiling: 2,097,152 bytes (2 MiB).
- Database size after apply: 129,638,400 bytes.
- Observed growth: 884,736 bytes (0.84375 MiB), within the ceiling.

## Applied production result

- BP07 migration ledger: 1/1.
- Career episodes: 500, exactly one per BP06 personnel record.
- Opening career events: 500.
- Career track distribution: 398 sworn, 20 reserve, 82 civilian.
- Rank assignments: 0.
- Post appointments: 0.
- Distinct linked personnel: 500.
- BP06 personnel and active primary engagements remained 500/500.
- BP05/BP06 ledgers remained 10/10 and 4/4.
- Career materialiser replay returned 500 and did not create duplicate episodes/events.
- Attempted career-event update was rejected; no tamper row persisted.
- `sw_police_career_owner` owns BP07 career objects.
- `sw_game_command` can execute the opening materialiser.
- `sw_game_readonly` can SELECT career records and cannot INSERT.
- Read-only and PUBLIC roles cannot execute the materialiser.
- Runtime opening state was not changed.

## Validation evidence

- Disposable PostgreSQL 18 workflow run #23 passed:
  https://github.com/Joshuaogri/saltwater/actions/runs/50869465549
- Production postflight was read-only after the installation transaction and confirmed all counts, ownership, grants, storage growth and idempotency.

## Remaining BP07 operational integration

The foundation and opening career histories are installed. The requested live workflows are not yet complete. Their correct owner interfaces remain absent from the audited production baseline:
- Promotion and confidential board authority: BP30/BP42.
- Unit transfers and unit membership: BP08.
- Retirement and temporal boundaries/current-service projections: BP06/BP37.
- Command succession and chief-term lifecycle: BP05.
- Professional-standards eligibility: BP31.

Do not create substitute BP07-owned copies of those interfaces or treat free-form authority references as validated grants. Continue integration against the authoritative owning packages, then add BP07 migrations and production acceptance tests for each workflow.


## Release 2 — production career read models

- Migration: 0002, `bp07_career_read_models`.
- Source bytes: 1,884 (0.0018 MiB).
- SHA-256: `3af256fb03aedf920aec3624a5d3978e1c00459a56d110c6f634a665f0704a8f`.
- Exact preflight database size: 129,638,400 bytes.
- Database size after migration: 129,662,976 bytes.
- Observed growth: 24,576 bytes (0.0234375 MiB), below the 1 MiB ceiling.
- BP07 ledger: 2/2.
- `sw_police.v_career_profile`: 500 rows, one per career episode.
- `sw_police.v_career_timeline`: 500 opening-event rows.
- Current rank assignments: 0; current post appointments: 0.
- Both views are owned by `sw_police_career_owner`.
- `sw_game_readonly` has SELECT and no INSERT; it cannot execute the materialiser.
- `sw_game_command` retains materialiser EXECUTE.
- Disposable PostgreSQL 18 validation run #39 passed:
  https://github.com/Joshuaogri/saltwater/actions/runs/50870598694

The views are read-only runtime surfaces. They do not add career facts or mutate BP05/BP06 data.


## Release 3 — runtime compatibility and BP06 rank-writer grants

- Migration 0003: `bp07_runtime_compatibility`.
- Source bytes: 9,159 (0.0087 MiB).
- SHA-256: `2da3c2488da47aa0c2253fc1f8a5b411729763b57f00ad78689f914f2689d1dc`.
- Migration 0004: `bp07_bp06_rank_writer_grants`.
- Source bytes: 715 (0.00068 MiB).
- SHA-256: `1b1fc795a6013466c29e6a22d391e56f9711f15b20ab1824c6fb7e69d393ad26`.
- Exact preflight database size: 129,662,976 bytes.
- Database size after both migrations: 130,211,840 bytes.
- Observed growth: 548,864 bytes (0.5234375 MiB), below the 2 MiB ceiling.
- BP07 ledger: 4/4.
- All 500 episodes now expose runtime identity fields: career_id, started_tick, career_stage=established, career_status=active; player_id remains NULL for the opening NPC cohort.
- All 500 career events now expose career/personnel links and resulting stage/status; no bootstrap core event IDs were fabricated.
- Rank assignment and post appointment tables expose the canonical runtime aliases required by the existing career/Chief services.
- BP06 personnel owner has SELECT on BP07 career episodes and rank definitions, SELECT/INSERT on rank assignments and career events, and no UPDATE permission on append-only career events.
- Rank assignments and post appointments remain 0/0.
- Runtime state remains `0:false:true:0`.
- Disposable PostgreSQL 18 validation run #75 passed:
  https://github.com/Joshuaogri/saltwater/actions/runs/50874083196

## Upstream owner source recovery

Twenty-five historical owner SQL sources pinned by the existing BP07 runtime dependency contract were recovered verbatim from commit `1f2598ead5ea9841ddb850ee626d7e6d49c3c131` into the relevant BP05/BP06/BP08/BP09/BP30/BP31/BP32/BP37/BP42 source-proposals folders. They are evidence only, not executable migrations. The exact inventory and owner-first implementation order are in `UPSTREAM-DEPENDENCY-RECOVERY.md`.


## Release 4 — BP06 opening Constable baseline and BP37 temporal foundation

### BP06 migration 0006 and opening rank assignments

- The exact already-applied BP06 migration 0005 source was restored to its production checksum `6228464899b3d5b305b9b8ed0263ea4ec6bfcfddf1ca1ebfac4d7ea227ccdc74`; it was not rewritten.
- BP06 migration 0006: `bp06_opening_constable_bootstrap_guard`.
- Source bytes: 6,837 (0.00652 MiB).
- SHA-256: `881cb9add6ca05d97d783530d4ac00014dca3b8909aea68e6ce96d5625a54015`.
- The forward migration corrects the opening rank writer to require the unopened, player-absent tick-zero bootstrap.
- Exact preflight database size: 130,621,440 bytes.
- Database size after migration and rank baseline: 131,203,072 bytes.
- Observed growth: 581,632 bytes (0.5546875 MiB), below the 2 MiB ceiling.
- BP06 ledger: 6/6; BP07 ledger: 4/4.
- 418 initial substantive Constable assignments: 398 sworn officers and 20 reserves.
- 418 append-only rank-change events; 500 opening-career events remain intact.
- 82 civilians receive no rank; all 524 authorised posts remain vacant.
- Idempotent replay returns the existing assignment; non-Constable and civilian assignments were rejected in disposable PostgreSQL.
- Runtime state remained `0:false:true:0`.

### BP37 temporal registry and date reader

- Migration 0001: `bp37_temporal_configuration`, 15,308 bytes.
- SHA-256: `cb076a0ced2f3ddb4b37d8ba7d44c7cb4f18ff2f3d89b4e97898efe56b188ba3`.
- Migration 0002: `bp37_world_date_at_tick_reader`, 7,336 bytes.
- SHA-256: `c62664e6f1e84df8fc0335a2f87113b8b7b33d4ee468eb5508195b71140e3c0f`.
- Exact preflight database size: 131,203,072 bytes.
- Database size after migration: 131,424,256 bytes.
- Observed growth: 221,184 bytes (0.2109375 MiB), below the 2 MiB ceiling.
- BP37 ledger: 2/2; owner: `sw_runtime_owner`.
- BP30 authority reader is available to BP37 runtime owner; the runtime owner can insert core events and read back only `event_id`, not the entire event table.
- Game-command and read-only roles can execute the tick-to-date reader; neither can directly read temporal configuration tables.
- No production temporal configuration, activation history or active configuration was inserted.
- The reader therefore fails closed until a BP30-approved configuration is registered and activated. No production date or calendar was inferred.
- Runtime state remained `0:false:true:0`.

### Current production counts

- BP05 ledger: 10/10.
- BP06 ledger: 6/6.
- BP07 ledger: 4/4.
- BP30 ledger: 2/2.
- BP37 ledger: 2/2.
- Personnel: 500; active primary engagements: 500.
- Career episodes: 500; career timeline events: 918.
- Rank assignments: 418; post appointments: 0.
- Database size: 131,424,256 bytes.


## Production integration snapshot — 2026-12-21

The BP07 career foundation is installed in Neon production:

- BP07 ledger 4/4; BP06 ledger 6/6; BP30 ledger 2/2; BP37 ledger 2/2.
- 500 career episodes and 500 opening career events.
- 418 initial substantive Constable assignments and 418 rank-change events:
  398 sworn officers + 20 reserves; 82 civilians remain unranked.
- Career profile view: 500 rows. Career timeline view: 918 rows.
- No post appointments, unit memberships, promotions or succession records have been fabricated.
- BP30 authority reader and BP37 temporal registry/world-date reader are installed, but authority grants, governance decisions and temporal configurations remain empty. Registration/activation and world-date lookup therefore fail closed.
- Runtime remains `state=0, player_present=false, bootstrap_open=true, world_tick=0`.
- Neon database size at verification: 131,432,448 bytes.
- BP37 migrations 0001/0002 source package: 22,644 bytes (0.0216 MiB); observed database growth from the immediate preflight baseline: 229,376 bytes (0.21875 MiB).

The remaining live BP07 workflows are blocked on owner-first BP06 current-service
projection, BP08 unit membership/roster interfaces, BP31 professional-standards
eligibility, BP32 qualifications, BP42 actor/session permissions and BP05 Chief
term/succession lifecycle. BP30 currently provides the read-only authority
decision interface but no trusted record writer or seeded authority records.


## Release 5 — BP06 current-service projection

- Migration 0007: `bp06_personnel_service_current_view`.
- Source bytes: 1,411 (0.00134 MiB).
- SHA-256: `fd2afdfd91df4c711de5a57ece6de75901895e2f5616e84e38587c4b22447d9f`.
- Exact preflight database size: 131,432,448 bytes.
- Database size after migration: 131,448,832 bytes.
- Observed growth: 16,384 bytes (0.015625 MiB), below the 1 MiB ceiling.
- BP06 ledger: 7/7.
- `sw_police.personnel_service_current`: 500 distinct current service rows at tick zero (398 sworn, 20 reserve, 82 civilian).
- All 500 are active primary engagements; no service state or personnel data was changed.
- View owner: `sw_police_personnel_owner`.
- SELECT is granted to `sw_police_career_owner`, `sw_game_command` and `sw_game_readonly`; no write privilege is granted.
- Disposable BP07 integration run #169 passed, including the 500-row service projection and access-control assertions:
  https://github.com/Joshuaogri/saltwater/actions/runs/50881843047
- Runtime state remains `0:false:true:0`.

The view is a read-only BP06 interface. A BP06-owned service lifecycle writer and an approved BP37 active calendar remain prerequisites for live retirement.


## Release 6 — BP06 service-transition writer and BP42 identity/permission foundation

### BP06 migration 0008

- Migration: `bp06_controlled_service_transition_writer`.
- Source bytes: 5,219 (0.00497 MiB).
- SHA-256: `f08287b2984ade8c3ea5f6a800923fbaa4e518bcfc0f02c6495ea13581f7dbdb`.
- Database size before: 131,842,048 bytes.
- Database size after: 131,883,008 bytes.
- Growth: 40,960 bytes (0.0390625 MiB).
- BP06 ledger: 8/8.
- Service transition function owner: `sw_police_personnel_owner`; EXECUTE only for `sw_police_career_owner`.
- 500 existing service events, 500 active primary engagements and 500 current-service rows unchanged.
- No retirement, separation or transfer records created.

### BP42 migrations 0001/0002

- Migration 0001: `bp42_actor_session_authorization`, SHA-256 `c445480b73eb9b094ca3d02da59c159a7aea1fb90a99cdee9bb1e2a6abf1ac04`.
- Migration 0002: `bp42_decision_scoped_permission_reader`, SHA-256 `8f1990f46a5d4ddabb34f48544205bb2c28b0e28ed77b5c62ebfe622a584b91b`.
- BP42 ledger: 2/2; owner: `sw_auth_owner`.
- BP42 reader EXECUTE is granted to `sw_game_command` only; read-only/PUBLIC and direct table access are denied.
- BP03 `sw_people.person` is referenced through narrow USAGE/REFERENCES grants.
- Production contains zero policy versions, principals, sessions, principal roles, permission grants and audit rows.
- No real player identity, raw credential, NPC login or session was created.
- BP42 disposable permission tests passed in the BP07 integration workflow.
- BP07 restricted promotion-panel access remains fail-closed until a verified authentication provider provisions the real player principal/session and BP42 policy grants.

The production foundation is installed; operational retirement/promotion remains gated on a real player session, BP30 governance decision, BP37 active calendar and the remaining BP08/BP31/BP32/BP05 owner interfaces.


## BP05 Chief-term interface integration — 2026-12-22

The BP05 authoritative Chief-term tables and lifecycle writer are now installed in Neon production. BP07 migration 0005, `0005_bp07_bp05_chief_appointment_reader_grant.sql`, grants BP05 only SELECT and REFERENCES on `career_episode` and `career_post_appointment`; BP05 has no INSERT or UPDATE privilege on BP07 appointments. This is the correct owner boundary: BP07 creates authorised post appointments, BP05 consumes them to create Chief-term records.

The global BP35 event interface is installed at global migration version 12. Both expected source-event foreign keys are present, and the BP05 schema-fingerprint reconciliation was corrected to use catalogue joins without requiring BP05 owner USAGE on `sw_core` before the narrow event grant. The checkpoint accepts exactly zero or both expected foreign keys and rejects a partial state. The correction is on main at commit `c32acdd053bf29ba09f76cfa63ec5b98ab154e90`; its disposable PostgreSQL validation passed 31 substantive checks on the preceding equivalent branch, and main fast feedback passed.

Read-only production verification reported: personnel 500; career episodes 500; career events 918; rank assignments 418 (398 sworn, 20 reserve); post appointments 0; Chief-term records/events 0/0; one vacant authorised Chief post; one canonical Chief-term event type; two Chief-term source-event foreign keys; BP05 12 migrations; BP06 10; BP07 5; BP07 operations 1; BP30 3; BP37 4; BP42 4; global migration version 12.

No Chief or post appointment was invented. A Chief term cannot be instantiated until a valid BP07-owned appointment exists and BP37 has an approved active calendar. The runtime must be running/player-present for lifecycle writes. Renewal responses additionally require the authenticated incumbent's BP42 session and scoped permission. Production BP42 principals/sessions/permission grants and BP30 governance authority records remain empty. Chief selection-cycle, acting-command and succession-handover operations are not yet complete.
