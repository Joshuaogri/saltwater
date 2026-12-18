# BP03 clean population schema — 2026-12-18

## Decision

BP03 residence storage is being isolated in a dedicated `sw_bp03` PostgreSQL schema. It uses the existing canonical Saltwater person, population qualification, simulation-event, SW-UNS name-registry and BP02 geography services. It does not replay or modify the legacy `sw_ops.schema_migration` history, and it does not replace or drop any existing production table.

## Workspaces

- Repository: `Joshuaogri/saltwater`
- Working branch: `bp03-clean-schema`
- Neon project: `misty-breeze-20463094`
- Isolated validation branch: `br-bitter-voice-bd4u05e4` (`bp03-clean-schema-validation-20261218`)
- Parent: production branch `br-still-cloud-bdvaw8u4`

All DDL and test writes described here were applied only to the isolated Neon validation branch. Production was not changed.

## New schema

Migration source: `db/bp03/001_clean_population_schema.sql`

The independently versioned `sw_bp03` namespace contains:

- `schema_migration` — BP03-local schema version record.
- `person_residence` — current and ended residence assignments linked to canonical people and active BP02 addresses.
- `person_residence_history` — append-only event history.
- `set_person_residence(...)` — validates the person, living state, active BP02 address and provenance; performs idempotent assignment/replay; updates the canonical usual-resident qualification.
- `end_person_residence(...)` — ends the current assignment and removes the usual-resident qualification.
- An immutable-history trigger and least-privilege grants for the existing game command/read-only roles.

The new schema deliberately does not create a second person identity system, a second population counter, household membership, or gameplay simulation mechanics.

## Importer adaptation

`runtime/bp03_resident_importer.py` now reads residence rows from `sw_bp03.person_residence` and calls `sw_bp03.set_person_residence`. The canonical person creation and SW-UNS name reservation still use the existing authoritative services.

## Validation performed on the isolated branch

- Schema DDL applied successfully as one transaction.
- BP03-local migration version 1 recorded.
- Command role can use the schema and execute the assignment function.
- Read-only role can select residence records.
- One canonical test person created.
- One active BP02 residence assigned.
- Exact residence replay returned the same residence ID (1); no duplicate residence was created.
- Population counter moved to 1 when the person became a usual resident.
- Residence end succeeded; current residences returned to 0, history retained both events, and population counter returned to 0.
- Attempted update of residence history was rejected by the append-only trigger.
- Test branch runtime was moved from stopped to ready solely to permit simulation-event writes; production runtime was not touched.

## Still outstanding

This is a successful schema and one-person integration proof, not the completed BP03 import.

1. Run importer preflight against the new schema and confirm its remaining dependencies.
2. Validate the exact 9,000-row identity/allocation crosswalk against active BP02 address and parcel identities.
3. Run the complete 9,000-person import and exact replay on this isolated branch.
4. Verify exactly 9,000 canonical people, usual residents, current residences and linked active name reservations; population counter must be 9,000.
5. Run tampered replay, conflicting source reference, rollback and partial-import rejection tests.
6. Prepare a production forward-only installation plan and report exact source transfer size before any production operation.

No production schema changes, resident imports, or gameplay changes have been made.


## Subsequent active-runtime discovery — 2026-12-18

A separate read-only audit identified the actual running world branch as Neon branch `saltwater-game-runtime` (`br-small-frog-bdu9xqr9`), not the default `production` branch used as the parent of this prototype.

The active game-runtime branch already contains:

- 9,003 canonical people in total.
- Exactly 9,000 BP03 civilian seed people.
- Exactly 9,000 usual residents.
- Exactly 9,000 current permanent residence assignments.
- Exactly 9,000 distinct residents with current residences linked to active BP02 addresses.
- Exactly 9,000 active canonical SW-UNS name reservations for those seeded people.
- Population counter 9,003, including three other canonical people.
- Running runtime, player present, world tick 56.

The active runtime also has `sw_people.person_residence`, `sw_people.person_residence_history`, `sw_people.set_person_residence` and `sw_people.end_person_residence` installed and populated. Migration versions 0050 and 0117 are not recorded in its main migration ledger, despite the 0050 residence objects and records being present.

**Deployment decision:** this clean-schema prototype is not the production path and must not be merged or deployed. Re-importing 9,000 people or creating a parallel residence store would risk duplication. Preserve the active runtime schema and data; continue with read-only migration provenance and ledger reconciliation there. No changes were made to the active runtime branch.
