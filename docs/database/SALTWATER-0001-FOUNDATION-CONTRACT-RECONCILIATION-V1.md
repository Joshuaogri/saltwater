# Saltwater fresh migration 0001 foundation contract reconciliation

**Version:** 0.1 — source-level audit, 2026-12-19  
**Status:** OPEN — FOUNDATION DDL NOT APPROVED  
**Repository:** `Joshuaogri/saltwater`, branch `main`  
**Authority:** SW-OPERATING-001; SW-UNS-001; BP01–BP44; BP38 schema ownership; BP39 persistence; BP42 security.  
**Target:** Existing Neon project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb` only.  
**Scope:** Reconcile the first fresh migration's identity, naming, event, ledger and dependency contracts. This document is not DDL, does not approve a migration, and does not authorise a production write.

## 1. Decision

Do not author or apply migration `0001` from Architecture V1 as currently written.

The first migration must establish a safe versioned migration authority and only those shared objects whose ownership and exact contracts are proven. It must not impose a universal UUID registry, install incomplete owner-dependent naming functions, or create a second clock/event/identity authority.

## 2. Evidence inspected

The audit inspected:

- `runtime/postgres_naming.py` — the current DB-API naming adapter and exact function calls/casts.
- `runtime/naming.py` — the canonical Python normalization implementation.
- `runtime/bp01_foundations.py` — global canon and exact hidden-truth trigger contract.
- `docs/blueprint/decisions/SW-UNS-001-universal-naming-standard.md` — adopted universal identity/name policy.
- `tests/pkg001/test_postgres_naming.py` — adapter contract tests.
- `tests/pkg001/naming_acceptance.sql` — expected cross-domain naming behaviour and dependencies.
- `runtime/bp38_record_store.py` — BP38 in-memory reference store and its declared persistence boundary.
- `runtime/postgres_security.py` — durable BP42 session, grant, delegation and audit SQL dependencies.
- `docs/database/SALTWATER-PRODUCTION-DATABASE-ARCHITECTURE-V1.md` and the current namespace/runtime inventories.

The live production catalogue was separately inspected read-only and then rechecked on 2026-12-19. It contains the four fresh migrations 0001–0004, 30 application tables and the `sw_core`, `sw_geo` and `sw_names` schemas. The database is PostgreSQL 18.7 and measured 12,713,984 bytes. It has no `sw_auth`, `sw_people`, `sw_incident`, `sw_crime` or `sw_police` schema. No production write occurred during this audit.

## 3. Identity-key mismatch — resolve before DDL

Architecture V1 states that all domain primary keys are stable UUIDs. Existing source contracts do not support treating that as a settled universal rule:

| Existing owner/API path | Observed identifier contract |
|---|---|
| `sw_names.reserve_name` | entity type text, entity ID `bigint`; the adapter also casts generation batch ID to `bigint` |
| `sw_names.reserve_business_name` | stable business identity `text` (the adapter validates up to 120 characters) |
| `sw_names.reserve_text_entity_name` | stable property/building/premises/organisation identity `text` (up to 120 characters) |
| Naming search results | reservation ID `bigint`; text-identity search returns `entity_ref` and no numeric `entity_id` |
| SW-UNS-001 | every entity has a permanent opaque identity; names are labels, never keys |
| BP02/BP03/BP04 acceptance sources | geography uses `spatial_id`; people use `person_id`; built-world sources use stable typed text IDs in relevant adapters |

**Required decision:** produce an owner-by-owner primary-key catalogue from the active BP specifications and surviving runtime adapters. Preserve each owner's stable identity and use typed owner references. If any owner is deliberately migrated to UUID, specify the compatibility adapter and prove all dependent runtime and acceptance contracts. Do not force all owners through a generic `entity_id` column or a polymorphic foreign key.

## 4. Naming authority and dependency order

SW-UNS-001 requires one global canonical-name authority, permanent name history, cross-type collision checks, explicit ambiguity, and only the exact Saltwater sovereign/city exception.

The current adapter exposes these database calls:

- `reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)`
- `reserve_business_name(text,text,text,text,text,text,bigint,bigint)`
- `reserve_text_entity_name(text,text,text,text,text,text,text,bigint,bigint)`
- `search_text_entity_name(text,text)`
- `search_business_name(text)`
- `record_generation_batch(text,smallint,smallint,text,bigint,bytea,integer,text,text,text)`
- `add_alias(text,bigint,text,text,text,text,bigint)`
- `change_status(bigint,text,bigint,text,text,text)`
- `search_name(text)`

These are adapter-observed argument types, not recovered historical function definitions. Return types, internal locking, full constraints, grants and function bodies remain unproven.

The surviving acceptance SQL demonstrates owner dependencies on:

- `sw_geo.entity` and `sw_geo.version` for geography identity and name changes;
- `sw_people.person` for complete person identity and name changes;
- `sw_core.simulation_event` and `sw_core.event_type` for attributed person/geography changes;
- `sw_runtime.state` for trusted in-world tick and pause/player-presence gating;
- `sw_names.registry`, `name_reservation` and `name_event` for name reservation, history and search.

Therefore the complete naming writer cannot be treated as an isolated, owner-independent 0001 feature. Its schema may be provisioned earlier only if its foreign-key/owner-registration design does not depend on absent owner tables; owner-bound functions, triggers and grants must follow their actual dependencies. The final migration graph must show this explicitly.

The accepted sovereign/city exception is exact: two separate geography entities named Saltwater, both returned as ambiguous by name-only search; no alias or third entity may use that normalized name. This must remain a constrained pair-specific exception, not a general duplicate-name allowance.

## 5. Normalizer parity and atomicity

The Python adapter calls `normalize_name` before database access, but the database remains authoritative. The acceptance SQL expects `sw_names.normalize_name` to enforce Unicode case-fold collision behaviour (including `Straße` versus `STRASSE`), canonical renames, former-name retention, collision rejection, and transactional creation/reservation.

Before implementation, acceptance must prove Python/database normalizer parity for the adopted SW-UNS-001 rules. A Python pre-check is not a uniqueness constraint. Reservation and owner creation/rename must share one transaction; a failed owner write must not leave a successful reservation, and concurrent duplicate requests must not both succeed.

The current adapter intentionally does not commit or roll back: the caller owns the transaction. New SQL writers must preserve this contract.

## 6. Shared event and clock dependency

The naming acceptance fixture records owner changes through `sw_core.simulation_event` and obtains the current in-world tick from `sw_runtime.state`. This means migration order must not install naming triggers that require event or clock objects before their owners are available.

BP35 remains the one event execution authority and BP37 the one clock authority. A database migration must persist their approved records, not create a second event engine or clock. Naming operations must not advance the fictional tick. Pause/player-absence gates must be consumed from the authoritative runtime state, not caller-supplied values.

## 7. BP38 record-store boundary

The inspected `runtime/bp38_record_store.py` declares its in-memory implementation to be a deterministic reference adapter for tests/previews, not durable production persistence. A generic canonical-record table in `sw_core` must not be added merely because the architecture diagram lists it. Before including it in 0001, reconcile the active BP38/BP39 specifications, any durable adapter actually present on `main`, exact record/event columns, typed references, idempotency and recovery ownership.

The canonical record envelope must not replace domain-owned tables or typed foreign keys.

## 8. 0001 foundation requirements and exclusions

Before DDL is authored, the foundation package needs a complete, source-backed specification for:

1. The one fresh migration ledger and runner contract: version, immutable name, SHA-256 checksum, Git commit, applied timestamp, schema fingerprint, ordering, advisory lock, transaction and failure behaviour.
2. A safe bootstrap order for creating the owning schema and its ledger without a second ledger or a partially trusted bootstrap state.
3. The exact BP35/BP37 shared event/tick persistence contracts that are genuinely required by later migrations, with no duplicate runtime authority.
4. BP42 migration-owner/runtime role boundaries and the initial least-privilege grants; runtime must not alter schema or migration history.
5. The SW-UNS-001 naming schema's owner registration and dependency graph, with numeric and text owner identifiers preserved where required.
6. A schema fingerprint and read-only parity check that detects missing, extra and drifted objects without applying production writes.
7. Disposable PostgreSQL acceptance for clean install, repeat refusal, checksum mismatch, out-of-order history, interrupted transaction rollback, normalizer parity, concurrent name reservation and typed owner integrity.

Do not put the following in 0001 without a separately evidenced owner contract: a universal UUID entity registry; owner-dependent naming triggers before owner tables exist; generic polymorphic foreign keys; duplicate event/clock/schedule systems; gameplay population, geography, businesses or police seed data; concealed case truth; or an unverified BP38 durable-record implementation.

## 9. Migration and production gates

- New migrations start at `0001`; no deleted historical migration/proposal files are restored.
- All schema changes remain on GitHub `main` and must be reflected on the one permitted Neon production branch after the specific production write is explicitly approved.
- Before any production migration, measure the exact migration artifact size in MB and the current production database size in MB; present both and obtain approval for that specific operation.
- Disposable PostgreSQL validation is required before production approval; it is not a Neon branch.
- A push-triggered workflow may perform read-only parity detection/reporting only. It must not apply migrations automatically.
- No Vercel builds/deployments or Render operations.

## 10. Open decisions blocking 0001

| ID | Blocking decision | Required evidence |
|---|---|---|
| FND-01 | Owner-specific primary-key types | BP02/BP03/BP04 and all runtime identity adapters reconciled |
| FND-02 | Exact migration-ledger bootstrap | runner source, lock and failure tests |
| FND-03 | BP35/BP37 event/tick DDL ownership | exact source contracts and BP37 pause/player-presence tests |
| FND-04 | SW-UNS schema/function dependency order | complete owner FK/registration plan and SQL acceptance mapping |
| FND-05 | Python/database name-normalizer parity | deterministic shared test vectors |
| FND-06 | BP38 durable canonical-record boundary | active BP38/BP39 contract and durable adapter evidence |
| FND-07 | BP42 initial roles and grants | exact principal/session/role model and least-privilege test |
| FND-08 | Complete migration fingerprint scope | deterministic object inventory and drift test |

**Disposition:** migration 0001 is not yet specified sufficiently for safe DDL. The next design work is to close FND-01 through FND-08 from current source and active BP ownership. No migration file has been created, no SQL has been executed against production, and no Neon data has been changed.


## 11. FND-01 owner identity follow-up — BP02/BP03/BP04

The owning specifications and surviving source adapters were inspected directly.

### BP02 — geography

- The active BP02 specification requires stable, opaque, non-semantic spatial IDs for geography, areas, parcels, addresses, roads, nodes, segments, features and off-map references. IDs remain stable across name/geometry/version changes.
- `runtime/bp02_parcel_address_identity.py` creates portable deterministic string identities: `SWP-` plus a source-derived digest for parcels and `SWA-` plus a source-derived digest for addresses. Its explicit policy says portable string IDs are used and database surrogate IDs are never embedded.
- The surviving naming acceptance SQL refers to `sw_geo.entity.spatial_id` as a `bigint`, while BP02 operational import consumers use stable `source_id` values to join BP02 address/parcel records. These are distinct identity layers and must not be conflated.

### BP03 — people

- The active BP03 specification requires one immutable canonical `person_id`; all roles and domain links reuse it. Population membership, residence, employment and other relationships do not create new person identities.
- The surviving naming acceptance SQL declares its local `v_person_id` as `integer` and receives it from `sw_people.person.person_id`. This is evidence of the legacy test contract, not by itself approval to make the new physical key an integer.
- The fresh design must preserve one person identity and the 10,000-person atomic population ledger. It must not infer a UUID conversion or a second generic entity key without an explicit owner-level compatibility decision.

### BP04 — built world

- The active BP04 specification requires separate immutable identities for property, building, premises, unit, access point, asset, business, organisation, establishment, facility and their relationships.
- `runtime/bp04_property_stack_importer.py` consumes source-owned IDs directly for `organisation_id`, `property_id`, `address_id`, `building_id`, `premises_id`, `unit_id` and other owner records. The naming adapter independently accepts stable text business IDs and stable text property/building/premises/organisation IDs.
- These stable source identities must remain resolvable and must not be replaced by generated database IDs in import manifests or cross-domain references.

### FND-01 disposition

The specifications establish **opaque, immutable, owner-specific identity**, and the surviving importers/acceptance contracts now resolve the core BP02/BP03/BP04 representations:

| Owner | Canonical portable/stable ID | Physical key used by current contract | Evidence / compatibility |
|---|---|---|---|
| BP02 geography entity | `entity_code` text (for example `saltwater-state`, `SWR-V01`) | `sw_geo.entity.spatial_id integer` identity surrogate | BP02 runtime identity-bridge fixture and geography identity acceptance. The surrogate is internal; portable IDs remain text. |
| BP02 parcel | `source_id` text (portable SWP-/candidate identity) | `sw_geo.bp02_parcel.source_id text` | BP03 residence acceptance inserts/links by source ID; parcel dossier importer separately uses numeric spatial identity plus version. |
| BP02 address | `source_id` text (portable SWA-/candidate identity) | `sw_geo.bp02_address.source_id text` | BP03 residence acceptance resolves addresses by source ID; address remains BP02-owned. |
| BP03 person | immutable `person_id` | `sw_people.person.person_id integer` identity | BP03 population/residence/naming acceptance and opening resident/police seed tests use integer person IDs. Names and roles do not create new identities. |
| BP04 business | stable `business_id` text | `sw_property.business.business_id text` | Business naming adapter and PostgreSQL acceptance use stable text IDs. |
| BP04 property/building/premises/organisation | stable owner-specific text IDs | text keys in `sw_property` owner tables | SW-UNS text-entity adapter and BP04 specification; each entity type remains distinct. |

The fresh SW-UNS representation is deliberately typed, not a universal identity table: numeric owner keys are stored in `name_reservation.entity_id bigint` (wide enough for current integer owner keys), while stable text owner keys are stored in `entity_ref text`. `entity_type_contract` records numeric/text identity kind, owner schema/relation/column and whether that owner is connected. Owner existence and row locking are performed by the owner-specific validator; the owner contract remains disconnected until the physical table and least-privilege lock grants are installed. No universal UUID conversion is justified.

The complete catalogue must still record, for every BP01–BP44 entity, the canonical ID, physical key type, source/import key, FK target, adapter compatibility and replay implications. **FND-01 is partially resolved for BP02/BP03/BP04, not closed globally.** No production import or Neon write is authorised by this audit.


## 12. FND-02 existing migration-runner and workflow audit

The current migration tools were inspected before any new runner was proposed.

### Existing global runner — `scripts/migrate.py`

- It expects source files under `db/migrations/`, requires contiguous four-digit versions from 0001, hashes exact file bytes, takes a PostgreSQL advisory lock, applies each file transactionally and validates recorded checksums.
- Its live ledger contract is `sw_ops.schema_migration`, not a newly approved fresh-ledger contract.
- Its schema fingerprint explicitly excludes `sw_geo` and selected BP02 bridge objects. It therefore does not represent the single global schema authority required by SW-OPERATING-001 §5B.
- It verifies a database URL but the inspected runner does not independently prove the Neon project ID and branch ID before a write.
- The current `main` tree has no `db/migrations/` directory or migration SQL files. This runner is not presently a usable fresh migration package.

### Existing BP02 runner — `scripts/migrate_bp02.py`

- It explicitly maintains a second ledger, `sw_geo.bp02_schema_migration`, and a separate advisory lock.
- It reports that it never reads or changes `sw_ops.schema_migration`.
- This is incompatible with the current operating rule requiring one global migration ledger and runner for BP02 and all other schema changes.
- The current tree has no `db/domain-migrations/bp02/` directory or migration SQL files. Do not restore that independent stream.

### Existing workflow disposition

- `.github/workflows/neon-foundation-migration.yml` was a manually dispatched production-write workflow. It directly applied the legacy `db/migrations/0001_foundation.sql` using `DATABASE_URL`, without the current exact project/branch identity guard or the required specific approval gate. The referenced migration file is absent from current `main`.
- That legacy workflow has now been disabled with job-level `if: false` on 2026-12-19. The disablement was read back and verified on `main`. Commit: `74c6c41`.
- `.github/workflows/neon-production-migrations.yml` is already disabled and remains so.
- `.github/workflows/neon-migration-ledger-readonly.yml` is manually dispatched and read-only, but still invokes the legacy global and independent BP02 ledgers. It is not a valid fresh-schema parity check until rewritten against the approved single-ledger design.
- `.github/workflows/bp02-independent-domain-migration.yml` provisions disposable PostgreSQL only; it is not a production Neon writer. Its separate-ledger assumptions and references to removed migration files are legacy and must be reconciled before it is treated as current fresh-schema acceptance.
- No push-triggered fresh-schema parity detector was found in the inspected workflow set. The required future workflow must be read-only on GitHub pushes; production application remains a separate manually approved operation.

### FND-02 disposition

The repository contains useful historical runner logic (checksum validation, ordered discovery, advisory locking and transactional application), but it is **not reusable unchanged**. The new runner must have one ledger for all schemas, exact Neon project/branch/database identity verification, a deterministic complete schema fingerprint, clean-install and interrupted-transaction tests, and a hard separation between read-only parity detection and specifically approved production writes.

No migration was applied. The only workflow change was disabling the unsafe legacy production entry point. No Neon production write, Vercel operation or Render operation occurred.


## 13. FND-03 BP35/BP37 event and clock owner follow-up

The shared event, schedule and clock adapters were inspected in `runtime/event_engine.py`, `runtime/scheduling.py`, `runtime/kernel.py`, `runtime/temporal.py` and `runtime/recovery.py`.

### Canonical runtime state and tick

- `runtime/kernel.py` defines one `RuntimeState` with lifecycle, player-presence, bootstrap and `world_tick` state. The PostgreSQL adapter reads `sw_runtime.state`.
- Lifecycle transitions lock the singleton runtime-state row with `FOR UPDATE`, validate player-presence/bootstrap constraints, update the state and append the corresponding event.
- Tick advancement also locks the same state row. It requires the runtime to be running and the player present, and the requested tick must equal the current tick plus exactly one. The transaction updates `sw_runtime.state.world_tick`, appends `CLOCK_ADVANCE` to `sw_core.simulation_event`, and updates the last-event reference.
- The kernel's event insert path resolves `event_type_id` through `sw_core.event_type` and writes the shared `sw_core.simulation_event` envelope with tick, causation/correlation, idempotency and source metadata.
- BP03 movement supplied during a tick is required to carry the exact tick being committed. The clock transaction does not accept a caller-selected future tick.

### BP35 event work

- `runtime/event_engine.py` has an in-memory reference store and a PostgreSQL adapter.
- The PostgreSQL adapter submits work through `sw_runtime.submit_event_work`, adds prerequisites through `sw_runtime.add_event_prerequisite`, claims through `sw_runtime.claim_due_event_work()` and finishes through `sw_runtime.finish_event_work`.
- The due-work claim function takes no caller-supplied tick; the database-side function must derive or validate eligibility against the canonical runtime clock.
- The engine refuses submission/claim/execution when runtime lifecycle is not RUNNING or the player is absent, and rechecks state around handler execution.

### BP37 schedules and temporal configuration

- `runtime/scheduling.py` explicitly states that the runtime kernel owns clock advancement; scheduling owns tick-based eligibility, not a second clock.
- `PostgresScheduleStore` uses `sw_runtime.create_schedule`, `claim_due_schedule()`, `release_unstarted_schedule_claim` and `finish_schedule`. Claiming is database-side and does not accept a caller-provided tick.
- Schedule claims retain claim tokens, attempt counts, retry ticks, expiry and completion state. A due schedule does not itself confer domain-action authority; the owner handler must still enforce its own policy.
- `runtime/temporal.py` reads the active versioned calendar/timezone configuration through `sw_runtime.get_active_temporal_configuration()`. Civil-time conversion is a projection from canonical ticks, not an independent clock.

### BP39 recovery dependency

- `runtime/recovery.py` calls `sw_runtime.capture_checkpoint_manifest`, `capture_domain_record_manifest`, validation functions and event-claim recovery functions.
- Recovery may reconcile or quarantine claimed work, but it must not advance the canonical clock or bypass the player-presence/pause boundary.

### FND-03 disposition

The source supports one BP37-owned runtime-state/tick authority, one BP35 event-work engine, one BP37 tick-based schedule store and one shared BP35 event envelope in `sw_core`. These are existing adapter contracts, not proof that their SQL objects are installed in production. The exact DDL, constraints, claim/lease lock order, function bodies, permissions, recovery transaction contract and disposable PostgreSQL acceptance source must be reconciled before 0001 or its immediate dependent migrations are authored.

Do not replace the database-side no-argument due-claim functions with caller-supplied ticks, add a second schedule/queue/clock, or let a background job advance game time while paused or player-absent. FND-03 remains open pending exact owner DDL and acceptance evidence. No tests or production SQL were run for this follow-up.


## 14. FND-06 BP38 durable record-store correction

**Correction to §7:** the earlier statement that the inspected BP38 record store is only an in-memory reference implementation was incomplete. The current `runtime/bp38_record_store.py` contains both:
- `InMemoryRecordStore`, explicitly intended for deterministic tests/previews; and
- `PostgresRecordStore`, a durable adapter using an explicitly injected psycopg connection factory and trusted BP42 authorization callback.

The durable adapter is implemented against the existing BP38-owned `sw_core` record contract. Source inspection confirms it reads/writes:
- `sw_core.canonical_record`;
- `sw_core.canonical_record_event`;
- `sw_core.record_schema_contract`;
- `sw_core.record_reference_namespace_contract`;
- `sw_core.blueprint_owner_registry`;
- `sw_core.canonical_record_current`, `canonical_record_outbox` and `canonical_record_integrity` read models.

The adapter requires explicit BP42 authorization for record action, source, reference, field and read scopes; rechecks source/reference access; binds writes to actor, trusted recorded tick and idempotency; and writes record plus event in a transaction. Corrections append a successor record rather than updating the original. Database-side schema/namespace registration and integrity views are part of the acceptance contract. The adapter does not itself own BP39 backup/restore execution.

The existing focused integration suite `tests/pkg001/test_bp38_postgres_integration.py` exercises the durable adapter against disposable PostgreSQL, including idempotent creation, correction lineage, append-only protections, owner/schema/reference registration, current/outbox/integrity projections, and BP19/BP20 persistence adapters. The test is explicitly skipped unless a disposable `DATABASE_URL` and psycopg are available. Historical workflow evidence in BP38's owning specification reports 19 focused disposable-PostgreSQL tests and full PKG-001 integration success; this audit did not rerun those workflows.

### FND-06 disposition

**The durable BP38 adapter is already implemented and must be preserved.** FND-06 is narrowed from “does a durable adapter exist?” to “reconcile the existing BP38 physical schema contract and its migration provenance into the fresh 0001+ migration sequence.” The exact current schema DDL and authoritative fresh migration file are not present in the current `main` migration tree, and production Neon has no user schema objects. Do not copy historical proposal files into the fresh migration baseline or replace the adapter. Extract the exact table, view, constraint, trigger, index and function contract from surviving source/tests/blueprint, then author a new fresh migration only after dependencies and BP42 grants are resolved.

BP39 remains the separate owner of checkpoint/recovery execution. Its existing adapter and acceptance SQL consume the BP38/runtime schema; they do not make BP38 a second recovery authority. No Neon write or workflow run occurred during this correction.


## 15. FND-07 BP42 security-owner and initial-grant follow-up

The active BP42 specification, runtime/security.py, runtime/postgres_security.py, focused PostgreSQL tests and tests/pkg001/bp42_decision_scoped_permission_reader_acceptance.sql were inspected.

### Durable identity/session/policy contract already present in source

The PostgreSQL security adapters depend on the BP42-owned sw_auth namespace and the following durable records/readers:

- sw_auth.principal: stable principal UUID, issuer, subject and principal kind;
- sw_auth.session: session/principal binding, credential digest, issue/expiry, status, policy version and revocation;
- sw_auth.principal_role: role assignment and revocation;
- sw_auth.policy_version: immutable historical policy versions with an active-version selector;
- sw_auth.permission_grant: scoped action/resource/purpose/effect grants, attached to principal, role or principal kind, with validity/revocation;
- sw_auth.audit: durable authorization/security audit records;
- sw_auth.matching_permission_grants(session, action, resource, purpose, effective_time): database-side grant resolver constrained to the verified session.

The Python AuthorizationService separates authentication/session verification, permission decision, and audit append. PostgresSessionVerifier, PostgresGrantProvider and PostgresAuditSink consume the durable schema. A separate PostgresAuditReader requires its own explicit audit-review permission and returns bounded metadata; inability to authorize or audit the review fails closed.

The focused disposable PostgreSQL tests cover session/principal binding, active policy version, role and principal grants, explicit deny precedence, expiry/revocation, durable append-only audit, policy replacement without rewriting historical audit, audit-reader separation, and composition of the player command gateway. The BP42 SQL acceptance also explicitly rejects direct permission-grant enumeration by ordinary game roles.

### Runtime database role boundary

Existing SQL acceptance names sw_game_command and sw_game_readonly as runtime database roles. These are not human/persona principals; they are constrained database execution roles. The acceptance expects them not to have direct SELECT on protected permission-grant catalogues or recovery artifacts, and not to execute protected administrative/recovery functions. Runtime domain services must use approved, narrowly scoped functions/readers and BP42 checks rather than broad table grants.

The source and acceptance establish that the security schema, tables, functions, and least-privilege runtime grants are part of the required physical contract. They do not provide a complete fresh-install bootstrap specification for:
- schema/table owner roles and their NOLOGIN/inheritance attributes;
- a distinct migration executor identity and its membership/assumption path;
- runtime login principals and secret delivery (not to be created in DDL);
- default privileges for future BP schemas/tables/functions;
- exact grants/revokes for every BP42 object and every domain-owner schema;
- the controlled mechanism for SECURITY DEFINER functions, fixed search paths and ownership;
- how the migration ledger is readable to parity checks but immutable to runtime roles.

### FND-07 disposition

Preserve the existing BP42 principal/session/grant/audit model; do not replace it with generic PostgreSQL role checks or treat sw_game_command as a human principal. Before DDL, prepare a per-schema object privilege matrix with separate migration-owner, runtime-command, runtime-readonly, application login, service, audit-review and isolated-test identities. Runtime roles must not own schemas, alter migrations, create objects, grant privileges, read raw secrets, enumerate policy catalogues or mutate audit history. The migration identity must not be used by runtime application connections.

### Read-only production role inventory and adapter/ACL mismatch — 2026-12-19

The live production role catalogue contains `sw_core_owner`, `sw_geo_owner`, `sw_names_owner`, `sw_migration_executor`, `sw_schema_verifier`, `sw_game_command` and `sw_game_readonly`. All seven are NOLOGIN, non-superuser, non-createdb, non-replication and NOBYPASSRLS. `sw_migration_executor` has CREATEROLE and NOINHERIT; it has SET memberships for `sw_core_owner`, `sw_geo_owner` and `sw_names_owner`, plus separate ADMIN OPTION memberships for `sw_geo_owner` and `sw_names_owner` (not `sw_core_owner`). This elevated migration-only capability must not be reused by runtime. `sw_game_command` and `sw_game_readonly` remain non-login group roles. The current application connection is `neondb_owner`, which is privileged and must not become the player runtime identity. No `sw_auth_owner` role exists.

A source-level privilege mismatch must be resolved before a fresh BP42 migration is authored: `PostgresSessionVerifier` directly reads session, principal, policy-version and role-assignment tables; `PostgresSessionLifecycle` directly inserts/revokes sessions; `PostgresAuditSink` directly appends audit rows; and `PostgresAuditReader` directly reads and aggregates audit metadata. The historical BP42 proposal revokes all direct table privileges from both game roles and supplies no narrow functions for those adapter operations. It therefore cannot be copied unchanged. The scoped grant reader and delegated-authority functions already use narrow SECURITY DEFINER calls, but session verification/issuance/revocation and audit append/review need matching owner-controlled functions or a separately proven service-role boundary.

Preserve the existing BP42 model and resolve the exact operation-to-role matrix, SECURITY DEFINER owner/search-path contracts, migration executor path, and external login secret delivery before creating `sw_auth` objects. FND-07 remains open. No credentials, database roles, grants or production objects were created or changed.


## 16. FND-08 existing schema fingerprint and read-only workflow audit

The existing scripts/migrate.py fingerprint implementation and .github/workflows/neon-migration-ledger-readonly.yml were inspected directly.

### Existing fingerprint coverage

The current global fingerprint enumerates eight catalogue groups for schemas whose names begin sw_: schemas, relations, columns, constraints, indexes, routines, triggers and policies. It captures schema ACL text, relation kind/RLS flags/ACL/view definitions, column type/nullability/default/identity/generated attributes, constraint definitions, index definitions, routine identity arguments/kind/ACL/function definitions, trigger definitions/enabled state, and row-security policy expressions.

However, this is explicitly a historical global-runner fingerprint, not a complete fresh-database fingerprint:
- It excludes the entire sw_geo schema.
- It excludes selected BP02 objects in sw_runtime and selected BP02/name-integration routines and triggers.
- It does not inventory PostgreSQL types/enums/domains/composites, extension membership/version, sequences as independent state (sequence relations are named but sequence values/ownership semantics are not represented), collations, operator classes, text-search objects, publications/subscriptions, default privileges, role attributes/memberships, database-level settings, or ownership as a first-class independent catalogue.
- Its schema scope is inferred from the sw_ prefix rather than an explicit approved schema manifest, so unexpected or missing owner schemas are not fully governed by a fixed expected list.
- The legacy global runner reads sw_ops.schema_migration and the separate BP02 runner maintains another ledger, so the fingerprint cannot prove a unified migration history.

The current fingerprint is useful historical code to learn from, but its exclusions and catalogue coverage must not be copied into the fresh design.

### Existing read-only workflow limitation

The existing manually dispatched neon-migration-ledger-readonly workflow invokes the legacy global and BP02 ledgers and reads DATABASE_URL from a GitHub secret. It does not independently attest the connected Neon project ID, branch ID and database name against the only permitted Saltwater target before reporting success. It is therefore not a compliant fresh-schema parity detector, despite being read-only. It must remain non-authoritative until replaced with a single-ledger, exact-target, fresh-fingerprint verifier.

### FND-08 disposition

The fresh verifier must compare a deterministic explicit allowlist of approved schemas and a complete object catalogue against the exact source-controlled desired schema and the single migration ledger. It must report missing, extra and changed objects by category; verify owners, grants, RLS, default privileges and security-definer routine properties; detect unapproved extensions and schema creation; and include the exact Neon project/branch/database identity in its read-only report. It must never apply DDL, create a ledger, repair drift or write an audit row during parity detection.

A schema fingerprint is a comparison artifact, not a substitute for migration checksums or semantic acceptance. A matching fingerprint cannot prove gameplay behaviour, data correctness or domain acceptance. FND-08 remains open until the exact fresh object manifest, canonical serialization and disposable PostgreSQL drift tests are specified. No production query beyond the already authorised read-only inspection, no migration, and no workflow run occurred during this audit.


## 17. FND-04 SW-UNS naming dependency and owner-write integration follow-up

The active SW-UNS-001 standard, runtime naming adapters, naming acceptance SQL, and BP02/BP03/BP04 naming tests were reconciled. This section supersedes any assumption that the shared naming registry can be installed as a self-contained first migration.

### Ownership and dependency graph

- BP38 owns the authoritative shared naming registry, reservation/history model, uniqueness enforcement and controlled registry functions. SW-UNS-001 is the policy authority, not a second data store.
- BP02 owns geography identity and canonical address/road/place names. The surviving acceptance contract uses sw_geo.entity and sw_geo.version. Geography identity remains owner-specific; portable source IDs and spatial_id are distinct representations and must be joined through the approved owner mapping.
- BP03 owns canonical person identity and legal/full-name lifecycle through sw_people.person. Person names cannot be generated or renamed by inserting directly into the shared registry without a BP03-owned person operation and event provenance.
- BP04 owns business, property, building, premises and organisation identity. Its business adapter uses stable text business IDs; its text-entity adapter accepts stable text IDs for other BP04 entity types. BP04 imports preserve those IDs and must not be rewritten as generated numeric keys.
- BP35 owns the shared event envelope in sw_core; BP37 owns the trusted tick/runtime state in sw_runtime. Naming changes consume these authorities and must never create their own event stream or clock.
- BP42 authorizes protected reservation, lookup, correction and review operations. BP44 governs controlled vocabulary/configuration version changes. BP43 owns cross-domain naming acceptance and regression evidence.

### Required dependency order

A safe fresh migration sequence must provision owner tables before installing any FK, trigger or writer that refers to them. The current source implies this partial order (not yet a final migration-number plan):

1. Establish the single global migration authority and approved database roles.
2. Provision BP35/BP37 event and trusted-clock prerequisites required by domain writes.
3. Provision the minimum BP02 geography identity/version records and BP03 person identity, plus BP04 business/property identity tables, using their own canonical key contracts.
4. Provision BP38 shared naming registry, immutable history/reservation structures, typed owner-reference rules and the exact Saltwater two-root exception.
5. Install owner-specific BP02/BP03/BP04 controlled naming adapters, triggers or service functions only after their owner tables, event references, tick and BP42 checks exist.
6. Install cross-domain search, near-duplicate review, audit projections and BP43 acceptance only after all relevant owners are present.

This is a dependency graph, not permission to pull all BP02–BP04 domain schemas into migration 0001. The first migration should contain only the true bootstrap prerequisites and ledger/roles; owner schema DDL should follow its owning migration sequence.

### Specific integration constraints from surviving tests

- Geography version changes are expected to preserve spatial identity and create a new canonical-name reservation while superseding the former name.
- Person creation requires a BP35 PERSON_CREATED event and BP37 tick; the active adapter explicitly reserves the complete canonical name through the controlled BP38 function. The historical test comments state that an earlier implicit INSERT-time naming trigger was removed, so do not restore that trigger by assumption.
- Person profile changes use a BP35 PERSON_PROFILE_CHANGED event and preserve the prior full name as superseded history.
- BP04 business creation and name reservation share one caller-owned PostgreSQL transaction. The adapter intentionally does not commit/rollback. A failed business creation must roll back both owner row and name reservation.
- Business and other BP04 text-entity lookups must return the stable text owner reference without inventing a numeric entity ID.
- Shared canonical names and aliases collide across owner types. The only duplicate canonical key is the exact Saltwater sovereign-root/playable-city pair; name-only search must return both as ambiguous.
- Direct registry writes must not bypass the reservation functions, owner authorization or immutable name-event history.
- Reservation concurrency uses database uniqueness/advisory locking and owner-row locking; the surviving BP04 test explicitly checks advisory-lock-before-owner-row-lock order. Do not invent a conflicting lock order without reconciling BP02/BP03/BP04 writers.

### FND-04 disposition

The logical owner graph and key integration constraints are now documented. FND-04 remains open because the fresh physical DDL and exact owner FK/reference strategy, transaction/lock order across BP02/BP03/BP04, BP35/BP37 and BP42, and per-operation grants are not present in the current migration tree. No owner schema is copied into 0001 and no historical migration is restored.

## 18. FND-05 Python/PostgreSQL normalizer parity follow-up

The current Python normalizer in runtime/naming.py is version 1. Its exact transformation sequence is:

1. Unicode NFKC normalization;
2. canonical punctuation translation for typographic apostrophes, quote marks and dash variants;
3. reject Unicode control and surrogate characters;
4. locale-independent Unicode casefold;
5. trim leading/trailing whitespace and remove apostrophes;
6. convert hyphen/dash runs to spaces;
7. convert remaining non-word runs to spaces using Unicode word semantics;
8. collapse tokens with one ASCII space;
9. map the final token through the versioned road suffix map (rd→road, st→street, ave/av→avenue, cres→crescent, cl→close, ln→lane, dr→drive, sq→square, pl→place, ct→court, mews→mews).

The display spelling is retained separately and is not rewritten by the comparison key. The Python implementation exposes NORMALIZER_VERSION=1. The near-duplicate helper computes PostgreSQL pg_trgm-compatible Jaccard similarity over padded word trigrams.

### Existing evidence and limits

- tests/pkg001/test_naming.py verifies Python NFKC/casefold, full-width compatibility characters, punctuation/spacing, road suffix equivalence, display preservation and control-character rejection.
- tests/pkg001/naming_acceptance.sql requires PostgreSQL normalize_name to reject the Straße/STRASSE case-fold collision and applies the database function when comparing canonical keys.
- tests/pkg001/test_business_naming_postgres.py compares Python pg_trgm_similarity with PostgreSQL sw_names.similarity and show_trgm for selected pairs, verifies 0.90 near-duplicate review behaviour, and performs a 29,602-entry cross-domain opening-name preflight through sw_names.normalize_name.
- The adapter persists normalizer_version in generation-batch manifests, and the business acceptance expects normalizer version 1.
- These are source-level test contracts. The SQL definition of sw_names.normalize_name and the DDL defining its collation/extension/operator classes are absent from current main, so this audit cannot prove that PostgreSQL implements the same Unicode normalization, punctuation map, whitespace semantics, road-suffix map, invalid-character rejection or version behavior as Python.
- The existing SQL acceptance tests one Unicode case-fold collision, not the complete parity matrix. Selected pg_trgm similarity pairs do not prove all normalizer transformations match.

### Required parity contract before fresh DDL

Create one versioned shared test-vector catalogue from NORMALIZER_VERSION=1 and the SW-UNS-001 rules. Each vector must include input UTF-8, expected normalized key or rejection, and category. Cover NFKC compatibility forms, Unicode casefold expansions, combining marks, apostrophe/dash/quote variants, whitespace/control/surrogate handling, punctuation-only/empty input, every road suffix, locale-independent behavior, and Saltwater root exception separately from normalization. Execute the same vectors against Python and PostgreSQL and compare exact UTF-8 output byte-for-byte. Add randomized deterministic Unicode/property tests and ensure generator manifests pin the normalizer version. Verify pg_trgm operator class, extension ownership/version and similarity parity independently from normalization.

The SQL normalizer must not silently use a different locale/collation or a narrower built-in lower()/regexp_replace() approximation. If exact NFKC+casefold parity cannot be implemented with approved PostgreSQL facilities, define one reviewed deterministic database implementation and prove it with the vectors before exposing reservation functions. Any future normalizer change requires a versioned compatibility/migration plan; never silently recompute existing permanent reservation keys in place.

### FND-05 disposition

Python normalizer v1 and meaningful Python/SQL acceptance expectations exist, but exact PostgreSQL function source and full parity evidence are missing. FND-05 remains open; no new normalizer implementation or schema DDL has been written. No tests or production SQL were run during this audit.


## 19. FND-02 fresh single-ledger bootstrap and runner contract

The existing scripts/migrate.py and tests/database/test_migrate.py were inspected at function and assertion level. The historical runner has reusable primitives, but the fresh runner contract is now specified below without restoring its old SQL or ledger.

### Reusable proven source behavior

- Migration discovery accepts only four-digit ordered filenames and hashes exact file bytes with SHA-256.
- Discovery rejects nonconforming filenames, duplicate names and gaps in the sequence beginning at 0001.
- Ledger validation rejects unknown versions, name/identity mismatch, checksum drift and gaps in recorded history.
- The runner obtains a PostgreSQL advisory lock before applying and releases it in a finally block.
- It owns transaction boundaries: SQL files contain one outer BEGIN/COMMIT pair, which the runner unwraps; nested transaction control is rejected; each migration body and its ledger record execute in one transaction.
- A migration is recorded only after its SQL body executes; the existing runner verifies the resulting version/name/checksum record.
- Default mode is read-only verification; application requires an explicit --apply flag.
- Unit tests cover ordered discovery, exact-byte hashing, prefix selection, invalid upper bounds, gap rejection, filename rejection, ledger gaps, unknown versions, identity/checksum mismatch and transaction-wrapper validation.

### Required fresh bootstrap behavior

The first fresh migration, 0001, must create only the minimum global operations schema and the one migration ledger required to record itself, plus the reviewed bootstrap roles/privileges needed to continue safely. The runner acquires the stable global advisory lock before it checks for the ledger. If the ledger is absent, only the exact source-controlled 0001 bootstrap is eligible; it creates the ledger and its own ledger row in the same transaction. If any part fails, both ledger and all 0001 objects roll back, leaving the database at the known empty baseline. A second attempt may then run the same exact 0001 bytes.

The runner must refuse an absent ledger if any non-bootstrap application object is already present, unless a separately reviewed and explicitly approved baseline-adoption procedure is supplied. There is no automatic adoption of legacy objects or ledgers.

The one ledger must record at least version, immutable migration name, SHA-256 of exact migration bytes, Git commit SHA, applied timestamp and deterministic post-migration schema fingerprint. It must enforce primary-key uniqueness on version and immutable identity/checksum once recorded. Runtime application roles receive no INSERT/UPDATE/DELETE/DDL privilege on the ledger. Only the migration executor may append a version, and no normal workflow may rewrite historical rows.

### Fresh runner hard gates

Before any connection can execute DDL, the runner must independently verify the exact Neon target identity using trusted connection/provider metadata and database identity, not a user-supplied label alone: project misty-breeze-20463094, branch br-still-cloud-bdvaw8u4, database neondb. A direct non-pooled connection is required. If project/branch identity cannot be independently attested, the runner must refuse production apply. Disposable PostgreSQL uses an explicit test-only mode and cannot satisfy the production identity gate.

Additional requirements:
- one global ledger and one global advisory lock across all owner schemas, including BP02 geography;
- lock namespace/version documented and stable across runner versions;
- reject unknown, duplicate, missing, reordered, edited or out-of-order migration files before executing any pending SQL;
- verify the entire existing ledger and live schema before applying the first pending migration;
- apply exactly the explicitly approved migration prefix, not automatically every file on main;
- capture exact artifact bytes and MB size, current production DB size and expected growth before seeking approval;
- no automatic write from a push-triggered workflow; push workflows are read-only parity reports only;
- calculate and store the post-migration fingerprint inside the same transaction as the migration ledger row;
- after commit, reopen/read back the ledger and complete schema fingerprint on the same exact target;
- return nonzero and report the first mismatch without attempting repair;
- prohibit application login credentials from being used as migration executor credentials.

### Disposable acceptance matrix before production approval

The new runner must have isolated PostgreSQL tests for: empty-database bootstrap; atomic rollback of a deliberately failing 0001; exact idempotent verification after successful 0001; refusal when the ledger is absent but unrelated objects exist; second-ledger/legacy-ledger detection; wrong project/branch/database rejection; pooled-connection rejection; missing/edited/extra/out-of-order migration rejection; duplicate version/name rejection; checksum mismatch; transaction interruption; concurrent runner serialization; lock release after failure; runtime-role denial of ledger mutation; and fingerprint readback after each migration.

### FND-02 disposition

The migration runner's reusable behavior and the new fresh bootstrap requirements are now explicit. The old global runner cannot be used unchanged because it points to the removed legacy migration tree and sw_ops ledger contract, excludes BP02 geography from its fingerprint, lacks the exact production target attestation, and permits applying the complete pending prefix when invoked with --apply. The independent BP02 runner remains prohibited. The new runner source and 0001 SQL are not yet implemented because FND-01/FND-03/FND-07/FND-08 and the exact bootstrap role contract must be closed first. No production SQL or workflow was run.


## 20. Consolidated 0001 readiness register — 2026-12-19

This register supersedes any informal impression that a documented contract is thereby physically implemented. A blocker is closed only when its required source evidence, DDL/runner implementation where applicable, disposable PostgreSQL acceptance and source-controlled proof all exist.

| Gate | Current evidence | Disposition for 0001 |
|---|---|---|
| FND-01 owner identity types | BP02 portable source IDs plus legacy numeric spatial_id; BP03 legacy integer person_id in naming fixture; BP04 stable text business/property/building/premises/organisation IDs. No universal UUID conversion contract. | OPEN — owner key catalogue and adapter compatibility decisions required. |
| FND-02 one migration ledger and runner | Legacy runner primitives inspected; exact new bootstrap/runner requirements documented in §19. Legacy global/BP02 ledgers conflict; legacy production workflow disabled. | DESIGN CONTRACT DOCUMENTED; IMPLEMENTATION OPEN. |
| FND-03 BP35/BP37 event and clock | Existing kernel, event engine, schedule, temporal and recovery adapter contracts documented in §13. | OPEN — exact fresh DDL, locking, grants and disposable acceptance required. |
| FND-04 SW-UNS owner dependencies | BP02/BP03/BP04/BP35/BP37/BP38/BP42/BP43/BP44 owner and dependency order documented in §17. | OPEN — exact owner DDL, transaction and lock order, FK/reference strategy and grants required. |
| FND-05 normalizer parity | Python normalizer v1 and test expectations documented in §18; PostgreSQL implementation source absent from current migration tree. | OPEN — shared byte-exact vectors and actual PostgreSQL parity implementation/tests required. |
| FND-06 BP38 durable records | Existing PostgresRecordStore and sw_core canonical record contract confirmed in §14. | EXISTENCE CONFIRMED; FRESH DDL/DEPENDENCY RECONCILIATION OPEN. |
| FND-07 BP42 security | Read-only production role inventory now confirms the existing owner/migration/game roles; §15 identifies direct-table adapter dependencies that conflict with the historical blanket revokes. No `sw_auth_owner`, `sw_auth` schema or application login exists. | OPEN — reconcile adapter operations with narrow owner-controlled functions, per-object grants and secret-delivered runtime login. |
| FND-08 schema fingerprint/parity | Historical fingerprint and read-only workflow audited in §16; exclusions and incomplete catalogue documented. | OPEN — explicit fresh schema manifest, canonical fingerprint and disposable drift tests required. |

### Current decision

Migration 0001 is **NOT READY FOR DDL**. This is not a Neon connectivity problem. It is a source-contract and migration-governance readiness problem. The next work should close the owner identity catalogue (FND-01) and exact schema namespace/object ownership map, then reconcile the BP35/BP37 and BP42 bootstrap dependencies. Do not start creating empty placeholder schemas or a partial ledger merely to make the production catalogue look populated.

No production Neon writes, migration executions, imports, Vercel operations, Render operations or new Neon branches have occurred in this review.


## 21. FND-03 BP35/BP37 physical persistence contract and missing DDL provenance

The BP35-01 and BP37-01 implementation packages, BP37-03 temporal persistence decision, runtime adapters, and surviving event-dispatch acceptance SQL were inspected.

### Shared BP37 runtime-state owner

The one canonical runtime state is represented by sw_runtime.state and is consumed by runtime/kernel.py. The state includes lifecycle, player presence, bootstrap gate, world_tick and last_event_id. Lifecycle changes and tick advancement lock the singleton state row. Tick advancement requires RUNNING plus player-present, increments exactly one tick, writes the corresponding shared sw_core.simulation_event and updates the last-event watermark in the same transaction. No caller-supplied future tick or wall-clock elapsed-time advancement is allowed.

### BP35 event persistence

The approved bounded BP35-01 implementation uses the existing sw_core event identity/envelope and BP37 runtime functions for durable execution work:
- sw_runtime.event_work;
- sw_runtime.event_work_attempt (append-only attempts/outcomes);
- sw_runtime.event_work_prerequisite (causal dependencies);
- sw_runtime.submit_event_work;
- sw_runtime.add_event_prerequisite;
- sw_runtime.claim_due_event_work();
- sw_runtime.finish_event_work.

Claims use the trusted runtime tick and singleton lifecycle state. Due work ordering is deterministic; causal prerequisites must be completed; claims use tokens; stale tokens fail; attempts are bounded and poison work quarantines; no event intake/claim/handler execution proceeds while paused or player-absent. A pause/stop transition waits for active dispatch to finish. BP35 handlers remain domain-owned and do not manufacture domain success.

The approved BP35 package reports a successful historical disposable PostgreSQL run and measured proposal growth. This is evidence for that bounded increment, not proof that the physical objects exist in current production or that the old SQL proposal file survives in current main.

### BP37 schedule, temporal configuration and recovery

BP37-01 uses the same sw_runtime.state and sw_core.simulation_event; its schedule registry and claim/finalize operations are database-side and due eligibility is derived from world_tick. The implementation package documents historical disposable PostgreSQL acceptance for the bounded schedule increment.

BP37-03 records the immutable temporal configuration registry and active selection, plus append-only activation history. The active temporal configuration is consumed by the runtime and bound into BP39 checkpoint identity/fingerprint validation. It does not create a second clock or select Saltwater's actual calendar values. The design package records a historical disposable PostgreSQL run for this persistence/runtime integration.

BP39 recovery consumes BP37 claims/checkpoints and refuses to resume if unresolved claims or temporal configuration mismatches remain. Recovery must not advance the clock.

### DDL and provenance gap

The current main tree has no db/migrations/ or db/proposals/ directory. The historical BP35-01 and BP37-01 packages describe SQL proposal files 0007 and 0006, and BP37-03 describes historical migration 0057, but those exact SQL files are not present in current main. Their historical CI runs and storage measurements are useful behavioural/physical evidence, but cannot supply the exact source-controlled DDL/checksums required for a fresh migration baseline. Do not reconstruct SQL by guessing from acceptance calls or restore the deleted proposal/migration files.

### FND-03 disposition refinement

The logical/runtime contract and historical disposable verification are now established. FND-03 remains open only for a fresh source-controlled DDL reconstruction based on current adapters/specifications, exact BP35/BP37/BP39/BP42 ownership and grants, one global migration ledger, current deterministic schema fingerprint, and reproducible disposable PostgreSQL acceptance. The fresh DDL must retain the same owner interfaces and single runtime/clock/event authority; it must not be a blind copy of the historical proposal design.


## 22. FND-07 exact game-role privilege boundary from surviving acceptance

The surviving security_boundary.sql, auth_persistence_acceptance.sql, bp42_decision_scoped_permission_reader_acceptance.sql and bp42_delegated_authority_acceptance.sql were inspected to make the initial privilege requirements concrete.

### sw_game_readonly

The read-only game role may read approved player-safe projections such as the runtime tick, geography, people and the permitted shared name registry/catalogue. It must not INSERT, UPDATE or DELETE canonical person rows, mutate runtime state, or gain access to protected BP42 grant/session/principal catalogues. The acceptance explicitly checks that a direct runtime-state UPDATE fails.

### sw_game_command

The command role is not a general table-writer. It must not directly INSERT/UPDATE/DELETE canonical people, UPDATE runtime state, INSERT the shared simulation-event envelope, or INSERT naming reservations/name events/generation batches. It may EXECUTE narrowly scoped controlled operations such as the approved BP38/BP42 naming reservation and generation-manifest functions, and the scoped BP42 grant reader where explicitly granted. It must not directly enumerate sw_auth.permission_grant, sw_auth.session, sw_auth.principal or delegated-authority records.

### BP42 security-definer reader boundary

The acceptance requires sw_auth.matching_permission_grants to be SECURITY DEFINER with fixed search_path exactly pg_catalog, sw_auth; executable by sw_game_command; not executable by sw_game_readonly; and not executable by PUBLIC. Raw permission-grant catalogue access is denied to both game roles. The delegated-authority writer is executable only by the command role and is not directly readable by either game role. Audit history is append-only; ordinary game roles cannot mutate it.

### BP42 owner/operator separation

The durable auth_persistence acceptance establishes that principal/session/role/grant/policy and audit administration is not a game-command responsibility. Session and grant lifecycle changes must pass the BP42-controlled writer boundary, and audit rows cannot be rewritten after the fact. The fresh bootstrap must provision owner roles and SECURITY DEFINER ownership so these guarantees survive role membership changes and default privileges.

### Remaining privilege-matrix work

These tests establish concrete negative grants for the two game roles and one scoped reader/writer pair. They do not define every grant for all 14+ runtime schemas, the migration executor, database owner, service identities, BP39 recovery operator, audit reviewer, or BP43 test identity. Nor do they establish production login roles or credential delivery. The final matrix must enumerate every table/view/sequence/function by owner and access mode, including future-object default privileges and PUBLIC revocations. FND-07 remains open until that complete matrix and disposable role-switch acceptance exist.


## 23. FND-01 importer-level identity contract refinement

A further source inspection of runtime/bp02_parcel_address_identity.py, runtime/bp03_resident_importer.py and runtime/bp04_property_stack_importer.py confirms that source IDs are first-class integration keys, not disposable staging labels.

### BP02 identity bridge

- BP02 derives deterministic portable parcel/address references using SHA-256-derived SWP-/SWA- string IDs from source identities.
- The identity adapter explicitly states that database surrogate spatial IDs are never embedded in portable manifests.
- BP03's resident allocation joins BP02 address and parcel records by their stable source IDs and crosswalks those to BP04 address references. The bridge therefore must preserve both the portable source identity and any BP02-owned physical surrogate without conflating them.

### BP03 person identity

- The resident importer stages candidate/allocation/source references as text and then invokes the BP03-owned sw_people.create_person operation to create the canonical person.
- Its surviving local PL/pgSQL declaration uses created_person_id integer, and downstream person/name/residence/population references use that returned person_id.
- This confirms the legacy BP03 integration contract is integer-typed at the call boundary. It does not establish that a new schema must retain integer forever; any alternative requires a deliberately versioned adapter and tests proving every current reader/writer/import replay path remains compatible.

### BP04 built-world identity

- The property-stack importer consumes owner IDs directly from its source records: organisation_id, property_id, address_id, building_id, premises_id, unit_id, access_point_id, business_id, establishment_id and many related record IDs.
- These IDs are carried as text in the import manifest/adapter contract and are excluded from generic update-on-conflict mutable columns; the IDs are stable identity, not replaceable generated values.
- BP04 business naming separately requires stable text business IDs, while property/building/premises/organisation naming uses stable text entity references.
- The live runtime namespace contract is sw_property, not the conceptual sw_world name in Architecture V1.

### FND-01 disposition refinement

The source now proves three different identity representations in the active integration surface: BP02 portable text source IDs with a separate spatial surrogate, BP03 integer person_id at the existing creation boundary, and BP04 stable text IDs for built-world records. A generic UUID primary-key rewrite would break current adapters unless each boundary is explicitly migrated and compatibility-tested. The owner identity catalogue must record the stable public/source ID and physical key separately, including typed crosswalks and replay behaviour. FND-01 remains open; no universal UUID conversion or physical key type is selected here.



## 24. FND-01 architecture identity correction and FND-05 live PostgreSQL capability probe — 2026-12-19

### Architecture identity correction

Architecture V1 contained a universal UUID primary-key rule and required every entity to be duplicated into a generic `sw_core.entity` registry. Those rules conflict with the active integration evidence already recorded in §§17 and 23. The architecture was corrected on `main` in commit `53adc09c422e2fb037508f2a8246cc52006fdf21`:

- Identity is owner-specific; UUIDs are permitted only where the owner contract and all adapters/import/replay paths support them.
- No generic entity row is required for every domain record. Domain-owned primary keys remain authoritative.
- BP02 portable SWP-/SWA- source IDs remain distinct from any geography-owned physical surrogate.
- BP03 person key type must remain compatible with the current `sw_people.create_person` call boundary until a versioned adapter change is designed and proven.
- BP04 stable text business/property/building/premises/organisation IDs are preserved.
- Cross-domain relationships require typed owner references and enforceable foreign keys; the shared naming registry is not a substitute identity master.

The source file was read back from `main` after the commit. This corrects the documented architecture contradiction; it does not close FND-01 until the complete owner-key catalogue and FK compatibility matrix exist.

### Live PostgreSQL 18 normalizer capability probe (read-only)

The permitted production target was queried read-only. Observed values:

- Database: `neondb`; server: PostgreSQL `18.7 (fc890652)`.
- Database size at probe: `10,903,552` bytes (10.904 decimal MB).
- ICU collations available: `853`; `und-x-icu` exists.
- Recorded and actual ICU collation versions for `und-x-icu` both report `153.121`.
- PostgreSQL built-in `normalize(text, NFKC)` returned `Foundry Street` for full-width `Ｆｏｕｎｄｒｙ　Street`.
- `casefold(text)` under `und-x-icu` returned `strasse` for `Straße`; the combined NFKC → ICU casefold → NFKC probe returned `strasse` for `Ｓｔｒａße`.

This establishes that the live PostgreSQL major version exposes native primitives capable of implementing important portions of Python normalizer v1 without installing an extension. It does **not** establish complete parity. The probe did not test punctuation translation, control/surrogate rejection, whitespace collapsing, Python Unicode `\w` semantics, road suffix mapping, empty/punctuation-only values, ICU/Python Unicode-version compatibility, or the complete output byte-for-byte vector set. No persistent SQL function, collation, extension, schema object or data was created or changed.

### FND-05 next required implementation proof

Before a fresh `sw_names.normalize_name` function is accepted:
1. Pin the supported Python Unicode data version and the PostgreSQL ICU collation/version contract; fail closed on an unreviewed version mismatch.
2. Define one versioned shared vector file covering all transformations and rejection cases from §18.
3. Implement the PostgreSQL function using explicit NFKC and deterministic ICU casefold semantics, plus reviewed punctuation/control/whitespace/token/suffix handling.
4. Run the same vector corpus against Python and a disposable PostgreSQL 18 instance; compare normalized UTF-8 bytes exactly.
5. Add deterministic generated Unicode/property cases and retain normalizer version in every generator manifest.
6. Verify the `pg_trgm` extension/operator-class and similarity behaviour separately; do not confuse similarity parity with normalizer parity.

### Updated disposition

FND-01 is materially clarified but remains open pending the complete identity/FK matrix. FND-05 has a viable PostgreSQL 18 implementation direction, but remains open pending a source-controlled SQL implementation and disposable byte-exact parity evidence. No production write, migration, extension installation, workflow run, Vercel operation, Render operation or Neon branch creation occurred.



## 25. FND-05 PostgreSQL expression-level parity probe — 2026-12-19

A second read-only production query tested the PostgreSQL expression components beyond NFKC/casefold. Using explicit ICU casefold, the following source transformations produced the expected comparison tokens for the sampled inputs:

- Typographic apostrophe `’` translated to ASCII apostrophe and then removed: `St. John’s—Foundry “Road”` → `st johns foundry road`.
- Em dash translated to hyphen and treated as a token separator.
- NFKC full-width text and ideographic spacing: `Ｆｏｕｎｄｒｙ　Street` → `foundry street`.
- Unicode casefold expansion: `Straße` → `strasse`.
- Accented Latin and CJK letters plus underscore/digits were retained by the sampled `[[:alnum:]_]` character class under the tested database collations.

The tested expression order was: NFKC → punctuation translation → ICU casefold → apostrophe removal → dash-run replacement → non-word-run replacement → whitespace collapse/trim. This is an expression prototype only, not a persisted function or a proof of full Python parity. It has not yet covered every punctuation variant, non-composing combining marks, every Unicode script/category, control-character rejection, all road suffixes, or the complete deterministic corpus. The SQL implementation must be compared byte-for-byte against Python vectors in disposable PostgreSQL 18 before it can be accepted. The production database remains unchanged.



## 26. FND-05 shared-vector read-only expression comparison — 2026-12-19

The 43-case versioned corpus was added to `tests/pkg001/naming_normalizer_v1_vectors.json` (commit `6adb08e6c5a2947e4a7a5a8b6f06cbd98f0b8b30`). A companion test module was added in commit `dca778b4cbcb7199b67bf342f57eadd663fe5337`; it verifies Python normalizer v1 and provides an opt-in disposable-PostgreSQL byte-comparison test through `SALTWATER_NORMALIZER_PG_DSN`.

A read-only expression probe against the existing PostgreSQL 18.7 production server evaluated all **37 valid vectors** using native NFKC, explicit ICU casefold, punctuation translation, apostrophe removal, dash handling, Unicode alphanumeric/underscore tokenization, whitespace collapse and road-suffix mapping. It returned **zero mismatches** against the expected UTF-8 keys.

A separate read-only probe evaluated the four SQL-representable invalid cases (empty-after-trim, punctuation-only, line-feed and tab): all were correctly identified for rejection by the tested empty-key/control-character checks. NUL and lone-surrogate inputs cannot be represented as PostgreSQL UTF-8 text parameters; the companion test therefore treats client-boundary rejection as the expected result for those two vectors.

This is materially stronger implementation evidence for the expression design, but it is **not** a completed database acceptance run: the tested expression was issued as a read-only query, not installed as `sw_names.normalize_name`; the companion PostgreSQL test has not run against a disposable instance; the production ICU/Python Unicode-version compatibility gate is still unresolved; and `pg_trgm` similarity/operator-class parity remains a separate requirement. No persistent object or production data changed.



## 27. FND-07 bootstrap role boundary and production executor capability — 2026-12-19

### Existing application-role evidence

The surviving security acceptance scripts establish these concrete group-role expectations:

- `sw_game_readonly` is a non-mutating application group. It may SELECT only approved player-safe data/projections. Existing acceptance checks deny INSERT/UPDATE/DELETE on `sw_people.person`, deny UPDATE on `sw_runtime.state`, and require SELECT on the approved naming registry/read projection.
- `sw_game_command` is not a general writer. It must not directly mutate people, runtime state, the shared event envelope, name reservations, name events or generator manifests. It may execute only explicitly granted controlled functions such as `sw_names.reserve_name`, `sw_names.record_generation_batch`, and the BP42 decision-scoped grant reader.
- Neither game role may enumerate `sw_auth.principal`, `session`, `permission_grant` or delegated-authority records.
- `sw_auth.matching_permission_grants` must be SECURITY DEFINER, have fixed `search_path=pg_catalog,sw_auth`, be executable by `sw_game_command`, and not be executable by `sw_game_readonly` or PUBLIC.
- BP42 session/grant administration and append-only security audit are not direct game-command responsibilities. Runtime database roles are not human/player principals.

### Live production connection capability (read-only inspection)

The only permitted production branch was confirmed as project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4` named `production`, database `neondb`, PostgreSQL 18.7. The read-only inspection connection role was `neondb_owner`; catalogue inspection reports `rolsuper=false`, `rolcreaterole=true`, `rolcreatedb=true`, `rolinherit=true`. This shows the current owner connection has role-creation capability, but it is not a reason to use that identity as an application login or to bypass a dedicated migration executor.

