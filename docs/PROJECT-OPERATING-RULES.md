# SW-OPERATING-001 — Feature Freeze and Mandatory Read-First Rule

**Status:** ACTIVE — mandatory project operating rule  
**Effective:** 2026-12-05  
**Authority:** Explicit user instruction  
**Repository:** `Joshuaogri/saltwater`, `main` only

## 1. Mandatory first read

**This document must be read before every Saltwater work session and before every task, edit, implementation, test change, audit, or database operation.** It is the first operational instruction, not optional background reading.

After reading this rule, read only the additional authoritative material needed for the task, in this order:

1. [Master Blueprint BP01–BP44](../SALTWATER-MASTER-BLUEPRINT.md) and [SW-CANON-003 restoration decision](SW-CANON-003-restore-44-blueprint-framework.md) for project canon and active ownership.
2. [BP01–BP44 Completion Dashboard](../BP-01-44-COMPLETION-DASHBOARD.md) and [Division Specification Register](../DIVISION-SPECIFICATION-REGISTER.md) for current evidence and status.
3. The exact owning BP specification under `docs/blueprint/divisions/`.
4. Existing implementation, migrations/proposals, tests, prior decisions, and latest relevant workflow evidence before changing anything.

Do not rely on conversation summaries, old plans, stale dashboard snapshots, or assumptions instead of reading the current files on `main`. Check the latest repository state before each change.

## 2. Feature expansion is frozen

**Do not expand the feature set.** Until the user explicitly lifts this freeze, do not introduce new gameplay features, optional capabilities, new subsystems, new standalone blueprints, speculative enhancements, or additional scope.

Permitted work is limited to:
- fixing a demonstrated defect in existing approved scope;
- completing an already approved and unfinished requirement;
- connecting existing components where the approved design already requires the integration;
- correcting tests, fixtures, CI, dependency order, or acceptance evidence;
- auditing and reconciling existing requirements, implementation and test results;
- documenting verified status and removing genuine duplication without deleting useful history or working functionality.

A task is not permission to expand scope. If a proposed change is an enhancement rather than necessary completion or correction, do not implement it.

## 3. Preserve completed work; no duplication

Before changing a component, inspect its current implementation, tests, migrations, decisions and latest passing evidence. Reuse it. Do not rebuild, rename, replace, or create a parallel implementation merely to make progress appear larger.

Use one shared Simulation Director and the existing canonical runtime, clock, scheduler, event engine and domain handlers. Do not create competing automation engines, clocks, schedulers, queues, ledgers, or sources of truth.

Keep original BP01–BP44 as the active canonical structure. Historical BP01–BP15 consolidated materials are supplementary evidence only and do not replace original BP specifications or acceptance catalogues.

## 4. Player and NPC boundary

Saltwater is a single-player fictional simulation. The user is the only human player. Every other person and role in the simulated world is an NPC/game entity. NPCs perform routine work autonomously through the approved shared Simulation Director. Do not add routine NPC approval, submission, assignment, or administration steps for the player. Preserve decisions that genuinely belong to the player.

## 5. Delivery and database boundaries

- Work directly on GitHub `main`; do not create implementation branches or pull requests.
- Keep feedback and tests as fast as practical without weakening meaningful acceptance.
- Do not claim a test, blueprint, integration, or deployment is complete without current reproducible evidence.
- Disposable PostgreSQL validation is not production deployment.
- Do not write to production Neon unless the user explicitly approves the specific operation after receiving its measured upload/import size in MB.
- Report blockers plainly; fix the exact demonstrated issue rather than expanding scope.

## 5A. Vercel and cost-protection boundary

**Vercel is disabled for routine Saltwater development by default. The user must explicitly authorize each specific Vercel operation before it is performed.** This rule applies to all project work, agents, integrations, scripts and workflows, not only to manual dashboard actions.

Without that specific authorization, do not:
- start, trigger, retry, or request a Vercel build;
- create, deploy, redeploy, promote, or roll back a Vercel deployment;
- change Vercel project settings or deployment configuration;
- enable paid usage, accept a paid upgrade, change plans, or incur a charge through Vercel;
- use Vercel operations as a routine way to test, verify, or debug a change.

