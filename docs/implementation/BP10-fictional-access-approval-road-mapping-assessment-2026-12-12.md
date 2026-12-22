# BP10 fictional access-point approval and road-mapping assessment

Date: 2026-12-12  
Target: Saltwater game-runtime Neon branch `br-small-frog-bdu9xqr9`  
Geography release: `SW-BP02-OPERATIONAL-GEOGRAPHY-V1`

## Player decision

The player has authorised all 2,948 BP02 access-point records for fictional in-game approval. This is a game-world governance decision. It is not a representation of real-world physical inspection, property rights, legal access, or external verification.

The implementation must record one release-scoped player decision and delegate only the resulting in-game connector-registration work to the NPC Director. It must not fabricate physical or legal evidence fields to satisfy the legacy per-access-point approval function.

## Runtime evidence

The runtime branch contains 2,948 access points, 367 road nodes, and 685 road segments in the accepted BP02 release. The current connector table is empty. The existing per-access-point connector registration function still requires a per-record BP30 decision and physical/legal evidence states; it therefore does not yet implement the player's release-wide fictional approval.

A nearest-node-only audit found all 2,948 points have a nearest node, but distance is not a valid proof of a road connection and is not used as the approval rule.

A segment-projection audit against the 685 BP02 road segments found:
- 1,936 access points within 50 metres of a road segment.
- 1,760 within 25 metres.
- 254 more than 250 metres from the nearest segment.
- Median nearest-segment distance: approximately 22.30 metres.
- 90th percentile: approximately 236.24 metres.
- Maximum: approximately 670.62 metres.

These figures are a geometry triage signal, not a statement that a road entrance physically exists.

## Required implementation

1. Add a BP30 release-scoped player approval record for `SW-BP02-OPERATIONAL-GEOGRAPHY-V1`, explicitly labelled `PLAYER_GAMEWORLD_APPROVAL` and covering the 2,948 in-game access-point decisions.
2. Authenticate the player through the existing game API identity context. Do not accept a caller-supplied player identity as proof of authority.
3. Update connector semantics so game-world approval is not mislabeled as real-world physical verification or legal authorization.
4. Deterministically project access-point coordinates onto BP02 road segments and choose a connector endpoint according to a documented routing rule. Preserve the segment and projection evidence in the audit record.
5. Automatically register only mappings that pass the deterministic mapping policy. Send ambiguous, distant, missing-coordinate, or otherwise unmappable records to the NPC exception queue.
6. Keep registration idempotent, append-only, tick-effective, and limited to the accepted BP02 release.
7. Verify resolver behaviour and actual in-game patrol/navigation use before claiming end-to-end completion.

## Change boundary

This assessment does not alter BP02 source geography, insert connector rows, create governance approvals, or modify the default production Neon branch. It does not apply a migration. The game-runtime branch remains the only intended deployment target for the next implementation step.
