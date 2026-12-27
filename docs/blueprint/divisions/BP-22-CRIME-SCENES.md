# BP-22 — Crime Scenes

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation status:** COMPLETE — durable BP38 integration, BP39 checkpoint/recovery integration, BP42 permissions and production Neon installation verified  
**Verification status:** 9/9 formal criteria PASS. Disposable PostgreSQL acceptance, BP39 checkpoint capture/validation/recovery, BP22 owner validation, BP42 permission acceptance and production Neon postflight all passed

## Simple game model

BP22 manages fictional examination locations. The user is the only human player; the NPC Director controls all NPC officers and scene staff.

1. Create a scene with a canonical BP04 location reference, optional BP12 incident/BP15 case references, purpose and fictional authority reference.
2. Progress the scene through a simple lifecycle: proposed, designated, assessed, controlled, examination, suspended, released, reopened, closed or cancelled.
3. Record scene entry/exit events, including role, purpose, zone and uncertainty. Unknown or reconstructed access remains explicitly uncertain; the system never invents a complete access log.
4. Add search areas and track progress as completed, partial, inaccessible or deferred. Incomplete coverage must retain its limitations.
5. Add text notes with source references, certainty and limitations.
6. Link recovery requests to BP23 by reference. BP23 owns exhibit registration and custody.

## Ownership and boundaries

- BP02/BP04 own canonical geography and property records. BP22 stores location references only.
- BP12 owns incidents; BP15 owns cases; BP16 owns investigative strategy; BP20 owns surveillance records.
- BP22 owns scene status, access log, scene notes and search-area progress.
- BP23 owns exhibits, recovery acceptance and continuity after transfer. BP24 owns forensic examinations.
- No automatic crime finding, suspect identification, guilt inference or hidden-truth access.
- No media, audio, video, bodycam or binary storage. Text-first records only.
- Fictional authority references are game mechanics, not real-world legal advice or process.
- No technical real-world search or covert-entry instructions; this is a lightweight simulation record system.
- BP38 owns append-only durable record storage; BP39 owns checkpoint/recovery and restore governance. BP22 uses BP38 snapshots and never writes its own tables.
- Production Neon installation is complete: global migration v14 registers the BP22 record contract, BP39 owner migration v1 provides checkpoint/recovery manifests, and BP42 owner migration v12 installs 63 BP22 player/record permissions. The production postflight verified all three ledgers and the BP22 contract.

## Implementation

- Domain rules: `runtime/bp22_crime_scenes.py`
- Durable adapter: `runtime/bp22_crime_scene_store.py` over `PostgresRecordStore` in BP38.
- Application wiring: `runtime/application.py` injects the durable scene store into the player command interface.
- Record contract: global migration `0014_bp22_crime_scene_record_contract.sql`; BP42 permission migration `0012_bp42_bp22_crime_scene_player_grants.sql`.
- Focused tests: `tests/pkg001/test_bp22_crime_scenes.py`, `test_bp22_crime_scene_store.py`, `test_bp22_player_interface.py`, and `test_bp22_postgres_integration.py`.
- Player commands: `scene list/create/show/state/access/area/area-status/boundary/boundary-status/hazard/hazard-status/search/handover/note/recovery/recovery-detail`.
- The BP38 adapter stores complete versioned scene snapshots, restores them after interface restart, and preserves corrections as append-only record versions. The domain rules remain database-free.
- BP42 gates scene commands and the narrow BP38 record create/find/list/read/correct operations. Source, person, access-point and authority references remain owner-controlled.

The implementation now covers the compact scene lifecycle, versioned uncertain boundaries, access log, hazard/contamination controls, search-area progress and search activity, source-linked notes, BP23 recovery context and scene handover events. All 9 formal BP22 criteria are PASS, including BP22-AT-09. The BP22 owner validator was exercised against a real PostgreSQL checkpoint manifest and append-only canonical record/version chain; BP39 checkpoint/recovery and BP42 permissions are installed in production Neon. Production checkpoint `1a6662b9-13ab-4748-9ebb-15202a14669c` passed BP22 owner validation. The overall BP39 checkpoint separately reports the BP04 business-minimum gate as failed because `sw_property.business` currently has zero rows; this is a cross-blueprint BP04 registry issue, not a BP22 scene-record validation failure. See the [BP22 criterion evidence register](../../implementation/BP22-criterion-evidence-register-2026-12-27.md).


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
