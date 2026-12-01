# BP06–BP08 disposable runner plan — 2026-12-01

## Scope and safety

This plan concerns only `.github/workflows/pkg001-disposable-postgres.yml`, whose PostgreSQL service is a disposable CI database. It does not authorize or perform a production Neon write. BP01–BP04 remain frozen; BP05 remains protected.

## Confirmed current workflow

The existing PKG-001 workflow provisions PostgreSQL 16, uses the isolated database `saltwater_test`, applies the BP06–BP08 schema proposals/migrations, and currently invokes the broad personnel/career/unit acceptance scripts plus three BP06 tests. The current workflow does not invoke the focused BP06/BP07 assets listed below.

No separate workflow file was found for these focused test assets in `.github/workflows`. Repository presence is therefore not execution evidence.

## Focused tests not currently invoked by PKG-001

| Asset | Required fixture / state | Safe sequencing notes |
|---|---|---|
| `bp06_npc_personnel_career_acceptance.sql` | Runtime at bootstrap/initial tick; creates its own test records inside a transaction and rolls back | Can be isolated, but run only after all referenced schema objects, ranks, posts and event types exist |
| `bp06_temporal_personnel_reporting_acceptance.sql` | BP05/BP07 temporal reporting readers and populated relevant reporting links | Run after BP05/BP07 migrations and any fixture-producing test it expects |
| `bp07_npc_post_concurrency_setup.sql` | Runtime and at least two vacant Patrol Officer posts; creates `sw_test.bp07_npc_post_concurrency_fixture` and advances runtime | Must run once, immediately before the dependent concurrency/lifecycle sequence |
| `bp07_npc_post_concurrency_acceptance.sh` | Setup fixture and multiple independent PostgreSQL sessions | Shell script is specifically a concurrency test; invoke with bash and preserve parallel-session behavior |
| `bp07_npc_post_vacate_acceptance.sql` | Concurrency fixture and retry appointment produced by concurrency script | Must follow concurrency test |
| `bp07_npc_post_transfer_acceptance.sql` | Same fixture; explicitly consumes post-vacating result and competing appointment | Must follow vacate; it advances the simulation tick |
| `bp07_npc_rank_transition_acceptance.sql` | Same fixture and retry NPC's still-open substantive rank | Must be run before the vacate script closes that retry NPC's appointment only if fixture preconditions are confirmed; rank test uses fixture effective tick and advances runtime |
| `bp07_effective_unit_supervisory_readiness_acceptance.sql` | Current unit memberships and current tick | Run after transfer; asserts the one-member Patrol/Traffic state resulting from transfer |
| `bp07_retirement_contract_acceptance.sql` | BP07 retirement writer, BP37 temporal configuration registry, CAREER_ENDED event type | Schema/contract test; can run after migrations without the NPC concurrency fixture |
| `bp07_retirement_positive_path_acceptance.sql` | Disposable BP05/BP06/BP07/BP37 structures; creates a large retirement/successor fixture and truncates its dedicated fixture table | Run in a fresh disposable DB or in a dedicated isolated job; do not mix its tick-zero setup with the mutable NPC concurrency sequence |

## Critical ordering correction

The test files are not an unordered list. The observed code establishes these constraints:
- Setup must precede concurrency, vacate, transfer, rank and readiness.
- Vacate must precede transfer.
- Transfer must precede readiness.
- The rank-transition test operates on the retry NPC recorded in the fixture and expects the fixture's effective tick. Because vacate advances the global tick and closes that NPC's post, its exact position in the sequence must be resolved by an end-to-end run or a corrected isolated fixture. Do not infer a safe order from filenames.
- The retirement positive-path script sets the runtime to tick zero and constructs its own test world. It must not be run after a prior suite has advanced the same runtime unless a fresh database/job is used.
- The concurrency script launches independent sessions; converting it into a single transaction or serial SQL block would invalidate the concurrency assertion.

## Recommended implementation

Use two separate disposable jobs, both using the existing PostgreSQL 16 service pattern and the same pinned schema setup:
1. **BP06 focused job:** run the personnel career acceptance and temporal reporting acceptance in a deterministic order, with an explicit assertion that the DB is disposable and the expected schema is present.
2. **BP07 mutable NPC lifecycle job:** apply the required schema once, then run fixture setup and a verified sequence for concurrency, rank transition, vacate, transfer and readiness. If a clean sequence cannot satisfy the tick and appointment preconditions, split rank transition into its own fresh disposable job with its own fixture.
3. **BP07 retirement job:** use a fresh disposable database for retirement contract and positive-path acceptance. The positive-path test owns tick-zero runtime setup.

The current PKG-001 workflow is already long and stateful. Avoid appending tests that reset the clock or mutate shared fixtures to its tail. A separate job is safer and makes failures attributable.

## Acceptance policy

Until a workflow step exists and a successful run is tied to the tested commit SHA:
- mark the focused test as present but not CI-executed;
- do not mark its canonical acceptance IDs passed;
- do not retire overlapping scenarios;
- do not count a test merely because a prior unrelated workflow passed.

No test was removed, rewritten or run by this documentation change.