### Fresh bootstrap decision still required

For 0001, the minimum group-role contract is:
1. a dedicated migration executor distinct from all runtime logins;
2. an owner role for the bootstrap schema/ledger;
3. a read-only schema-verifier identity that can inspect the ledger/catalogue but cannot write;
4. `sw_game_command` and `sw_game_readonly` as NOLOGIN group roles, with no grants on the migration ledger;
5. no application/player/NPC credential provisioned as part of schema migration.

The executor's actual login/secret, membership/SET ROLE chain, schema-owner roles, default privileges, PUBLIC revocations, and Neon provider role-creation boundaries must be proven before writing the bootstrap SQL. Do not create a broad CREATEROLE runtime role. The exact per-object grant matrix for the full 15+ namespace candidate set remains open.

### Production workflow containment

The following legacy or insufficiently guarded workflows were disabled on `main`: the old global/BP02 ledger verifier, temporary production write probe, independent BP02 migration workflow, legacy BP38 baseline comparison, secret-only Neon storage baselines, and the legacy BP02/BP03 production schema/data release paths. Their prior assumptions include removed migration files, the prohibited second BP02 ledger, stale production byte baselines or no exact target attestation. The disabled files are preserved as historical evidence and have not been deleted.

FND-07 remains open. No production role, schema, grant, migration or gameplay data was changed.



