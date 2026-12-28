# BP26 criterion evidence register — 2026-12-27

**Blueprint:** BP-26 — Custody and Detention  
**Repository:** `Joshuaogri/saltwater`, branch `main`  
**Formal denominator:** 12 criteria from the BP17–BP44 Streamlined Acceptance Catalogue.  
**Current status:** Compact gameplay baseline and durable BP38 persistence are implemented and disposable-PostgreSQL validated. BP26 global migration 0018 and BP42 migrations 0016–0017 are installed and read-only verified in production Neon. BP26-AT-01 is passed; the other 11 formal criteria remain partial pending the integrations and evidence listed below.

## Reproducible evidence

- Compact gameplay baseline: GitHub Actions run [48549382571](https://github.com/Joshuaogri/saltwater/actions/runs/48549382571), 12/12 focused tests.
- BP03/BP25 owner-link intake regression: focused custody job in GitHub Actions run [52189622396](https://github.com/Joshuaogri/saltwater/actions/runs/52189622396), 24/24 tests passed.
- Safeguarding review command, closure and chronology regressions: focused custody job in run [52275638972](https://github.com/Joshuaogri/saltwater/actions/runs/52275638972), 39/39 tests passed.
- Automatic safeguarding escalation: focused BP26 integration run [52281227204](https://github.com/Joshuaogri/saltwater/actions/runs/52281227204), **32/32 tests passed**. An overdue review is persisted as a unique NPC-supervisor escalation at the next canonical tick advance; closed items remain closed.
- BP28 court-order release adapter: dedicated GitHub Actions run [52279588803](https://github.com/Joshuaogri/saltwater/actions/runs/52279588803), **5/5 tests passed**. Matching bail/release orders are accepted; mismatched person/case, unrecorded or non-release orders, and release before order issue are rejected.
- BP39 recovery contracts plus BP26 justice bridge: GitHub Actions run [52280419103](https://github.com/Joshuaogri/saltwater/actions/runs/52280419103), **56/56 tests passed**, including the BP26 court-release and BP30 detention-authority bridge. This validates BP39 technical/owner contract tests, BP28 court-order release and BP30 detention-authority checks.
- BP30 detention-authority gate and BP28 court-release bridge: dedicated run [52280419287](https://github.com/Joshuaogri/saltwater/actions/runs/52280419287), **9/9 tests passed**, including the due-review enforcement regression. Effective BP30 grant, holder, action and custody scope are required; wrong-scope, expired, revoked and overdue/unreviewed grants are rejected.
- Physical BP26 PostgreSQL backup/restore and owner gate: disposable workflow [52280525282](https://github.com/Joshuaogri/saltwater/actions/runs/52280525282) — PASS. A custody episode with one structured clock snapshot survived `pg_dump`/`pg_restore` into a fresh database; the BP26 owner validator passed after restore. This validates physical backup/restore of BP26 records, but the full BP39 checkpoint-manifest pipeline is still separate.
- Safeguarding review command/parser and pause-aware custody regression: focused `fast-custody-detention` job in run [52274834266](https://github.com/Joshuaogri/saltwater/actions/runs/52274834266), 38/38 tests passed; the run's separate investigation job has an unrelated BP24 method-version failure.
- Durable persistence and BP25 integration: GitHub Actions run [52182761671](https://github.com/Joshuaogri/saltwater/actions/runs/52182761671), **45/45 tests passed**.
- Global migration: `db/migrations/0018_bp26_custody_record_contracts.sql`; manifest `db/schema-manifests/0018.json`.
- BP42 migration: `db/domain-migrations/bp42/0016_bp42_bp26_custody_player_grants.sql`.
- Runtime: `runtime/bp26_custody_detention.py`, `runtime/bp26_custody_store.py`, `runtime/player_interface.py`, `runtime/application.py`.
- Disposable PostgreSQL confirms custody episode contract, existing BP26 typed namespace, BP42 canonical grants, append-only version progression and restart restore.
- Production read-only preflight: [run 52182937520](https://github.com/Joshuaogri/saltwater/actions/runs/52182937520) — PASS; confirmed the exact target and baseline before authorization. Guarded production installation: [run 52184271775](https://github.com/Joshuaogri/saltwater/actions/runs/52184271775) — PASS. Global migration 0018 checksum `812371a6122c8ee04ec5e234015eee3b4dfd6aa750c7f4a69f74f9852be98e99`, manifest checksum `10b114818894bbc6afb221df861f770be85e1d351194890bbfcaa588cf8b81a1`, artifact 1,441 bytes; global plan SHA-256 `1d508b28ab842c1cdab44eea5a1b90011b025201ce9923cc43ce23b53410231c`. BP42 migration 0016 checksum `fb5a04229f6f468e6549a8e63e77415e41808c04c63afdfd16f186f190bfdcde`, artifact 3,542 bytes; BP42 plan SHA-256 `213e3dab46ad35a825121aa20c19eb05d928736e71e92c1d02722ce7efdd4dfc`. Production postflight: global migration 18; BP42 migration 16; one BP26 custody contract; one BP26 typed namespace; 8 canonical-record grants; 18 gameplay/domain grants; 0 custody records. Database size 157,810,688 bytes (8,192-byte growth from BP42; global migration growth 0). BP38/BP39 owner-ledger checks passed read only. No production records were seeded.

## Formal acceptance assessment

| Criterion | Current evidence | Assessment / remaining work |
|---|---|---|
| BP26-AT-01 — Custody episode | Stable custody ID links case, person and originating BP25 arrest; BP38 canonical record store and typed namespace are tested. BP03 canonical-person existence and BP25 arrest/person/case relationships are checked at live intake; regression tests passed 24/24 in run 52189622396. | **PASS.** The live intake boundary resolves the canonical BP03 person and rejects missing or mismatched BP25 ownership. |
| BP26-AT-02 — Handover decision | Intake requires a completed BP25 arrest and records NPC custodian and event. | Partial. Structured offer/arrival/final-decision snapshots now persist and enforce state progression; compact intake still accepts directly rather than requiring the staged handover lifecycle. |
| BP26-AT-03 — Booking and identity | Facility, cell, person, case, arrest, receiving custodian, received tick and chronology persist. | Partial. Booking identity, confidence, discrepancy references and original-belief-preserving corrections now persist; BP03 source resolution and correction authority remain. |
| BP26-AT-04 — Detention authority | Release and transfer require explicit authority references. Structured detention authority scope, conditions, start/expiry and review snapshots persist. A BP26 adapter now requires an effective BP30 grant for the decision-maker, `custody_detention` action and exact custody scope; wrong-scope, expired and revoked grants fail closed. Eight focused bridge tests passed in run 52279831958. | Partial. BP30 grant validation is implemented at the domain adapter boundary; runtime command composition, automatic expiry/review scheduling and production authority source wiring remain. |
| BP26-AT-05 — Custody clock and reviews | Events use monotonic simulation ticks. BP37 canonical runtime world tick and pause state now drive the custody clock; elapsed time freezes during pause and resumes from the canonical clock. Focused custody tests passed in run 52189144251. | Partial. Canonical BP37 clock/pause integration is implemented; detention-authority extension and suspension decisions still need end-to-end runtime enforcement and criterion-level evidence. |
| BP26-AT-06 — Capacity and placement | Intake and transfer carry facility/cell references. | Partial. Placement snapshots validate capacity, staffing, accessibility, separation and unavailable state; live facility/cell occupancy and staffing data are not connected. |
| BP26-AT-07 — Risk and safeguarding | Welfare checks record COMPLETED/DECLINED with actor, tick and note. Structured safeguarding events/reviews persist with actor, basis, action and canonical tick. On canonical simulation tick advancement, overdue open reviews now append one immutable NPC-supervisor `SAFEGUARDING_ESCALATION` snapshot per due deadline; closed items do not escalate, and a new review moves the next deadline. Focused BP26 integration suite run 52281227204 passed 32/32 tests. | Partial. Automatic overdue escalation is persisted and visible; BP41 notification delivery, supervisor acknowledgement/action and end-to-end safeguarding follow-up remain. |
| BP26-AT-08 — Healthcare and welfare | Welfare-check events are persisted without creating medical records. | Partial. Healthcare concerns, referrals, emergency-response flags and outcome references now persist; downstream service execution remains. |
| BP26-AT-09 — Communication and access | Contact references and outcomes are stored without copying correspondence. | Partial. Visit/legal/interpreter/support arrangements and time-bounded authority references now persist; access execution and restriction lifecycle remain. |
| BP26-AT-10 — Property, incidents and movement | Facility/cell changes on acknowledged transfer; custody event history is append-only. | Partial. Personal-property and movement snapshots now persist; BP23 exhibits remain reference-only and incident/complaint/injury/force owner interfaces remain. |
| BP26-AT-11 — Release and transfer | Release requires authority; transfer completes only after receiving NPC acknowledgement; rejection returns to original facility/cell. A new BP26 justice adapter consumes only a BP28-recorded BAIL/RELEASE order matching the custody case and person; it rejects unrecorded, mismatched, wrong-type and future-dated orders. Five initial focused bridge tests passed in dedicated run 52279588803; the expanded eight-test bridge suite passed in run 52279831958; the adapter verifies matching case/person, BP28-issued BAIL/RELEASE event, order reference, and issue chronology. | Partial. BP28 bail/release order consumption is implemented at the domain adapter boundary; player command/runtime composition, hospital and court-attendance transfers, and BP29 corrections admission integration remain. |
| BP26-AT-12 — Handover, security and recovery | BP42 workflow and canonical-record grants validated in disposable PostgreSQL; BP38 restart restore passes. A physical PostgreSQL `pg_dump`/`pg_restore` into a fresh database preserved the BP26 custody episode and structured CLOCK snapshot, and the BP26 owner validator passed post-restore in run 52280525282. | Partial. BP42 migration 0017 is installed; physical BP26 backup/restore and owner validation now pass. Full BP39 checkpoint-manifest integration, shift handover and BP43 formal evidence remain. |

## Production installation boundary

BP26 global migration 0018 and BP42 migration 0016 are installed in production Neon and verified by guarded workflow run [52184271775](https://github.com/Joshuaogri/saltwater/actions/runs/52184271775). Production currently has global migration 18, BP42 migration 17, one custody episode contract, one BP26 namespace, 8 canonical-record grants, 19 BP26 gameplay/domain grants and zero custody records. BP42 migration 0017 adds the one structured custody-control grant; database size remains 157,810,688 bytes. Production installation is complete; no custody records were seeded. Full formal acceptance remains partial as shown above.


## Code reconciliation — 2026-12-28

A follow-up source audit compared the formal criteria with the live command path, canonical store, BP25 interfaces and the additional control-model module.

- The compact BP26 command path remains the implemented gameplay path: `runtime/player_interface.py` calls `bp26_custody_detention.py` and persists episodes through `bp26_custody_store.py`; production assembly injects that store from `runtime/application.py`.
- `runtime/bp26_custody_controls.py` contains the BP26 value objects and validators; `runtime/player_interface.py` now invokes them through the `custody control` command and `runtime/bp26_custody_detention.py` appends validated snapshots to the existing custody episode.
- The BP26 expansion workflow, [run 52186883246](https://github.com/Joshuaogri/saltwater/actions/runs/52186883246), passed 59/59 disposable tests, including live command progression and BP38 save/restore for structured control snapshots.
- `validate_owner_links` is now invoked by the live intake command when the production BP03 resolver is injected. Production assembly creates `PostgresBP03NPCPersonResolver` and passes its canonical existence callback into `PlayerCommandInterface`. Intake rejects unresolved BP03 people and mismatched/incomplete BP25 arrest/person/case links. Regression coverage was added; the corrected fixture is committed as `34d9fdc32622a7115301b6216762f2d1af3ecdc3`. The corresponding `Saltwater fast feedback` run 52187756353 is still pending and has zero jobs, so this integration is implemented but not yet counted as validated. The staged handover snapshot path is integrated and persisted, but the compact intake command still accepts directly. The authority, placement, safeguarding, healthcare, access, property and movement snapshots are now part of the BP38 custody episode payload.
- The custody clock helper accepts a pause boundary but is not yet bound to BP37's canonical clock/pause source. A helper-level pause test is not evidence of runtime pause enforcement.
- BP42 migrations 0016 and 0017 and BP38 episode persistence are installed and verified. BP39 recovery and BP43 criterion-level evidence are still not demonstrated for the expanded lifecycle.

**Reconciliation decision:** retain the original compact gameplay implementation and the new control models; do not create a second custody engine or repeat the already-installed migrations. The formal criteria remain **12/12 partial** because several owner integrations and operational lifecycles remain incomplete, despite the newly connected and tested control snapshots. The separate fast-feedback workflow also had a failure in its BP16 investigation job; its BP26 custody job passed, and this does not change the BP26 disposable result.


## Structured lifecycle-control expansion — 2026-12-28

The former standalone control models are now connected to the existing custody domain and player command path through `custody control`. Validated control snapshots are appended to the existing BP38 custody episode and restored from the canonical record payload. The new command is BP42-gated by the dedicated BP42 migration 0017. Handover state progression, booking-belief preservation, detention-authority identity and review progression, and placement identity are checked at the domain boundary.

**Verification:** guarded GitHub Actions run [52186883246](https://github.com/Joshuaogri/saltwater/actions/runs/52186883246) completed successfully. Its disposable PostgreSQL job passed **59/59 tests**, including the new player-command handover progression test and BP38 structured-control round-trip test. BP42 migration 0017 was applied and checksum-verified in the disposable database.

**Production Neon installation:** the same guarded run passed the explicit approval check, exact-target read-only preflight, migration apply and read-only postflight. Production target: project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, endpoint `ep-rough-shadow-bdexbsy3`, database `neondb`. Global migration remains 18; BP42 is now 17. Migration `bp42_bp26_custody_expansion_grant` checksum is `4f50739b7c500adb79508f9cc593fcc2d47eb9474baeed02552d9a66a8937cfa`. The new custody-control grant count is 1. No custody records were seeded. Database size remained **157,810,688 bytes**; measured migration growth was **0 bytes**.

The formal 12-criterion assessment remains partial. The command/store integration now persists structured control snapshots, but the implementation does not fabricate BP03 owner-backed person resolution, BP37 live clock/pause binding, authoritative live facility capacity, BP39 recovery proof or BP43 sign-off.


## BP03 intake-owner integration — 2026-12-28 follow-up

- `runtime/player_interface.py` now invokes `validate_owner_links` at custody intake whenever the production canonical BP03 person resolver is configured.
- `runtime/application.py` constructs `PostgresBP03NPCPersonResolver` from the existing database connection and injects a boolean resolver into the player command interface. No BP03 records are created or mutated by BP26.
- The focused regression test covers unresolved canonical person rejection, valid canonical person acceptance, and a mismatched BP25 arrest/person/case relationship. Its fixture correction is on `main` at `34d9fdc32622a7115301b6216762f2d1af3ecdc3`.
- GitHub Actions run [52187756353](https://github.com/Joshuaogri/saltwater/actions/runs/52187756353) is pending with zero jobs created. The BP42 focused verification run [52187756338](https://github.com/Joshuaogri/saltwater/actions/runs/52187756338) completed successfully; the BP25 disposable PostgreSQL restart/migration validation [52187756370](https://github.com/Joshuaogri/saltwater/actions/runs/52187756370) also completed successfully. Neither substitutes for the pending BP26/BP03 focused job.
- Read-only production Neon verification on 2026-12-28 confirms global migration 18, BP42 migration 17, BP37 migration 22 and BP39 migration 1 remain present with their recorded checksums. No new BP26 schema migration is required for the BP03 intake resolver integration.


## BP37 canonical custody-clock integration — 2026-12-28

- Custody intake now starts a `CustodyClock` snapshot at the exact canonical BP37 `RuntimeKernel` world tick that records accepted custody; the snapshot is appended to the existing BP38 custody episode.
- The player custody view computes elapsed simulation ticks from the canonical runtime tick, not wall-clock time or caller-supplied timestamps. The view reconstructs the transient pause boundary from the authoritative runtime lifecycle; BP37's world tick freezes while paused, so no elapsed custody simulation ticks accrue during pause.
- Player-supplied `CLOCK` snapshots are rejected; clock ownership remains with the runtime. No new database schema or migration is needed because BP38 already persists typed custody control snapshots.
- Focused regression tests cover automatic clock start, canonical tick advancement, pause freeze, resume progression, rejection of forged clock values, and restart using the restored BP37 world tick. GitHub Actions run [52189144251](https://github.com/Joshuaogri/saltwater/actions/runs/52189144251), job `fast-custody-detention`, passed; compile also passed.
- This closes the BP26-AT-05 runtime clock/pause integration gap at the command and persistence boundary. Formal overall acceptance remains partial until reviews/deadline enforcement and the other outstanding criteria are proven.


## Facility and cell source audit — 2026-12-28

A read-only production Neon audit checked the existing BP04 and BP09 owners before connecting placement enforcement:

- `sw_property.facility` and `sw_property.facility_service_operational_state` exist, but the production `sw_property.facility` table currently contains **0 rows**.
- BP09 `sw_police.resource_facility_profile`, `sw_police.resource_facility_use`, and `sw_police.resource_facility_readiness` exist, but each currently contains **0 rows**.
- BP09 facility-use records describe personnel/unit use of police facilities; they are not a detention-cell occupancy ledger. The BP04 facility register has no cell-level custody inventory. No detention-cell table or canonical cell registry was found in the production schema.
- Therefore BP26 must not infer cell capacity, occupancy, accessibility, separation, or staffing from generic police-facility capacity or unseeded property data. The current placement value-object validation remains helper-level evidence only. The next implementation step is a BP26-owned, BP38-persisted facility/cell profile and occupancy interface (or a formally approved upstream source contract), with disposable tests before any production install.
- This is a verified data-owner/inventory gap, not permission to seed invented production facilities or to repurpose BP09 personnel-use records.


## BP39 custody restore-owner validation — 2026-12-28

- Added `validate_bp26_checkpoint_records` in `runtime/bp26_custody_store.py`. It is a read-only BP26 owner gate for a BP39 checkpoint after the BP38 domain-record manifest has passed. It checks BP26 schema version, canonical typed custody reference, custody lifecycle, originating handover event, event-ID uniqueness, monotonic event chronology, actor attribution, and each persisted structured control snapshot (including custody-clock boundaries).
- Added a regression covering a persisted custody episode with its BP37 clock snapshot and a fail-closed result when the BP38 manifest gate is not passing.
- GitHub Actions run [52189622396](https://github.com/Joshuaogri/saltwater/actions/runs/52189622396), job `fast-custody-detention`, passed **24/24 tests**; compile passed. The overall fast-feedback run failed in a separate non-BP26 job; the BP26 focused job itself passed.
- This provides the BP26 domain-owner validation hook needed by BP39's `validate_checkpoint_with_domains` coordinator. A physical PostgreSQL backup/restore run with the BP26 owner gate is still required before BP26-AT-12 can be marked passed.
