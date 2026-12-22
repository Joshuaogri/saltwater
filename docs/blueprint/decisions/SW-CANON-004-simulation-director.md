# SW-CANON-004 — Shared Simulation Director

- **Status:** Approved architectural direction
- **Effective:** 2026-12-05
- **Project:** Saltwater
- **Scope:** All 44 canonical blueprints (BP-01–BP-44)
- **Change type:** Cross-blueprint runtime architecture; no production database change

## Decision

Saltwater will use one reusable Simulation Director as the central coordinator for routine NPC activity across all blueprints. Blueprint-owned services remain responsible for their own domain rules, authoritative records, permissions, and outcomes. They expose activity handlers to the shared Director rather than implementing independent scheduling and orchestration engines.

The user is the sole human player. Every other person represented in Saltwater is an NPC. Routine NPC activity must proceed without player submission, assignment, confirmation, or approval. The Director controls NPC activity execution; it does not take player-reserved decisions.

## Existing foundations to reuse

The Director MUST build on existing shared runtime foundations and MUST NOT introduce a second clock, scheduler, event queue, or duplicate event history:

- **BP-37 tick/runtime foundation:** the canonical simulation tick, running/paused state, player-presence rule, and tick-based schedules.
- **BP-35 event dispatch:** accepted event work, handler key/version, due tick, priority, prerequisites, idempotent intake, claims, attempts, retries and outcomes.
- **BP-01 / BP-44 canon and implementation controls:** stable identities, domain ownership, authority boundaries, test evidence and change control.

Existing BP-35 and BP-37 capabilities are foundations, not proof that a complete Director is already implemented. Their current limitations and missing integration must be tested before being treated as complete.

## Shared Director responsibilities

1. Read the committed simulation tick and runtime state; do not advance time independently.
2. Discover and claim due NPC activity work through the existing shared schedule/event-dispatch mechanisms.
3. Resolve eligible NPCs from authoritative domain records at the activity's effective tick. Never invent personnel, qualifications, availability, assignments, evidence, authority or outcomes.
4. Invoke the registered blueprint-owned handler using a versioned, typed activity contract.
5. Let the owning blueprint validate and commit its domain outcome atomically, including any required authority, eligibility, evidence, resource and policy rules.
6. Record completion, retryable failure or quarantine through the existing dispatch lifecycle. Preserve idempotency and causal links.
7. Continue routine NPC activity while the simulation is running and player-present. Respect pause, stop, recovery and player-session boundaries.
8. Surface consequential player decisions to the player instead of silently deciding them.

## Blueprint integration contract

Each blueprint that owns NPC activity supplies only:
- activity types and versioned handler contracts;
- due conditions and domain-specific scheduling inputs;
- authoritative NPC eligibility and selection rules;
- domain validation, state transitions and outcome writer;
- retryability and terminal-failure classification;
- concise acceptance tests for its Director integration.

The blueprint MUST NOT create a parallel Director, generic scheduler, generic event queue, duplicate NPC identity store, or duplicate authoritative activity ledger. The Director MUST NOT bypass a blueprint's domain writer or own domain facts that belong to that blueprint.

## Player agency and automation boundary

The Director automatically handles ordinary NPC work, including routine scheduling, staffing/participant selection, execution, follow-up and recording. Player approval is not a prerequisite for routine NPC administration.

The Director does not make decisions explicitly reserved to the player, impersonate the player, or silently decide consequential player choices. NPC decisions remain NPC decisions and are resolved under the owning blueprint's rules and delegated authority.

## Reliability and determinism

- Same committed state, tick, rules, random seed and player action produce the same outcome unless a documented nondeterministic input is recorded.
- Every accepted activity has a stable identity and idempotency key.
- A retried activity must not duplicate its domain outcome.
- Dependencies are explicit; cycles are rejected.
- An unavailable or ineligible NPC does not get fabricated into eligibility. The activity waits, retries, selects another eligible NPC under domain rules, or fails with a typed reason.
- Pausing freezes simulation progression and NPC activity; real-world elapsed time does not advance the world.
- Failed handlers cannot leave partially committed domain outcomes.

## Implementation sequence

1. Inventory the existing BP-35 and BP-37 runtime functions, handler registry, claim/recovery behaviour, and current workflow coverage. Reuse what exists.
2. Define the minimal shared Director coordinator and activity-handler contract on top of those foundations. Add only missing shared capabilities.
3. Prove one end-to-end NPC activity through schedule, dispatch, domain handler, atomic outcome, replay and pause/resume behaviour.
4. Connect each blueprint's existing NPC activity writers to the shared contract, in dependency order. Preserve successful implementations; do not recreate completed domain logic.
5. Add one focused integration test per blueprint and a compact shared Director regression suite. Run tests in disposable PostgreSQL only.
6. Reconcile evidence against the original BP-01–BP-44 criteria. Do not mark a blueprint complete merely because its handler is registered.

## Acceptance criteria

- One shared Director coordinates activities across multiple blueprint domains.
- There is exactly one canonical simulation clock, scheduling foundation and event-dispatch mechanism.
- Blueprint handlers remain the sole owners of domain validation and authoritative outcomes.
- Routine NPC activities run without player administration.
- Player-reserved decisions remain under player control.
- Eligibility, authority, deterministic replay, idempotency, failure handling and pause semantics are demonstrated by tests.
- No duplicate activity outcome or parallel scheduler/event ledger is created.
- All tests run against disposable environments; production Neon is unchanged unless separately authorised.

## Non-goals

This decision does not authorise production Neon writes, invent missing domain data or NPC qualifications, waive legal/policy/authority checks, collapse blueprint ownership, or claim the Director is implemented. It establishes the approved architecture and implementation direction only.

## Change control

This decision supplements the original BP-01–BP-44 specifications and BP-44 implementation standard. It does not merge blueprints or supersede domain requirements. Amendments require a new decision record and impact assessment.
