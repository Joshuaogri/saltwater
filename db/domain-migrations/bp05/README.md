# BP05-owned police architecture core migration stream

This is a clean, BP05-local migration stream recovered from historical source
commit \`777ad61ff589f2f9b25702c05934d281531dba91\`. It does not replay or adopt
the removed global migration ledger.

## Included structural scope

The ten contiguous migrations install the BP05-owned institutional architecture:

- one police department, four command portfolios, 12 divisions and 31 units;
- nine substantive ranks (Recruit remains a service standing, not a rank);
- 48 position definitions;
- 500 original authorised posts plus 24 Academy establishment posts = 524;
- 48 organisational components and effective-dated hierarchy/reporting;
- 16 functional responsibility definitions and accountable coverage;
- 523 direct line-management relationships for non-Chief posts;
- append-only structure changes, effective-tick runtime guard, ownership history,
  functional-coverage supersession and coordinated reorganisation/reporting graph.

The stream creates **no personnel, police staff, recruits, career appointments or
unit memberships**. All 524 authorised posts remain vacant. BP03 remains the
canonical person owner; BP06 remains the personnel owner; BP07 remains the
career/post-occupancy owner; BP08 remains the unit deployment owner.

## Historical extraction and deferred interfaces

Historical proposal \`0023_bp05_police_architecture.sql\` contained
\`sw_police.command_delegation\` with foreign keys to the BP06-owned
\`sw_police.personnel\` table. That table is not present in the current production
database. The command-delegation table is therefore deliberately deferred rather
than introducing a fake personnel table or weakening the cross-domain foreign key.
It must be added in a later BP05/BP06 interface migration after the BP06 owner table
is installed.

The following BP05 features are also deliberately outside this structural-core
stream because their authoritative dependencies are not yet installed in the
current production database: acting-command appointments and succession (BP06/BP07),
organisational command handover (BP06/BP07/BP35), Chief term and selection lifecycle
(BP06/BP07/BP35/BP37), player renewal commands (BP42), funded-post consumer
projection (BP34), Chief qualification policy (BP32), and the Chief event-work
bridge (BP35). Their historical source files and acceptance tests are retained in
repository history and must be restored as separately owned interface migrations;
they are not silently dropped from BP05's full acceptance scope.

## Runtime and extension prerequisites

The current \`sw_runtime.state\` singleton is authoritative for simulation state and
tick. BP05 receives only schema USAGE and SELECT on that table, granted by its
existing \`sw_runtime_owner\`; it does not create a second clock or runtime state.

The coordinated reorganisation writer uses \`pgcrypto.digest\`. The runner installs
the trusted \`pgcrypto\` extension in \`public\` if it is absent, before assuming
\`sw_police_owner\`. The extension is included in the BP05 fingerprint.

## Migration order

| BP05 version | Historical source |
|---:|---|
| 0001 | proposal 0023 (BP06 personnel-dependent command-delegation table deferred) |
| 0002 | proposal 0041 |
| 0003 | proposal 0270 |
| 0004 | proposal 0043 |
| 0005 | migration 0063 |
| 0006 | migration 0064 |
| 0007 | migration 0065 |
| 0008 | migration 0066 |
| 0009 | migration 0068 |
| 0010 | migration 0069 |
| 0011 | authoritative Chief-term ledger |
| 0012 | Chief-term lifecycle writer |
| 0013 | BP32 training-schema visibility |
| 0014 | BP33 Chief-term reader grant |
| 0015 | BP07 post-definition reader grant |
| 0016 | tick-zero initial Chief-term writer |
| 0017 | approved Chief substantive-rank eligibility (orders 6–8) |

## Runner and safety

\`scripts/migrate_bp05.py\` is read-only by default. Applying requires
\`--apply\` and a non-empty \`--approval-reference\`. Production database
\`neondb\` additionally requires \`--allow-production\`. The runner verifies the
exact database target, owner-role profile, runtime-owner access, contiguous local
versions, SHA-256 checksums and a schema fingerprint after every migration. All pending migrations and ledger rows commit atomically; `--max-growth-bytes` enforces a database-size ceiling and rolls back the entire migration batch if exceeded. The disposable run measured 2,949,120 bytes of in-transaction growth, so the guarded validation and proposed production apply use a 5 MiB ceiling.
Production application is a separate guarded workflow and is not triggered by
this disposable validation workflow.


## Chief-term lifecycle extension — 2026-12-21

BP05 migrations 0011–0012 install the authoritative Chief-term ledger, immutable lifecycle events, current-tick projection, session-bound player renewal response and trusted runtime scheduler writer. The policy is one five-year initial term plus one five-year renewal maximum; a third term is prohibited. The BP37 calendar helper calculates anniversary ticks using the approved Gregorian/UTC configuration. No Chief/personnel/appointment rows are seeded by these migrations.

The BP05 extension has explicit upstream owner prerequisites, applied before BP05 migrations:

- BP06 migration 0010 grants BP05 SELECT/REFERENCES on the personnel identity table only.
- BP07 migration 0005 grants BP05 SELECT/REFERENCES on career episodes and post appointments only.
- BP37 migration 0003 grants REFERENCES on temporal configuration and column-scoped UPDATE(last_event_id) on runtime state; it does not grant broad runtime-state UPDATE.
- BP35 global migration 0012 creates the canonical event type and grants BP05 only event_type SELECT, simulation_event INSERT, event_id SELECT/REFERENCES and event sequence USAGE.
- BP42 migration 0004 exposes a verified active-session-person reader and the existing decision-scoped permission reader. BP05 receives EXECUTE only, not direct session/principal/permission catalogue access.

Because the BP05 fingerprint intentionally covers shared BP06/BP07 objects and runtime-state ACLs, the runner now supports a separately approved, auditable upstream fingerprint reconciliation. The production sequence must first verify the original BP05 10/10 baseline, apply only the named owner migrations, reconcile the fingerprint with an approval reference, then apply BP05 0011–0012. The full-stack disposable workflow exercises the same dependency order.


## Chief-term and HR/career owner interfaces

- `0011` validates the Chief term against the actual BP07 career schema: the appointment identifies its career episode, and the episode supplies the personnel identity. It does not assume legacy `position_appointment_id`, `personnel_id` or `appointment_type` columns on the appointment table.
- `0014` grants BP33 HR read-only access to Chief-term and post-definition records.
- `0015` grants BP07's career owner read-only access to canonical post, position and rank definitions. BP07 remains the sole owner of career appointments; BP05 post/position rows are not directly mutated by BP07.


- `0016` adds the BP05-owned tick-zero initial Chief term writer. It requires a BP07 substantive appointment to the canonical Chief post, the BP37 five-calendar-year anniversary boundary, and BP42's NPC/player-binding reader. It creates the immutable term row and source event; it does not select or invent the incumbent.


## Chief eligibility rank boundary — 2026-12-22

BP05 migration `0017` narrows the canonical Chief position rank band to orders 6–8. Chief Superintendent (6), Assistant Chief (7), and Deputy Chief (8) are eligible; Superintendent (5) and below are ineligible, and Chief of Police (9) is excluded from ordinary candidate selection/reappointment. The BP07 appointment writer already enforces the canonical position rank band, so this migration closes the appointment-path gap as well as the selection-cycle filter. No NPC is promoted or appointed by this migration.
