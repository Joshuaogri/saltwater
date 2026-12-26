# BP03 person knowledge boundary acceptance

**Original disposable acceptance:** 2026-11-27  
**Production installation:** 2026-12-26 21:24 UTC  
**Blueprint:** BP03 — Population and Individual Simulation  
**Latest disposable verification:** [BP03 person detail and knowledge verification, run 52010647942](https://github.com/Joshuaogri/saltwater/actions/runs/52010647942)  
**Result:** PASS  
**PostgreSQL:** Disposable PostgreSQL 16.16  
**Main commit checked out by successful verification:** `98513edfbc6e2387364ed65c6682e3a19fc24b33`

## Implemented

- A person can acquire a sourced knowledge item linked to a canonical simulation event.
- Each item records the recipient, optional source person, information reference, knowledge kind (observed, received or inferred), acquisition tick, recorded tick, confidence, source, actor and reason.
- A person cannot acquire knowledge before the referenced source event occurs or after the current simulation tick.
- Knowledge is recorded as a reference to an information item/event, not a copy of hidden global truth.
- Knowledge history is append-only; corrections or later acquisitions require new sourced records.
- The summary projection reports item count and latest acquisition tick.
- Command execution is restricted to the game command role; read access is through the game read-only role.

## Acceptance exercised

- Create distinct canonical recipient and source people.
- Reference the source person's canonical creation event.
- Record a received knowledge item with source person, acquisition tick and confidence.
- Replay the same source reference and verify no duplicate.
- Verify all provenance and epistemic fields are retained.
- Verify the summary projection reconciles.
- Attempt to mutate a knowledge item and verify rejection.
- Entire fixture transaction rolled back; no persistent game population was created.

## Scope boundary

This is a knowledge-provenance boundary, not a complete NPC reasoning or dialogue engine. It does not itself determine whether an observation is true, infer guilt, or grant player access to private knowledge. BP-21, BP-35 and BP-42 retain their respective intelligence, event-execution and permission responsibilities.

## Production Neon installation

- BP03 migration `0005_bp03_person_knowledge_boundary` is installed on the canonical production `neondb` branch and recorded as BP03 ledger version 5.
- Stored SHA-256: `e6d2e064d6e7f1245d88a42d687be9b56ec5919dce2201493a9ee9ba378fe087` (matches the current `main` migration file).
- Installed objects: `sw_people.person_knowledge_item`, `sw_people.person_knowledge_summary`, and `sw_people.record_person_knowledge(...)` owned by `sw_people_owner`; the `PERSON_KNOWLEDGE_ACQUIRED` event type is registered.
- Access verified: `sw_game_command` can execute the writer but cannot insert directly; `sw_game_readonly` can read but cannot execute the writer.
- Production knowledge rows: 0. No fixture people, test knowledge, or other test data were inserted.
- Canonical world tick remained 0.
- Database size changed from 157,294,592 to 157,401,088 bytes (+106,496 bytes, approximately 0.106 MB).

BP19's actual NPC dialogue responder/provider is still a separate outstanding runtime integration; this migration supplies the canonical per-person knowledge boundary, not dialogue generation.