## 28. FND-02 exact Neon target attestation implementation — 2026-12-19

A fresh read-only target guard was added:
- `scripts/neon_target_guard.py` (commit `25078e6a0ea9b7532bea6ab10f711c4f260bdbcb`, with TLS hardening in `e18324071d86d320ca18b98e84cf59e9421046c3`).
- `tests/database/test_neon_target_guard.py` (commit `4ad473adcbb1b7d2b7efe7aa4eb08186596c8f38`).

The guard is designed to fail closed unless all of the following agree:
- Neon API attests project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, branch name `production`, and ready state.
- Neon API attests the exact read-write endpoint `ep-rough-shadow-bdexbsy3`, active, enabled, direct/non-pooled.
- The PostgreSQL URL uses TLS, database `neondb`, and the exact provider-returned direct host `ep-rough-shadow-bdexbsy3.c-8.us-east-2.aws.neon.tech`.
- The live PostgreSQL connection independently reports database `neondb` and PostgreSQL 18.

The guard requires `NEON_API_KEY` and `DATABASE_URL`; it does not print either secret and performs no database writes. Its unit tests cover exact target acceptance, pooler rejection, wrong database, branch mismatch and endpoint-host mismatch. The guard has been read back from GitHub `main`, but its unit tests and live API invocation have not yet been executed. The repository must supply a narrowly scoped Neon API key secret before the future read-only workflow can run.

