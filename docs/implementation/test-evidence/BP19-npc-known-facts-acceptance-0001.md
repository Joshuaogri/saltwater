# BP19 NPC known-facts acceptance evidence 0001

**Blueprint:** BP19 — Interviews and Interrogations  
**Repository:** Joshuaogri/saltwater  
**Branch:** main  
**Verification commit:** `568d279e65fb615a5abef97e3d0e003539202777`  
**Focused workflow:** [BP19 interviews and NPC knowledge focused verification](https://github.com/Joshuaogri/saltwater/actions/runs/52108792213)  
**Result:** PASS

## Implemented

- `runtime/bp19_npc_knowledge_context.py` projects only BP03 knowledge entries whose exact `information_ref` identifies a BP20 observation.
- Source records are resolved through the existing BP38 canonical record store as the NPC Director actor. BP38 applies BP42 record, source and field authorization before the payload is returned.
- The resolver accepts only `investigations/surveillance.operation` records and never discloses every observation in an operation merely because the NPC knows its root source reference.
- Observation tick must not exceed the interview tick. BP03 acquisition and recorded tick cutoffs are enforced by the existing BP03 reader.
- The default responder only answers when a meaningful question term matches a projected observation. It repeats the recorded description, certainty and limitation and cites the BP03-known source.
- If no matching known observation exists, the NPC records a source-free `NON_ANSWER`. No fake citation is created.
- The player interface passes the NPC's known-fact projection to the existing responder hook. Application composition supplies the BP03/BP38 context provider when the trusted NPC-to-person resolver and Director credential are configured.
- If the canonical NPC identity cannot be resolved or BP42 denies the read, the system fails closed and the NPC does not invent an answer.

## Source-owner scope

BP20 surveillance observations are the currently supported durable narrative source. BP21 intelligence and BP22 scene records are currently domain-level in-memory models; BP22 explicitly has no persistence adapter. They are not treated as queryable BP38 content by this release. BP17 participant/safeguarding records are not witness transcripts. Additional source owners can be added only when their durable owner-specific read contract exists.

## Focused acceptance

The workflow completed successfully:

1. Python compile check for BP19, BP20, BP36, player interface and application composition — PASS.
2. Existing BP19 interview record tests — PASS.
3. New BP19 NPC knowledge context and player-interface integration tests — PASS.\n4. BP42 Director policy/audit and Simulation Director regression tests — PASS (51 tests).

Test coverage in the focused run: 31 existing BP19 interview tests, 10 NPC knowledge/player-interface tests, 28 BP42 game-access tests and 23 Simulation Director tests (92 total).

The new tests cover exact known observation matching, non-disclosure of unrelated observations in the same record, future observation rejection, hidden-truth rejection, non-BP20 owner rejection, missing identity fail-closed behavior, conservative source-bound answers, source-free non-answers, player-interface prompt injection, hidden-truth source-reference rejection, and canonical NPC identity resolution that excludes the player binding.

## Persistence and production boundary

- BP03 person-knowledge migration 0005 is already installed in production Neon and was independently verified in the prior BP03 acceptance evidence.
- BP19 continues to use the existing BP38 canonical interview record store. No BP19-specific database migration is required.
- A read-only production Neon check found 0 BP03 person-knowledge rows, 0 BP20/BP21/BP22/BP24 source events, and world_tick 0. This is consistent with the current design-stage world; no NPC facts were fabricated or seeded.
- BP03 migration 0005 supplies the durable append-only writer, but source-owning event flows must call that writer when an NPC actually acquires information. BP19 only consumes that owner-approved knowledge; it does not invent or seed facts.
- This implementation and its focused tests did not write to production Neon or advance the game world tick.
- No Vercel or Render operation was performed. Repository code is committed to `main`; deployment of the hosted runtime is a separate operation and remains subject to the existing deployment authorization rules.

## Status

**BP19 repository implementation: COMPLETE.**  
**BP19 focused verification: PASS.**  
**Production database schema dependency: INSTALLED (BP03 migration 0005 and shared BP38 store).**  
**Hosted runtime deployment: NOT PERFORMED.**


## BP19-AT-01 through BP19-AT-12 coverage

| Acceptance criterion | Current implementation/test evidence |
|---|---|
| BP19-AT-01 — Interview identity | Stable session IDs, existing case/participant references, unique participant validation; `test_interview_references_case_and_participants`, `test_unique_participants_and_purpose_required`. |
| BP19-AT-02 — Simple lifecycle | Create/start/pause/resume/complete transitions and invalid chronology; lifecycle and pause/resume tests in `test_bp19_interviews.py`. |
| BP19-AT-03 — Participants and roles | Registered-speaker enforcement and role recording; `test_unregistered_speaker_rejected`, `test_participant_role_is_recorded_for_registered_person`. |
| BP19-AT-04 — Exact dialogue | Speaker, exact wording, type, order and non-answer representation; `test_turn_sequence_preserves_exact_words_and_speaker`, `test_non_answer_is_explicit_not_inferred`. |
| BP19-AT-05 — NPC replies | Exact BP03-known BP20 observation resolution, tick cutoff, BP42-protected BP38 read, question matching and source-free non-answer; all tests in `test_bp19_npc_knowledge_context.py`. |
| BP19-AT-06 — Hidden-truth boundary | BP14 information and hidden-truth source references are rejected by both resolver and interview turn rules; hidden-truth tests in both focused suites. |
| BP19-AT-07 — Neutral outcomes | Non-answers do not create guilt or credibility scores; `test_non_answer_never_creates_guilt_or_credibility_score`. |
| BP19-AT-08 — Player control | Responder receives the player's exact question and only returns a matching known observation; non-matching questions produce a non-answer. |
| BP19-AT-09 — Derivatives | Transcript/summary/translation derivatives retain source-turn links; derivative and translation tests in `test_bp19_interviews.py`. |
| BP19-AT-10 — Corrections and disputes | Corrections and disputes append history without rewriting originals; correction and dispute tests in `test_bp19_interviews.py`. |
| BP19-AT-11 — Save and restore | BP38 interview records round-trip across store instances and preserve update history; BP38 store tests in `test_bp19_interviews.py`. |
| BP19-AT-12 — Test evidence | Focused GitHub Actions workflow passed 92 tests and compile checks on verification commit `568d279e65fb615a5abef97e3d0e003539202777`. |

The test catalogue retains older procedural traceability, but those out-of-scope requirements are not separate deliverables under the simplified fictional gameplay scope.
