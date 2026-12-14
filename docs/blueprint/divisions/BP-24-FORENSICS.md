# BP-24 — Forensic Examination

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Automated verification:** PASSED — GitHub Actions run `48546863491` (30/30 jobs, including `fast-forensic-examination` and `fast-player-interface`)

## Purpose

BP24 records fictional forensic examination requests, examiner assignment, findings, quality review and reports. Keep it simple and use the existing NPC Director for NPC examiners and reviewers. The player remains the only human player.

## Ownership

- **BP23:** exhibit identity, packaging, custody, storage and transfers.
- **BP24:** examination requests, assigned examiner, method reference, findings, limitations, review and report.
- **BP15/BP16:** case and investigation.
- BP24 stores references to those records; it does not duplicate them.

## Compact workflow

1. Request an examination against one or more existing BP23 exhibit references, with case, purpose, question, discipline, method and authority references.
2. NPC Director or player accepts and assigns an examiner and method, or rejects/cancels the request.
3. The assigned examiner records text findings as OBSERVATION, RESULT, INTERPRETATION or LIMITATION.
4. Work moves through IN_PROGRESS, COMPLETED and REVIEWED.
5. A reviewed examination may issue a report. Later clarifications are addenda; the original report and findings remain unchanged.

## Rules

- Every action has a player/NPC Director actor, unique event ID and monotonic in-game tick.
- Findings require an assigned examiner and preserve method reference and limitations.
- Negative, inconclusive and limited findings are allowed; no forced positive result.
- Forensic findings do not identify guilt, access BP14 hidden truth or decide a case.
- Text only: no audio, video, image or binary payloads.
- No background/off-screen examination while the player is absent.
- No database persistence or Neon writes in this compact runtime baseline; durable storage remains with BP38/BP39.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