The provider metadata currently reports branch logical size `35,291,136` bytes (provider logical-size metric), while PostgreSQL `pg_database_size(neondb)` reports `10,903,552` bytes. These are different measurements and must never be substituted for each other. The latter is the required database-size baseline for migration sizing.

FND-02 remains open until the fresh migration runner uses this guard before any DDL, and the disposable bootstrap/rollback/concurrency tests pass. No production write occurred.


## 29. Provisional 0001 security-bootstrap slice and disposable PostgreSQL 18.7 proof — 2026-12-19

### Implemented on GitHub main

- `db/migrations/0001_database_bootstrap.sql`: first fresh migration. It creates only the bootstrap security/ledger layer; it does not import people, geography, properties, gameplay or other world data.
- `db/schema-manifests/0001.json`: versioned, explicit manifest for the `public` and `sw_core` schemas, five Saltwater group roles, their internal membership and the sole baseline extension `plpgsql`.
- `scripts/fresh_migrate.py`: single global ledger runner, contiguous migration discovery, checksums and manifest hashes, advisory lock, atomic DDL+ledger insert, idempotent replay and fail-closed production target check.
- `scripts/fresh_schema_fingerprint.py`: transactional PostgreSQL catalogue fingerprint. It runs on the same transaction/connection as uncommitted DDL, so the fingerprint and migration ledger entry are atomic. It covers database/schema ownership and ACLs, relations, columns, constraints, indexes, sequences, types, enums, routines, aggregates, triggers, policies, rules, collations, operators/opclasses/families, casts, text search, conversions, default privileges, role attributes/memberships, database role settings, publications, languages and event triggers.
- `scripts/neon_target_guard.py`: exact Neon API project/branch/endpoint attestation, direct non-pooled host match, TLS requirement and independent PostgreSQL database/version check.
- Unit tests in `tests/database/test_fresh_migrate.py`, `test_fresh_schema_fingerprint.py` and `test_neon_target_guard.py`.

