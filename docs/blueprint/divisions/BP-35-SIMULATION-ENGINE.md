# BP-35 — Simulation Engine

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED COMPACT SCOPE  
**Implementation:** EXISTING CORE REUSED AND INTEGRATED  
**Status:** COMPLETE — existing compact engine reused and verified
**Automated verification:** PASSED — runtime kernel, event engine and Simulation Director suites, plus compile, in GitHub Actions run `48558259529`
**Production Neon verification (2026-12-28):** BP35 owner migrations 0001–0009 (9/9), event-work relations and the four registered event-work functions are installed. Read-only migration-checksum and owner-grant verification passed in run `52340807059`.

## Simple operating model

BP35 is the game's engine. It controls when approved work runs, in what order, and whether it must wait, retry or stop. It does not invent outcomes or take ownership of another blueprint's records.

The existing runtime kernel, event engine, tick scheduler and single shared Simulation Director are reused. No duplicate clock, NPC director, event queue or domain record system is created.

## What BP35 does

1. **Run / pause:** start, pause, resume, stop and safely halt the simulation.
2. **Freeze time:** no player presence or paused game means no world tick, NPC action or scheduled activity.
3. **Process events:** accept registered event types, enforce owner/version contracts, stable ordering and idempotency.
4. **Respect causality:** child work waits for required parent events to complete.
5. **Handle failures:** retry eligible failures within a limit; quarantine exhausted or invalid work without exposing private error details.
6. **Coordinate NPCs:** the one Simulation Director runs bounded scheduled work and event work. NPCs remain NPCs; the player remains the only human player.

## Ownership

- BP14 owns crime generation and hidden truth; BP35 only coordinates due execution.
- BP12 and all other domain blueprints own their records and business rules.
- BP37 owns canonical time and recurring schedule semantics; BP35 consumes that clock.
- BP38/BP39 own authoritative records, persistence and recovery.
- BP40/BP41 own player-facing presentation and notifications.
- BP42 owns permissions; BP43 owns cross-domain test governance.
- The NPC Director is one shared coordinator, not a separate director per blueprint.

## Safety and game rules

- No offline progression. Wall-clock time never advances the fictional world.
- The Director never advances time; only the canonical BP37 clock does.
- No domain result is fabricated because a task is due or an NPC is idle.
- The engine does not control the player's officer, solve cases, or disclose hidden truth.
- Event handlers receive stable idempotency keys and return safe outcome references.
- Ordering is deterministic by due tick, priority and stable event ID.
- Failed work is retried only within its configured attempt limit; exhausted work is quarantined.
- All runtime records remain text-first and auditable.
- BP35's existing owner migration chain is installed in production Neon. The engine reuses the existing event queue, shared Simulation Director and BP37 clock; no second queue, clock or director is created.

## Existing implementation reused

- `runtime/kernel.py`: lifecycle, player-presence gate, canonical tick checks and event causality.
- `runtime/event_engine.py`: registered event contracts, deterministic dispatch, idempotency, prerequisites, retries and quarantine.
- `runtime/scheduling.py`: recurring tick-based schedules.
- `runtime/simulation_director.py`: one bounded coordinator for event and schedule work.
- `tests/pkg001/test_runtime_kernel.py`, `test_event_engine.py`, `test_simulation_director.py`: focused executable acceptance coverage.

## Compact acceptance gate

- Runtime cannot start before bootstrap is closed and the player is present.
- Paused, absent, recovering or halted runtime cannot advance world activity.
- Duplicate idempotency keys cannot create duplicate work.
- Event owner, handler and schema versions must match registered contracts.
- Work is ordered deterministically and causal prerequisites must complete first.
- A successful handler must return a safe outcome reference.
- Failures retry only to the configured limit, then quarantine.
- Concurrent claims cannot execute the same work twice.
- One Director cycle runs bounded schedule and event work without advancing time.
- No domain handler is allowed to expose hidden case truth.

**Completion boundary:** this compact runtime engine is the executable BP35 baseline. Extended AI narrative generation, detailed citywide fidelity simulation, load testing and complete BP43 cross-domain scenario coverage remain later integration work; they are not required to duplicate or redesign the engine core.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

## Focused completion evidence

The existing runtime kernel, event engine, scheduler and single Simulation Director were retained without rebuilding or adding a second coordinator. The independent focused workflow passed compilation and:

- `tests.pkg001.test_runtime_kernel`
- `tests.pkg001.test_event_engine`
- `tests.pkg001.test_simulation_director`

GitHub Actions run `48558259529` verifies the compact runtime baseline. Production owner-ledger checksums, event-work relations and owner grants were independently verified read-only in run `52340807059`. Expanded AI narrative simulation and citywide fidelity/load testing remain outside this compact scope.
