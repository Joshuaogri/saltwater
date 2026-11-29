# BP05 coordinated reorganisation — implementation contract

**Date:** 2026-11-29  
**Branch:** `main`  
**Status:** Implementation contract; proposals 0062/0069 and migrations 0068/0069 implement the first atomic ownership, hierarchy and reporting-link reorganisation slice. Full BP05 reorganisation and downstream reader cutover remain PARTIAL.

## Purpose

BP05 must support one atomic organisational reorganisation affecting multiple components and the linked establishment. A reorganisation must preserve the old structure for historical reads while moving the authorised posts, position definitions and functional responsibilities to their new owners at one committed simulation tick.

The existing `apply_organisation_component_change` writer remains intentionally single-component and retains its dependency safeguards. The separate coordinated writer now handles declared ownership, parent-version and reporting-link moves atomically; the single-component writer's restrictions remain in force and are not bypassed.

## Source-schema finding

The current schema stores `position_definition.component_id` and `authorised_post.component_id` directly on their identity rows. The current functional coverage table is append-only and has effective tick columns, but its support-component rows are attached to a coverage version. The existing component and reporting relationship histories are effective-dated. There is no complete effective-dated assignment history for positions and posts.

Consequently, updating the direct component columns would rewrite the apparent owner of historical positions and posts. Creating new position/post identities for every move would instead break stable identifiers and downstream BP06/BP07/BP08 references. Neither approach is acceptable.

## Required persistence model

Implement additive, append-only ownership history without changing stable position, post or personnel identifiers:

1. **Position ownership history** — one immutable assignment record per position and effective interval, with source reorganisation ID, source event, actor, authority and reason.
2. **Post ownership history** — the same for each authorised post. Position-definition ownership and individual authorised-post ownership are independent dimensions because position definitions are reusable catalogue entries. A post may be assigned to a different component from its position definition; both identities and all downstream personnel/unit links remain stable.
3. **Functional coverage history** — retain the existing immutable coverage versions and create a coordinated replacement version whenever accountable owner, operational performer, supervisor or support-component ownership changes. Close the previous version at the boundary without updating/deleting immutable history; if the existing schema cannot express this, add a supersession/termination ledger and resolve coverage through a tick-aware view.
4. **Reorganisation batch and item ledger** — an immutable batch record plus ordered component, position, post, reporting-link and function-coverage transfer items. Implemented through `organisation_reorganisation` and `organisation_reorganisation_item`; all items share one effective tick and one source event.
5. **Stable identity and history views** — provide tick-aware views for position owner and post owner, and update runtime readers to consume those views instead of treating the direct component columns as temporal truth.

The direct component columns remain the baseline/creation attributes for compatibility until all runtime readers have migrated. They must not be rewritten as a shortcut.

## Atomic command contract

The future controlled writer must:

- accept one complete, canonical reorganisation manifest and idempotency key;
- lock the runtime singleton and the organisation-wide structural advisory lock;
- require running state, player presence and exact equality with the committed world tick;
- lock all affected components and linked establishment rows in deterministic identifier order;
- validate the complete before/after graph before writing any item;
- reject duplicate IDs, missing items, stale source versions, overlapping ownership intervals, hierarchy cycles, orphaned posts/positions, and broken reporting/function coverage;
- validate all authority references against the authoritative BP30 governance decision/record interface, not arbitrary non-empty text;
- preserve active personnel appointments, BP06 career history, BP08 unit memberships, cases, assignments, resources and historical event provenance;
- write the batch, all ownership/coverage/reporting history, and one canonical simulation event in one transaction;
- rely on transaction rollback so any failed item leaves no partial batch;
- enforce command-role-only execution with SECURITY DEFINER and a fixed search path; direct table writes remain revoked;
- replay idempotently only when the full canonical request payload matches.

## Required read and integration work

Before enabling transfers, inventory every runtime/database reader of `position_definition.component_id` and `authorised_post.component_id`. Migrate relevant BP05, BP06, BP07, BP08 and BP09 reads to tick-aware ownership resolution. BP42 must expose purpose- and scope-filtered read APIs rather than broad table access.

## Acceptance matrix

Disposable PostgreSQL acceptance must cover:

