# BP40-04 — Domain-specific nested blueprint workspaces

**Project:** Saltwater  
**Blueprint:** BP40 — Interface  
**Branch:** `main`  
**Verification:** [GitHub Actions run 48581396672](https://github.com/Joshuaogri/saltwater/actions/runs/48581396672)  
**Verified commit:** `8b8cc61972b57b80ff7cb9cb31ed81fcdf88701f`  
**Result:** PASS — focused automated verification

## Delivered

- Added `website/blueprint-workspaces.js` with a dedicated gameplay/workspace profile for each of BP01–BP44.
- Every profile explains its domain purpose, player-facing decisions, NPC Director responsibilities, record families, lifecycle and connected blueprint references.
- Each blueprint section now opens five further views: purpose and scope; gameplay workflow; records and history; player and NPC roles; connected blueprints.
- Cross-blueprint references are clickable and open the referenced BP workspace.
- BP32 remains the deeper institutional example: its Academy schools, pathways, course catalogue, assessments, qualifications, learner records and honours structure remain separately navigable.
- The website explicitly distinguishes design/workspace content from live records and connected domain actions.

## Verification

The BP40 focused workflow passed:

1. Python compile check for BP40 player interface modules.
2. 56 Python player command, workspace and interface tests.
3. JavaScript syntax checks for `app.js`, `academy-data.js` and `blueprint-workspaces.js`.
4. Eight browser catalogue tests, including:
   - 14 distinct Academy schools/offices;
   - eight mandatory Recruit School modules;
   - five Intelligence College progression levels;
   - Aviation qualification and renewal records;
   - individual honours assessment records;
   - complete dedicated content definitions for all 44 blueprints;
   - rendered-page navigation target checks across all blueprint sections and all five detail views;
   - five detailed section views;
   - BP32 career-long Academy scope.

## Boundaries

- This is a content/navigation increment, not a full browser end-to-end click test.
- It does not claim that all listed record families, lifecycle operations or cross-BP services are live.
- The authoritative player/runtime bridge, universal BP42 enforcement, full accessibility acceptance and the complete ten-criterion BP40 catalogue remain open.
- BP40 remains **PARTIAL**.

No production Neon write, migration, seed, upload, Vercel deployment or public deployment was performed.


## Follow-on increment — contextual links to existing screens

**Verification:** [BP40 focused run 48582035136](https://github.com/Joshuaogri/saltwater/actions/runs/48582035136) — PASS.

- Blueprint overview pages now display shortcuts to existing game screens where a corresponding screen is present.
- Nested section detail pages display the same contextual shortcuts.
- Verified mappings include BP02 → map; BP04 → property, businesses and organisations; BP32 → Academy/training; BP38 → record search; BP40 → player console; BP43 → acceptance/evidence.
- The route tests check every mapped destination against the known website routes. No non-existent route is advertised.
- All 11 browser/catalogue/rendering tests passed, including the new contextual-link tests.

These are navigation integrations to existing screens. They do not imply that the destination screen supports every record family described by its blueprint.


## Follow-on increment — keyboard navigation and focus

**Verification:** [BP40 focused run 48582417935](https://github.com/Joshuaogri/saltwater/actions/runs/48582417935) — PASS.

- Added a skip-to-main-content link.
- Added visible keyboard focus indicators for links, buttons, fields and other interactive controls.
- Added `aria-current="page"` to the active pinned workspace and blueprint navigation item.
- Moving to another screen returns keyboard focus to the main content region without a second scroll.
- Added regression tests for these accessibility behaviours.
- All 12 browser/catalogue/rendering tests passed.

This is a practical keyboard-accessibility improvement, not a claim of full WCAG or assistive-technology certification.


## Follow-on increment — live local command navigation

**Verification:** [BP40 focused run 48583074044](https://github.com/Joshuaogri/saltwater/actions/runs/48583074044) — PASS.

- The player command console now accepts local navigation commands: `help`, `where`, `home`, `map`, `records`, `property`, `businesses`, `organisations`, `academy`, `tests`, `workspace BP01–BP44`, and `back`.
- Unknown/gameplay commands are explicitly reported as not connected; they do not produce simulated results or mutate state.
- Nested routes retain the active BP identity in the sidebar, including BP32 Academy pages.
- All 14 browser/catalogue/rendering tests passed, including console command and nested-route tests.

This enables real website navigation through the command console, not authoritative police command execution.


## Bridge diagnostic command — 2026-12-10

The player console now accepts `bridge`, reports PKG-005 and PKG-006 as implemented, and separately reports that the trusted host credential provider and browser transport are not connected. The header and prompt use the same accurate host-bridge status. It remains a local diagnostic only and does not dispatch a gameplay command.

[BP40 focused verification run 48585372258](https://github.com/Joshuaogri/saltwater/actions/runs/48585372258) passed: 82 Python tests and 15 browser tests; JavaScript syntax check and Python compilation passed. The browser test confirms the bridge diagnostic does not invoke navigation or a game operation.
