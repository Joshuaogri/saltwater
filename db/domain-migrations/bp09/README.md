# BP09 resource management and crime-occurrence persistence

> **Recovery update — 2026-12-25:** The historical completed package has been recovered verbatim into `historical-source-archive/`. The historical SQL remains archival reference only; the fresh-schema migration chain is still to be recreated separately. See the archive README and the fresh-schema plan below.


## Current repository and Neon audit — 2026-12-22

BP09 is **not production-complete**. There is no BP09 owner migration runner,
no numbered BP09 owner migration, and no BP09 owner-ledger table in Neon.
The current production database has no `sw_crime` schema, no crime occurrence
tables, no resource model/asset/allocation tables, and no unit resource
readiness projection.

The repository contains working Python-side components and tests for:
- deterministic crime-occurrence generation with concealed truth and
  time-bounded fact disclosure;
- a trusted adapter that maps generated people and locations to canonical
  BP03/BP02 identities;
- a trusted persistence service that expects the atomic
  `sw_crime.create_occurrence(jsonb)` writer;
- officer-authorised, field-redacted resource-readiness and inventory reads.

These runtime components are not backed by installed BP09 persistence
contracts in Neon. The current database also has no `sw_incident` schema,
which is an upstream BP12 dependency used by the occurrence-writer acceptance
suite. BP09 must not create or own BP12 incident records to work around this.

The old asset-reservation workflow references the removed
`db/proposals/0169_bp09_asset_reservation_lifecycle.sql` path. That file is
not present on `main`; the repository's fast-feedback sentinel explicitly
marks that proposal chain as retired. It is not evidence of a current BP09
release and must not be replayed.

## Required implementation order

1. Reconcile BP12's canonical incident identity and writer contract.
2. Create the BP09-owned migration runner, ledger, owner role and disposable
   fixture. Keep concealed truth and NPC knowledge inaccessible to game roles.
3. Install the occurrence, occurrence-fact, hidden-truth, fact-knowledge and
   player-projection records, plus atomic `create_occurrence(jsonb)` and
   tick-bounded `player_facts(text,bigint)` readers.
4. Add BP09 resource catalogue, requirement, asset, allocation and readiness
   contracts consumed by the existing resource service and BP08 readiness.
5. Integrate vehicle/resource lifecycle and dispatch readiness only after the
   BP09 owner contracts are installed and tested.
6. Run the complete BP09 disposable acceptance suite, then perform a read-only
   production preflight. No production import, seed or migration is implied by
   this plan.

No BP09 production objects or records were created during this audit.
