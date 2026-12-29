# Live Neon Status — Uncapped Population Policy

**Checked:** 2026-12-29  
**Purpose:** Read-only verification of the live production database after adopting SW-CANON-003.  
**Policy:** No population admission cap of any kind.  
**Repository source:** `Joshuaogri/saltwater`, `main`  
**Production target inspected:** Saltwater Neon project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb`.

## 1. Production inspection result

The production database still has the former 10,000-person ceiling. The read-only inspection found:

- `sw_core.schema_migration` latest recorded global migration version: **27**. Global migrations 0028 and 0029 are not recorded as installed.
- `sw_people.bp03_schema_migration` latest BP03-specific ledger version: **5**.
- `sw_people.population_counter` still has constraint `population_counter_living_included_check`:
  `CHECK ((living_included >= 0) AND (living_included <= 10000))`.
- `sw_people.population_state` still has trigger `population_cap_guard`, calling `enforce_population_cap`.
- No `sw_core.world_config` table was present in the inspected production schema; therefore the SW_CORE compatibility migration 0029 has no `world_config` row/column to change on this snapshot.

**Conclusion:** The source repository and disposable acceptance now implement uncapped population admission, but live production Neon is not yet uncapped. A valid person admission above 10,000 may still be rejected by the production database until BP03 migration 0028 is installed.

## 2. Source and disposable verification

The current source migrations are:

- `db/migrations/0028_bp03_uncapped_population.sql`: drops the legacy BP03 counter ceiling constraint and old trigger/function; installs nonnegative-only population-counter integrity.
- `db/migrations/0029_sw_core_uncapped_population_configuration.sql`: retires a legacy nullable world-configuration population-limit field where that legacy table/column exists.

Disposable PostgreSQL acceptance passed in [run 52546270697](https://github.com/Joshuaogri/saltwater/actions/runs/52546270697), commit `34963e68e73e4dcf8854f6242138429511e56d98`. It applied the fresh schema and both migrations, then passed:
- 1,000 canonical record/audit-event volume;
- BP06 active police appointment and principal/person identity checks;
- resident admission above 10,000;
- active police-service population accounting at 10,001;
- rollback to the reconciled 10,000 baseline;
- two simultaneous valid resident admissions above 10,000, with both transactions committing and reconciling.

The repository-wide policy audit passed in [run 52547587057](https://github.com/Joshuaogri/saltwater/actions/runs/52547587057): 2,245 tracked text files scanned, zero active code-enforcement findings, zero unqualified document cap claims, all migration-chain checks passed.

## 3. Production restriction and remaining step

No SQL write, migration, seed, import, or configuration change was made during this inspection. The BP43 specification explicitly prohibits production Neon writes. SW-CANON-003 authorises implementation and disposable testing, not production installation.

To make the live game uncapped, the remaining operation is a reviewed production preflight followed by the approved application/recording of BP03 migration 0028, with post-migration verification that:
- the old counter check is absent;
- `population_cap_guard` and `enforce_population_cap` are absent;
- the nonnegative-only counter guard is present;
- admissions above 10,000 succeed and reconcile.

**Production installation is pending separate explicit user authorization.** No production write is implied by this status record.
