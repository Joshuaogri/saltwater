# BP20 Surveillance — Acceptance Evidence 0001

**Blueprint:** BP-20 — Surveillance  
**Branch:** `main`  
**Status:** COMPLETE  
**Production schema:** Installed on Saltwater Neon `production`  
**Scope:** Fictional, text-first surveillance records only. No audio/video capture, automated identity recognition, hidden-truth access, guilt scoring, or background collection.

## Implementation

- `runtime/bp20_surveillance.py` owns operations, source registration/status, lifecycle, attributed observations, exact source links, source-linked derivatives and bounded coverage statements.
- `runtime/player_interface.py` exposes the surveillance commands and applies BP42 operation, source and field permissions. Mutations require active play and use the simulation clock; reads do not advance it.
- `runtime/application.py` composes `PostgresSurveillanceStore(bp38_records)` into the production player application. BP20 uses the BP38 canonical record store; no separate BP20 data table is required.
- BP20 records are owner-domain `investigations`, type `surveillance.operation`, schema version 1, and typed reference namespace `bp20`.
- Source and observation limitations remain explicit. No observation or unavailable coverage is never treated as proof of absence. Derivatives retain exact observation IDs and do not replace originals.

## Formal acceptance — 9/9 PASS

| Criterion | Evidence and result |
|---|---|
| BP20-AT-01 Operation authority | Operation creation requires purpose, scope, existing case/investigation references and a fictional authority reference. Persisted player commands require BP42 read grants for all three linked references. Unit and player-interface tests pass. |
| BP20-AT-02 Source registration | Unique source ID, type, owner, availability, limitations and effective period are retained; out-of-period and unavailable-source observations are rejected. Unit tests and PostgreSQL restore test pass. |
| BP20-AT-03 Operation lifecycle | Planned, authorised, active, paused, completed and cancelled transitions are validated and attributed; invalid transitions are rejected. Unit tests and PostgreSQL lifecycle restore test pass. |
| BP20-AT-04 Observation provenance | Observation retains source, observer, tick, context/location, method, certainty and limitation. Unit tests and PostgreSQL lifecycle restore test pass. |
| BP20-AT-05 Collection limits | Coverage distinguishes unavailable sources, no observations and limited observations; no-coverage/no-observation never implies absence. Unit and player-interface tests pass. |
| BP20-AT-06 Derivative integrity | Derivatives require existing unique observation IDs and preserve original observations. Unit and PostgreSQL lifecycle restore tests pass. |
| BP20-AT-07 Owner boundaries | BP20 stores references to other owners' records; it does not create BP18 suspects, BP21 assessments or BP23 exhibits. External links are reference-only. Unit and cross-blueprint BP16 specialist tests pass. |
| BP20-AT-08 Permissions and time | Persisted reads, writes, source access and field projection are BP42-gated; mutations require active play and use the simulation tick. Player-interface and BP42 projection tests pass. |
| BP20-AT-09 Persistence and evidence | Full operation/source/observation/derivative lifecycle survives a new PostgreSQL store instance; corrections create append-only BP38 versions; denied access fails closed. Disposable PostgreSQL tests pass. Production Neon contract and owner namespace are independently verified. |

## Automated verification

- BP20 domain suite: **19 tests passed**, fast-surveillance job in [GitHub Actions run 52109847862](https://github.com/Joshuaogri/saltwater/actions/runs/52109847862), job `fast-surveillance`.
- Player-interface/regression suite: **86 tests passed**, including nine BP20-specific permission, command, restore and source-read tests; job `fast-player-interface` in [run 52109847862](https://github.com/Joshuaogri/saltwater/actions/runs/52109847862).
- Disposable PostgreSQL/BP38 integration: **24 tests passed**, including both BP20 persistence tests and the full BP20 lifecycle/observation/derivative restore test; [run 52109847837](https://github.com/Joshuaogri/saltwater/actions/runs/52109847837).
- Runtime compilation passed in run 52109847862.
- The aggregate fast-feedback workflow had one unrelated existing BP19 player-application factory regression failure; the BP20 domain, player-interface and PostgreSQL jobs all passed. That unrelated failure is not represented as a BP20 pass.

## Production Neon verification (read-only)

Target: project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb`.

- `sw_core.schema_migration`: version **7**, `bp20_surveillance_record_contract`.
- Installed checksum: `68275fff9d4c4911aeff682f6890080d7d51b72fa5cd5682cd5839270ccd1597`.
- `sw_core.record_schema_contract`: `investigations.surveillance.operation`, schema version 1, owning blueprint `BP-20`.
- `sw_core.record_reference_namespace_contract`: namespace `bp20`, owning blueprint `BP-20`, unresolved typed references allowed for the operation's stable BP20 ID.
- `sw_core.blueprint_owner_registry`: `BP-20` → owner namespace `bp20`.
- Current BP20 production records: **0**. No test or sample records were inserted.
- Production world tick: **0**. No production time or gameplay state was advanced.

No additional Neon migration was necessary: BP20 migration 0007 and its BP38 persistence dependency were already installed. No Vercel, Render or Cloudflare deployment was performed; this evidence establishes repository implementation and Neon schema installation, not a hosted-runtime deployment.