- a multi-component move with multiple positions and posts;
- transfer of accountable, performing, supervising and support function roles;
- a complete reporting-graph reparent with no cycles;
- historical reads immediately before, at and after the effective tick;
- stable position, post, personnel and appointment identifiers;
- preservation of occupied posts and personnel/unit assignments;
- stale manifest/version, omitted dependency, duplicate item and invalid BP30 authority rejection;
- overlapping transfer and concurrent writer serialization;
- paused, player-absent and future-tick rejection;
- full rollback after an injected failure late in the manifest;
- idempotent identical replay and conflicting replay rejection;
- BP05/BP06/BP07/BP08/BP09/BP30/BP35/BP37/BP42/BP44 integration.

## Completion rule

Do not mark coordinated reorganisation complete when only batch tables or a manifest validator exist. Completion requires the controlled writer, temporal ownership readers, governance validation, security boundary and the full acceptance matrix to pass. Until then BP05 remains **PARTIAL**, and the existing single-component restrictions remain active.


## BP05 — immutable functional-coverage supersession and temporal reads (2026-11-29)

Proposal `0060` and migration `0066` add an append-only supersession ledger for police functional-coverage versions. A replacement must be the next version of the same function and begin at the exact supersession tick; an earlier coverage version remains unchanged for historical reads. Tick-aware resolver functions return the version and its linked support-component rows that apply at a requested tick, and a current-tick view follows the BP37 runtime clock. Direct ledger writes remain unavailable to both game roles; read-only temporal resolver access is granted. A disposable positive-path acceptance verifies the old version immediately before the boundary, the replacement at/after the boundary, support rows following the selected immutable version, and access controls. This is a history/read-model foundation only: the coordinated reorganisation command does not yet write these rows, BP30 governance authority validation is not implemented, and BP05 remains PARTIAL. Production Neon remains unchanged; migration 0066 is source-only.

