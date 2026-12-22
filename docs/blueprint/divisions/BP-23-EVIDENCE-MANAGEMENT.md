# BP-23 — Evidence Management

**Project:** Saltwater — fictional, text-first police simulation  
**Implementation status:** PARTIAL  
**Verification status:** FAST_FEEDBACK_PASSED — 40/40 jobs on `main`

## Simple game model

BP23 gives each exhibit a stable ID and tracks its source references, current holder/location, condition notes, packaging/seal labels and custody history. The user is the only human player; the NPC Director handles all NPC custodians and laboratory staff.

1. Register an exhibit from a BP22 recovery or another existing source reference. Incomplete intake may be provisional only when the missing information is explicitly recorded.
2. Accept initial custody into a named fictional custodian and storage location.
3. Record transfers as dispatched and pending. The receiving NPC must explicitly accept or reject; dispatch alone never changes the recorded custodian.
4. Add condition assessments, packaging and seal references without overwriting earlier history.
5. Link forensic submissions to BP24. Return from examination is a separate acknowledged custody event.
6. Quarantine an item when a discrepancy needs review. Preserve the event history and unresolved gaps.

## Ownership and boundaries

- BP22 owns scene control, search and recovery context; BP23 links to it without copying it.
- BP23 owns exhibit IDs and custody/continuity records.
- BP19/BP20/BP21 own their original interview, surveillance and intelligence records; BP23 stores references only.
- BP24 owns forensic methods, results and interpretation. BP23 records submission/return references only.
- Registration or custody does not establish authenticity, guilt, evidential weight or admissibility.
- No hidden-truth access, automatic guilt inference, media/binary storage or real-world procedural advice.
- NPC Director controls all NPC actors. All mechanics are fictional.
- BP38/BP39 own durable persistence. No Neon writes or migrations.

## Implementation

- Runtime: `runtime/bp23_evidence_management.py`
- Focused tests: `tests/pkg001/test_bp23_evidence_management.py` plus player-command coverage in `tests/pkg001/test_player_interface.py` and `tests/pkg001/test_player_commands.py`.
- Player commands: `evidence list/register/show/custody/transfer/accept/reject/condition/package/forensic-submit/forensic-return/quarantine`.
- Commands reuse `runtime/bp23_evidence_management.py` through `runtime/player_interface.py`; exhibits are currently in-session only and do not claim restart recovery.
- GitHub Actions fast-feedback run **48545744602** on commit `7859815619ce49d497d578d778db343d68a5ceb3` passed **40/40 jobs**, including `compile`, `fast-evidence-management` and `fast-player-interface`.

Detailed digital acquisition, cryptographic integrity workflows, complex seal/packaging hierarchies, multi-item manifests, disclosure/court interfaces, detailed retention/disposal, specialist contamination reviews, BP42 integration, durable BP38/BP39 storage and BP43 criterion-level evidence remain outstanding. BP23 remains PARTIAL; do not rebuild the working baseline.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
