# BP04-owned SQL migration stream

This directory contains 40 BP04-owned SQL migrations, recovered from the historical
global migration source at commit `777ad61ff589f2f9b25702c05934d281531dba91` plus the required business-lifecycle writer proposal.

## Renumbering and exclusions

- BP04 stream `0001–0027` maps to historical global migrations `0003–0029`.
- BP04 stream `0028–0034` maps to historical global migrations `0033–0039`.
- Historical `0030–0032` are deliberately excluded: they belong to BP33/BP34.
- No historical global migration ledger rows are copied, replayed, or adopted.

The SQL payloads are preserved from the historical source. Their BP04-local order is
contiguous and independent from `sw_ops.schema_migration`.

## Required prerequisites and application order

1. Apply global migrations `0001–0009`.
2. Apply BP02 domain migrations `0001–0002` and import the approved BP02 operational
   geography package.
3. Apply remaining global migrations through current `0011`, which installs BP03
   person/residence foundations.
4. Apply this BP04 stream using `scripts/migrate_bp04.py`.

Historical BP04 migration 0027 (new BP04 version 0025) validates references to
`sw_people.person`; therefore BP03 must exist before BP04. BP04 does not create or
own BP03 person identities. BP02 remains authoritative for canonical geography.

## Ledger and integrity

The 35th source migration extracts the controlled NPC Director business-event writer from historical proposal 0289. Migration 0036 installs explicit game-role grants: read access only for the two game roles, no direct table writes, and execute permission only for the approved business lifecycle writer. Future BP04 tables inherit read-only grants; future functions remain private unless explicitly granted. Migration 0037 adds a BP04-owned SECURITY DEFINER identity verifier for SW-UNS; `sw_names_owner` receives EXECUTE only, preserving BP04 row-lock authority without granting table or column access. The runner creates/uses the dedicated NOLOGIN `sw_property_owner` role in disposable validation and requires it to be pre-provisioned in production.

The runner stores BP04 checksums and per-migration schema fingerprints in
`sw_property.bp04_schema_migration`. The ledger is excluded from the 115-table
operational BP04 schema acceptance count. The global runner excludes `sw_property`
from its own schema fingerprint, preventing cross-domain drift attribution.

The runner is read-only by default. `--apply` is required to write, and production
database `neondb` additionally requires `--allow-production`. No production
migration or property import is performed by this repository recovery.


## Canonical police employer

BP04 migration `0039` owns the canonical organisation identity `SWPS-DEP-001` (Saltwater Police Service). BP33 may reference this employer when materialising police employment, but it does not insert or update BP04 organisation rows.


## BP11 interagency service registry

BP04 migration 0040 creates `sw_property.bp04_interagency_service_registry` under `sw_property_owner`. It is a configuration-only partner-service registry; it creates no agencies, partner services, capacity or availability records. BP11 and BP10 receive SELECT-only access for service readiness and interagency routing. BP04 remains the authoritative owner of the registry.