### Disposable proof

GitHub Actions run `50502657534` completed successfully on PostgreSQL 18.7. The job log confirms:

- 16 included unit tests passed.
- 0001 applied atomically; schema fingerprint recorded as `3f2f4583d70d09a693998668e711a7d32a7d7c6577ec3fe15a5179282a9e900e`.
- The 5,041-byte migration increased the disposable database from 7,935,679 to 8,132,287 bytes (196,608 bytes growth).
- Read-only verification matched the ledger and live catalogue.
- Idempotent replay left both database size and migration/operation row counts unchanged.
- A deliberately failing 0002 test raised division-by-zero; its new table and ledger entry were both rolled back. The original single 0001 ledger row remained.

The 16-test run did not yet include `tests.pkg001.test_naming_normalizer_vectors`; that suite has since been added to the manual disposable workflow and still requires its own successful execution.

### Production safeguards

The runner has two separate stages:
1. `--preflight --through-version N` measures the exact pending migration bytes, current database bytes, target identity and plan SHA-256 without writes.
2. Production `--apply` requires the exact reviewed plan SHA, exact database byte baseline and approval reference `APPROVED:<plan SHA-256>`. A changed database size, migration checksum, manifest or target invalidates that approval.

The migration executor is a NOLOGIN, NOINHERIT CREATEROLE group role; it is distinct from player/NPC runtime roles. The core owner role owns the bootstrap schema. The schema verifier is SELECT-only. The game command/read-only roles have no access to the bootstrap schema. The migration and operation ledgers are protected by append-only update/delete/truncate triggers.