Before asking for authorization, explain the exact operation, why it is necessary, and any known usage, rate-limit, or cost implications. Check the available usage/limit information first where possible. Never accept an upgrade or enable paid usage on the user's behalf. If a rate limit or usage limit is reached, stop; do not repeatedly retry. Wait for the applicable reset or propose a no-cost alternative.

Prefer existing working infrastructure and GitHub-based source checks or GitHub Actions when appropriate. These alternatives are not permission to trigger unnecessary workflows or consume paid CI minutes: inspect existing results first, use the smallest relevant check, and avoid duplicate runs. Do not rebuild or redeploy merely to confirm a change when source-level or existing test evidence is sufficient.

This restriction does not authorize any Neon write. The separate production Neon approval and measured-size rule in this document remains in force. No platform, connector, API, CI service, or external provider may be used to bypass the user's cost-protection requirement.

## 5B. Mandatory GitHub-to-Neon schema and migration parity

**Every schema or migration change made in Saltwater GitHub must be reflected in the corresponding Neon database branch.** GitHub `main` is the versioned source of truth for migration files; Neon is the live database state. A schema change is not complete merely because its SQL file, application code, or disposable test has been committed.

For every schema/migration change:
- The only permitted Neon target for Saltwater is project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb`. Do not inspect, connect to, create, use, or write to any other Neon branch for Saltwater.
- Apply the ordered, versioned migration to that exact production target using the repository's established migration mechanism. Verify project ID, branch ID and database name from the live connection before any write. Use a direct (non-pooled) Neon connection for migrations.
- Disposable PostgreSQL may be used for automated tests; it is not a Neon branch and must not be used as a reason to create or use another Neon branch.
- Verify the resulting schema and migration-history record in that same Neon branch, and run the relevant checks. Record the migration version, target branch, outcome and evidence.
- Keep migration files, schema expectations and Neon migration history in agreement. Detect and resolve missing, unapplied, out-of-order, duplicated or drifted migrations before declaring parity.
- No Saltwater runtime, staging, validation or development Neon branches are permitted. Schema validation before production uses disposable PostgreSQL only.
- **Production safety remains unchanged:** do not apply a production Neon migration or schema write without the user's explicit approval for that specific operation and a measured upload/import size in MB first. Read-only inspection and disposable/validation-branch testing do not authorize a production write.
- Never silently skip a required Neon application because a GitHub commit or CI test passed. If a migration cannot safely be applied, report the exact blocker and leave the task open.
- The GitHub Actions workflow `.github/workflows/neon-production-migration-preflight.yml` is the mandatory read-only parity alarm. It runs on migration/manifest/runner changes to `main` and once daily. It must fail visibly if the production ledger is absent, any migration is pending or out of order, checksums/manifests differ, or the live schema fingerprint drifts. A green result means verified parity; a red result is an alarm, not permission to write.
- Automatic production application is the intended steady state only after the foundation DDL contract and migration release are approved. The workflow must continue to use `scripts/fresh_migrate.py`, the exact Neon target guard, measured artifact/database sizes, migration ledger and schema fingerprint. Never replace these controls with direct SQL or a generic deployment action. Until the foundation hold is closed, keep the workflow read-only and alarm on the existing gap.

This is a standing rule for all Saltwater work, including BP03 and every later blueprint. It does not authorize gameplay activation, population import, or any other production data write.

## 6. Completion standard

A blueprint is complete only when its original active specification has been reconciled to implemented behaviour and reproducible acceptance evidence. A passing focused test, green workflow, code presence, or historical consolidated test does not by itself complete an entire blueprint.

**Default instruction:** read first, preserve what works, fix or finish only what is already approved, prove it, and stop. No feature expansion without explicit user instruction.

## 5C. Fresh production database baseline

The user directed a fresh database design rather than restoration of the removed historical migration system. The current clean design authority is [Saltwater Production Database Architecture v1](database/SALTWATER-PRODUCTION-DATABASE-ARCHITECTURE-V1.md). Do not restore the deleted legacy SQL migrations or proposal files as the new schema baseline. New migrations start at version `0001` with new checksums and a new migration ledger. Historical files may be consulted only as non-authoritative evidence of old behaviour; they are not migration inputs.

The fresh design does not itself authorise production writes. Before the first production migration or any later production seed/import, report the exact artifact/import size and measured current database size in MB, then obtain the required explicit approval for that specific write. A schema migration must never insert gameplay population, geography or business data.