**Verification:** focused BP05 disposable workflow [run 46288264079](https://github.com/Joshuaogri/saltwater/actions/runs/46288264079) passed. Source commits: proposal `250e8bd473b3f376b6acf0fb662b2e005d99c410`, migration `4c9bb04d14e46c227e47380410d37cd065934da0`, acceptance `baee1ac71635ca3577d83b655d285e51d388cd5c`, workflow `ab58c8cc726fd589823ec5785c976fd224a79b57`.


## BP30 authority records — BP05 governance-validation interface (2026-11-29)

Added proposal `0061` and migration `0067` as a narrow BP30 governance-record foundation consumed by the BP05 coordinated reorganisation writer. The additive `sw_governance` schema defines immutable authority grants, append-only grant suspension/reactivation/revocation events, immutable governance decisions, and a command-role-only `decision_authorises` resolver. Validation binds the approving actor, decision class/action, exact scope, effective tick, expiry and grant recipient/action/scope; suspended and revoked grants fail closed. Grant transitions advance effective time, and revocation is terminal. The disposable acceptance uses synthetic test-only grant/decision records and checks valid approval, wrong actor/action, pre-effective use, suspension, reactivation, revocation, terminal revocation and role boundaries. No fictional Saltwater authority grants or decisions have been seeded.

This is an authority-record/resolver foundation, not a complete BP30 governance runtime or a completed BP05 reorganisation writer. BP30 controlled record-creation workflows, initial canonically sourced grant setup, BP05 now consumes the resolver in its coordinated writer; complete BP30 controlled record-creation workflows, initial canonically sourced grant setup, downstream reader migration and cross-blueprint acceptance remain. BP05 remains **PARTIAL**. Production Neon remains unchanged; migration 0067 is source-only.

**Verification:** focused BP05 disposable workflow [run 46288854072](https://github.com/Joshuaogri/saltwater/actions/runs/46288854072) passed. Source commits: proposal `269d0fdd39cd4a3a3fee9a2a4671eac41b3986dc`, migration `b07a2ef5a43867072e0abe263854cc422ba5fbb5`, acceptance `e56e436bfaec6c4147d4b0c6369a6c67e2fa2d97`.


## Ownership semantics correction — catalogue positions versus authorised posts (2026-11-29)

A review of the BP05 establishment seed exposes an important distinction that the original contract stated too rigidly. A `position_definition` is a reusable role/position catalogue entry; the same position identity can support authorised posts in multiple components. For example, the unit-supervisor and patrol position definitions are reused by posts across multiple operational units. Therefore, the position catalogue's baseline `component_id` must not be treated as the owner of every post created from that position, and a blanket rule requiring every post's resolved component to equal its position's resolved component would reject valid baseline arrangements.

The coordinated writer must treat these as two separate ownership dimensions:

1. **Position-definition ownership** — the organisational component responsible for the reusable position definition. Transfer only when that catalogue responsibility itself changes.
2. **Authorised-post ownership** — the component to which an individual establishment slot is assigned. Each post may be transferred independently while preserving its stable `post_id`, `position_id`, slot, status, occupancy history and downstream personnel/unit links.

A post transfer must continue to reference its existing position definition and satisfy the position's type, substantive-rank range and other eligibility constraints. It must not require the position definition to move with it. Conversely, if a position definition is transferred, existing posts do not silently move; each required post transfer must be explicitly listed in the manifest. The writer must reject omitted or duplicate post items only where the declared change scope requires them, and must validate the final post distribution against the reusable position definition.

This correction supersedes the earlier blanket sentence in the post-ownership requirement that a post cannot be assigned to a component different from its position's resolved owner. It is a prerequisite to implementing the writer against the actual 500-post establishment rather than a simplified one-position/one-component model.

## Implemented writer slice — proposal 0062 / migration 0068 (2026-11-29)

The first atomic writer is now implemented as `sw_police.apply_coordinated_organisation_reorganisation(...)`. Its current manifest supports three item collections:

- `positions`: position catalogue ownership transfers (`position_id`, `from_component_id`, `to_component_id`).
- `posts`: individual authorised-post ownership transfers (`post_id`, `from_component_id`, `to_component_id`).
- `functions`: functional coverage replacements (`prior_coverage_id`, `replacement_coverage_id`, `accountable_owner_component_id`, `operational_performer_component_id`, `supervisor_component_id`).

The root manifest also carries explicit `open_cases_preserved`, `assignments_preserved`, `resources_preserved` and `historical_records_preserved` boolean confirmations. The writer checks active destination components, expected current owners, unique item identities, a current BP30 decision for `organisation_reorganisation` over `police_service / SWPS-DEP-001`, running/player-present runtime and exact committed tick. It creates one structure version and canonical structure-change event, an immutable reorganisation header with SHA-256 manifest digest, position/post transfer rows and replacement function-coverage versions with cloned support rows plus supersession rows. These writes are atomic. Direct DML remains revoked; only the command role can execute the writer.

The disposable positive-path acceptance checks a combined position/post/function reorganisation, actor-authority rejection without partial writes, historical resolution before and at the effective tick, support-row cloning, idempotent replay, conflicting replay rejection, manifest hash presence and role boundaries. The full focused BP05 workflow [46290206076](https://github.com/Joshuaogri/saltwater/actions/runs/46290206076) passed all 23 steps, including the complete BP07 retirement positive path.

**Not yet implemented by this writer:** component parent/reporting-graph reorganisation, transfer of post-to-post position-reporting links, explicit case/assignment/resource dependency manifests beyond preservation attestations, comprehensive concurrent-writer and injected late-failure rollback tests, and downstream BP06/BP08/BP42 tick-aware reader integration. These are still completion blockers; BP05 remains PARTIAL. Production Neon was not changed.

## Implemented coordinated hierarchy/reporting slice — proposal 0069 / migration 0069 (2026-11-29)

The existing `sw_police.apply_coordinated_organisation_reorganisation(...)` writer is extended with three additional manifest arrays:

- `component_parents`: `{component_id, from_parent_component_id, to_parent_component_id}`. The writer checks the expected parent and active destination, protects the root, validates the complete proposed parent graph for cycles, and appends a new immutable `organisation_component_version` in the shared structure version.
- `reporting_relationships`: `{prior_relationship_id, replacement_relationship_id, from_component_id, to_component_id, relationship_type, relationship_scope}`. The prior component relationship is ended through `reporting_relationship_termination`; a new provenance-bearing relationship supersedes it.
- `post_reporting_relationships`: `{prior_relationship_id, replacement_relationship_id, subordinate_post_id, supervisor_post_id, relationship_type, relationship_scope}`. The prior post-to-post relationship is ended through `position_reporting_relationship_termination`; a new relationship preserves the subordinate and supervisor post identities exactly as declared.

An ordered append-only `organisation_reorganisation_item` ledger now records position owner, authorised-post owner, function coverage, component parent, component reporting and post reporting items. `position_reporting_at_tick(p_tick)` resolves post-reporting links historically and filters terminated links. The one writer transaction still supplies the BP30 authority check, running/player-present guard, exact committed tick, structure version, canonical event, manifest digest and idempotency check. A failure in any graph/reporting write rolls back the earlier ownership/function writes.

**Acceptance passed:** [BP05 disposable PostgreSQL workflow 46291419962](https://github.com/Joshuaogri/saltwater/actions/runs/46291419962) completed successfully. The acceptance combined a position transfer, authorised-post transfer, function-coverage replacement, component reparent, explicit component reporting-link replacement and post-to-post reporting-link replacement. It checked historical reads before and at the boundary, ordered item-ledger completeness, termination/replacement records, BP30 actor rejection, rejection of an authorised reparenting cycle without a partial batch, idempotent replay, conflicting replay rejection and writer role boundaries. Existing BP05 suites and the BP07 NPC retirement positive path also passed in the same workflow.

**Remaining gaps:** acceptance does not yet prove multiple simultaneous component-parent moves, every possible hierarchy/reporting cycle and dependency rejection, explicit omitted/duplicate relationship negative paths, injected late-failure rollback or concurrent writer serialization. Downstream BP06/BP08/BP42 readers have not yet all been audited and migrated from baseline `component_id` fields to tick-aware resolvers. These remain completion blockers; BP05 remains PARTIAL and production Neon remains unchanged.


## Downstream reader integration progress — 2026-11-29

BP08 reader cutover is implemented in proposal/migration 0070: unit establishment, unit staffing readiness, career-post membership creation and the PostgreSQL NPC dispatch workforce reader now resolve authorised-post ownership at the relevant BP37 tick through `authorised_post_component_owner_at`. The NPC workforce reader also filters membership and appointment intervals at the committed tick. Acceptance verifies the live transfer in the same transaction as the BP05 coordinated-reorganisation fixture and separately verifies baseline reconciliation across the 31-unit/480-post establishment. BP06 personnel-supervision readers and BP42 purpose/scope-filtered read APIs remain outstanding, as do complete dependency reconciliation, multi-change concurrency tests and injected late-failure rollback tests. The coordinated-reorganisation contract remains open; BP05 remains PARTIAL.


## BP06 downstream personnel-reader integration — 2026-11-29

BP06 integration is implemented in proposal/migration 0071. `personnel_supervision_links_at_tick(p_tick)` resolves individual person-to-person supervision links on their effective intervals. `personnel_reporting_at_tick(p_tick)` combines BP05's historical post-reporting resolver with BP07 career-post occupancy and BP06 primary service intervals to return the people occupying each side of a structural reporting relationship. These are separate read models: a recruit-supervisor authorisation is not silently inferred from a structural post hierarchy, and structural reporting is not copied into or used to rewrite the individual supervision ledger. Current-tick views are provided, and read-function execution is limited to the game command/read-only roles.

Acceptance is included in BP05 disposable architecture workflow [46294096845](https://github.com/Joshuaogri/saltwater/actions/runs/46294096845), which passed all 25 steps; Python regression [46294091789](https://github.com/Joshuaogri/saltwater/actions/runs/46294091789) passed all 50 steps. BP42 purpose/scope-filtered read APIs remain the next downstream integration. Full dependency reconciliation, multi-change concurrency and injected late-failure rollback acceptance remain open. BP05 remains PARTIAL.


## BP42 purpose/resource-scoped grant reader progress — 2026-11-29

The first BP42 downstream read-boundary slice is implemented in migration 0072. A decision-scoped PostgreSQL function accepts a persisted session ID plus action, resource, purpose and security timestamp; it derives principal and role assignments from the session and returns only matching active grants. It enforces exact purpose, exact or trailing-prefix resource scope, principal and principal-kind constraints, role assignments, active policy/session and revocation windows. The runtime provider no longer loads the entire grant catalogue. PUBLIC/read-only function execution is revoked; only the game command role may execute the function; direct game-role table reads remain unavailable. The runtime retains explicit-deny precedence and defensive matching.

BP05 disposable architecture workflow [46294897511](https://github.com/Joshuaogri/saltwater/actions/runs/46294897511) passed all 26 steps; full Python regression [46294805306](https://github.com/Joshuaogri/saltwater/actions/runs/46294805306) passed all 50 steps. This does not complete BP42's wider redaction, search, cache, export, media, notification or hidden-truth controls. BP05 remains PARTIAL pending those wider access interfaces and the remaining coordinated graph acceptance work.
