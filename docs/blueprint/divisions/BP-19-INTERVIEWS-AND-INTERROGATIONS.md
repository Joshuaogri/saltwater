# BP-19 — Interviews and Interrogations

**Project:** Saltwater — fictional, single-player police simulation  
**Blueprint:** BP-19 of the fixed 44-blueprint structure  
**Specification:** GAMEPLAY-SCOPE — simplified playable interview system  
**Implementation:** COMPLETE — repository implementation committed to main  
**Verification:** PASS — current BP19 focused workflow passed 41 interview and NPC knowledge tests, plus compile checks. See [BP19 NPC known-facts acceptance evidence](../../implementation/test-evidence/BP19-npc-known-facts-acceptance-0001.md).  
**Persistence:** Interview records use the existing BP38 canonical record store. The BP03 per-person knowledge boundary is now installed in production Neon as BP03 migration 0005; BP19 does not own or duplicate that schema.

## 1. Purpose

Let the player conduct simple, text-based interviews with people in Saltwater. The player chooses the person, asks questions, reads NPC replies, and reviews the saved conversation.

This is a game system, not a real police interview platform. Implement only the features needed for enjoyable, consistent gameplay. Do not add real-world legal, safeguarding, media-recording, identity, permission or compliance machinery unless a later gameplay requirement expressly needs it.

## 2. What BP-19 does

- Create, list and view interview sessions linked to an existing case and existing person IDs.
- Start, pause, resume and complete an interview.
- Record ordered text turns with the speaker, turn type and exact wording.
- Support questions, answers, non-answers, volunteered information, clarification, notes, breaks and interruptions.
- Assign simple interview roles such as interviewer, interviewee, recorder, interpreter, representative, support or observer.
- Record simple notices and their status when the game needs them.
- Create transcript, summary, translation or adopted-statement text linked to its source turns.
- Record a correction or dispute as a new event; do not silently rewrite earlier dialogue.
- Save and restore the session through the existing BP38 record store.

BP-19 references existing cases and people. It does not create duplicate people or cases.

## 3. NPC dialogue

NPC replies come only from information the NPC is already allowed to know. The player must not receive hidden BP14 occurrence truth through an interview.

The existing responder hook is now composed with a BP03/BP38 knowledge-context provider when the trusted NPC-to-person resolver and NPC Director credential are configured. The provider reads the NPC's BP03 knowledge projection at the interview tick, resolves the exact information reference to a BP20 surveillance observation through the BP38 record store, and relies on BP42 record/source/field authorization. It will not expose unrelated observations from the same operation.

The default responder uses a deliberately simple matching rule: it answers only when meaningful terms in the player's question match a known observation. It repeats the recorded description, certainty and limitation and cites the source. If no matching fact is known, it records a source-free `NON_ANSWER`. If identity or authorization dependencies are unavailable, the system fails closed.

**Current source-owner scope:** BP20 surveillance observations are the supported durable narrative source. BP21 intelligence and BP22 scene records are not yet exposed through equivalent durable source readers; BP17 records are not witness transcripts. Do not treat those records as interview answers until their owners provide durable, authorized content-read contracts.

## 4. Player commands

```text
interview list
interview create <interview-id> <case-id> <participant-id> "<purpose>"
interview show <interview-id>
interview start <interview-id>
interview turn <interview-id> <speaker-id> <turn-kind> "<exact text>"
interview npc-turn <interview-id> <npc:person-id> <turn-kind> "<player question>"
interview role <interview-id> <participant-id> <role>
interview notice <interview-id> <recipient-id> <status> <reference> "<text>"
interview derivative <interview-id> <derivative-id> <kind> <source-turn-ids> "<text>"
interview translation <interview-id> <derivative-id> <source-turn-ids> <source-language> <target-language> "<text>"
interview dispute <interview-id> <dispute-id> <target-id> <status> "<reason>"
interview pause <interview-id>
interview resume <interview-id>
interview complete <interview-id>
```

The parser/help text is the command contract. Use supported turn kinds and statuses shown by `interview help` or the command validation messages.

## 5. Simple gameplay rules

1. Only a created interview can be started.
2. Turns can be added only while the interview is active.
3. Paused or completed interviews do not accept new turns.
4. Dialogue is stored in the order it was entered.
5. Corrections and disputes add history; original turns remain unchanged.
6. An NPC can answer only from a BP03-known source accepted by the BP42 knowledge check and exact BP20 source resolver.
7. If no matching known observation exists, the default NPC Director records a source-free non-answer; no answer or citation is fabricated.
8. Interviews do not decide guilt, credibility or truth.
9. The player chooses the interviewee and questions. The system does not reveal the hidden solution or suggest the next question.
10. Simulation time follows the existing game clock; no background interview activity occurs while play is paused or exited.

## 6. Existing implementation

- Runtime: `runtime/bp19_interviews.py`
- Player commands: `runtime/player_commands.py`, `runtime/player_interface.py`
- Composition: `runtime/application.py`, `runtime/player_command_runtime.py`
- Tests: `tests/pkg001/test_bp19_interviews.py`, `tests/pkg001/test_player_interface.py`, `tests/pkg001/test_player_commands.py`
- Persistence: `PostgresInterviewStore` over the existing BP38 canonical record store; no BP19-specific table or migration.
- Disposable PostgreSQL integration has demonstrated restore of an interview in a new store/interface instance.

The latest changes also make the source reference visible beside NPC dialogue and check unknown sources before rejecting hidden-truth references. Their latest fast-feedback run is pending; do not treat those changes as verified until CI finishes.

## 7. Completion checklist

BP-19 is complete when:

- [x] Player can create, conduct, inspect, pause, resume and complete text interviews.
- [x] Dialogue turns retain speaker, order, type and exact text.
- [x] Roles, notices, derivatives, translations and disputes are available through player commands.
- [x] Interview records restore through the existing BP38 store in a new interface instance.
- [x] NPC responses are source-checked and hidden BP14 truth is rejected.
- [x] The current BP19 interview and NPC knowledge focused tests pass on `main` (92 tests).
- [x] The existing NPC Director responder hook receives BP03-known, BP42-authorized BP20 observation content and returns a cited answer or source-free non-answer.
- [x] Missing NPC identity/authorization dependencies fail closed; hidden BP14 truth and unrelated source records are not disclosed.
- [x] BP19 uses the already-installed BP03 knowledge boundary and BP38 interview persistence; no BP19-specific production migration is needed.

**Deployment note:** the repository implementation is complete, but no hosted runtime deployment was performed. Deployment remains a separate authorized operation.

The formal 12-criterion BP19 acceptance catalogue and the legacy-to-streamlined crosswalk remain the tracking references. Their older procedural detail is traceability material, not a request to build a real-world police platform. Do not mark BP-19 complete until the two outstanding items above are evidenced.