The disposable workflow is manual-only after its one-shot proof run. Legacy migration workflows that rely on the removed two-ledger design, old proposals, secret-only target selection or unapproved production writes have been disabled. No Neon production schema, role, grant or data has been changed.

### Remaining 0001 acceptance boundary

**This is not yet the complete Architecture V1 migration 0001.** The committed file is a provisional security/ledger bootstrap slice. It does not yet create the full approved schema set, shared entity/name registry, audit/event foundation or all ownership contracts described by Architecture V1. The architecture document remains marked reviewed but not approved for production DDL. The migration must be reconciled with the approved SW-NAM-001 scope and the BP02/BP03/BP04 owner identity contracts before it can be considered a complete 0001 baseline.

The bootstrap SQL and runner are proven on disposable PostgreSQL 18.7, but not yet installed on production Neon. The provider API key required by the new target guard must be available to the future read-only/approved workflow. Production preflight must be run and reviewed before any apply. No production approval has been supplied.

FND-02 is now implemented for the first fresh migration and has disposable proof; later migration concurrency, role-provisioning and clean-install tests remain required as the schema grows. FND-07 bootstrap roles are implemented and tested, while the complete owner/grant matrix for all domain schemas remains open. FND-08 fingerprint coverage is implemented for the current manifest and tested on PostgreSQL 18.7; the manifest must expand with each later migration.


