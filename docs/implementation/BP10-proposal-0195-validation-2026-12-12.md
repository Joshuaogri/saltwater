# BP10 proposal 0195 validation results

Date: 2026-12-12  
Repository: `Joshuaogri/saltwater`, branch `main`  
Disposable Neon validation branch: `br-silent-cloud-bd7ezsmx`  
Parent: game-runtime branch `br-small-frog-bdu9xqr9`

## Result

Proposal 0195 was applied successfully to a disposable clone of the game-runtime branch after correcting the existing connector table constraint names. The disposable branch was used for all write tests; the game-runtime branch and default production branch were not changed by this validation.

A test-only player approval was created using an active player session in the disposable clone. The approval was explicitly labelled as a disposable test fixture and as fictional game-world approval.

The NPC review worker completed the 2,948-record batch:

| Outcome | Count |
|---|---:|
| Automatically mapped to a BP02 road segment and endpoint node | 1,936 |
| Routed to NPC exception review | 1,012 |
| Total reviewed | 2,948 |

The worker created exactly 1,936 approved connector records using the new `game_world_approved` / `game_world_authorised` states. These states are explicitly documented as game-world decisions, not real-world physical or legal verification.

## Acceptance checks passed

- Proposal DDL and function definitions applied successfully on the disposable branch.
- One authenticated active player session created the release-wide game-world approval.
- The worker processed all 2,948 access points without aborting.
- Connector count and unique access-point count both equal 1,936.
- The resolver returned a connector for a mapped access point.
- A second worker run returned 0 new mappings and 0 new exceptions, confirming idempotent processing.
- No connector was created for the 1,012 NPC exception records.
- All connector records reference the accepted BP02 release and the selected segment projection evidence.

## Live game-runtime schema installation

After disposable validation, Proposal 0195's schema, functions, constraints and grants were installed on the game-runtime branch only. The release-wide approval table and mapping review table remain empty; no player approval or access-point connector has been inserted yet. The default production branch remains untouched.

The Render player API now has an authenticated `POST /api/player/access-points/approve` endpoint. It derives the session UUID from the verified bearer credential, checks the configured player principal, records the player decision and invokes the NPC mapping worker in one database transaction. The API reads only aggregate mapping counts through a narrow SECURITY DEFINER function; the underlying review ledger remains unreadable to the API role. Player sign-in in the Render website invokes this endpoint using the current in-memory session credential.

## Remaining integration gates

- Bind the authenticated player session ID from the server-side game API to `authorise_bp02_gameworld_access_points`; never accept a caller-supplied session ID from an untrusted request body.
- Wire the trusted NPC Director/background worker to `review_bp02_access_points_gameworld`.
- Confirm the game API and patrol command path resolve these connectors in the live game-runtime branch.
- After those checks pass, apply the validated proposal to `br-small-frog-bdu9xqr9` only. Do not apply it to the default production branch.

## Scope

No BP02 source geography was changed. No real-world inspection, property-rights or legal-access claim was created. No BP02 geography rows, player approvals, mapping outcomes or connector rows were inserted into the live game-runtime branch during schema installation. The default production branch remains untouched.


## Superseding live game-runtime result — 2026-12-12

The earlier statement above that the live game-runtime branch had no player approval or connectors is historical and is superseded by the completed run below.

- Player approval was successfully recorded in `br-small-frog-bdu9xqr9` using an active authenticated player session. Approval ID: `06c60b2a-5ccd-4d83-a9fc-3d0fb5729f1c`.
- Proposal 0195's first-pass worker mapped 1,936 points and classified 1,012 as distance-only exceptions.
- Proposal 0196 was installed on the game-runtime branch. It resolves distance-only exceptions against the nearest existing public BP02 road segment, stores the actual offset and selects the nearer segment endpoint. It does not create or modify BP02 roads.
- The second-pass resolver successfully resolved 1,012 points; unresolved distance exceptions: 0.
- Final live game-runtime counts: 2,948 BP02 access points; 1 player approval; 1,936 first-pass mappings; 1,012 second-pass resolutions; 2,948 approved fictional game-world connectors; 2,948/2,948 successful resolver checks; 0 unresolved exceptions.
- The default production branch `br-still-cloud-bdvaw8u4` was not modified.
- This records fictional player-authorised game-world access and road-network routing, not real-world physical inspection or legal access verification.

The SQL functions were applied and invoked successfully on the game-runtime branch. Authenticated website/API sign-in automation and an end-to-end player command through the browser remain separate integration checks; the Chromium environment previously could not resolve the hosted game website.
