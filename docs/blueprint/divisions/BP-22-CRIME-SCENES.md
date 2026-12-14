# BP-22 — Crime Scenes

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation status:** PARTIAL  
**Verification status:** FAST_FEEDBACK_PASSED — 40/40 jobs on `main`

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
- BP38/BP39 own durable storage. No Neon writes or migrations.

## Implementation

- Runtime: `runtime/bp22_crime_scenes.py`
- Focused tests: `tests/pkg001/test_bp22_crime_scenes.py` and BP22 player-command coverage in `tests/pkg001/test_player_interface.py` and `tests/pkg001/test_player_commands.py`.
- Player commands: `scene list/create/show/state/access/area/area-status/note/recovery`.
- Commands reuse `runtime/bp22_crime_scenes.py` through `runtime/player_interface.py`; scene records are currently in-session only and do not claim restart recovery.
- GitHub Actions fast-feedback run **48545226430** on commit `c2a66338aa944c9c0ad4ba72e687229cf1cbea0d` passed **40/40 jobs**, including `compile`, `fast-crime-scenes` and `fast-player-interface`.

Detailed scene geometry, safety assessments, complex multi-zone boundaries, contamination review, specialist search protocols, media integrity, BP42 integration, scene handover governance, durable BP38/BP39 storage and BP43 criterion-level evidence remain outstanding. BP22 remains PARTIAL; do not rebuild the working baseline.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