## 30. FND-04/FND-05 SW-UNS naming dependency and normalizer reconciliation — 2026-12-19

### Observed adapter contract

`runtime/postgres_naming.py` is the active PostgreSQL adapter. It does not commit or roll back; the caller owns the surrounding transaction. Its observed SQL call shapes are:

- `reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)`
- `reserve_business_name(text,text,text,text,text,text,bigint,bigint)`
- `reserve_text_entity_name(text,text,text,text,text,text,text,bigint,bigint)`
- `search_name(text)`, `search_business_name(text)`, `search_text_entity_name(text,text)`
- `record_generation_batch(text,smallint,smallint,text,bigint,bytea,integer,text,text,text)`
- `add_alias(text,bigint,text,text,text,text,bigint)`
- `change_status(bigint,text,bigint,text,text,text)`

These are observed adapter argument shapes, not proof of existing production SQL functions. The fresh production database currently has no `sw_names` schema or naming routines.

The adapter distinguishes numeric owner references (`entity_id bigint`, used for geography/person) from stable text references (`entity_ref text`, used for business/property/building/premises/organisation). This is not a universal UUID identity model. BP02's portable source IDs such as `SWP-...` and `SWA-...` remain separate from the legacy `spatial_id bigint` surrogate. BP03's immutable `person_id` is authoritative, but its fresh physical SQL type still needs owner approval; an old fixture using integer is not sufficient proof. BP04 stable text IDs remain text.

The current fresh SW-UNS storage candidate therefore uses a typed owner contract plus separate numeric/text reference slots. It does not create a generic entity table. All owner contracts are initially disabled; a name cannot be reserved against an owner until that owner's fresh table and explicit validator are installed and tested. The candidate owner relation names are not enabled by metadata alone.

### Python normalizer contract

`runtime/naming.py` version 1 performs Unicode NFKC normalization, Unicode case-folding, punctuation/apostrophe normalization, non-word separator collapse, whitespace trimming and approved terminal road-suffix expansion. It rejects control characters and names that normalize to an empty key. The SQL implementation must remain byte-for-byte behaviorally aligned at the normalized-key level.

### PostgreSQL 18 capability and read-only parity proof

Read-only inspection of the exact production Neon database established:

