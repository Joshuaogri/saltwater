# BP04 AC-F07 hidden-truth firewall regression evidence

**Date:** 2026-11-28  
**Status:** PARTIAL — central policy gate tested; complete application-route integration remains open.

## Scope tested

The Python regression workflow [46175832366](https://github.com/Joshuaogri/saltwater/actions/runs/46175832366) passed with the new `tests/pkg001/test_hidden_truth_firewall.py` suite.

The suite verifies:
- Exact, standalone, case-sensitive lowercase `bingo` is the only reveal trigger accepted for a player principal.
- Officer, administrator, operator, developer, service, system and test principals cannot reveal protected truth, even with the exact trigger.
- Ordinary information surfaces (case view, investigation lead, suspect record, search index, map, notification, report, export, analytics, logs, NPC dialogue, AI context and error message) receive default-deny decisions when requesting hidden truth.
- Authorization audit records contain decision metadata and do not contain the fixture's perpetrator IDs, accomplice IDs or protected truth payload.

## Boundary and remaining work

This validates the central authorization/reveal policy and its fail-closed default-deny behavior. It does **not** prove every live application query, map, notification, report, export, cache, NPC dialogue or AI-context route is connected to that policy, nor that hidden truth is physically isolated from all ordinary data stores and telemetry. The security integration checklist in `docs/security/ACTOR-AUTHORIZATION-AND-HIDDEN-TRUTH.md` remains authoritative for those outstanding tasks.

Accordingly AC-F07 moves from NOT VERIFIED to PARTIAL, not PASS.

No production Neon migration, import or write occurred.
