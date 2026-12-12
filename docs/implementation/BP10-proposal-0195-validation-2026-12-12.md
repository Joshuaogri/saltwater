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

## Remaining integration gates

- Bind the authenticated player session ID from the server-side game API to `authorise_bp02_gameworld_access_points`; never accept a caller-supplied session ID from an untrusted request body.
- Wire the trusted NPC Director/background worker to `review_bp02_access_points_gameworld`.
- Confirm the game API and patrol command path resolve these connectors in the live game-runtime branch.
- After those checks pass, apply the validated proposal to `br-small-frog-bdu9xqr9` only. Do not apply it to the default production branch.

## Scope

No BP02 source geography was changed. No real-world inspection, property-rights or legal-access claim was created. No data was written to the live game-runtime branch or the default production branch during this validation.
