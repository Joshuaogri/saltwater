# BP19 NPC known-facts acceptance evidence 0001

**Blueprint:** BP19 — Interviews and Interrogations  
**Repository:** Joshuaogri/saltwater  
**Branch:** main  
**Verification commit:** `c28ec8e331032f661c08b01ad323353944464dc9`  
**Focused workflow:** [BP19 interviews and NPC knowledge focused verification](https://github.com/Joshuaogri/saltwater/actions/runs/52107638924)  
**Result:** PASS

## Implemented

- `runtime/bp19_npc_knowledge_context.py` projects only BP03 knowledge entries whose exact `information_ref` identifies a BP20 observation.
- Source records are resolved through the existing BP38 canonical record store as the NPC Director actor. BP38 applies BP42 record, source and field authorization before the payload is returned.
- The resolver accepts only `investigations/surveillance.operation` records and never discloses every observation in an operation merely because the NPC knows its root source reference.
- Observation tick must not exceed the interview tick. BP03 acquisition and recorded tick cutoffs are enforced by the existing BP03 reader.
- The default responder only answers when a meaningful question term matches a projected observation. It repeats the recorded description, certainty and limitation and cites the BP03-known source.
- If no matching known observation exists, the NPC records a source-free `NON_ANSWER`. No fake citation is created.
- The player interface passes the NPC's known-fact projection to the existing responder hook. Application composition supplies the BP03/BP38 context provider when the trusted NPC-to-person resolver and Director credential are configured.
- If those trusted identity or authorization dependencies are unavailable, the system fails closed and the NPC does not invent an answer.

## Source-owner scope

BP20 surveillance observations are the currently supported durable narrative source. BP21 intelligence and BP22 scene records are currently domain-level in-memory models; BP22 explicitly has no persistence adapter. They are not treated as queryable BP38 content by this release. BP17 participant/safeguarding records are not witness transcripts. Additional source owners can be added only when their durable owner-specific read contract exists.

## Focused acceptance

The workflow completed successfully:

1. Python compile check for BP19, BP20, BP36, player interface and application composition — PASS.
2. Existing BP19 interview record tests — PASS.
3. New BP19 NPC knowledge context tests — PASS.

Test coverage in the focused run: 31 existing BP19 interview tests plus 9 new NPC knowledge context tests (40 total).

The new tests cover exact known observation matching, non-disclosure of unrelated observations in the same record, future observation rejection, hidden-truth rejection, non-BP20 owner rejection, missing identity fail-closed behavior, conservative source-bound answers, source-free non-answers, player-interface prompt injection, and hidden-truth source-reference rejection.

## Persistence and production boundary

- BP03 person-knowledge migration 0005 is already installed in production Neon and was independently verified in the prior BP03 acceptance evidence.
- BP19 continues to use the existing BP38 canonical interview record store. No BP19-specific database migration is required.
- This implementation and its focused tests do not write to production Neon or advance the game world tick.
- No Vercel or Render operation was performed. Repository code is committed to `main`; deployment of the hosted runtime is a separate operation and remains subject to the existing deployment authorization rules.

## Status

**BP19 repository implementation: COMPLETE.**  
**BP19 focused verification: PASS.**  
**Production database schema dependency: INSTALLED (BP03 migration 0005 and shared BP38 store).**  
**Hosted runtime deployment: NOT PERFORMED.**