- PostgreSQL server version `180007` (18.7).
- Built-in `casefold(text)` and `normalize(text,text)` are available.
- ICU collation `pg_catalog."und-x-icu"` exists; recorded collation version and actual version both report `153.121`.
- `pg_trgm` default version `1.6` is available, trusted and relocatable. It is **not installed** in production.

A read-only SQL expression using NFKC, ICU case-folding, the SW-UNS punctuation rules, Unicode alphanumeric filtering and suffix expansion matched all 37 valid normalizer vectors (zero mismatches). Separate read-only probes confirmed rejection classification for control characters and empty/punctuation-only names. This is expression-level parity evidence, not a deployed SQL function or a write test.

### Candidate migration 0002

`db/migrations/0002_sw_uns_registry_storage.sql` and `db/schema-manifests/0002.json` are authored on GitHub main. They provision the dedicated `sw_names_owner`, `sw_names` schema, trusted `pg_trgm` extension, ICU-backed `normalize_name` function, typed owner-contract rows (all disabled), generation-batch storage, name-reservation storage with `GLOBAL`/`SOVEREIGN_ROOT` namespace slots, the `sw_names.registry` read model, append-only name events, uniqueness/search indexes and least-privilege grants. No names or generated candidates are imported.

**Disposable acceptance passed** on PostgreSQL 18.7 in GitHub Actions run `50505043565` (commit `48a80489`). The run performed a clean 0001–0002 install, read-only preflight, per-migration catalogue fingerprint verification, role/ACL checks, append-only TRUNCATE checks, stored SQL normalizer vectors, Python/PostgreSQL trigram parity, idempotent replay and a deliberately failing migration rollback.

- Total migration artifact: 19,790 bytes (0.019790 decimal MB).
- 0001 bootstrap: 5,041 bytes; disposable database growth 196,608 bytes.
- 0002 naming registry: 14,749 bytes; disposable database growth 425,984 bytes.
- Final disposable database size: 8,558,271 bytes (8.558 MB).
- 0001 fingerprint: `e158d42f56384b73c9281f373c8196cd15394f34322bc11d719d77e22c2c225d`.
- 0002 fingerprint: `e65305c84fb32bad4cb48ba67e088d00ee442609f02aefafe591424c0573373a`.
- Python/PostgreSQL normalizer: 37 valid vectors matched; invalid-input rejection checks passed, with NUL/lone-surrogate rejection correctly occurring at the client encoding boundary.
- Python `pg_trgm_similarity` and PostgreSQL `pg_trgm.similarity`: 12 comparison pairs matched, including underscore word-boundary behavior.
- Idempotent replay added no second ledger or operation record; forced 0003 rollback left the two successful migration records intact and created no test table.

This proves the current 0001–0002 candidate on disposable PostgreSQL only. The workflow is back to manual-only. **No production Neon schema, extension, role or data has been created.**

### Candidate migration 0003

`db/migrations/0003_sw_uns_registry_routines.sql` and `db/schema-manifests/0003.json` add the controlled SW-UNS reservation/search/status API, the owner-row validator, the special two-root Saltwater namespace, append-only reservation events, business trading/legal uniqueness and a transaction-bound generation-batch preflight record. Batch candidate names are locked in deterministic order; bulk reservation can skip per-row near-duplicate scans only when the exact preflight and reservations share one transaction. No domain entities or generated names are imported.

**Full disposable acceptance passed** on PostgreSQL 18.7 in GitHub Actions run `50505973860` (commit `d1c6dfd`), job `clean-install-and-rollback`.

- Total 0001–0003 migration artifact: 55,819 bytes (0.055819 decimal MB).
- 0003 routines: 36,029 bytes (0.036029 MB); disposable database growth 106,496 bytes (0.106496 MB).
- Final disposable database size after 0003: 8,664,767 bytes (8.665 MB).
- 0003 fingerprint: `4648e2e4de9fec30517af8f05adc3b1c4deefebc369933d813fc739756fd9b93`.
- The 18-test unit suite passed (one optional database test skipped in that separate step); all four stored normalizer/trigram tests passed; all eight SW-UNS routine acceptance tests passed.
- The acceptance verified advisory-lock-before-owner-row-lock order, fixed-search-path SECURITY DEFINER functions, disconnected-owner fail-closed behavior, direct-insert rejection, batch preflight idempotency and same-transaction enforcement, the two Saltwater geography candidates, and rejection of a business Saltwater claim.
- Clean 0001–0003 install and catalogue fingerprints passed; replay created no additional migration or operation records.
- Forced 0004 failure rolled back its DDL and ledger entry; the three successful migrations remained intact.
- The disposable workflow has been returned to manual-only operation.

This proves the current 0001–0003 candidate on disposable PostgreSQL only. **No production Neon schema, extension, role or data has been created.**

### FND-04/FND-05 disposition

- FND-04: adapter signatures, caller-owned transaction boundary, advisory lock before owner-row lock, fail-closed disconnected-owner contracts, transaction-bound generation preflight and append-only name events are implemented and passed disposable acceptance. Actual owner-table validators and grants remain gated on BP02, BP03 and BP04 migrations.
- FND-05: closed for the version-1 normalizer and trigram scorer: stored SQL normalizer and 37 valid vectors pass; 12 trigram parity pairs pass. Future normalizer-version migration and owner-level integration remain separate acceptance work.
- No production naming schema, extension, role or data has been created.


## 22. Fresh 0001–0004 validation evidence reconciliation — 2026-12-19

This section records the completed fresh migration validation run after correction of the PostgreSQL role-membership manifest representation. It supersedes any earlier statement in this document that the corrected 0001–0004 package has not yet passed disposable installation. It does **not** approve production application or claim that BP01–BP44 persistence is complete.

### Source-controlled correction

The 0002–0004 schema manifests preserve all distinct PostgreSQL grant records for a role pair, including grants with different grantor/admin-option state. The fresh fingerprint loader validates membership entry shape and declared roles without incorrectly imposing uniqueness on the role pair alone. Regression tests cover both multiple grants for one pair and the committed manifest counts.

### Completed workflow evidence

- GitHub Actions run: [50513876897](https://github.com/Joshuaogri/saltwater/actions/runs/50513876897)
- Commit tested: `b1db9d6485dcd19decb276a30e2de59f7467be9b`
- Result: **SUCCESS** on disposable PostgreSQL 18.7.
- Fresh migrations 0001–0004 applied in order; each post-migration fingerprint matched its source manifest.
- Migration runner/fingerprint/target-guard unit tests passed.
- Clean-install role boundaries and append-only ledger checks passed.
- PostgreSQL normalizer v1 output matched the Python vector corpus byte-for-byte.
- SW-UNS controlled registry routine acceptance passed.
- BP02 fresh geography acceptance passed, including stable identity/version, append-only, portable parcel/address bridge, and naming adapter transaction ownership.
- Idempotent replay passed; database bytes before and after replay were both 10,581,695.
- Deliberately failed migration 0005 rolled back both its DDL and migration-ledger entry.
- Disposable database growth across the four migrations was measured; this measurement is not a production growth forecast.

### Updated gate disposition

| Gate | Evidence now available | Current disposition |
|---|---|---|
| FND-01 owner identity types | BP02/BP03/BP04 core identity representations documented; no complete BP01–BP44 owner-key catalogue. | OPEN — partial owner catalogue only. |
| FND-02 one migration ledger and runner | Fresh runner, single ledger, lock, exact-byte checksums, apply gate and disposable clean-install/rollback/replay evidence now exist. Exact production target attestation and full production approval workflow remain separate gates. | IMPLEMENTED FOR CURRENT FRESH PACKAGE; PRODUCTION APPLY GATE NOT CLEARED. |
| FND-03 BP35/BP37 event and clock | Runtime adapters and acceptance contracts exist, but the required BP35/BP37 DDL sources are not in the current `db/migrations/` tree. | OPEN — physical persistence migration not integrated. |
| FND-04 SW-UNS owner dependencies | SW-UNS and BP02 geography are present and tested. BP03 people and BP04 owner tables/functions and their event/clock/security integrations are not part of migrations 0001–0004. | OPEN — owner graph only partially provisioned. |
| FND-05 normalizer parity | Current PostgreSQL normalizer v1 vector corpus passed byte-for-byte against Python in run 50513876897. | CLOSED FOR NORMALIZER V1 CORPUS; future version changes require new vectors and migration evidence. |
| FND-06 BP38 durable records | Durable adapter is confirmed, but its complete physical schema contract is not in migrations 0001–0004. | OPEN — fresh BP38 DDL and dependency integration required. |
| FND-07 BP42 security | Production role audit confirms `sw_core_owner`, `sw_geo_owner`, `sw_names_owner`, `sw_migration_executor`, `sw_schema_verifier`, `sw_game_command` and `sw_game_readonly` exist; all are NOLOGIN. The migration executor has CREATEROLE and SET memberships for the existing owner roles, plus ADMIN OPTION membership for `sw_geo_owner` and `sw_names_owner`. No `sw_auth_owner`, `sw_auth` schema or dedicated player-runtime login exists. | OPEN — initial foundation roles are present; BP42 schema, object grants, runtime login and secret-delivery boundary remain required. |
| FND-08 schema fingerprint/parity | Explicit manifests and fresh catalogue fingerprints matched for all objects in migrations 0001–0004; drift tests and read-only parity workflow exist. | CLOSED FOR CURRENT 0001–0004 SCOPE; expand manifests as further owner schemas are added. |

### Current production position

The production Neon database was rechecked read-only on 2026-12-19: 12,713,984 bytes (12.713984 MB), PostgreSQL 18.7, database `neondb`; 30 application tables; four migration-ledger rows; latest migration 0004. Its installed application schemas are `sw_core`, `sw_geo` and `sw_names`. `sw_game_command` and `sw_game_readonly` are NOLOGIN group roles; the available `neondb_owner` connection is privileged and is not suitable as the player runtime identity. No `sw_auth` schema or application login exists.

The corrected four-migration SQL artifact totals 86,388 bytes (0.086388 MB). The combined SQL plus four JSON manifests total approximately 0.095 MB as measured from the current source contents. Disposable growth is not treated as a guaranteed production growth estimate.

**No production DDL was executed during this audit.** The successful disposable run does not, by itself, authorise a production write. The remaining production gate is to reconcile the foundation/owner dependencies, verify the exact current production target and runner approval plan, and obtain approval for the specific production apply. Push-triggered Neon parity remains read-only.
